
import test from 'node:test';
import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
import {chromium,webkit} from 'playwright';
const source=readFileSync('z37-ui.js','utf8');
function slice(start,end){
 const a=source.indexOf(start);assert.ok(a>=0,start);const b=source.indexOf(end,a+start.length);assert.ok(b>a,end);return source.slice(a,b);
}
const registration=slice(' const signupPending',' const entryRequests');
const actualResume=slice(' function assignedTableKey',' function tournamentEntry');
const entryConfirm=slice(' async function confirmTournamentEntry',' function refundText');
const orbitCta=slice(' cta.onclick=async()=>',' async function sync()');
assert.match(source,/section hidden data-tournament-entry/);
assert.match(source,/!t\.my_registered&&!t\.can_register\)\)continue/);
const harness=String.raw`
const $=(s,r=document)=>r.querySelector(s);
const esc=v=>String(v??'');
let busy=false,owner='julio-mock',openingTournamentTable=false,attemptedTournamentTable=null,dominoCurrentTableId=0,dominoViewAway=false;
const entryRequests=new Set(),mini=new Set(),state={items:[],slide:0,screen:document.body,infoOpen:false};
const host=document.createElement('div');document.body.append(host);
const shadow=host.attachShadow({mode:'open'});
shadow.innerHTML='<section data-tournament-entry><p role="status"></p><button id="cta">Entrar al torneo</button></section>';
const cta=shadow.querySelector('#cta'),msg=shadow.querySelector('[role="status"]');
let t, options={};
const accountId=()=>owner,active=()=>t,tone=()=>{},tableOpen=()=>options.alreadyAtTable===true,seconds=()=>options.remaining||0;
const updateTournamentEntry=()=>{},render=()=>{cta.disabled=false;},sync=async()=>{},refresh=async()=>{},drawSlide=()=>{},rememberTournamentEntry=()=>{};
const dominoResetTableEffects=()=>{},hide=()=>{},show=()=>{},cleanup=()=>{},notes=[];
window.confirm=()=>options.acceptQueue!==false;
const dominoAcquireWakeLock=async()=>{},dominoForceLandscape=async()=>{},dominoStartPolling=()=>{},dominoHeartbeat=async()=>{},dominoStartRealtime=async()=>{},loadDominoState=async()=>{};
async function open(){state.items=options.fresh||[];}
async function rpc(name,args){
 notes.push({name,args});
 if(name==='dfc_z40_register_tournament_multi'){
   if(options.serverClosed)return {error:{message:'La inscripción está cerrada'}};
   return {data:{status:'registered',currency:args.p_currency,amount:0}};
 }
 if(name==='dfc_z39_tournament_entry_catalog')return options.catalogError?{error:{message:'sin conexión'}}:{data:options.fresh||[{...t}]};
 if(name==='rf_domino_resume_v11')return {data:options.resume!==false};
 if(name==='dfc_z29_table_screen')return {data:{ok:true}};
 if(name==='dfc_z39_confirm_tournament_entry')return options.entryClosed?{error:{message:'Se agotó el tiempo para entrar'}}:{data:{status:'confirmed',confirmed_at:'test'}};
 throw Error('Unexpected RPC: '+name);
}
window.setup=(given,opts={})=>{t=given;options=opts;notes.length=0;state.items=[];mini.clear();msg.textContent='';render();};
window.snapshot=()=>({notes:[...notes],mini:[...mini],current:dominoCurrentTableId,status:msg.textContent,registered:!!t.my_registered,confirmed:t.entry_confirmed_at||null});
window.selectServerClose=()=>{t.can_register=false;};
`;
const row=(extra={})=>({id:'event-one',name:'Copa de prueba',starts_at:'2026-12-20T19:00:00Z',signup_mode:'free',can_register:false,my_registered:true,...extra});
for(const engine of [chromium,webkit])test(engine.name()+' exact public CTA and helpers in full DOM with no network',async()=>{
 const b=await engine.launch();
 try{
  const context=await b.newContext({offline:true,viewport:{width:399,height:708},serviceWorkers:'block'}),p=await context.newPage();
  const requests=[];p.on('request',r=>requests.push(r.url()));
  await p.setContent('<main>Prototipo de diagnóstico sin red</main>');
  await p.addScriptTag({content:[harness,registration,actualResume,entryConfirm,orbitCta].join('\n')});
  const cta=p.locator('#cta'),confirm=p.getByRole('dialog',{name:'Confirmar inscripción'});
  await p.evaluate(row=>setup(row),row({my_registered:false,can_register:true}));
  await cta.click();await confirm.waitFor();assert.deepEqual((await p.evaluate(()=>snapshot())).notes,[]);
  await confirm.getByRole('button',{name:'Cancelar'}).click();await confirm.waitFor({state:'detached'});
  assert.deepEqual((await p.evaluate(()=>snapshot())).notes,[]);
  await cta.click();await confirm.getByRole('button',{name:'Confirmar',exact:true}).click();
  await p.waitForFunction(()=>snapshot().registered);
  assert.deepEqual((await p.evaluate(()=>snapshot())).notes,[{name:'dfc_z40_register_tournament_multi',args:{p_tournament:'event-one',p_currency:'free',p_fc:0,p_diamonds:0}}]);
  await p.evaluate(row=>setup(row,{serverClosed:true}),row({my_registered:false,can_register:true}));
  await cta.click();await confirm.getByRole('button',{name:'Confirmar',exact:true}).click();
  await p.waitForFunction(()=>snapshot().status==='La inscripción está cerrada');
  assert.equal((await p.evaluate(()=>snapshot())).registered,false);
  await p.evaluate(row=>setup(row),row({my_registered:false,can_register:true}));
  await cta.click();await confirm.waitFor();await p.evaluate(()=>selectServerClose());
  await confirm.getByRole('button',{name:'Confirmar',exact:true}).click();await confirm.waitFor({state:'detached'});
  assert.deepEqual((await p.evaluate(()=>snapshot())).notes,[]);
  await p.evaluate(r=>setup(r,{remaining:21}),row({entry_engine_table_id:717}));await cta.click();
  assert.deepEqual((await p.evaluate(()=>snapshot())).notes,[]);
  await p.evaluate(r=>setup(r,{fresh:[{id:'event-other',entry_engine_table_id:900},{...r,entry_engine_table_id:819}]}),row({entry_engine_table_id:717}));
  await cta.click();await p.waitForFunction(()=>snapshot().current===819);
  assert.deepEqual((await p.evaluate(()=>snapshot())).notes,[{name:'dfc_z39_tournament_entry_catalog',args:undefined},{name:'rf_domino_resume_v11',args:{p_table_id:819}}]);
  // Retomar auto verifies same physical ID both for resume and for player control.
  await p.evaluate(r=>setup(r),row({entry_engine_table_id:899,playing_auto:true}));
  await cta.click();await p.waitForFunction(()=>snapshot().current===899);
  let sent=(await p.evaluate(()=>snapshot())).notes;
  assert.deepEqual(sent.slice(1),[{name:'rf_domino_resume_v11',args:{p_table_id:899}},{name:'dfc_z29_table_screen',args:{p_table_id:899,p_inside:true}}]);
  // Previously confirmed but still on a different table: never resume early or reconfirm.
  await p.evaluate(r=>setup(r,{alreadyAtTable:true}),row({entry_engine_table_id:819,entry_other_table:true,entry_confirmed_at:'test'}));
  await cta.click();await p.waitForFunction(()=>t.message?.includes('Termina tu partida actual'));
  sent=(await p.evaluate(()=>snapshot())).notes;
  assert.deepEqual(sent.map(r=>r.name),['dfc_z39_tournament_entry_catalog']);
  // No matching event: no other assigned ID, no silent collapse; retry remains visible.
  await p.evaluate(r=>setup(r,{fresh:[{id:'event-other',entry_engine_table_id:900}]}),row({entry_engine_table_id:717}));
  await cta.click();await p.waitForFunction(()=>t.message.includes('Vuelve a intentarlo'));
  let out=await p.evaluate(()=>snapshot());assert.equal(out.notes.length,1);assert.deepEqual(out.mini,[]);
  // No assignment yet: confirm own registration once and wait, never attempt resume.
  await p.evaluate(r=>setup(r),row({entry_engine_table_id:null}));
  await p.evaluate(()=>{const a=cta.onclick();const b=cta.onclick();return Promise.all([a,b]);});
  out=await p.evaluate(()=>snapshot());assert.deepEqual(out.notes.map(r=>r.name),['dfc_z39_tournament_entry_catalog','dfc_z39_confirm_tournament_entry']);assert.equal(out.confirmed,'test');
  // Closed entry rejects without fake seating or a success message.
  await p.evaluate(r=>setup(r,{entryClosed:true}),row({entry_engine_table_id:null}));
  await cta.click();await p.waitForFunction(()=>t.message==='Se agotó el tiempo para entrar');
  out=await p.evaluate(()=>snapshot());assert.equal(out.confirmed,null);assert.deepEqual(out.mini,[]);
  // While on another table, consent is required; accepted queue confirms, never resumes now.
  await p.evaluate(r=>setup(r,{alreadyAtTable:true,acceptQueue:false}),row({entry_engine_table_id:null,entry_other_table:true}));
  await cta.click();await p.waitForFunction(()=>!busy);
  out=await p.evaluate(()=>snapshot());assert.equal(out.notes.length,1);assert.equal(out.confirmed,null);
  await p.evaluate(r=>setup(r,{alreadyAtTable:true,acceptQueue:true}),row({entry_engine_table_id:null,entry_other_table:true}));
  await cta.click();await p.waitForFunction(()=>snapshot().confirmed==='test');
  out=await p.evaluate(()=>snapshot());assert.deepEqual(out.notes.map(r=>r.name),['dfc_z39_tournament_entry_catalog','dfc_z39_confirm_tournament_entry']);
  // A ready seat which cannot be resumed leaves the CTA available for retry, never jumps elsewhere.
  await p.evaluate(r=>setup(r,{resume:false}),row({entry_engine_table_id:818}));
  await cta.click();await p.waitForFunction(()=>t.message?.includes('Tu mesa está asignada'));
  out=await p.evaluate(()=>snapshot());assert.deepEqual(out.mini,[]);assert.ok(!await cta.isDisabled());
  assert.deepEqual(requests,[]);
 }finally{await b.close();}
});
