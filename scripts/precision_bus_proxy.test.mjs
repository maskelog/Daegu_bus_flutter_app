import assert from 'node:assert/strict';
import test from 'node:test';
import { readFileSync } from 'node:fs';
import { createContext, runInContext } from 'node:vm';
import { createHandler, parseRouteMap, provider, selectPositions, unpack } from './precision_bus_proxy.mjs';
const now = Date.parse('2026-12-12T08:10:30Z');
const area = '2700000000';
const appRouteId = '3000623002';
const nationalId = 'sample623';
const routes = parseRouteMap(JSON.stringify({
  [appRouteId]: { stdgCd: area, routeIds: [nationalId], routeNo: '623' }
}));
const sample = {
  stdgCd: area, rteId: nationalId, vhclNo: 'one', rteNo: null,
  lat: 35.871, lot: 128.601,
  gthrDt: '2026-12-12 17:10:00.123456', evtType: 'GNSS', oprDrct: '135',
};
function body(items) { return { response: { header: { resultCode: '00' }, body: { items: { item: items } } } }; }

test('fresh GNSS route and area only, preserving most recent sample for each vehicle', () => {
  const rows = [
    { ...sample, lat: 35.873, gthrDt: '2026-12-12 17:10:20' }, sample,
    { ...sample, vhclNo: 'opposite', rteId: 'different' },
    { ...sample, vhclNo: 'other-city', stdgCd: '3100000000' },
    { ...sample, vhclNo: 'gps-only', evtType: 'GPS' },
    { ...sample, vhclNo: 'stale', gthrDt: '20261212170800' },
    { ...sample, vhclNo: 'future', gthrDt: '2026-12-12T17:11:30+09:00' },
    { ...sample, vhclNo: 'no-time', gthrDt: '', totDt: '20261212171020' },
  ];
  const positions = selectPositions(rows, routes.get(appRouteId), now);
  assert.equal(positions.length, 1);
  assert.equal(positions[0].latitude, 35.873);
  assert.equal(positions[0].observedAt, '2026-12-12T08:10:20.000Z');
  assert.equal(positions[0].busNumber, '623');
});

test('read API envelope and reject an unauthorized response', () => {
  assert.deepEqual(unpack(body([sample])).items, [sample]);
  assert.throws(() => unpack({ response: { header: { resultCode: '30' }, body: {} } }));
});

test('simultaneous requests share one national feed fetch with bounded cache', async () => {
  let hits = 0;
  let time = now;
  const read = provider({
    serviceKey: 'reserved+symbol=1',
    now: () => time,
    fetchImpl: async (uri) => {
      hits++;
      assert.equal(uri.searchParams.get('serviceKey'), 'reserved+symbol=1');
      assert.equal(uri.searchParams.get('stdgCd'), area);
      assert.equal(uri.pathname, '/B551982/rte/rtm_loc_info');
      return new Response(JSON.stringify(body([sample])));
    },
  });
  const result = await Promise.all([read('rtm_loc_info', area), read('rtm_loc_info', area)]);
  assert.equal(hits, 1);
  assert.equal(result[0][0].rteId, nationalId);
  time += 21_000;
  await read('rtm_loc_info', area);
  assert.equal(hits, 2);
});

test('unmapped route does not call provider or leak data and mapped route has exact ID', async () => {
  let hits = 0;
  const handle = createHandler({ routes, readRows: async () => { hits++; return [sample]; }, now: () => now });
  async function req(url) {
    let status;
    let value;
    await handle({ url, method: 'GET' }, {
      writeHead: (code) => { status = code; },
      end: (v) => { value = JSON.parse(v); },
    });
    return { status, value };
  }
  assert.equal((await req('/api/precision/positions?routeId=other')).status, 404);
  assert.equal(hits, 0);
  const mapped = await req('/api/precision/positions?routeId=' + appRouteId);
  assert.equal(mapped.status, 200);
  assert.equal(mapped.value.routeId, appRouteId);
  assert.equal(mapped.value.buses[0].source, 'KLID_GNSS');
});

test('Kakao marker distinguishes GNSS without interpolating raw vehicle markup', () => {
  const html = readFileSync(new URL('../assets/kakao_map.html', import.meta.url), 'utf8');
  const pos = html.indexOf('function addBusMarker(');
  const end = html.indexOf('// 배치 + 증분 마커 업데이트', pos);
  assert.ok(pos >= 0 && end > pos);
  const rendered = [];
  const markers = [];
  const vm = createContext({
    kakao: { maps: {
      LatLng: class { constructor(lat, lng) { this.lat = lat; this.lng = lng; } },
      Marker: class { setMap() {} }, Size: class {}, Point: class {},
    } },
    map: {}, busMarkers: markers,
    createSafeSVGMarker(svg) { rendered.push(svg); return {}; },
  });
  runInContext(html.slice(pos, end), vm);
  runInContext("addBusMarker(35.87,128.6,'623','route',true);addBusMarker(35.87,128.6,'<x>','route',false);", vm);
  runInContext("addBusMarker(35.87,128.6,'623','route','DAEGU_ACCUBUS');addBusMarker(35.87,128.6,'623','route','DAEGU_BIS_STOP');", vm);
  assert.equal(markers.length, 4);
  assert.match(rendered[2], /#5146BC/);
  assert.match(rendered[3], /#FF9800/);
  assert.match(rendered[0], /#087F8C/);
  assert.match(rendered[1], /#FF9800/);
  assert.match(rendered[1], /&lt;x&gt;/);
});
