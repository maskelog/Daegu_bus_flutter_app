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


// ---- Public ingress. Authenticate before touching storage or reading JSON. ----
// One owner + at most 15 additional private installations. The publisher is
// separate from the owner AND readers. Do not forward any raw token into the DO.
const publishPath = '/ops/city-snapshot';
const routePath = /^\/api\/precision\/daegu-map\?routeId=([0-9]{10})$/;
const maxBatch = 1024 * 1024;
const historyMs = 600_000;
const cadence = 30;
const modes = new Set(['legacy', 'pilot623', 'bulk']);
const actions = new Set([samplePath, statusPath, tlsPath, publishPath]);
function response(code, payload) {
  const headers = {'Cache-Control':'private, no-store', 'X-Content-Type-Options':'nosniff'};
  if (payload.retryAfter > 0) headers['Retry-After'] = String(payload.retryAfter);
  return Response.json(payload, {status: code, headers});
}
const unavailable = () => response(503, {error:'unavailable', retryAfter:300});
const hidden = () => response(404, {error:'not_found'});

async function identify(req, env) {
  const match = /^Bearer ([A-Za-z0-9_-]{43})$/.exec(req.headers.get('authorization') ?? '');
  if (!match) return null;
  const devices = env.DEVICE_SHA256S ? env.DEVICE_SHA256S.split(',') : [];
  if (devices.length > 15) return null;
  const entries = [env.PILOT_SHA256, ...devices];
  if (env.PUBLISHER_SHA256) entries.push(env.PUBLISHER_SHA256);
  if (entries.some(k => typeof k !== 'string' || !/^[0-9a-f]{64}$/.test(k)) ||
      new Set(entries).size !== entries.length) return null;
  const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(match[1])));
  let role = null;
  entries.forEach((expected, slot) => {
    let different = 0;
    for (let i = 0; i < 32; i++) different |= digest[i] ^ parseInt(expected.slice(i*2, i*2+2),16);
    if (different === 0) role = slot > devices.length ? 'publisher' : String(slot);
  });
  return role;
}

export default {
  async fetch(request, env) {
    try {
      const u = new URL(request.url), path = u.pathname + u.search;
      const isMap = routePath.test(path), upload = path === publishPath;
      const mode = env.MAP_MODE ?? 'legacy';
      const size = request.headers.get('content-length') ?? '0';
      if (u.origin !== site || request.method !== 'POST' ||
          (!actions.has(path) && !isMap) || !modes.has(mode) ||
          request.headers.has('origin') || request.headers.has('transfer-encoding') ||
          request.headers.has('content-encoding') ||
          (isMap && (mode === 'legacy' || request.headers.get('x-bus-action') !== 'visible-map')) ||
          (path === samplePath && request.headers.get('x-bus-action') !== 'manual-sample')) return hidden();
      if (upload) {
        if (mode !== 'bulk' || !request.body || !/^[1-9]\d{0,6}$/.test(size) || Number(size) > maxBatch ||
            request.headers.get('content-type') !== 'application/json') return hidden();
      } else if (size !== '0' || (request.body && !request.headers.has('content-length'))) return hidden();
      const role = await identify(request, env);
      if (role === null || upload !== (role === 'publisher') ||
          ((path === statusPath || path === tlsPath) && role !== '0') ||
          (mode === 'bulk' && path === tlsPath)) return hidden();
      if ((isMap || path === samplePath || upload) && env.CITY_ENABLED !== '1') return unavailable();
      // Misconfigured bulk mode fails CLOSED. There is never an upstream fallback.
      if (mode === 'bulk' && !env.PUBLISHER_SHA256 && path !== statusPath) return unavailable();
      const store = env.CITY_BUDGET;
      const object = store.get(store.idFromName('daegu-623-v1'));
      const headers = {
        'x-city-enabled':env.CITY_ENABLED === '1' ? '1' : '0',
        'x-mode':mode, 'x-slot':role,
      };
      if (upload) headers['x-snapshot-size'] = size;
      return await object.fetch('https://internal' + path, {
        method:'POST', headers, ...(upload ? {body: request.body, duplex:'half'} : {}),
      });
    } catch { return unavailable(); }
  },
};

