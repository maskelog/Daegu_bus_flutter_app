// Opt-in, user-initiated sample of the public city map. Never called from GET.
const root = 'https://accubus.daegu.go.kr:8095/dbms_web_api';
const route = '3000623002';
const dayMs = 86_400_000;
const kstMs = 9 * 3_600_000;
const cooldownMs = 300_000;
const maxAgeMs = 90_000;
const trim = (s) => typeof s === 'number' || typeof s === 'string' ? String(s).trim() : '';

function body(payload) {
  const header = payload?.header;
  if (header?.success != null && ![true, 'true', 'Y', '1', 1].includes(header.success)) return null;
  if (header?.resultCode != null && !['0', '00', '0000', '200', 'NORMAL_SERVICE'].includes(trim(header.resultCode))) {
    return null;
  }
  return payload?.body;
}

export function candidates(payload) {
  const rows = body(payload);
  if (!Array.isArray(rows) || rows.length > 500) return [];
  const selected = new Map();
  for (const row of rows) {
    const id = trim(row?.crfId);
    const direction = trim(row?.moveDir);
    if (trim(row?.routeId) !== route || !/^[A-Za-z0-9_-]{1,32}$/.test(id) ||
        !/^[01]$/.test(direction) || (row.routeNo != null && trim(row.routeNo) !== '623')) continue;
    if (!selected.has(id)) selected.set(id, { id, direction });
    if (selected.size === 2) break;
  }
  return [...selected.values()];
}

export function observation(payload, candidate, now) {
  const row = body(payload);
  if (!row || trim(row.routeId) !== route || trim(row.crfId) !== candidate.id ||
      trim(row.moveDir) !== candidate.direction) return null;
  // The city's initial map feature is seeded *after* its ordered vertex
  // loop. A single snapshot has no animation clock: never interpolate, pick
  // the first point, or substitute raw GPS when the display point is absent.
  const path = row.vertexList;
  if (!Array.isArray(path) || !path.length) return null;
  const vertex = path[path.length - 1];
  if (!vertex || (vertex.routeId != null && trim(vertex.routeId) !== route) ||
      (vertex.crfId != null && trim(vertex.crfId) !== candidate.id) ||
      (vertex.moveDir != null && trim(vertex.moveDir) !== candidate.direction)) return null;
  const x = trim(vertex.xPos);
  const y = trim(vertex.yPos);
  if (!/^\d{3}(?:\.\d+)?$/.test(x) || !/^\d{2}(?:\.\d+)?$/.test(y)) return null;
  const longitude = Number(x);
  const latitude = Number(y);
  if (!(longitude >= 128 && longitude <= 129.5 && latitude >= 35.3 && latitude <= 36.7)) return null;
  // The detail record owns the observation time. Vertices need not have gpsTm.
  const tm = trim(row.gpsTm);
  if (!/^(?:[01]\d|2[0-3])[0-5]\d[0-5]\d$/.test(tm)) return null;
  const seconds = Number(tm.slice(0, 2)) * 3600 + Number(tm.slice(2, 4)) * 60 + Number(tm.slice(4));
  let time = Math.floor((now + kstMs) / dayMs) * dayMs - kstMs + seconds * 1000;
  if (time - now > dayMs / 2) time -= dayMs;
  if (time > now || now - time >= maxAgeMs) return null;
  return {
    source: 'DAEGU_ACCUBUS', coordinateSource: 'WEB_LAST_VERTEX',
    latitude, longitude, busNumber: '623',
    observedAt: new Date(time).toISOString(),
  };
}

export function manualDaegu({ enabled = false, fetchImpl = fetch, now = Date.now } = {}) {
  if (enabled !== true) return null;
  if (process.env.NODE_TLS_REJECT_UNAUTHORIZED === '0') throw new Error('TLS verification required');
  let pending;
  let day;
  let used = 0;
  let next = 0;
  let cached = [];
  async function load(path) {
    const today = Math.floor((now() + kstMs) / dayMs);
    if (today !== day) { day = today; used = 0; }
    if (used >= 24) throw new Error('Daily limit');
    used++;
    const response = await fetchImpl(root + path, {
      headers: { accept: 'application/json' }, redirect: 'error',
      cache: 'no-store', signal: AbortSignal.timeout(2000),
    });
    if (!response.ok || !response.body) throw new Error('Map sample unavailable');
    const date = response.headers.get('date');
    if ((date && !(Math.abs(Date.parse(date) - now()) < maxAgeMs)) ||
        Number(response.headers.get('age')) >= 90) throw new Error('Old response');
    const chunks = [];
    let length = 0;
    for await (const chunk of response.body) {
      length += chunk.length;
      if (length > 256 * 1024) throw new Error('Map sample too large');
      chunks.push(chunk);
    }
    return JSON.parse(Buffer.concat(chunks).toString('utf8'));
  }
  async function sample() {
    const list = candidates(await load('/realtime/pos/' + route + '?routeTCd=g'));
    const rows = [];
    for (const vehicle of list) {
      try {
        const detail = await load('/realtime/vhcPos/' + vehicle.id + '?posNo=0');
        const bus = observation(detail, vehicle, now());
        if (bus) rows.push(bus);
      } catch {
        // Stop the batch after an upstream failure; never probe a replacement.
        break;
      }
    }
    return rows;
  }
  return {
    has: (id) => id === route,
    async request(id) {
      if (id !== route) return { status: 404 };
      const at = now();
      const today = Math.floor((at + kstMs) / dayMs);
      if (!pending && at >= next && (day !== today || used < 24)) {
        next = at + cooldownMs;
        cached = [];
        pending = sample().then((rows) => { cached = rows; })
          .catch(() => { cached = []; }).finally(() => { pending = null; });
      }
      if (pending) await pending;
      const current = now();
      const buses = cached.filter(({ observedAt }) => {
        const age = current - Date.parse(observedAt);
        return age >= 0 && age < maxAgeMs;
      });
      const reset = used >= 24 ? (day + 1) * dayMs - kstMs : 0;
      const retryAfter = Math.max(1, Math.ceil((Math.max(next, reset) - current) / 1000));
      return { status: buses.length ? 200 : 429, buses, partial: true, retryAfter };
    },
  };
}
