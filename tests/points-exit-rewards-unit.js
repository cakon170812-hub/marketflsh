'use strict';
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path'),vm=require('node:vm');
const root=path.resolve(__dirname,'..'),read=n=>fs.readFileSync(path.join(root,n),'utf8');
const script=read('script.js'),admin=read('z37-admin.js'),visual=read('z39-visual.js'),css=read('z39-visual.css');
function between(s,a,b){const i=s.indexOf(a),j=s.indexOf(b,i);assert.ok(i>=0&&j>i);return s.slice(i,j)}
async function exit(seat,free){
 let removed=false,rendered=false,stopped=false,hidden=[],events=[];
 const resume={disabled:false,onclick(){},closest(){return null},remove(){removed=true}};
 const ctx={dominoCurrentTableId:397,dominoViewAway:true,dominoState:{},dominoJoinConfig:{},dominoLobbyData:{my_table:397,my_state:'active'},
 window:{sb:{rpc:async()=>({data:seat})},dispatchEvent:e=>events.push(e.type)},document:{getElementById:id=>id==='dominoResumeTableBtn'?resume:null},
 CustomEvent:class{constructor(type){this.type=type}},hide:id=>hidden.push(id),dominoStopPolling(){stopped=true},dominoStopRealtime:async()=>{},dominoReleaseWakeLock:async()=>{},dominoResetTableEffects(){},dominoReleaseLandscape(){},loadMe:async()=>{},renderMe(){},renderDominoLobby(){rendered=true},console};
 vm.runInNewContext(between(script,'window.dfcLeaveConfirmedTable=','(() => {')+'\n'+between(script,' async function leaveFinishedPoints(){',' replayButton.onclick=')+'\nthis.leave=leaveFinishedPoints;',ctx);
 if(free){
   await ctx.leave();assert.equal(ctx.dominoCurrentTableId,null);assert.equal(ctx.dominoState,null);assert.equal(ctx.dominoLobbyData.my_table,null);
   assert.ok(removed&&rendered&&stopped&&events.includes('dfc:points-seat-released'));
 }else{
   await assert.rejects(ctx.leave());assert.equal(ctx.dominoCurrentTableId,397);assert.equal(removed,false);assert.equal(hidden.length,0);
 }
}
function switchMode(){
 const raw=between(admin,"saveHandler(form,'dfc_z37_admin_save_points',",',async (id,status)=>').split("saveHandler(form,'dfc_z37_admin_save_points',")[1];
 const mapper=vm.runInNewContext('('+raw+')',{table:null});assert.equal(mapper({scoring_unido:'1'}).scoring_mode,'unido');assert.equal(mapper({}).scoring_mode,'individual');
 assert.ok(admin.includes('data-scoring-note'));
}
function pendingCards(){
 const listeners={},removed=[],cards=['A','B'].map(id=>({dataset:{dfcGiftId:id},remove(){removed.push(id)}}));
 const ctx={me:{id:'owner'},document:{addEventListener:(type,fn)=>listeners[type]=fn,getElementById:()=>({querySelectorAll:()=>cards})}};
 vm.runInNewContext(between(script,'(function dfcPendingGiftOnly(){','/* Z40 - approved C search panel'),ctx);
 listeners['dfc:giftRedeemed']({detail:{owner:'other',giftId:'A'}});assert.equal(removed.length,0);
 listeners['dfc:giftRedeemed']({detail:{owner:'owner',giftId:'A'}});
 listeners['dfc:reward-remote-settled']({detail:{owner:'owner',key:'flash:B'}});assert.deepEqual(removed,['A','B']);
 assert.ok(!script.includes('dfc_z39_opened_gifts')&&!script.includes('dfc_z39_opened_diamonds'));
 assert.ok(script.includes('pendingCards.map(card=>draw(card,claim))'));
 assert.ok(visual.includes(':is(.dfc-reward-flash,.dfc-reward-diamonds) .dfc-reward-label'));
 assert.ok(css.includes('--dfc-diamond-package:url')&&css.includes('--dfc-flash-package:url'));
}
(async()=>{await exit({ok:true,state:'free'},true);await exit({ok:true,state:'active',table_id:397},false);await exit({ok:true,state:'free',waiting_table_id:397},false);console.log('PASS: verified definitive exit and stale resume removal');switchMode();console.log('PASS: two scoring modes saved');pendingCards();console.log('PASS: pending-only chests and shared design');})().catch(error=>{console.error(error);process.exitCode=1;});
