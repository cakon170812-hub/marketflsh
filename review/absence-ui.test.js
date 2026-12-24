'use strict';
const assert=require('node:assert/strict'),vm=require('node:vm'),fs=require('node:fs');
const source=fs.readFileSync(require.resolve('../script.js'),'utf8').split('/* DFC_AUTO_EXIT_RECONCILE_BEGIN */')[1].split('/* DFC_AUTO_EXIT_RECONCILE_END */')[0];
const sandbox={window:{addEventListener(){}},document:{addEventListener(){}},setInterval(){},Date};
vm.runInNewContext(source,sandbox);
async function run(){
 const make=sandbox.window.dfcCreateExitReconciler;
 const initial={account:'a',table:5,visible:true,spectating:false,needsCheck:true};
 const free={data:{ok:true,state:'free',table_id:null,waiting_table_id:null}};
 for(const [label,value] of [['active',{data:{ok:true,state:'active',table_id:5}}],['abandoned',{data:{ok:true,state:'abandoned',table_id:5}}],['waiting',{data:{ok:true,state:'free',waiting_table_id:8}}],['moved',{data:{ok:true,state:'active',table_id:8}}],['offline',{error:{message:'offline'}}]]){
  let calls=0;
  const check=make({context:()=>initial,check:async()=>value,leave:async()=>calls++});
  assert.equal(await check(),false,label);assert.equal(calls,0,label);
 }
 let calls=0;const leave=async t=>{assert.equal(t,5);calls++};
 assert.equal(await make({context:()=>initial,check:async()=>free,leave})(),true);
 assert.equal(calls,1);
 assert.equal(await make({context:()=>({...initial,spectating:true}),check:async()=>free,leave})(),false);
 let ctx=initial;
 const race=make({context:()=>ctx,check:async()=>{ctx={...ctx,account:'other'};return free},leave});
 assert.equal(await race(),false);assert.equal(calls,1);
 console.log('PASS auto exit UI: free only, never spectator, no pending or moved seat, stale account ignored');
}
run().catch(e=>{console.error(e);process.exitCode=1});
