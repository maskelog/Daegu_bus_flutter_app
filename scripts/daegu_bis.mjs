import { isAbsolute } from 'node:path';

// Public service 15139134. This is a stop reference, NOT precise vehicle GPS.
const endpoint = 'https://apis.data.go.kr/6270000/dbmsapi02/getPos02';
const intervalMs = 90_000;
const code = (s) => typeof s === 'string' && /^\d{10}$/.test(s);
const trim = (s) => typeof s === 'number' || typeof s === 'string' ? String(s).trim() : '';

export async function readDaeguStops(path) {
  if (!isAbsolute(path) || /^[\\/]{2}/.test(path)) throw new Error('Invalid stop DB path');
  // Loaded only when public BIS is explicitly configured (Node 22.13+).
  const { DatabaseSync } = await import('node:sqlite');
  const db = new DatabaseSync(path, { readOnly: true, allowExtension: false });
  try {
    const stops = new Map();
    // The bundled DB's five-digit bsId is NOT the portal's ten-digit bsId.
    const rows = db.prepare('SELECT station_id, latitude, longitude, route_list FROM bus_stops');
    for (const row of rows.iterate()) {
      const { station_id: id, latitude, longitude } = row;
      if (!code(id) || !Number.isFinite(latitude) || !Number.isFinite(longitude) ||
          !(latitude >= 35.3 && latitude <= 36.7 && longitude >= 128 && longitude <= 129.5)) continue;
      const routes = new Set(trim(row.route_list).split(',').map(trim));
      // Ambiguous identifiers must never pick an arbitrary coordinate.
      stops.set(id, stops.has(id) ? null : { latitude, longitude, routes });
    }
    return stops;
  } finally {
    db.close();
  }
}

function normalize(payload, routeId, number, stops, fetchedAt) {
  const data = payload?.response ?? payload;
  const header = data?.header;
  const result = trim(header?.resultCode);
  if (!header || header.success === false ||
      (result && !['0', '00', '0000', 'NORMAL_SERVICE'].includes(result)) ||
      (!result && header.success !== true)) return [];
  const items = data.body?.items?.item ?? data.body?.items ?? data.body;
  const rows = Array.isArray(items) ? items : [items];
  const markers = new Map();
  for (const row of rows) {
    if (!row || trim(row.routeNo) !== number ||
        (row.routeId != null && trim(row.routeId) !== routeId)) continue;
    const id = trim(row.bsId);
    const stop = stops.get(id);
    if (!code(id) || !stop?.routes.has(number)) continue;
    // One marker per stop. Never use a plate, infer vehicle GPS, or convert arTime
    // to an observation time. fetchedAt only bounds the age of this proxy result.
    markers.set(id, {
      source: 'DAEGU_BIS_STOP', busNumber: number,
      latitude: stop.latitude, longitude: stop.longitude, fetchedAt,
    });
    if (markers.size >= 120) break;
  }
  return [...markers.values()];
}

async function readBounded(response) {
  if (!response.ok || !response.body) throw new Error('BIS not available');
  const chunks = [];
  let size = 0;
  for await (const chunk of response.body) {
    size += chunk.length;
    if (size > 512 * 1024) throw new Error('BIS response too large');
    chunks.push(chunk);
  }
  return JSON.parse(Buffer.concat(chunks).toString('utf8'));
}

export async function publicBis({
  key, routeMap, dbPath, fetchImpl = fetch, now = Date.now,
  loadStops = readDaeguStops, maxDaily = 900,
}) {
  if (!key && !routeMap && !dbPath) return null;
  if (!key?.trim() || !routeMap || !dbPath) throw new Error('Incomplete BIS configuration');
  const serviceKey = /%[0-9a-f]{2}/i.test(key) ? decodeURIComponent(key.trim()) : key.trim();
  const routes = new Map(Object.entries(JSON.parse(routeMap)));
  if (!routes.size || [...routes].some(([id, n]) => !code(id) || typeof n !== 'string' ||
      !/^[가-힣A-Za-z0-9][가-힣A-Za-z0-9 .·()-]{0,23}$/.test(n))) {
    throw new Error('Invalid public BIS route map');
  }
  const stops = await loadStops(dbPath);
  const cache = new Map();
  let day;
  let used = 0;
  async function request(routeId) {
    const today = new Date(now() + 9 * 3600_000).toISOString().slice(0, 10);
    if (today !== day) { day = today; used = 0; }
    if (used >= maxDaily) return [];
    used++;
    const uri = new URL(endpoint);
    uri.search = new URLSearchParams({ serviceKey, routeId });
    const response = await fetchImpl(uri, {
      headers: { accept: 'application/json' }, redirect: 'error',
      signal: AbortSignal.timeout(2500),
    });
    const data = await readBounded(response);
    return normalize(data, routeId, routes.get(routeId), stops, new Date(now()).toISOString());
  }
  return {
    has: (id) => routes.has(id),
    async positions(id) {
      if (!routes.has(id)) return [];
      const cached = cache.get(id);
      if (cached && now() < cached.expires) return cached.work;
      // Simultaneous clients and provider failures share this per-route cooldown.
      const work = request(id).catch(() => []);
      cache.set(id, { expires: now() + intervalMs, work });
      return work;
    },
  };
}
