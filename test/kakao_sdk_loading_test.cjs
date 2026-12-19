const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

const html = fs.readFileSync('assets/kakao_map.html', 'utf8');

function loadPage({ failed = false } = {}) {
  const events = [];
  let completeSdkLoad;
  const context = vm.createContext({
    console,
    document: { getElementById: () => ({}) },
    setTimeout: () => 1,
    setInterval: () => 1,
    clearInterval: () => {},
    mapEvent: { postMessage: json => events.push(JSON.parse(json)) },
    kakao: failed ? undefined : {
      maps: { load: callback => { completeSdkLoad = callback; } },
    },
  });
  context.window = context;
  const tags = [...html.matchAll(/<script\b([^>]*)>([\s\S]*?)<\/script>/g)];
  for (const [, attributes, code] of tags) {
    if (attributes.includes('src=')) {
      const handler = attributes.match(failed ? /onerror="([^"]*)"/ : /onload="([^"]*)"/);
      if (handler) vm.runInContext(handler[1], context);
    } else {
      vm.runInContext(code, context);
    }
  }
  return { context, events, complete: () => completeSdkLoad() };
}

test('SDK bootstrap does not announce readiness before constructors are loaded', () => {
  const page = loadPage();
  assert.equal(page.events.some(event => event.type === 'mapLoaded'), false);
  page.context.kakao.maps.LatLng = function LatLng() {};
  page.context.kakao.maps.Map = function Map() {};
  page.complete();
  assert.equal(page.events.filter(event => event.type === 'mapLoaded').length, 1);
  assert.equal(typeof page.context.initMap, 'function');
});

test('SDK download failure is reported to Flutter instead of announcing readiness', () => {
  const page = loadPage({ failed: true });
  assert.equal(page.events.some(event => event.type === 'mapLoaded'), false);
  assert.equal(page.events.some(event => event.type === 'mapError'), true);
});

test('Android permits the HTTP CDN script selected by Kakao for the localhost origin', () => {
  const config = fs.readFileSync('android/app/src/main/res/xml/network_security_config.xml', 'utf8');
  const host = new URL('http://t1.kakaocdn.net/mapjsapi/js/main/4.5.31/kakao.js').hostname;
  const allowed = [...config.matchAll(/<domain-config cleartextTrafficPermitted="true">([\s\S]*?)<\/domain-config>/g)]
    .some(([, block]) => [...block.matchAll(/<domain(?: includeSubdomains="(true|false)")?>([^<]+)<\/domain>/g)]
      .some(([, subdomains, domain]) => host === domain || (subdomains === 'true' && host.endsWith('.' + domain))));
  assert.equal(allowed, true, `${host} is blocked before Kakao's constructors can load`);
});
