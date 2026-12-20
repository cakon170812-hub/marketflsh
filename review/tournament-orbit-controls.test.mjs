
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {chromium,webkit} from 'playwright';
const src=readFileSync('z37-ui.js','utf8');
const orbit=src.slice(src.indexOf('function reminderEditor(anchor)'),src.indexOf(' function boot(){'));
assert.match(orbit,/function startOrbit/);
const fixture=String.raw`
const $=s=>document.querySelector(s);
let sharedNow=Date.now(), virtualNow=sharedNow, own='mock-user', chargeCalls=0;
Date.now=()=>virtualNow;
let schedule=[], catalogue=[], settings=[], adminWrites=[], action=[], orbitHandles, releaseSignup;
const accountId=()=>own,dominoSoundIsEnabled=()=>false, tableOpen=()=>false;
const state={screen:document.body,items:[],slide:0,infoOpen:false};
const registerTournament=async(t,button,msg)=>{++chargeCalls;action.push(['signup-preview',t.id]);await new Promise(resolve=>releaseSignup=resolve);msg.textContent='Saldo insuficiente';};
const confirmTournamentEntry=async()=>{},openAssignedTournamentTable=async()=>true,rememberTournamentEntry=()=>{};
const rpc=async(name)=>{ if(name==='dfc_orbita_feed')return {data:schedule.map(x=>({...x,server_now:new Date(virtualNow).toISOString()}))};
 if(name==='dfc_z39_tournament_entry_catalog')return {data:catalogue.map(x=>({...x,server_now:new Date(virtualNow).toISOString()}))};
 if(name==='dfc_z37_admin_tournaments')return {data:catalogue.map(x=>({id:x.id,name:x.name}))};
 throw Error('unexpected '+name);
};
const db=()=>({from:()=>({select:async()=>({data:settings}),upsert:async c=>{adminWrites.push(c);return {error:null};}})});
function configure(names){
 schedule=names.map((n,i)=>({tournament_id:n,minutes:5,reminders:[1],schedule_revision:'1',design:'Órbita',note:'Nota '+n,enabled:true}));
 catalogue=names.map((n,i)=>({id:n,name:n,starts_at:new Date(sharedNow+90000+i*1000).toISOString(),entry_fc:3,entry_diamonds:0,signup_mode:'fc',state:'open',can_register:true,my_registered:false}));
 settings=schedule;
}
document.getElementById('promotersInfoBtn').onclick=()=>action.push(['promoter']);
`;
for(const engine of [chromium,webkit])test(engine.name()+' actual sphere UI buttons, touch reopening and admin settings (all mock)',async()=>{
 const b=await engine.launch();
 try{
  const context=await b.newContext({offline:true,viewport:{width:414,height:800},hasTouch:true,serviceWorkers:'block'}),p=await context.newPage();
  const requests=[];p.on('request',r=>requests.push(r.url()));
  await p.setContent('<button id="promotersInfoBtn" hidden>promotor</button>');
  await p.addScriptTag({content:fixture+'\nconfigure(["Solo"]);'+orbit+'\nstartOrbit();'});
  const n=p.locator('#name'), orb=p.locator('#orb'), section=p.locator('section[data-tournament-entry]'), cta=p.locator('#cta');
  await n.getByText('Solo').waitFor();
  assert.equal(await p.locator('#prev').isVisible(),false);assert.equal(await p.locator('#next').isVisible(),false);assert.equal(await p.locator('#all').isVisible(),false);
  await p.locator('#skip').click();assert.match(await section.getAttribute('class'),/mini/);assert.equal(await cta.isVisible(),false);
  await orb.tap();assert.equal(await cta.isVisible(),true);
  await p.locator('#close').click();assert.match(await section.getAttribute('class'),/mini/);
  await orb.focus();await orb.press('Enter');assert.equal(await cta.isVisible(),true);
  // Enter triggers the expanded action; Space reopens mini, and neither key repeats a pending action.
  await orb.press('Enter');await p.waitForFunction(()=>typeof releaseSignup==='function');
  await orb.press('Space');assert.deepEqual(await p.evaluate(()=>action),[['signup-preview','Solo']]);
  await p.evaluate(()=>releaseSignup());
  await p.getByRole('button',{name:'Recargar con un promotor'}).waitFor();
  await orb.press('Space');assert.deepEqual(await p.evaluate(()=>action),[['signup-preview','Solo'],['promoter']]);
  assert.match(await section.getAttribute('class'),/mini/);
  // Sign-out/account change resets prior notices and private mini state; two-event mock gives stable fresh pair.
  await p.evaluate(()=>{configure(['Uno','Dos']);own='mock-other';});
  await p.locator('#next').waitFor();
  const current=()=>n.textContent();
  const first=await current();assert.ok(['Uno','Dos'].includes(first));
  await p.locator('#next').click();assert.notEqual(await current(),first);
  await p.locator('#prev').click();assert.equal(await current(),first);
  await orb.focus();await orb.press('ArrowRight');assert.notEqual(await current(),first);
  await orb.press('ArrowLeft');assert.equal(await current(),first);
  // Horizontal gesture on full orb moves carousel. Compact drag changes position without submitting.
  let rect=await orb.boundingBox();
  await p.mouse.move(rect.x+rect.width/2,rect.y+rect.height/2);
  await p.mouse.down();await p.mouse.move(rect.x+rect.width/2-58,rect.y+rect.height/2,{steps:4});await p.mouse.up();
  assert.notEqual(await current(),first);
  await p.locator('#all').click();assert.match(await section.getAttribute('class'),/mini/);
  rect=await orb.boundingBox();let card=await section.boundingBox();
  const shift=card.x<100?95:-95;
  await p.mouse.move(rect.x+rect.width/2,rect.y+rect.height/2);
  await p.mouse.down();await p.mouse.move(rect.x+rect.width/2+shift,rect.y+rect.height/2,{steps:4});await p.mouse.up();
  let after=await section.boundingBox();assert.ok(Math.abs(after.x-card.x)>20);
  assert.equal(await cta.isVisible(),false);
  await orb.focus();await orb.press('Space');assert.equal(await cta.isVisible(),true);
  // Omit full event then scheduled reminder qualifies again at the revised one-minute threshold.
  await p.locator('#skip').click();assert.match(await section.getAttribute('class'),/mini/);
  await p.evaluate(()=>{virtualNow=sharedNow+33000;});await cta.waitFor();
  // Admin access is bridged in z37-admin after permission; here only fire the existing internal launcher and assert mock save/exit.
  const settingsDialog=p.locator('dialog').filter({hasText:'Diseño de la esfera'});
  await p.evaluate(()=>document.getElementById('dfcOrbitSettings').click());await settingsDialog.waitFor();
  await settingsDialog.locator('#event').locator('option').first().waitFor({state:'attached'});
  assert.equal(await settingsDialog.locator('#event option').count(),2);
  await settingsDialog.locator('#event').selectOption('Uno');
  await settingsDialog.locator('#enabled').uncheck();await settingsDialog.locator('#minutes').fill('12');
  await settingsDialog.locator('#theme').selectOption('Eclipse');
  await settingsDialog.locator('#note').fill('Vista de prueba');
  await settingsDialog.getByRole('button',{name:'+ Agregar aviso'}).click();
  await settingsDialog.getByLabel('Minutos antes del torneo').last().fill('30');
  await settingsDialog.getByRole('button',{name:'Quitar'}).first().click();
  await settingsDialog.getByRole('button',{name:'Guardar cambios'}).click();
  await settingsDialog.getByText('Guardado',{exact:true}).waitFor();
  assert.deepEqual(await p.evaluate(()=>adminWrites),[{reminders:[30],tournament_id:'Uno',enabled:false,minutes:12,design:'Eclipse',note:'Vista de prueba'}]);
  await settingsDialog.getByRole('button',{name:'Salir'}).click();await settingsDialog.waitFor({state:'hidden'});
  assert.deepEqual(requests.filter(x=>/^https?:/.test(x)),[]);
 }finally{await b.close();}
});
