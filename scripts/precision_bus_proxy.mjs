import { createServer } from 'node:http';
import { pathToFileURL } from 'node:url';
import { daeguSnapshot } from './daegu_snapshot.mjs';
import { publicBis } from './daegu_bis.mjs';
import { manualDaegu } from './daegu_manual.mjs';

const upstreamRoot = 'https://apis.data.go.kr/B551982/rte/';
const pageSize = 500;
const cacheMillis = 20_000;
const freshMillis = 90_000;
const trim = (value) => typeof value === 'string' || typeof value === 'number'
  ? String(value).trim() : '';
const code = (s) => /^\d{10}$/.test(s);
const ident = (s) => /^[\p{L}\d_-]{1,48}$/u.test(s);
const zone = '+09:00';
const kstDay = (now) => new Date(now + 9 * 3600_000).toISOString().slice(0, 10);

export function collectTime(value) {
  const raw = trim(value);
  if (/^\d{14}$/.test(raw)) {
    return Date.parse(raw.replace(/^(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})$/,
      '$1-$2-$3T$4:$5:$6') + zone);
  }
  const date = raw.replace(' ', 'T');
  if (!/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d+)?(?:Z|[+-]\d\d:\d\d)?$/.test(date)) {
    return NaN;
  }
  return Date.parse(/(?:Z|[+-]\d\d:\d\d)$/.test(date) ? date : date + zone);
}

export function unpack(payload) {
  const response = payload?.response ?? payload;
  const header = response?.header;
  const body = response?.body;
  const result = trim(header?.resultCode);
  if (!['00', '0', '0000', 'NORMAL_SERVICE'].includes(result) || !body) {
    throw new Error('Provider did not return an authorized success response');
  }
  const records = Array.isArray(body) ? body : body.items?.item ?? body.items ?? body.item;
  const items = Array.isArray(records) ? records
    : (records && typeof records === 'object' && ('rteId' in records)) ? [records] : [];
  const totalValue = Number(body.totalCount);
  const totalCount = body.totalCount != null && Number.isSafeInteger(totalValue) && totalValue >= 0
    ? totalValue : null;
  return { items, totalCount };
}

export function parseRouteMap(raw) {
  const map = new Map();
  const root = JSON.parse(raw || '{}');
  if (!root || Array.isArray(root) || typeof root !== 'object') throw new Error('Invalid route map');
  for (const [appRouteId, e] of Object.entries(root)) {
    const area = trim(e?.stdgCd);
    const routes = Array.isArray(e?.routeIds) ? e.routeIds.map(trim) : [];
    const number = trim(e?.routeNo);
    if (!ident(appRouteId) || !code(area) || !number || number.length > 24 ||
        !routes.length || routes.some((r) => !ident(r))) throw new Error('Invalid route mapping entry');
    map.set(appRouteId, { area, routes: new Set(routes), number });
  }
  return map;
}

export function selectPositions(records, entry, now = Date.now()) {
  const newest = new Map();
  for (const row of records) {
    if (trim(row?.stdgCd) !== entry.area || !entry.routes.has(trim(row?.rteId))) continue;
    if (trim(row.evtType).toUpperCase() !== 'GNSS') continue;
    const vehicleId = trim(row.vhclNo);
    const lat = Number(row.lat);
    const lng = Number(row.lot);
    const observedAt = collectTime(row.gthrDt);
    if (!ident(vehicleId) || !(lat >= 32 && lat <= 39 && lng >= 124 && lng <= 132) ||
        !Number.isFinite(observedAt) || observedAt > now + 10_000 ||
        now - observedAt > freshMillis) continue;
    if ((newest.get(vehicleId)?.time ?? -Infinity) >= observedAt) continue;
    const bearing = trim(row.oprDrct) ? Number(row.oprDrct) : NaN;
    newest.set(vehicleId, {
      time: observedAt,
      vehicle: {
        busNumber: entry.number, source: 'KLID_GNSS',
        latitude: lat, longitude: lng,
        observedAt: new Date(observedAt).toISOString(),
        ...(Number.isFinite(bearing) && bearing >= 0 && bearing < 360 ? { bearing } : {}),
      }
    });
  }
  // Older clients still deduplicate by vehicleId. A response-local ordinal
  // preserves this contract without exposing the provider's vehicle number.
  return [...newest.values()].slice(0, 120).map(({ vehicle }, i) => ({
    ...vehicle, vehicleId: String(i + 1),
  }));
}

export function provider({ serviceKey, fetchImpl = fetch, maxPages = 3, maxDaily = 4500, now = Date.now }) {
  const memo = new Map();
  const pending = new Map();
  let used = 0;
  let day = '';
  async function load(operation, area) {
    if (!serviceKey || !code(area) || !['rtm_loc_info', 'mst_info'].includes(operation)) {
      throw new Error('Provider is not configured');
    }
    const items = [];
    for (let page = 1; page <= maxPages; page++) {
      const today = kstDay(now());
      if (today !== day) { used = 0; day = today; }
      if (used >= maxDaily) throw new Error('Provider budget exhausted');
      used++;
      const uri = new URL(operation, upstreamRoot);
      uri.search = new URLSearchParams({
        serviceKey, stdgCd: area, pageNo: String(page), numOfRows: String(pageSize), type: 'JSON',
      });
      const response = await fetchImpl(uri, {
        headers: { accept: 'application/json' },
        redirect: 'error',
        signal: AbortSignal.timeout(3500),
      });
      if (!response.ok) throw new Error('Provider request not successful');
      const result = unpack(await response.json());
      items.push(...result.items);
      if (result.items.length === 0 || (result.totalCount == null
        ? result.items.length < pageSize : items.length >= result.totalCount)) break;
    }
    return items;
  }

  return (operation, area) => {
    const slot = operation + ':' + area;
    const hit = memo.get(slot);
    if (hit && hit.expires > now()) return Promise.resolve(hit.rows);
    if (pending.has(slot)) return pending.get(slot);
    const work = load(operation, area).then((rows) => {
      memo.set(slot, { rows, expires: now() + cacheMillis });
      return rows;
    }).catch((error) => {
      // A short cooldown protects the provider after a 401/429/outage.
      memo.set(slot, { rows: [], expires: now() + cacheMillis });
      throw error;
    }).finally(() => pending.delete(slot));
    pending.set(slot, work);
    return work;
  };
}