function requireValid(ok) { if (!ok) throw Error('invalid snapshot'); }
function exact(object, keys) {
  requireValid(object && typeof object === 'object' && !Array.isArray(object) &&
    Object.keys(object).length === keys.length && keys.every(k => Object.hasOwn(object,k)));
}
function instant(raw) {
  requireValid(typeof raw === 'string' && raw.length === 24);
  const ms = Date.parse(raw);
  requireValid(Number.isFinite(ms) && new Date(ms).toISOString() === raw);
  return ms;
}

// This is OUR normalized interchange, not a claim of any public bulk endpoint.
// The publisher must supply actual final display vertices and original UTC GPS
// times. A complete valid snapshot replaces the prior city in one SQLite row.
function parseCity(doc, now) {
  exact(doc, ['format','capturedAt','routes']);
  requireValid(doc.format === 'daegu-mapped-v1');
  const at = instant(doc.capturedAt);
  requireValid(at <= now && now - at < maxAgeMs &&
    Array.isArray(doc.routes) && doc.routes.length >= 1 && doc.routes.length <= 512);
  const index = Object.create(null), seen = new Set();
  for (const r of doc.routes) {
    exact(r, ['routeId','busNumber','vehicles']);
    const id = r.routeId, label = r.busNumber;
    requireValid(typeof id === 'string' && /^\d{10}$/.test(id) && !Object.hasOwn(index,id) &&
      typeof label === 'string' && /^[가-힣A-Za-z0-9][가-힣A-Za-z0-9 .·()-]{0,23}$/.test(label) &&
      label === label.trim() && (id !== route || label === '623') &&
      Array.isArray(r.vehicles) && r.vehicles.length <= 120);
    const points = [];
    for (const v of r.vehicles) {
      const hasHeading = v != null && Object.hasOwn(v,'heading');
      const keys = ['vehicleRef','moveDir','observedAt','lastVertex'];
      if (hasHeading) keys.push('heading');
      exact(v, keys);
      requireValid(!hasHeading || (Number.isFinite(v.heading) && v.heading >= 0 && v.heading < 360));
      exact(v.lastVertex, ['xPos','yPos']);
      const {xPos:x, yPos:y} = v.lastVertex;
      const time = instant(v.observedAt);
      requireValid(typeof v.vehicleRef === 'string' && /^[a-zA-Z0-9_-]{1,32}$/.test(v.vehicleRef) &&
        !seen.has(v.vehicleRef) && seen.size < 4096 && ['0','1'].includes(v.moveDir) &&
        at >= time && now - time < maxAgeMs &&
        Number.isFinite(x) && x >= 128 && x <= 129.5 &&
        Number.isFinite(y) && y >= 35.3 && y <= 36.7);
      seen.add(v.vehicleRef); // Snapshot-scoped only; never persisted or returned.
      points.push([time,x,y,v.moveDir,hasHeading ? v.heading : null]);
    }
    index[id] = [label,points];
  }
  return {at, index};
}

async function readCity(request) {
  const expected = Number(request.headers.get('x-snapshot-size'));
  requireValid(Number.isSafeInteger(expected) && expected > 0 && expected <= maxBatch);
  const reader = request.body.getReader();
  const bytes = new Uint8Array(expected);
  let used = 0;
  const timer = setTimeout(() => {reader.cancel().catch(()=>{});}, 5000);
  try {
    for (;;) {
      const {done,value} = await reader.read();
      if (done) break;
      used += value.byteLength;
      requireValid(used <= expected);
      bytes.set(value, used-value.byteLength);
    }
    requireValid(used === expected);
  } finally { clearTimeout(timer); await reader.cancel().catch(()=>{}); }
  return parseCity(JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(bytes)),Date.now());
}

