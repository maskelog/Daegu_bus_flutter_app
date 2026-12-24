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
  let now=initial, calls=0, synced=0, fail=false, failure=false, slow=false;
  Date.now=()=>now;
  const db=new DatabaseSync(':memory:');
  const storage={sql:{exec: (stmt,...args)=> {
    const result=db.prepare(stmt).all(...args);
    return {toArray:()=>result};
  }},transactionSync(fn){
      db.exec('BEGIN'); try { const x=fn(); db.exec('COMMIT'); return x; }
      catch(e) { db.exec('ROLLBACK'); throw e; }
    }, async sync(){if (fail) throw Error('storage');synced++;}};
  let obj=new CityBudget({storage});
  const env={PILOT_SHA256:digest,CITY_ENABLED:'1',CITY_BUDGET:{
    idFromName(name){assert.equal(name,'daegu-623-v1');return name;},
    get(){return {fetch:(url,init)=>obj.fetch(new Request(url,init))};},
  }};
  globalThis.fetch=async(url,init)=>{
    assert.ok(synced>0);calls++;
    if (slow) await new Promise(resolve=>setTimeout(resolve,5));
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
  return {send,env,db,slow:()=>slow=true,stats:()=>({calls,synced}),later:ms=>now+=ms, restart:()=>obj=new CityBudget({storage}),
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
  assert.deepEqual(await (await x.send('/ops/status')).json(),{enabled:false,used:0,retryAfter:0,mode:'legacy'});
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

const sha=token=>createHash('sha256').update(token).digest('hex');
const credential=()=>randomBytes(32).toString('base64url');
const second=credential(), publisher=credential();
const auth=token=>({authorization:'Bearer '+token});
const mapPath=id=>'/api/precision/daegu-map?routeId='+id;
const read=(x,id=ref.routeId,token=key)=>x.send(mapPath(id),{},{
  ...auth(token),'x-bus-action':'visible-map',
});
const sendDoc=(x,doc,token=publisher,extra={})=>{
  const body=typeof doc==='object'?JSON.stringify(doc):doc;
  return x.send('/ops/city-snapshot',{body},{...auth(token),'content-type':'application/json',
    'content-length':String(Buffer.byteLength(body)),...extra});
};
function makeDoc(n=2,count=2){
  const at=Date.now()-1000;
  const routes=Array.from({length:n},(_,i)=>({
    routeId:i?String(3001000000+i):ref.routeId,busNumber:i?'노선'+i:'623',
    vehicles:Array.from({length:count},(_,j)=>({
      vehicleRef:'tmp_'+i+'_'+j,moveDir:String(j%2),
      observedAt:new Date(at-j*10).toISOString(),
      lastVertex:{xPos:vertex.xPos+j/1000000,yPos:vertex.yPos+i/1000000},
      ...(j%2===0?{heading:90}:{}),
    })),
  }));
  return {format:'daegu-mapped-v1',capturedAt:new Date(at).toISOString(),routes};
}
function config(x,mode='bulk'){
  Object.assign(x.env,{MAP_MODE:mode,DEVICE_SHA256S:sha(second),PUBLISHER_SHA256:sha(publisher)});
  return x;
}

test('bulk is strictly zero-origin: missing, unsupported, stale, expired, slow, cold, legacy, no TLS probe',async()=>{
  const x=config(setup());
  const before=sockets;
  assert.equal((await read(x)).status,200);
  assert.deepEqual((await (await x.send()).json()).buses,[]);
  assert.equal((await x.send('/ops/tls')).status,404);
  const doc=makeDoc();
  assert.equal((await sendDoc(x,doc)).status,200);
  x.restart();
  const a=await read(x);
  assert.equal(a.headers.get('retry-after'),'30');
  const data=await a.json();
  assert.equal(data.mode,'bulk');
  assert.equal(data.partial,false);
  assert.equal(data.buses.length,2);
  assert.deepEqual(data.buses[0],{busNumber:'623',latitude:vertex.yPos,longitude:vertex.xPos,moveDir:'0',
    source:'DAEGU_ACCUBUS',coordinateSource:'WEB_LAST_VERTEX',
    heading:90,observedAt:doc.routes[0].vehicles[0].observedAt});
  assert.equal(data.buses[1].moveDir,'1');assert.ok(!('heading' in data.buses[1]));
  assert.doesNotMatch(JSON.stringify(data),/tmp_|vehicleRef|crfId|vhcNo|private/);
  assert.doesNotMatch(x.db.prepare('SELECT body FROM latest WHERE id=1').get().body,/tmp_|vehicleRef|crfId|vhcNo/);
  assert.equal((await (await x.send()).json()).buses.length,1);
  assert.equal((await (await read(x,'3000000000')).json()).state,'not_covered');
  assert.equal((await (await read(x,doc.routes[1].routeId,second)).json()).buses[0].busNumber,'노선1');
  x.later(89000);x.restart();
  const old=await (await read(x)).json();
  assert.equal(old.state,'last_known');assert.equal(old.buses.length,0);
  assert.equal(old.lastKnown.length,2);assert.deepEqual((await (await x.send()).json()).buses,[]);
  x.later(510000);
  assert.deepEqual((await (await read(x)).json()).lastKnown,[]);
  assert.equal((await (await x.send('/ops/status')).json()).used,0);
  assert.equal(x.stats().calls,0);assert.equal(sockets,before);
});

test('4,000 vehicles / 200 routes in one upload: 2,400 independently authenticated reads, no fanout',async()=>{
  const x=config(setup());
  const readers=[key,second,...Array.from({length:14},credential)];
  x.env.DEVICE_SHA256S=readers.slice(1).map(sha).join(',');
  const doc=makeDoc(200,20);
  assert.ok(Buffer.byteLength(JSON.stringify(doc))<1048576);
  assert.equal((await sendDoc(x,doc)).status,200);
  for(let round=0;round<15;round++){
    x.restart();
    const jobs=Array.from({length:160},(_,j)=> {
      const row=doc.routes[(round*160+j)%200];
      return read(x,row.routeId,readers[j%16]).then(async r=>{
        assert.equal(r.status,200);const p=await r.json();
        assert.equal(p.routeId,row.routeId);assert.equal(p.buses.length,20);
        assert.ok(p.buses.every(b=>b.busNumber===row.busNumber));
      });
    });
    await Promise.all(jobs);
    // Advance one minute; publish a newly timestamped synthetic generation.
    if(round!==14){x.later(60000);assert.equal((await sendDoc(x,makeDoc(200,20))).status,200);}
  }
  assert.equal(x.db.prepare('SELECT COUNT(*) as n FROM latest').get().n,1);
  assert.equal(x.db.prepare('SELECT COUNT(*) as n FROM ingress').get().n,17);
  assert.equal(x.stats().calls,0);
});

test('publisher-only, no privilege confusion, no extra URL/body parameters, independent ingress limits',async()=>{
  const x=config(setup());
  const doc=makeDoc();
  for(const other of [key,second,credential()]) assert.equal((await sendDoc(x,doc,other)).status,404);
  for(const other of [second,publisher]) for(const op of ['/ops/tls','/ops/status']){
    assert.equal((await x.send(op,{},auth(other))).status,404);
  }
  assert.equal((await read(x,ref.routeId,publisher)).status,404);
  for(const id of ['3000623002&x=2','', 'abcdefghij','3000623002/', 'https://example.org', '300062300%32']){
    assert.equal((await read(x,id)).status,404);
  }
  assert.equal((await sendDoc(x,doc,publisher,{'content-length':'1048577'})).status,404);
  assert.equal((await sendDoc(x,doc,publisher,{'content-type':'text/plain'})).status,404);
  assert.equal((await sendDoc(x,doc)).status,200);
  x.restart();assert.equal((await sendDoc(x,doc)).status,429);
  for(let i=0;i<12;i++)assert.equal((await read(x)).status,200);
  x.restart();assert.equal((await read(x)).status,429);
  assert.equal((await read(x,ref.routeId,second)).status,200);
  x.env.PUBLISHER_SHA256=sha(second);
  assert.equal((await read(x)).status,404);
  x.env.PUBLISHER_SHA256=undefined;
  assert.equal((await read(x)).status,503);
  x.env.DEVICE_SHA256S=Array.from({length:16},()=>sha(credential())).join(',');
  assert.equal((await read(x)).status,404);assert.equal(x.stats().calls,0);
});

test('malformed or partial generation never replaces previous one; omissions never resurrect',async()=>{
  const x=config(setup());
  const first=makeDoc();
  assert.equal((await sendDoc(x,first)).status,200);
  x.later(30000);
  assert.equal((await sendDoc(x,first)).status,409);
  x.later(30000);
  const bad=makeDoc();bad.routes[1].vehicles[1].lastVertex.yPos=999;
  assert.equal((await sendDoc(x,bad)).status,400);
  x.restart();
  const row=(await (await read(x)).json()).buses[0];
  assert.equal(row.observedAt,first.routes[0].vehicles[0].observedAt);
  x.later(30000);
  assert.equal((await sendDoc(x,makeDoc(1))).status,200);
  x.restart();
  assert.equal((await (await read(x,first.routes[1].routeId)).json()).state,'not_covered');
  assert.equal(x.stats().calls,0);
});

test('strict schema rejects duplicates, raw GPS, wrong label, invalid time, bad heading and direction',async()=>{
  const x=config(setup());
  for(const mutate of [
    doc=>doc.routes.length=0,doc=>doc.routes[0].routeId='bad',
    doc=>doc.routes[0].busNumber='wrong',doc=>doc.routes[0].busNumber='<xx>',
    doc=>doc.routes[1].routeId=ref.routeId,doc=>doc.routes[0].vehicles[0].moveDir='2',
    doc=>doc.routes[0].vehicles[0].heading=360,doc=>doc.routes[0].vehicles[0].vehicleRef='tmp_1_1',
    doc=>doc.routes[0].vehicles[0].observedAt=new Date(Date.now()+1000).toISOString(),
    doc=>doc.routes[0].vehicles[0].observedAt=new Date(Date.now()-90000).toISOString(),
    doc=>doc.routes[0].vehicles[0].observedAt='125142',doc=>doc.capturedAt='2026-99-00T01:01:01.000Z',
    doc=>doc.routes[0].vehicles[0].vhcNo='not_allowed',
    doc=>doc.routes[0].vehicles[0].lastVertex.yPos=128,
    doc=>doc.routes[0].vehicles[0].lastVertex.xPos='128.6',
    doc=>delete doc.routes[0].vehicles[0].lastVertex,
    doc=>doc.routes[0].vehicles[0].xPos=128.5,
    doc=>doc.routes[0].vehicles=makeDoc(1,121).routes[0].vehicles,
  ]){
    const doc=makeDoc();mutate(doc);assert.equal((await sendDoc(x,doc)).status,400);
    x.later(30000);
  }
  assert.equal((await sendDoc(x,'{')).status,400);
  assert.equal(x.db.prepare('SELECT COUNT(*) as n FROM latest').get().n,0);
  assert.equal(x.stats().calls,0);
});

test('one 623 flight for concurrent owner+device, filter other routes, outages and restart preserve cap',async()=>{
  const x=config(setup(),'pilot623');
  assert.equal((await (await read(x,'3000304001',second)).json()).state,'not_covered');
  assert.equal(x.stats().calls,0);
  x.slow();
  const responses=await Promise.all(Array.from({length:20},(_,j)=>read(x,ref.routeId,j%2?second:key)));
  for(const r of responses){
    assert.equal(r.status,200);
    const doc=await r.json();
    assert.equal(doc.partial,true);assert.equal(doc.buses.length,1);
    assert.equal(doc.buses[0].longitude,vertex.xPos);
    assert.equal(doc.buses[0].latitude,vertex.yPos);
    assert.doesNotMatch(JSON.stringify(doc),/mock_ref|private|vhcNo|crfId/);
  }
  x.restart();assert.equal((await x.send()).status,200);
  assert.equal(x.stats().calls,2);
  x.later(92000);
  const old=await (await read(x)).json();
  assert.equal(old.retryAfter,208);assert.equal(old.state,'last_known');assert.equal(old.buses.length,0);
  x.later(208000);
  for(let i=0;i<11;i++){
    x.restart();assert.equal((await x.send()).status,200);
    x.later(300000);
  }
  assert.equal((await x.send()).status,429);assert.equal(x.stats().calls,24);
  x.later(86400000);assert.equal((await x.send()).status,200);
  x.env.MAP_MODE='bulk';assert.deepEqual((await (await read(x)).json()).buses,[]);
  assert.equal(x.stats().calls,26);
});

test('failed durable commit never incurs a request; failed upstream never retried',async()=>{
  let x=setup();x.failStore();assert.equal((await x.send()).status,503);assert.equal(x.stats().calls,0);
  x=setup();x.failProvider();assert.equal((await x.send()).status,429);
  x.restart();assert.equal((await x.send()).status,429);assert.equal(x.stats().calls,1);
});

test('old SQLite quota survives upgrade; invalid schema, unknown mode, disabled service all fail closed',async()=>{
  const x=config(setup(),'pilot623');
  const day=Math.floor((initial+9*3600000)/86400000);
  x.db.prepare('INSERT INTO quota VALUES (1,?,?,?)').run(day,24,initial);
  x.restart(); assert.equal((await x.send()).status,429);
  x.env.MAP_MODE='oops'; assert.equal((await x.send()).status,404);
  x.env.MAP_MODE='bulk';x.env.CITY_ENABLED='0';
  assert.equal((await sendDoc(x,makeDoc())).status,503);
  assert.equal((await read(x)).status,503);
  assert.equal(x.stats().calls,0);
});

