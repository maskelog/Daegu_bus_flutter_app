// Exercise the real page's station draw/click bridge without the Kakao CDN.
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';

const html = readFileSync(new URL('../assets/kakao_map.html', import.meta.url), 'utf8');
const section = (from, to) => {
  const start = html.indexOf('function ' + from + '(');
  const end = html.indexOf('function ' + to + '(', start + 1);
  assert(start >= 0 && end > start);
  return html.slice(start, end);
};

test('marker click returns its own BIS id after same-name marker replacements', () => {
  const sent = [];
  const noop = () => {};
  class MapItem { setMap() {} }
  const ctx = vm.createContext({
    kakao: {maps: {
      Marker: MapItem, Size: MapItem, Point: MapItem, LatLng: MapItem, InfoWindow: MapItem,
      event: {addListener: (target, type, callback) => { target[type] = callback; }},
    }},
    console: {log: noop}, setTimeout: noop, createSafeSVGMarker: noop,
    openInfoWindowWithBorderRemoval: noop, sendMessageToFlutter: (kind, data) => sent.push([kind, data.stationId]),
    map: {}, markers: [], kakaoStopCache: {}, _stationMarkerRefs: {},
  });
  vm.runInContext(section('_placeStationMarker', 'addStationMarker') +
    section('setStationMarkers', 'clearMarkers'), ctx);
  const first = {name: '금구1리', type: 'route', lat: 35.9, lng: 128.5, stationId: '7361000280'};
  const second = {...first, lng: 128.51, stationId: '7361000286'};
  ctx.setStationMarkers(JSON.stringify([first, second]));
  ctx.markers[1].click();
  assert.deepEqual(sent.pop(), ['stationClick', second.stationId]);
  ctx.setStationMarkers(JSON.stringify([{...first, stationId: second.stationId}]));
  assert.equal(ctx.markers.length, 1);
  ctx.markers[0].click();
  assert.deepEqual(sent.pop(), ['stationClick', second.stationId]);
});