// Deliberately separate fresh and last-known arrays; an old app only ever
// receives fresh buses. No identifier, source credential or raw GPS is stored.
function reply(id, kind, rows, retryAfter, legacy, known = true) {
  const now = Date.now();
  const buses = [], lastKnown = [];
  for (const row of rows) {
    const age = now - Date.parse(row.observedAt);
    if (age >= 0 && age < maxAgeMs) buses.push(row);
    else if (!legacy && age >= maxAgeMs && age < historyMs) lastKnown.push(row);
  }
  if (legacy) return response(buses.length ? 200 : 429,
    {routeId:route, partial:true, retryAfter, buses:buses.slice(0,1)});
  // Do not blend older markers with fresh positions. Absence is not "no buses running".
  return response(200, {routeId:id, mode:kind, partial:kind !== 'bulk' || !known || buses.length !== rows.length,
    state:buses.length ? 'fresh' : lastKnown.length ? 'last_known' : known ? 'waiting' : 'not_covered',
    retryAfter, buses, lastKnown:buses.length ? [] : lastKnown});
}

// All instances resolve the same permanent SQLite row. Reserve the entire
// batch synchronously, fail closed on storage error and never refund a slot.
export class CityBudget {
  constructor(ctx) {
    this.storage = ctx.storage;
    this.db = ctx.storage.sql;
    this.db.exec('CREATE TABLE IF NOT EXISTS quota (id INTEGER PRIMARY KEY, day INTEGER NOT NULL, used INTEGER NOT NULL, next INTEGER NOT NULL)');
    this.db.exec('CREATE TABLE IF NOT EXISTS latest (id INTEGER PRIMARY KEY, captured INTEGER NOT NULL, body TEXT NOT NULL)');
    this.db.exec('CREATE TABLE IF NOT EXISTS ingress (slot INTEGER PRIMARY KEY, minute INTEGER NOT NULL, burst INTEGER NOT NULL, day INTEGER NOT NULL, used INTEGER NOT NULL, next INTEGER NOT NULL)');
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
  // A fixed slot per provisioned reader, not an IP, device identifier or token.
  // 16 slots x 2880 admitted requests/UTC day + <=2880 publishes/day; no writes
  // for rejected requests. This is fair use, not an account-level DDoS shield.
  admit(slot, now) {
    return this.storage.transactionSync(() => {
      const [old] = this.db.exec('SELECT minute, burst, day, used, next FROM ingress WHERE slot=?',slot).toArray();
      const minute = Math.floor(now/60000), day = Math.floor(now/dayMs);
      if (old && (old.day > day || old.minute > minute)) throw Error('clock');
      const used = old?.day === day ? old.used : 0, burst = old?.minute === minute ? old.burst : 0;
      if (used >= 2880) return Math.ceil(((day+1)*dayMs-now)/1000);
      if (old?.next > now) return Math.ceil((old.next-now)/1000);
      if (burst >= 12) return Math.ceil(((minute+1)*60000-now)/1000);
      this.db.exec('INSERT INTO ingress(slot,minute,burst,day,used,next) VALUES (?,?,?,?,?,?) ' +
        'ON CONFLICT(slot) DO UPDATE SET minute=excluded.minute,burst=excluded.burst,' +
        'day=excluded.day,used=excluded.used,next=excluded.next',
        slot,minute,burst+1,day,used+1,slot === 16 ? now + cadence*1000 : 0);
      return 0;
    });
  }

  async publish(request) {
    let data;
    try { data = await readCity(request); }
    catch { return response(400,{error:'invalid_snapshot',retryAfter:cadence}); }
    const old = this.db.exec('SELECT captured FROM latest WHERE id=1').toArray()[0];
    if (old && data.at <= old.captured) return response(409,{error:'out_of_order',retryAfter:cadence});
    // No await between sequence check and complete replacement. Keep only one
    // generation; a route omitted by the publisher cannot leak from an old one.
    this.db.exec('INSERT INTO latest(id,captured,body) VALUES (1,?,?) ON CONFLICT(id) ' +
      'DO UPDATE SET captured=excluded.captured,body=excluded.body',data.at,JSON.stringify(data.index));
    this.city = data;
    await this.storage.sync();
    return response(200,{accepted:true,retryAfter:cadence});
  }

  fromCity(id,legacy) {
    if (!this.city) {
      const [row] = this.db.exec('SELECT captured,body FROM latest WHERE id=1').toArray();
      if (row) this.city = {at:row.captured,index:JSON.parse(row.body)};
    }
    if (!this.city || this.city.at > Date.now() || Date.now() - this.city.at >= historyMs) {
      return reply(id,'bulk',[],cadence,legacy);
    }
    const item = this.city.index[id];
    if (!item) return reply(id,'bulk',[],cadence,legacy,false);
    const [busNumber, points] = item;
    return reply(id,'bulk',points.map(([time,longitude,latitude,moveDir,heading]) => ({
      source:'DAEGU_ACCUBUS',coordinateSource:'WEB_LAST_VERTEX',busNumber,
      latitude, longitude, observedAt:new Date(time).toISOString(), moveDir,
      ...(heading === null ? {} : {heading}),
    })),cadence,legacy);
  }

  async runOneSample() {
    await this.storage.sync(); // fail closed BEFORE the first outbound byte
    let row;
    try { row = await readSample(); }
    catch { return; } // no automatic retry, no refund, never restamp the old row
    if (!row) return;
    this.db.exec('INSERT OR REPLACE INTO latest(id,captured,body) VALUES (2,?,?)',
      Date.parse(row.observedAt), JSON.stringify(row));
    await this.storage.sync();
  }

  async bounded623(legacy) {
    // All followers await one shared Promise<void>, never a Response stream.
    // Quota survives evictions/deploys, including after an interrupted request.
    let wait = 300;
    if (!this.pending) {
      const q = this.reserve(Date.now(),2);
      wait = q.wait;
      if (q.allowed) this.pending = this.runOneSample().finally(()=>{ this.pending = null; });
    }
    if (this.pending) await this.pending;
    const [row] = this.db.exec('SELECT body FROM latest WHERE id=2').toArray();
    return reply(route,'pilot623',row ? [JSON.parse(row.body)] : [],wait,legacy);
  }

  async fetch(request) {
    try {
      const u = new URL(request.url), path = u.pathname + u.search;
      const mode = request.headers.get('x-mode'), role = request.headers.get('x-slot');
      const live = request.headers.get('x-city-enabled') === '1';
      const id = routePath.exec(path)?.[1], legacy = path === samplePath;
      if (u.origin !== 'https://internal' || request.method !== 'POST' || !modes.has(mode)) return hidden();
      if (path === statusPath || path === tlsPath) {
        if (role !== '0' || (mode === 'bulk' && path === tlsPath)) return hidden();
        const q = this.reserve(Date.now(), path === tlsPath ? 1 : 0);
        if (path === statusPath) return response(200,{enabled:live, used:q.used, retryAfter:q.wait, mode});
        if (!q.allowed) return response(429,{retryAfter:q.wait});
        await this.storage.sync();
        return await tlsCheck();
      }
      if (!live) return unavailable();
      if (path === publishPath) {
        if (mode !== 'bulk' || role !== 'publisher') return hidden();
        const wait = this.admit(16,Date.now());
        if (wait) return response(429,{retryAfter:wait});
        return await this.publish(request);
      }
      if ((!id && !legacy) || !/^(?:[0-9]|1[0-5])$/.test(role ?? '') ||
          (id && mode === 'legacy')) return hidden();
      const wait = this.admit(Number(role),Date.now());
      if (wait) return response(429,{routeId:id ?? route,partial:true,buses:[],retryAfter:wait});
      if (mode === 'bulk') return this.fromCity(id ?? route,legacy);
      if (id && id !== route) return reply(id,'pilot623',[],300,false,false);
      return await this.bounded623(legacy);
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