export function createHandler({ routes, readRows, city, bis, manual, now = Date.now }) {
  return async (req, res) => {
    const send = (statusCode, data) => {
      res.writeHead(statusCode, {
        'Content-Type': 'application/json; charset=utf-8',
        'Cache-Control': 'no-store',
      });
      res.end(JSON.stringify(data));
    };
    let url;
    try { url = new URL(req.url || '/', 'http://localhost'); }
    catch { send(400, { error: 'bad_request' }); return; }
    const routeId = url.searchParams.get('routeId') ?? '';
    if (url.pathname === '/api/precision/daegu-sample' && req.method === 'POST' &&
        manual?.has(routeId) && url.searchParams.size === 1 &&
        req.headers?.['x-bus-action'] === 'manual-sample' && !req.headers.origin &&
        !req.headers['transfer-encoding'] && !Number(req.headers['content-length'])) {
      const { status, ...result } = await manual.request(routeId);
      send(status, { routeId, ...result });
      return;
    }
    if (url.pathname !== '/api/precision/positions' || req.method !== 'GET') {
      send(404, { error: 'not_found' });
      return;
    }
    const mapped = routes.get(routeId);
    const local = city?.has(routeId);
    const nearStop = bis?.has(routeId);
    if (!mapped && !local && !nearStop) { send(404, { error: 'route_not_configured' }); return; }
    // Select a single source. Never pair or count vehicles across different feeds.
    const positions = local ? await city.positions(routeId) : [];
    if (positions.length) { send(200, { routeId, buses: positions }); return; }
    if (mapped) {
      try {
        const rows = await readRows('rtm_loc_info', mapped.area);
        const buses = selectPositions(rows, mapped, now());
        if (buses.length) { send(200, { routeId, buses }); return; }
      } catch {
        // Never log URLs, headers or provider bodies containing a service key.
        if (!nearStop) { send(503, { error: 'precision_unavailable' }); return; }
      }
    }
    send(200, { routeId, buses: nearStop ? await bis.positions(routeId) : [] });
  };
}

async function main() {
  const { PRECISION_BUS_SERVICE_KEY: serviceKey, PRECISION_BUS_ROUTE_MAP: raw,
    PRECISION_BUS_PORT: port = '8081' } = process.env;
  const probe = process.argv[2] === '--probe';
  const keyValue = serviceKey?.trim() ?? '';
  const key = /%[0-9a-f]{2}/i.test(keyValue) ? decodeURIComponent(keyValue) : keyValue;
  if (probe && !key) throw new Error('Set PRECISION_BUS_SERVICE_KEY on the server');
  const readRows = provider({ serviceKey: key, maxPages: probe ? 8 : 3 });
  if (probe) {
    const [area, wanted] = process.argv.slice(3);
    if (!code(area) || !wanted?.trim()) throw new Error('Usage: --probe <10-digit area code> <route number>');
    const [routes, rows] = await Promise.all([readRows('mst_info', area), readRows('rtm_loc_info', area)]);
    const candidates = routes.filter((row) => trim(row?.stdgCd) === area && trim(row.rteNo) === wanted)
      .map((row) => ({
        routeId: trim(row.rteId), start: trim(row.stpnt), end: trim(row.edpnt),
        freshGnss: selectPositions(rows, { area, routes: new Set([trim(row.rteId)]), number: wanted }).length,
      }));
    console.log(JSON.stringify({ area, wanted, routesRead: routes.length, positionsRead: rows.length, candidates }));
    return;
  }
  const routes = parseRouteMap(raw);
  const city = daeguSnapshot({
    path: process.env.PRECISION_BUS_DAEGU_FILE,
    routeMap: process.env.PRECISION_BUS_DAEGU_ROUTES,
  });
  const bis = await publicBis({
    key: process.env.PRECISION_BUS_BIS_SERVICE_KEY,
    routeMap: process.env.PRECISION_BUS_BIS_ROUTES,
    dbPath: process.env.PRECISION_BUS_BIS_STOPS_DB,
  });
  const manual = manualDaegu({ enabled: process.env.PRECISION_BUS_DAEGU_MANUAL === '1' });
  if ((routes.size && !key) || (!routes.size && !city && !bis && !manual)) throw new Error('Missing route or provider');
  const parsedPort = Number(port);
  if (!Number.isInteger(parsedPort) || parsedPort < 1024 || parsedPort > 65535) throw new Error('Invalid server port');
  createServer(createHandler({ routes, readRows, city, bis, manual })).listen(parsedPort, '127.0.0.1', () => {
    console.log('Precision bus proxy listening on loopback port ' + parsedPort);
  });
}

if (process.argv[1] && pathToFileURL(process.argv[1]).href === import.meta.url) {
  main().catch(() => {
    console.error('Precision bus proxy failed: check environment, route map or provider access (no secrets logged).');
    process.exitCode = 1;
  });
}
