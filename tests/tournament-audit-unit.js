'use strict';
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path'),vm=require('node:vm');
const root=path.resolve(__dirname,'..'),read=n=>fs.readFileSync(path.join(root,n),'utf8');
const ui=read('z37-ui.js'),admin=read('z37-admin.js');
function between(s,a,b){const i=s.indexOf(a),j=s.indexOf(b,i);assert.ok(i>=0&&j>i,'source anchors');return s.slice(i,j);}
const fmt=new Intl.NumberFormat('es-DO'), now=Date.now();
function entry(){
 const note={textContent:''},button={textContent:'',hidden:false,disabled:false,classList:{toggle(){}}};
 const panel={dataset:{tournamentEntry:'test'},querySelector:s=>s==='[data-entry-time]'?note:button};
 const ctx={$:()=>panel,assignedTableKey:()=>'',attemptedTournamentTable:null,openingTournamentTable:false,entryRequests:new Set(),signupFormat:fmt,signupTerms:()=>({currency:'fc',label:'1 FC'})};
 vm.runInNewContext(between(ui,' function tournamentEntry(t){',' async function confirmTournamentEntry')+'\nthis.render=updateTournamentEntry;this.entry=tournamentEntry;',ctx);
 const t={id:'test',state:'locked',my_registered:true,starts_at:new Date(now-1000).toISOString(),entry_deadline:new Date(now+120000).toISOString(),entry_other_table:true,entry_confirmed_at:new Date(now).toISOString()};
 ctx.render(t);assert.equal(button.hidden,true);assert.equal(button.disabled,true);assert.match(note.textContent,/Entrada confirmada/);assert.match(note.textContent,/Termina tu partida/);
 ctx.render({...t,entry_confirmed_at:null});assert.equal(button.hidden,false);assert.equal(button.disabled,false);assert.equal(button.textContent,'Confirmar entrada');
 ctx.render({...t,entry_closed_at:new Date(now).toISOString()});assert.equal(button.hidden,true);assert.equal(button.disabled,true);
 const end={...t,state:'settled',entry_eliminated_at:new Date(now).toISOString(),entry_closed_at:new Date(now).toISOString(),final_position:4,my_prize_fc:12,my_prize_diamonds:9};
 assert.equal(Boolean(ctx.entry(end)),true);ctx.render(end);assert.match(note.textContent,/Puesto final: 4/);assert.match(note.textContent,/12 FC/);assert.match(note.textContent,/9 diamantes/);assert.doesNotMatch(note.textContent,/Has perdido/);
}
async function confirmation(accept,keepsSeat){
 const calls=[],feedback={textContent:''},button={disabled:false,closest:()=>({querySelector:()=>feedback})};
 const t={id:'test',entry_other_table:true},state={screen:{},items:[t]};let queries=0;
 const ctx={state,window:{confirm:()=>accept},accountId:()=> 'u',rememberTournamentEntry(){},entryRequests:new Set(),updateTournamentEntry(){},rpc:async(name,args)=>{calls.push(name);if(name==='dfc_z39_confirm_tournament_entry')return {data:{status:'confirmed',confirmed_at:'now'}};
   if(name==='rf_domino_012r_my_seat')return {data:{table_id:++queries===1||keepsSeat?123:null}};return {data:null};},refresh:async()=>{}};
 vm.runInNewContext(between(ui,' async function confirmTournamentEntry',' function signupStateNote')+'\nthis.confirm=confirmTournamentEntry;',ctx);
 await ctx.confirm(t,button);
 if(!accept){assert.equal(calls.length,0);return;}
 assert.equal(calls.filter(n=>n==='dfc_z39_confirm_tournament_entry').length,1);assert.equal(calls.filter(n=>n==='rf_domino_exit_now_v11').length,0);assert.equal(t.entry_other_table,true);assert.equal(ctx.entryRequests.size,0);
 assert.match(feedback.textContent,/Finaliza tu partida/);
}
async function invitation(){
 let calls=[],rendered,pooled;const ctx={accountId:()=>'u',invitationAccount:'u',invitationDone:new Set(),removeInvitation(){},invitationBusy:false,invitationPolling:false,hasPendingTournamentEntry:()=>false,followTournamentSeat:async()=>{},document:{hidden:false},tableOpen:()=>true,
 rpc:async name=>{calls.push(name);return {data:{invitation:{id:'i',name:'Torneo'},active:{id:'a',prize_pool:{total_fc:20}}}}},window:{dfcTablePots:{syncCatalog:(rows,uid)=>{pooled=[rows,uid];}}},showInvitation:(t,u)=>{rendered=[t,u];},console};
 vm.runInNewContext(between(ui,' async function pollTournamentInvitation',' function boot()')+'\nthis.poll=pollTournamentInvitation;',ctx);
 await ctx.poll();assert.equal(calls.join(','),'dfc_z40_tournament_invitation_status');assert.equal(rendered[0].id,'i');assert.equal(pooled[0][0].prize_pool.total_fc,20);
}
async function protectAdmin(){
 let called=0;const ctx={removing:false,notice:{textContent:''},window:{confirm(){called++;return true;}}};
 vm.runInNewContext(between(admin,'   async function removeTournament(table){','   add.onclick=')+'\nthis.removeTournament=removeTournament;',ctx);
 await ctx.removeTournament({id:'a',state:'running'});assert.equal(called,0);assert.match(ctx.notice.textContent,/Esp era|Espera/);
 await ctx.removeTournament({id:'a',state:'settlement_pending'});assert.equal(called,0);
}
function cancellation(){
 const ctx={signupFormat:fmt,signupTerms:()=>({currency:'fc',label:'1 FC',fc:1})};
 vm.runInNewContext(between(ui,' function refundText(terms){',' function drawSlide()')+'\nthis.note=signupStateNote;',ctx);
 const message=ctx.note({state:'cancelled',archived_at:'x'});assert.match(message,/El torneo fue cancelado/);assert.doesNotMatch(message,/Administración canceló/);
 assert.match(ui,/Ver clasificación y eliminados/);assert.match(ui,/Resultados del torneo/);
}
(async()=>{entry();console.log('PASS: aviso de asiento y resultado definitivo');await confirmation(false,true);await confirmation(true,true);await confirmation(true,false);console.log('PASS: consentimiento y comprobación del asiento');await invitation();console.log('PASS: invitación ligera conserva el bote');await protectAdmin();console.log('PASS: administración protege torneo activo');cancellation();console.log('PASS: resultados y cancelación veraces');})().catch(e=>{console.error(e);process.exitCode=1;});
