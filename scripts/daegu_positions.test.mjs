import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, writeFile, rm, symlink } from 'node:fs/promises';
import { resolve } from 'node:path';
import { tmpdir } from 'node:os';
import { manualDaegu, observation, candidates } from './daegu_manual.mjs';
import { publicBis } from './daegu_bis.mjs';
import { daeguSnapshot } from './daegu_snapshot.mjs';
import { createHandler, parseRouteMap } from './precision_bus_proxy.mjs';

const id = '3000623002';
const now = Date.parse('2026-12-13T03:51:44.382Z');
const ref = { routeId: id, crfId: 'mock_1', moveDir: '0' };
// Sanitized display and raw points from the same 623 detail. Only crfId is fictitious.
const vertex = { xPos: 128.59657596970234, yPos: 35.901882915601036, dstBsSeq: 14 };
const pos = { ...ref, xPos: 128.596608, yPos: 35.90172, gpsTm: '125142',
  posNo: 21738189, vertexList: [vertex] };
const json = (body) => new Response(JSON.stringify({ body }));
const manualPath = '/api/precision/daegu-sample?routeId=';
const standardPath = '/api/precision/positions?routeId=';
const headers = { 'x-bus-action': 'manual-sample' };
function invoke(options) {
  const handle = createHandler({ routes: new Map(), now: () => now, ...options });
  return async (url = manualPath + id, method = 'POST', hdr = headers) => {
    let status, value;
    await handle({ url, method, headers: hdr }, {
      writeHead: (s) => { status = s; },
      end: (v) => { value = JSON.parse(v); },
    });
    return { status, value };
  };
}

test('defaults off, no user tap on GET, wrong ID or missing action header', async () => {
  assert.equal(manualDaegu(), null);
  assert.equal(await publicBis({}), null);
  assert.equal(daeguSnapshot({}), null);
  assert.equal((await invoke({})()).status, 404);
  let calls = 0;
  const manual = manualDaegu({ enabled: true, fetchImpl: async () => { calls++; } });
  const req = invoke({ manual });
  for (const args of [[standardPath + id, 'GET'], [manualPath + id, 'GET'],
    [manualPath + 'other'], [manualPath + id, 'POST', {}], [manualPath + id + '&x=y'],
    [manualPath + id, 'POST', { ...headers, origin: 'https://example.org' }]]) {
    assert.equal((await req(...args)).status, 404);
  }
  assert.equal(calls, 0);
});

test('opaque identifiers, header, route, direction, GPS, day rollover and projection checks', () => {
  const candidate = { id: 'mock_1', direction: '0' };
  assert.deepEqual(candidates({ header: { success: false }, body: [ref] }), []);
  assert.deepEqual(candidates({ body: [{ ...ref, crfId: '../bad' }, { ...ref, routeId: 'bad' }, ref, ref] }), [candidate]);
  for (const mod of [{ routeId: 'bad' }, { moveDir: '1' },
    { crfId: 'mismatch' }, { gpsTm: '125145' }, { gpsTm: '125014' }, { gpsTm: '236000' }]) {
    assert.equal(observation({ body: { ...pos, ...mod } }, candidate, now), null);
  }
  assert.equal(observation({ body: { ...pos, gpsTm: '235959' } }, candidate,
    Date.parse('2026-12-13T15:00:02Z')).observedAt, '2026-12-13T14:59:59.000Z');
});

