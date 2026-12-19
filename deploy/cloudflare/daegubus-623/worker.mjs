import { connect } from 'cloudflare:sockets';

const site = 'https://daegubus-623.blitzmaske.workers.dev';
const host = 'accubus.daegu.go.kr';
const samplePath = '/api/precision/daegu-sample?routeId=3000623002';
const statusPath = '/ops/status';
const tlsPath = '/ops/tls';

// ---- Validated v3 parser from the application; no direct raw GPS fallback. ----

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

function candidates(payload) {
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

function observation(payload, candidate, now) {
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


// ---- Public ingress. No requests forwarded before authentication. ----
function response(code, payload) {
  return Response.json(payload, {
    status: code,
    headers: {'Cache-Control':'private, no-store', 'X-Content-Type-Options':'nosniff'},
  });
}
const unavailable = () => response(503, {error:'unavailable'});
const hidden = () => response(404, {error:'not_found'});

async function authorized(req, env) {
  const expected = env.PILOT_SHA256;
  if (!/^[0-9a-f]{64}$/.test(expected ?? '')) return false;
  const match = /^Bearer ([A-Za-z0-9_-]{43})$/.exec(req.headers.get('Authorization') ?? '');
  if (!match) return false;
  const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(match[1])));
  let different = 0;
  for (let i = 0; i < 32; i++) different |= digest[i] ^ parseInt(expected.slice(i*2,i*2+2),16);
  return different === 0;
}
export default {
  async fetch(request, env) {
    try {
      const u = new URL(request.url);
      const path = u.pathname + u.search;
      if (u.origin !== site || request.method !== 'POST' ||
          ![samplePath, statusPath, tlsPath].includes(path) ||
          request.headers.has('origin') || request.headers.has('transfer-encoding') ||
          (request.headers.get('content-length') ?? '0') !== '0' ||
          (path === samplePath && request.headers.get('x-bus-action') !== 'manual-sample') ||
          !(await authorized(request, env))) return hidden();
      if (request.body && !request.headers.has('content-length')) return hidden();
      if (path === samplePath && env.CITY_ENABLED !== '1') return unavailable();
      const store = env.CITY_BUDGET;
      const object = store.get(store.idFromName('daegu-623-v1'));
      // Do not forward Authorization, client cookies, IP, coordinates or any headers.
      return await object.fetch('https://internal' + path, {
        method: 'POST', headers:{'x-city-enabled':env.CITY_ENABLED === '1' ? '1' : '0'},
      });
    } catch { return unavailable(); }
  },
};

// All instances resolve the same permanent SQLite row. Reserve the entire
// batch synchronously, fail closed on storage error and never refund a slot.
export class CityBudget {
  constructor(ctx) {
    this.storage = ctx.storage;
    this.db = ctx.storage.sql;
    this.db.exec('CREATE TABLE IF NOT EXISTS quota (id INTEGER PRIMARY KEY, day INTEGER NOT NULL, used INTEGER NOT NULL, next INTEGER NOT NULL)');
  }
  reserve(now, cost) {
    return this.storage.transactionSync(() => {
      const day = Math.floor((now + kstMs) / dayMs);
      const reset = (day+1)*dayMs-kstMs;
      const [old] = this.db.exec('SELECT day, used, next FROM quota WHERE id=1').toArray();
      if (old && (old.day > day || old.used < 0 || old.used > 24)) throw Error('quota');
      const used = old?.day === day ? old.used : 0;
      // Avoid splitting a timed batch across two Korean calendar days.
      const next = Math.max(old?.next ?? 0, used + cost > 24 || reset - now < 15000 ? reset : 0);
      const wait = Math.max(0, Math.ceil((next-now)/1000));
      if (!cost || wait) return {allowed:false,used,wait};
      this.db.exec('INSERT OR REPLACE INTO quota(id,day,used,next) VALUES (1,?,?,?)',day,used+cost,now+cooldownMs);
      return {allowed:true, used:used+cost, wait:300};
    });
  }
  async fetch(request) {
    try {
      const u = new URL(request.url), path = u.pathname + u.search;
      const live = request.headers.get('x-city-enabled') === '1';
      if (request.method !== 'POST' || ![samplePath,statusPath,tlsPath].includes(path)) return hidden();
      if (path === samplePath && !live) return unavailable();
      const cost = path === statusPath ? 0 : path === tlsPath ? 1 : 2;
      const q = this.reserve(Date.now(), cost);
      if (cost === 0) return response(200, {enabled:live, used:q.used, retryAfter:q.wait});
      if (!q.allowed) return response(429, {routeId:route,partial:true,buses:[],retryAfter:q.wait});
      await this.storage.sync();
      if (path === tlsPath) return await tlsCheck();
      const bus = await readSample();
      return response(bus ? 200 : 429, {
        routeId:route, partial:true,retryAfter:300,buses:bus?[bus]:[],
      });
    } catch { return unavailable(); }
  }
}

// No HTTP payload, write or certificate exception. "opened" is connectivity
// evidence only; actual fetch support must be verified on a separate user tap.
async function tlsCheck() {
  let socket, timer;
  try {
    socket = connect({hostname:host,port:8095},{secureTransport:'on'});
    socket.closed.catch(()=>{});
    await Promise.race([socket.opened, new Promise((_, reject)=>{
      timer = setTimeout(()=>reject(Error('timeout')),4000);
    })]);
    return response(200,{tlsSocketOpened:true,httpTested:false,retryAfter:300});
  } catch {
    return response(502,{tlsSocketOpened:false,httpTested:false,retryAfter:300});
  } finally {
    clearTimeout(timer);
    if (socket) socket.close().catch(()=>{});
  }
}

async function readSample() {
  let spent = 0;
  async function read(path) {
    if (++spent > 2) throw Error('limit');
    const res = await fetch(root + path, {
      method:'GET',headers:{Accept:'application/json'},redirect:'manual',
      cache:'no-store', signal:AbortSignal.timeout(2500),
    });
    const date = res.headers.get('date');
    if (res.status !== 200 || !res.body || (date && !(Math.abs(Date.parse(date)-Date.now()) < maxAgeMs)) ||
        !(Number(res.headers.get('age') ?? '0') < 90)) throw Error('upstream');
    const reader = res.body.getReader();
    const decoder = new TextDecoder('utf-8',{fatal:true});
    let size = 0, text = '';
    try {
      for (;;) {
        const {value,done} = await reader.read();
        if (done) break;
        size += value.byteLength;
        if (size > 262144) throw Error('length');
        text += decoder.decode(value,{stream:true});
      }
      return JSON.parse(text + decoder.decode());
    } finally { await reader.cancel().catch(()=>{}); }
  }
  // Exactly one allowlisted route, first eligible vehicle only. Never retry.
  const first = candidates(await read('/realtime/pos/3000623002?routeTCd=g'))[0];
  if (!first) return null;
  const payload = await read('/realtime/vhcPos/' + first.id + '?posNo=0');
  return observation(payload, first, Date.now());
}

