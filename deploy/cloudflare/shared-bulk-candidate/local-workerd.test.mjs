// npm install --prefix ../daegu-mf-tools --ignore-scripts --no-audit --no-fund miniflare@4.20260730.0
// Uses a local workerd runtime and SQLite. The ONLY outbound binding is this
// in-process counter/mocked response. There is no deployed account or API.
import {createRequire} from 'node:module';
import assert from 'node:assert/strict';
import {mkdtempSync,rmSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {randomBytes,createHash} from 'node:crypto';
const {Miniflare}=createRequire(import.meta.url)('../daegu-mf-tools/node_modules/miniflare');
const dir=mkdtempSync(join(tmpdir(),'city-mf-'));
const [key,publisher,other,deviceA,deviceB]=Array.from({length:5},()=>randomBytes(32).toString('base64url'));
const digest=key=>createHash('sha256').update(key).digest('hex');
let mf, outbound=0;
const ref={routeId:'3000623002',moveDir:'0',crfId:'test'};
const site='https://daegubus-623.blitzmaske.workers.dev';
const readPath='/api/precision/daegu-map?routeId=';
const path=readPath+ref.routeId;
const push='/ops/city-snapshot';
async function start(mode){
  const options={
    compatibilityDate:'2025-10-01',modules:true,scriptPath:'worker.mjs',
    bindings:{CITY_ENABLED:'1',PILOT_SHA256:digest(key),PUBLISHER_SHA256:digest(publisher),
      DEVICE_SHA256S:[other,deviceA,deviceB].map(digest).join(','),MAP_MODE:mode},
    durableObjects:{CITY_BUDGET:{className:'CityBudget',useSQLite:true}},
    durableObjectsPersist:dir,
    outboundService:async req=>{
      outbound++;
      assert.equal(mode,'pilot623');
      const list=req.url.endsWith('/pos/3000623002?routeTCd=g');
      assert.ok(list || req.url.endsWith('/vhcPos/test?posNo=0'));
      const gpsTm=new Date(Date.now()+9*3600000-2000).toISOString().slice(11,19).replaceAll(':','');
      await new Promise(r=>setTimeout(r,40));
      return Response.json({header:{resultCode:'0000'},body:list?
        [ref]:{...ref,gpsTm,vertexList:[{xPos:128.55,yPos:35.88}]}});
    },
  };
  if(mf)await mf.dispose();
  mf=new Miniflare(options);
  await mf.ready;
}
async function send(p,token,doc){
  const body=doc?JSON.stringify(doc):undefined;
  const res=await mf.dispatchFetch(site+p,{
    method:'POST',headers:{'authorization':'Bearer '+token,'x-bus-action':'visible-map',
      ...(body?{'content-type':'application/json','content-length':String(Buffer.byteLength(body))}:{})},body});
  return {code:res.status,data:await res.json()};
}
try{
  await start('bulk');
  assert.equal((await send('/ops/status',other)).code,404);
  assert.equal((await send(path,key)).data.state,'waiting');
  const capturedAt=new Date(Date.now()-2000).toISOString();
  const routes=Array.from({length:200},(_,i)=>({
    routeId:i?String(3001000000+i):ref.routeId,busNumber:i?'노선'+i:'623',
    vehicles:Array.from({length:20},(_,j)=>({
      vehicleRef:'tmp_'+i+'_'+j,moveDir:String(j%2),observedAt:capturedAt,
      lastVertex:{xPos:128.55+j/1000000,yPos:35.88+i/1000000},
    })),
  }));
  const saved=await send(push,publisher,{format:'daegu-mapped-v1',capturedAt,routes});
  assert.equal(saved.code,200);
  const results=await Promise.all(Array.from({length:20},(_,i)=>send(readPath+routes[i].routeId,i%2?other:key)));
  results.forEach((r,i)=>{
    assert.equal(r.code,200); assert.equal(r.data.buses.length,20);
    assert.equal(r.data.buses[0].busNumber,routes[i].busNumber);
  });
  await start('bulk');
  assert.equal((await send(path,key)).data.buses.length,20);
  assert.equal(outbound,0);
  console.log('PASS workerd SQLite: 200 × 20 atomic upload, 20 parallel route reads, 2 identities, full restart, 0 upstream');
  await start('pilot623');
  const rows=await Promise.all(Array.from({length:20},(_,i)=>send(path,i%2?deviceA:deviceB)));
  assert.equal(outbound,2);
  for(const item of rows){assert.equal(item.code,200);assert.equal(item.data.buses.length,1);}
  await start('pilot623');
  const status=await send('/ops/status',key);
  assert.equal(status.data.used,2);assert.ok(status.data.retryAfter>0);
  assert.equal(outbound,2);
  console.log('PASS workerd SQLite: 20 same-route coalesced, only 2 simulated outbound, quota survives restart');
}finally{
  if(mf)await mf.dispose();
  rmSync(dir,{recursive:true,force:true});
}