test('623: same vehicle/time, official last map point, never raw GPS or a prior vertex', async () => {
  const candidate = { id: ref.crfId, direction: ref.moveDir };
  const payload = (body) => ({ header: { resultCode: '0000' }, body });
  const expected = { source: 'DAEGU_ACCUBUS', coordinateSource: 'WEB_LAST_VERTEX',
    latitude: vertex.yPos, longitude: vertex.xPos, busNumber: '623',
    observedAt: '2026-12-13T03:51:42.000Z' };
  assert.deepEqual(candidates(payload([ref])), [candidate]); // no list GPS timestamp
  assert.deepEqual(observation(payload(pos), candidate, now), expected);
  const first = { xPos: pos.xPos, yPos: pos.yPos };
  const read = (vertexList) => observation(payload({ ...pos, vertexList }), candidate, now);
  assert.deepEqual(read([first, vertex]), expected);
  assert.equal(observation({header:{resultCode:'9999'}, body:pos},candidate,now), null);
  for (const list of [null, undefined, {}, [], [null], [vertex, null],
    ...[{xPos:35},{xPos:127},{yPos:'NaN'},{xPos:vertex.yPos,yPos:vertex.xPos},
      {routeId:'wrong'},{crfId:'wrong'},{moveDir:'1'}].map((bad)=>[vertex,{...vertex,...bad}])]) {
    assert.equal(read(list), null);
  }
  const calls = [];
  const manual = manualDaegu({ enabled:true, now:()=>now, fetchImpl:async (url)=>{
    calls.push(new URL(url));
    return new Response(JSON.stringify(payload(calls.length===1 ? [ref] : pos)));
  } });
  const result = await invoke({manual})();
  assert.equal(result.status,200);
  assert.deepEqual(result.value.buses,[expected]);
  assert.equal(calls.length,2);
  assert.equal(calls[0].searchParams.get('routeTCd'),'g');
  assert.equal(calls[1].searchParams.get('posNo'),'0');
  assert.ok(calls[1].pathname.endsWith('/'+ref.crfId));
  assert.doesNotMatch(JSON.stringify(result), /mock_1|21738189|35\.90172|128\.596608/);
});

test('shared manual 623 sample: one list plus two unique details, no ids, cooldown and daily limit', async () => {
  let time = now;
  const seen = [];
  const manual = manualDaegu({ enabled: true, now: () => time, fetchImpl: async (url, options) => {
    seen.push({ url, options });
    if (url.includes('/pos/')) return json([ref, ref, { ...ref, crfId: 'mock_2' }, { ...ref, crfId: 'mock_3' }]);
    const gpsTm = new Date(time + 9 * 3600_000).toISOString().slice(11, 19).replaceAll(':', '');
    return json({ ...pos, crfId: url.includes('mock_2') ? 'mock_2' : 'mock_1', gpsTm, vhcNo: 'private' });
  } });
  const req = invoke({ manual });
  const [a,b] = await Promise.all([req(), req()]);
  assert.deepEqual(a,b);
  assert.equal(a.status, 200);
  assert.equal(a.value.buses.length, 2);
  assert.equal(a.value.partial, true);
  assert.equal(a.value.retryAfter, 300);
  assert.doesNotMatch(JSON.stringify(a), /mock_|private|vhcNo|crfId|vehicleId/);
  assert.equal((await req()).status, 200);
  assert.equal((await req(standardPath + id, 'GET')).status, 404);
  assert.equal(seen.length, 3);
  for (const {url, options} of seen) {
    assert.equal(new URL(url).protocol, 'https:');
    assert.equal(options.redirect, 'error');
    assert.deepEqual(options.headers, {accept:'application/json'});
  }
  time += 90_000;
  assert.equal((await req()).status, 429);
  for (let i = 0; i < 7; i++) { time += 300_000; assert.equal((await req()).status, 200); }
  time += 300_000;
  assert.equal((await req()).status, 429);
  assert.equal(seen.length, 24);
});

test('transport failure is not retried, including on another tap', async () => {
  let calls = 0;
  const manual = manualDaegu({ enabled: true, now: () => now,
    fetchImpl: async () => { calls++; throw new Error('TLS'); } });
  const req = invoke({ manual });
  assert.equal((await req()).status, 429);
  assert.equal((await req()).status, 429);
  assert.equal(calls, 1);
});

const routeMap = JSON.stringify({ [id]: { routeNo: '623', moveDirs: ['0'] } });
const sample = { routeId: id, xPos: pos.xPos, yPos: pos.yPos, moveDir: '0',
  observedAt: '2026-12-13T03:51:42Z', vehicleRef: 'sample-A' };
