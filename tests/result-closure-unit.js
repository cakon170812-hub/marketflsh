'use strict';
const assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm'),path=require('node:path');
const script=fs.readFileSync(path.join(__dirname,'..','script.js'),'utf8');
const start=script.indexOf('  async function showStandardClosure('),end=script.indexOf('  const previous=window.renderDominoState;',start);
assert.ok(start>=0&&end>start);
const fn=script.slice(start,end);
async function run({age=1000,hidden=false,playing=false,slow=false,kind='domino',rendered=true}={}){
 const token={},calls=[],now=Date.now(),closure={id:7,winner_user_id:'w',settled_at:new Date(now-age).toISOString()};
 const state={last_result:closure,seats:[{user_id:'w'}]};
 const scene={hand_id:'7',board:[[1,2]],move:{tile:[1,2]},rows:[],my_diamond_activity:{entries:1,net:0.02}};
 const ctx={pendingClosure:token,table:()=> '3',document:{hidden},dominoState:{last_result:closure,hand:playing?{status:'playing'}:null},
  closingDuration:10000,mfDominoNow:()=>now,Date,Promise,Number,String,
  setTimeout:fn=>{queueMicrotask(fn);},stateFrame:()=>({tiles:[[1,2]],tile:[1,2]}),
  show:(...args)=>{calls.push(['preview',args[6]]);return args[6];},
  closedTiles:()=>Promise.resolve([]),
  window:{sb:{rpc:()=>slow?new Promise(()=>{}):Promise.resolve({data:scene})},dfcShowStandardHandResult:async(...args)=>{calls.push(['result',args[2]]);return rendered;}}
 };
 const result=await vm.runInNewContext(fn+'\nshowStandardClosure',ctx)(state,closure,kind,'3',token);
 return {result,calls};
}
(async()=>{
 let r=await run();assert.equal(r.result,true);assert.deepEqual(r.calls,[['preview',10000],['result',10000]]);
 r=await run({age:24000,slow:true});assert.equal(r.result,true);assert.deepEqual(r.calls,[['result',0]]);
 r=await run({hidden:true});assert.equal(r.result,false);assert.deepEqual(r.calls,[]);
 r=await run({playing:true});assert.equal(r.result,false);assert.deepEqual(r.calls,[]);
 r=await run({rendered:false});assert.equal(r.result,false);
 r=await run({age:19000,kind:'trancazo'});assert.equal(r.result,true);assert.deepEqual(r.calls,[['preview',2000],['result',2000]]);
 assert.match(script,/const panelDuration=25000/);assert.match(script,/standardResult\.dataset\.handKey=resultKey;delete standardResult\.dataset\.pendingKey/);
 console.log('6 escenarios de presentación y contrato de tiempos: OK');
})().catch(e=>{console.error(e);process.exitCode=1;});
