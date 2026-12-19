import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';
const html=readFileSync(new URL('../assets/kakao_map.html',import.meta.url),'utf8');
const start=html.indexOf('function setPrecisionBuses(');
const end=html.indexOf('var precisionLastTs',start);
assert(start>=0&&end>start);
test('반복된 같은 관측의 경로는 한 번만 재생하고 선택 차량 표시를 갱신한다',()=>{
  const markers={};
  const env={map:{},precisionBuses:markers,precisionRaf:1234,
    _precisionImage:(label,selected)=>[label,selected],
    kakao:{maps:{LatLng:class{},Marker:class{
      constructor(config){this.config=config;}
      setMap(map){this.map=map;}
      setImage(image){this.config.image=image;}
      setZIndex(n){this.config.zIndex=n;}
      setPosition(){}
    }}}};
  vm.createContext(env); vm.runInContext(html.slice(start,end),env);
  const fix={id:'a',label:'2240',lat:35.87,lng:128.60,selected:true,positionKey:'1',path:[]};
  const paint=(x)=>env.setPrecisionBuses(JSON.stringify(x),5000);
  paint([fix]); assert.deepEqual(markers.a.marker.config.image,['2240',true]);
  const moved={...fix,positionKey:'2',path:[[35.87,128.60],[35.871,128.601]]};
  paint([moved]); paint([moved]); assert.equal(markers.a.queue.length,2);
  paint([{...moved,selected:false}]); assert.deepEqual(markers.a.marker.config.image,['2240',false]);
  assert.equal(markers.a.queue.length,2); paint([]);assert.equal(Object.keys(markers).length,0);
});