const fixture = {source: 'DAEGU_ACCUBUS', positions: [sample, { ...sample, yPos: 35.5, observedAt: '2026-12-13T03:51:40Z' },
  { ...sample, moveDir: '1', vehicleRef: 'sample-B' }, { ...sample, xPos: 127, vehicleRef: 'sample-C' },
  { ...sample, routeId: 'wrong', vehicleRef: 'sample-D' }, { ...sample, observedAt: '2026-12-13T03:51:45Z', vehicleRef: 'sample-E' }]};

test('private file valid, expired, corrupt and symlink; no re-stamping or raw identifiers', async (t) => {
  const dir = await mkdtemp(resolve(tmpdir(), 'test-bus-'));
  t.after(async () => rm(dir, { recursive: true, force: true }));
  const path = resolve(dir,'input.json');
  let time = now;
  const city = daeguSnapshot({ path, routeMap, now: () => time });
  await writeFile(path,JSON.stringify(fixture),{mode:0o600});
  const rows = await city.positions(id);
  assert.equal(rows.length, 1);
  assert.equal(rows[0].latitude, pos.yPos);
  assert.equal(rows[0].longitude, pos.xPos);
  assert.doesNotMatch(JSON.stringify(rows), /sample-A/);
  time += 95_000;
  assert.deepEqual(await city.positions(id), []);
  time += 10_000;
  await writeFile(path, '{');
  assert.deepEqual(await city.positions(id), []);
  assert.throws(() => daeguSnapshot({ path:'https://example.com/x',routeMap }));
  if (process.platform !== 'win32') {
    await writeFile(path,JSON.stringify(fixture));
    await symlink(path,path+'.link');
    assert.deepEqual(await daeguSnapshot({path:path+'.link',routeMap,now:()=>now}).positions(id),[]);
  }
});

test('dedicated public BIS key, strict stop membership, no conversion of unknown coordinates or arTime', async () => {
  let seen = 0;
  const bis = await publicBis({
    key:'dedicated-fixture',dbPath:'fixture',routeMap:JSON.stringify({[id]:'623'}),now:()=>now,
    loadStops: async () => new Map([['7000000000',{latitude:35.8,longitude:128.5,routes:new Set(['623'])}]]),
    fetchImpl:async (url) => {
      seen++;
      assert.equal(url.searchParams.get('serviceKey'),'dedicated-fixture');
      assert.equal(url.searchParams.get('routeId'),id);
      assert.equal(url.pathname,'/6270000/dbmsapi02/getPos02');
      const row = { routeNo:'623',bsId:'7000000000',vhcNo2:'private',arTime:'invalid',xPos:1 };
      return new Response(JSON.stringify({header:{success:true},body:{items:[row,row,{...row,bsId:'00000'}]}}));
    },
  });
  const [a,b] = await Promise.all([bis.positions(id),bis.positions(id)]);
  assert.equal(seen,1);
  assert.deepEqual(a,b);
  assert.deepEqual(a,[{source:'DAEGU_BIS_STOP',busNumber:'623',latitude:35.8,longitude:128.5,fetchedAt:new Date(now).toISOString()}]);
});

test('GET precedence: local city file, KLID GNSS, stop only; no identifier leakage', async () => {
  let time = now;
  let calls = 0;
  const routes = parseRouteMap(JSON.stringify({[id]:{routeNo:'623',stdgCd:'2700000000',routeIds:['mock']}}));
  const city=daeguSnapshot({path:resolve('fixture'),routeMap,read:async()=>fixture,now:()=>time});
  const req = invoke({routes, city, bis:{has:()=>true,positions:async()=>[{source:'DAEGU_BIS_STOP'}]},
    readRows:async()=>++calls===1 ? [{stdgCd:'2700000000',rteId:'mock',evtType:'GNSS',vhclNo:'private',
    gthrDt:new Date(time).toISOString(),lat:35.8,lot:128.5}] : [], now:()=>time});
  const get=async()=> (await req(standardPath + id,'GET')).value.buses;
  assert.equal((await get())[0].source,'DAEGU_ACCUBUS');
  assert.equal(calls,0);
  time+=100_000;
  const gnss=await get();
  assert.equal(gnss[0].source,'KLID_GNSS');
  assert.doesNotMatch(JSON.stringify(gnss), /private/);
  assert.equal((await get())[0].source,'DAEGU_BIS_STOP');
});
