import test from 'node:test';
import assert from 'node:assert/strict';
import {DatabaseSync} from 'node:sqlite';
import {readFileSync} from 'node:fs';
import {randomBytes,createHash} from 'node:crypto';

// Offline: run the actual module with only edge-native APIs substituted.
const source=readFileSync(new URL('worker.mjs',import.meta.url),'utf8')
  .replace("import { connect } from 'cloudflare:sockets';","const connect = globalThis.fakeConnect;");
let sockets=0,closed=0;
globalThis.fakeConnect=(address,options)=>{
  assert.equal(address.hostname,'accubus.daegu.go.kr');assert.equal(address.port,8095);
  assert.deepEqual(options,{secureTransport:'on'});sockets++;
  return {opened:Promise.resolve(),closed:Promise.resolve(),async close(){closed++;}};
};
const {default:worker,CityBudget}=await import('data:text/javascript;base64,'+Buffer.from(source).toString('base64'));
const site='https://daegubus-623.blitzmaske.workers.dev';
const path='/api/precision/daegu-sample?routeId=3000623002';
const key=randomBytes(32).toString('base64url');
const digest=createHash('sha256').update(key).digest('hex');
const ref={routeId:'3000623002',moveDir:'0',crfId:'mock_ref'};
const vertex={xPos:128.59657596970234,yPos:35.901882915601036};
const initial=Date.parse('2026-12-13T03:51:44.382Z');
function setup(){
  let now=initial, calls=0, synced=0, fail=false, failure=false;
  Date.now=()=>now;
  const db=new DatabaseSync(':memory:');
  const storage={sql:{exec: (stmt,...args)=> {
    const result=db.prepare(stmt).all(...args);
    return {toArray:()=>result};
  }},transactionSync:fn=>fn(), async sync(){if (fail) throw Error('storage');synced++;}};
  let obj=new CityBudget({storage});
  const env={PILOT_SHA256:digest,CITY_ENABLED:'1',CITY_BUDGET:{
    idFromName(name){assert.equal(name,'daegu-623-v1');return name;},
    get(){return {fetch:(url,init)=>obj.fetch(new Request(url,init))};},
  }};
  globalThis.fetch=async(url,init)=>{
    assert.ok(synced>0);calls++;
    if(failure)throw Error('no upstream');
    assert.equal(init.redirect,'manual');assert.equal(init.cache,'no-store');
    assert.deepEqual(init.headers,{Accept:'application/json'});
    const gpsTm=new Date(now+9*3600000-2000).toISOString().slice(11,19).replaceAll(':','');
    const base='https://accubus.daegu.go.kr:8095/dbms_web_api/realtime/';
    const list=url===base+'pos/3000623002?routeTCd=g';
    if(!list)assert.equal(url,base+'vhcPos/mock_ref?posNo=0');
    return Response.json({header:{resultCode:'0000'},body:list?
      [ref,...Array.from({length:100},(_,n)=>({...ref,crfId:'alt'+n}))]:
      {...ref,gpsTm,xPos:128.596608,yPos:35.90172,vertexList:[vertex],vhcNo:'private'}});
  };
  const send=(url=path,changes={},headers={})=>worker.fetch(new Request(site+url,{
    method:'POST',headers:{authorization:'Bearer '+key,'x-bus-action':'manual-sample',...headers},...changes,
  }),env);
  return {send,env,stats:()=>({calls,synced}),later:ms=>now+=ms, restart:()=>obj=new CityBudget({storage}),
    failStore:()=>fail=true,failProvider:()=>failure=true};
}
test('missing secrets, wrong bearer/route/origin/method/body and inactive city never reach provider',async()=>{
  const x=setup();
  for(const [url,init,headers] of [[path,{method:'GET'}],['/api/precision/positions'],[path+'0'],[path+'&x=1'],
    [path,{body:'data'}],[path,{}, {authorization:'Bearer '+'a'.repeat(43)}],[path,{}, {origin:'https://example.com'}],
    [path,{}, {'x-bus-action':'other'}]]){
    assert.equal((await x.send(url,init,headers)).status,404);
  }
  x.env.CITY_ENABLED=undefined;
  assert.equal((await x.send()).status,503);
  assert.deepEqual(await (await x.send('/ops/status')).json(),{enabled:false,used:0,retryAfter:0});
  x.env.PILOT_SHA256=undefined;
  assert.equal((await x.send()).status,404);
  assert.deepEqual(x.stats(),{calls:0,synced:0});
});
test('TLS probe opens once, no HTTP, 5 min across restarts',async()=>{
  const x=setup();
  assert.equal((await x.send('/ops/tls')).status,200);
  x.restart(); assert.equal((await x.send('/ops/tls')).status,429);
  assert.equal(sockets,1);assert.equal(closed,1);assert.equal(x.stats().calls,0);
});
test('concurrent requests and cold starts share the same SQL quota; no identifier leakage or raw point',async()=>{
  const x=setup();
  const responses=await Promise.all(Array.from({length:30},()=>x.send()));
  assert.equal(responses.filter(r=>r.status===200).length,1);
  assert.equal(responses.filter(r=>r.status===429).length,29);
  const result=await responses[0].json();
  assert.equal(result.buses.length,1);
  assert.deepEqual(result.buses[0],{source:'DAEGU_ACCUBUS',coordinateSource:'WEB_LAST_VERTEX',
    latitude:vertex.yPos,longitude:vertex.xPos,busNumber:'623',observedAt:'2026-12-13T03:51:42.000Z'});
  assert.doesNotMatch(JSON.stringify(result),/mock_ref|private|vhcNo|crfId/);
  x.restart();assert.equal((await x.send()).status,429);
  for(let i=0;i<11;i++){x.later(300000);x.restart();assert.equal((await x.send()).status,200);}
  x.later(301000);assert.equal((await x.send()).status,429);
  assert.equal(x.stats().calls,24);
  x.later(86400000);assert.equal((await x.send()).status,200);
});
test('failed durable commit never incurs a request; failed upstream never retried',async()=>{
  let x=setup();x.failStore();assert.equal((await x.send()).status,503);assert.equal(x.stats().calls,0);
  x=setup();x.failProvider();assert.equal((await x.send()).status,503);
  x.restart();assert.equal((await x.send()).status,429);assert.equal(x.stats().calls,1);
});

