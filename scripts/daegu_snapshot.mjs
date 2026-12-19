import { constants } from 'node:fs';
import { open } from 'node:fs/promises';
import { isAbsolute } from 'node:path';

const maxBytes = 512 * 1024;
const maxAgeMs = 90_000;
const cacheMs = 5_000;
const source = 'DAEGU_ACCUBUS';

// No network client here. Only a trusted local operator can replace the file.
async function readSnapshot(path) {
  const file = await open(path, constants.O_RDONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK);
  try {
    const stat = await file.stat();
    if (!stat.isFile() || stat.size < 1 || stat.size > maxBytes ||
        (process.platform !== 'win32' && (stat.mode & 0o007))) return null;
    const buffer = Buffer.alloc(stat.size + 1);
    const { bytesRead } = await file.read(buffer, 0, buffer.length, 0);
    if (bytesRead !== stat.size) return null;
    return JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(buffer.subarray(0, bytesRead)));
  } finally {
    await file.close();
  }
}

function parseRoutes(raw) {
  const root = JSON.parse(raw);
  if (!root || typeof root !== 'object' || Array.isArray(root) || !Object.keys(root).length) {
    throw new Error('Invalid Daegu route map');
  }
  const map = new Map();
  for (const [routeId, config] of Object.entries(root)) {
    const { routeNo, moveDirs } = config ?? {};
    if (!/^\d{10}$/.test(routeId) || typeof routeNo !== 'string' ||
        !/^[가-힣A-Za-z0-9][가-힣A-Za-z0-9 .·()-]{0,23}$/.test(routeNo) ||
        !Array.isArray(moveDirs) || !moveDirs.length ||
        moveDirs.some((dir) => dir !== '0' && dir !== '1')) {
      throw new Error('Invalid Daegu route mapping entry');
    }
    map.set(routeId, { routeNo, directions: new Set(moveDirs) });
  }
  return map;
}

function normalize(payload, routes, now) {
  const byRoute = new Map();
  if (payload?.source !== source || !Array.isArray(payload.positions) ||
      payload.positions.length > 2048) return byRoute;
  for (const row of payload.positions) {
    const route = routes.get(row?.routeId);
    if (!route || !route.directions.has(row.moveDir) ||
        ('routeNo' in row && row.routeNo !== route.routeNo)) continue;
    const { vehicleRef, xPos, yPos, observedAt } = row;
    if (typeof vehicleRef !== 'string' || !/^[A-Za-z0-9_-]{1,32}$/.test(vehicleRef) ||
        !Number.isFinite(xPos) || !Number.isFinite(yPos) ||
        !(xPos >= 128 && xPos <= 129.5 && yPos >= 35.3 && yPos <= 36.7)) continue;

    // Require the original instant including date. Never infer today from HHmmss
    // or re-stamp a stale source observation with the file's modification time.
    if (typeof observedAt !== 'string' ||
        !/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d{3})?Z$/.test(observedAt)) continue;
    const time = Date.parse(observedAt);
    if (!Number.isFinite(time) || time > now || now - time >= maxAgeMs ||
        new Date(time).toISOString() !== (observedAt.length === 20 ? observedAt.slice(0, -1) + '.000Z' : observedAt)) {
      continue;
    }
    if (!byRoute.has(row.routeId)) byRoute.set(row.routeId, new Map());
    const vehicles = byRoute.get(row.routeId);
    if ((vehicles.get(vehicleRef)?.time ?? -Infinity) >= time) continue;
    vehicles.set(vehicleRef, {
      time,
      bus: {
        source, busNumber: route.routeNo, latitude: yPos, longitude: xPos,
        observedAt: new Date(time).toISOString(),
      },
    });
  }
  // Drop operator-only references before retaining anything in shared memory.
  for (const [key, rows] of byRoute) {
    byRoute.set(key, [...rows.values()].sort((a, b) => b.time - a.time).slice(0, 120));
  }
  return byRoute;
}

export function daeguSnapshot({
  path, routeMap, now = Date.now, read = readSnapshot,
}) {
  if (!path && !routeMap) return null;
  if (!path || !routeMap || !isAbsolute(path) || /^[\\/]{2}/.test(path)) {
    throw new Error('Set both a private local snapshot file and its Daegu route map');
  }
  const routes = parseRoutes(routeMap);
  let pending;
  let cached = new Map();
  let expires = 0;
  return {
    has: (id) => routes.has(id),
    async positions(id) {
      if (!routes.has(id)) return [];
      if (now() >= expires) {
        pending ??= Promise.resolve().then(() => read(path))
          .then((data) => { cached = normalize(data, routes, now()); })
          .catch(() => { cached = new Map(); })
          .finally(() => { expires = now() + cacheMs; pending = null; });
        await pending;
      }
      const at = now();
      return (cached.get(id) ?? [])
        .filter(({ time }) => time <= at && at - time < maxAgeMs)
        .map(({ bus }) => bus);
    },
  };
}
