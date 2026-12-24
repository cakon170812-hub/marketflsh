'use strict';
const assert=require('node:assert/strict'),vm=require('node:vm'),fs=require('node:fs');
const script=fs.readFileSync(require.resolve('../script.js'),'utf8');
const source=script.split('/* DFC_RESULT_VISUAL_GATE_BEGIN */')[1].split('/* DFC_RESULT_VISUAL_GATE_END */')[0];
const sandbox={};vm.runInNewContext(source+'\nthis.wait=waitForResultVisuals;',sandbox);
async function run(){
 let t=0;
 const clock=()=>t,sleep=async ms=>{t+=ms;};
 const gate=(args)=>sandbox.wait({valid:()=>true,pending:()=>false,clock,sleep,...args});
 assert.equal(await gate({}),true);assert.equal(t,0,'empty import queue must not add delay');
 assert.equal(await gate({pending:()=>t<650}),true);assert.equal(t,650,'end on first completion tick');
 t=0;assert.equal(await gate({minWait:8000,pending:()=>t<2000}),true);assert.equal(t,8000);
 t=0;assert.equal(await gate({valid:()=>t<500,pending:()=>true}),false);assert.equal(t,500,'stale table or spectator must not ack');
 t=0;assert.equal(await gate({pending:()=>true,limit:1500}),false);assert.equal(t,1500,'timeout cannot falsely ack');
 assert.match(script,/pending:\(\)=>pointFlow\?\.key[\s\S]{0,180}tableImportsPending/);
 assert.match(script,/pending:\(\)=>tableImportsPending\(tableId,hand.id\),minWait/);
 assert.doesNotMatch(script,/shownAt\+8000/);
 console.log('PASS visual gate: no extra delay, wait for import queue, minimum safety and no false acknowledgement');
}
run().catch(e=>{console.error(e);process.exitCode=1});
