
import test from 'node:test';
import assert from 'node:assert/strict';
import {resolve,extname,sep} from 'node:path';
import {readFile,stat} from 'node:fs/promises';
import {spawn} from 'node:child_process';
import {createInterface} from 'node:readline';
import {once} from 'node:events';
import {chromium} from 'playwright';
const root=resolve('.');
const mime={'.html':'text/html','.js':'application/javascript','.css':'text/css','.png':'image/png','.jpg':'image/jpeg','.jpeg':'image/jpeg','.webp':'image/webp','.svg':'image/svg+xml'};
const tls=String.raw`
window.__appMockRPC=[];
{
const data = value=>({data:value,error:null});
const query = ()=>new Proxy({}, {get(_,name){if(name==='then')return resolve=>Promise.resolve(data([])).then(resolve);return ()=>query();}});
const channel=()=>new Proxy({}, {get(_,name){if(name==='then')return undefined;return ()=>channel();}});
window.supabase={createClient(){
 return {
  from:()=>query(),channel,removeChannel:async()=>null,
  rpc:async (name,args)=>{window.__appMockRPC.push(name);return window.fixtureRuntimeRead?window.fixtureRuntimeRead(name,args):data(null);},
  auth:{getSession:async()=>data({session:null}),getUser:async()=>data({user:null}),onAuthStateChange:()=>data({subscription:{unsubscribe(){}}})},
  storage:{from:()=>({getPublicUrl:()=>data({publicUrl:null})})}
 };
}};
}
`;
const csp="default-src 'self' data: blob:; script-src 'self' 'unsafe-inline' https://cdn.jsdelivr.net; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; connect-src 'self'; object-src 'none'; frame-src 'none'; form-action 'none'; base-uri 'self'; worker-src 'none'";
const install=String.raw`
const cache=new Map(), access=window.__exactTestAccess;
async function exactFixture(path,body){
 const res=await fetch('/fixture/points/'+path,{method:'POST',headers:{Authorization:'Bearer '+access.token,'Content-Type':'application/json'},body:JSON.stringify(body)});
 const data=await res.json();if(!res.ok)throw Error(data.error||'requiere revisión');return data;
}
window.getExactTestReceipt=uuid=>exactFixture('receipt',{request:uuid});
window.fixtureView=()=>exactFixture('view',{table:51});
window.fixtureWrongTable=[];
window.fixtureRuntimeRead=async(name,args={})=>{
 const data=data=>({data,error:null});
 if(['dfc_domino_styled_state','rf_domino_get_state_v160','rf_domino_012z8_spectate_state','dfc_points_scoreboard_victory','rf_domino_resume_v11'].includes(name)){
  if(args.p_table_id!==51){window.fixtureWrongTable.push({name,table:args.p_table_id});return {data:null,error:{message:'Reject nonexact destination'}};}
  const v=await fixtureView();
  if(v.exact_table_id!==51||!v.snapshot)return {data:null,error:{message:'No exact source state'}};
  if(name==='dfc_points_scoreboard_victory')return data(v.scoreboard);
  if(name==='rf_domino_resume_v11')return v.owned_seat_id?data(true):{data:null,error:{message:'No exact owned seat'}};
  return data(v.snapshot);
 }
 if(name==='rf_domino_get_lobby_v11'){
  const v=await fixtureView();
  return data({configs:[{id:51,name:v.snapshot.config.name,mode:'normal',active:true,min_entry:0,hand_stake:0}],tables:[{id:51,config_id:51,table_no:1,players:v.snapshot.seats.length,is_visible:true}],my_table:v.owned_seat_id?51:null,my_state:v.owned_seat_id?'active':null});
 }
 return data(null);
};
window.__DFC_REVIEW_CURRENCY_PROVIDER__={
 protocol:'dfc-regular-currency/v1',isolated:true,
 lookup:(c,act)=>act==='join'&&c.table===51&&c.config===access.config&&c.rules==='individual',
 async quote(c){
  const r=await exactFixture('quote',{config:c.config,table:c.table});
  if(r.state!=='quote'||r.exact_table_id!==c.table||typeof r.quote_token!=='string'||r.quote?.mode!=='both'||r.quote.scoring_mode!=='individual')throw Error('cotización exacta no encontrada');
  cache.set(c.table,r);
  const amount=(k,min)=>({entry:String(r.quote[k]),min_balance:String(r.quote[min]),wallet:k==='entry_diamonds'?'25':'20'});
  return {protocol:'dfc-regular-currency/v1',...c,joinable:true,mode:r.quote.mode,revision:String(r.revision),
   amounts:{fc:amount('entry_fc','min_pass_fc'),diamonds:amount('entry_diamonds','min_pass_diamonds')},
   pot:{fc:String(r.confirmed_pots.fc),diamonds:String(r.confirmed_pots.diamonds)}};
 },
 async confirm(a){
  const r=cache.get(a.context.table);
  if(!r||String(r.revision)!==a.revision)throw Error('cotización no encontrada');
  window.lastExactTestAttempt=a.request;
  const result=await exactFixture('join',{token:r.quote_token,request:a.request,fc:a.funds.fc,diamonds:a.funds.diamonds});
  window.lastExactTestResult=result;window.lastExactTestRequest=a.request;
  sessionStorage.setItem('review:exact-seat-request',a.request);
  return {simulated:true,accepted:result.exact_table_id===51&&result.match_id===r.match_id&&['waiting','playing'].includes(result.state)};
 }
};
`;

test('actual app Points spectator CTA → real disposable Postgres on localhost',async()=>{
 const s=spawn('python3',['review/points-app-loopback-server.py'],{stdio:['ignore','pipe','inherit']});
 let browser;
 try{
  const line=await Promise.race([once(createInterface({input:s.stdout}),'line'),once(s,'exit').then(v=>{throw Error('Fixture server exited '+v)})]);
  const access=JSON.parse(line[0]);const origin='http://127.0.0.1:'+access.port;
  browser=await chromium.launch();
  const seen=[], unexpected=[];
  async function boot(p,actor){
   await p.goto(origin+'/',{waitUntil:'load'});
   await p.waitForFunction(()=>Boolean(window.dfcZ37UI?.syncSpectator));
   assert.equal(await p.evaluate(()=>window.dfcReviewTableCurrency),undefined);
   await p.evaluate(a=>window.__exactTestAccess=a,{config:access.config,token:access.tokens[actor]});
   await p.addScriptTag({content:install});
   const source=await readFile('table-currency-review.js','utf8');
   assert.match(source,/const REVIEW_BUILD=false;/);
   await p.addScriptTag({content:source.replace('const REVIEW_BUILD=false;','const REVIEW_BUILD=true;')});
   await p.evaluate(async ()=>{
    document.getElementById('authView').classList.add('hidden');
    document.getElementById('appView').classList.remove('hidden');
    const initial=await fixtureView();
    if(initial.exact_table_id!==51||!initial.snapshot?.me)throw Error('No exact fixture state');
    me={id:initial.snapshot.me,name:'Jugadora de pruebas',role:'user',balance:20};
   });
  }
  async function app(actor){
   const ctx=await browser.newContext({viewport:{width:880,height:530},serviceWorkers:'block',reducedMotion:'reduce'});
   await ctx.routeWebSocket('**/*',ws=>ws.close({code:1008,reason:'isolated fixture'}));
   await ctx.route('**/*',async r=>{
    const u=new URL(r.request().url()), method=r.request().method();
    if(u.href==='https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2')return r.fulfill({contentType:'application/javascript',body:tls});
    if(u.origin!==origin||!['GET','POST'].includes(method))return r.abort();
    if(method==='POST'){
     if(!/^\/fixture\/points\/(quote|join|receipt|view)$/.test(u.pathname)){unexpected.push(u.pathname);return r.abort();}
     assert.equal(r.request().headers().authorization,'Bearer '+access.tokens[actor]);
     seen.push({actor,path:u.pathname,args:r.request().postDataJSON()});
     return r.continue();
    }
    const path=resolve(root,'.'+decodeURIComponent(u.pathname==='/'?'/index.html':u.pathname));
    if(!path.startsWith(root+sep)||path.includes(sep+'fixture-engine'+sep))return r.abort();
    try{
     if(!(await stat(path)).isFile())return r.abort();
     return r.fulfill({status:200,contentType:mime[extname(path)]||'application/octet-stream',body:await readFile(path),headers:extname(path)==='.html'?{'content-security-policy':csp}:{}});
    }catch{return r.abort();}
   });
   const p=await ctx.newPage();
   await boot(p,actor);
   await p.evaluate(async ()=>{if(!await window.enterDominoSpectatorTable(51))throw Error('The normal spectator route did not open');});
   const cta=p.locator('#dfcPointsSpectatorJoin button[data-action=join]');
   await cta.waitFor({state:'visible',timeout:12000});
   await cta.click({timeout:10000});
   const modal=p.locator('dialog.dfc-currency-review').filter({hasText:'Confirmar y sentarme'});
   await modal.getByText('Aporte al bote: 0.5 FC',{exact:true}).waitFor({timeout:10000});
   assert.equal(await modal.getByText('Aporte al bote: 5 diamantes',{exact:true}).isVisible(),true);
   return {p,modal};
  }
  const a=await app(0);
  assert.ok(await a.modal.getByText('Bote de la partida: 0 FC',{exact:true}).isVisible());
  assert.ok(await a.modal.getByText('Bote de la partida: 0 diamantes',{exact:true}).isVisible());
  async function resume(page){
   const ownership=await page.evaluate(async ()=>{
    const receipt=await window.getExactTestReceipt(sessionStorage.getItem('review:exact-seat-request'));
    const view=await window.fixtureView();
    if(receipt.exact_table_id!==51||view.exact_table_id!==51||view.match_id!==receipt.match_id||!view.owned_seat_id||view.owned_by!==me.id)throw Error('No exact owned seat');
    hide('dominoTablePanel');
    await window.openDominoLobby();
    // Existing app's resumeReservedSeat also invokes this handler directly after an authoritative seat.
    const resume=document.getElementById('dominoResumeTableBtn');
    if(typeof resume?.onclick!=='function')throw Error('Cannot use exact app resume handler');
    await resume.onclick();
    return {id:view.owned_seat_id,user:view.owned_by};
   });
   await page.waitForFunction(owner=>dominoCurrentTableId===51&&window.dominoSpectatorMode===false&&dominoState?.seats?.some(seat=>seat.id===owner.id&&seat.user_id===owner.user),ownership,{timeout:12000});
   await page.locator('#dominoTablePanel.active #dominoStage').waitFor();
   return ownership;
  }
  const join=async (x)=>{
   await x.modal.getByLabel('Saldo que quieres llevar a la mesa (FC)',{exact:true}).fill('1');
   await x.modal.getByLabel('Saldo que quieres llevar a la mesa (diamantes)',{exact:true}).fill('4');
   assert.equal(await x.modal.getByText('Total: 1.5 FC',{exact:true}).isVisible(),true);
   assert.equal(await x.modal.getByText('Total: 9 diamantes',{exact:true}).isVisible(),true);
   await x.modal.getByRole('button',{name:'Confirmar entrada simulada'}).click();
   await x.modal.getByText('Confirmación simulada. No hay cobro ni asiento real.').waitFor();
   const result=await x.p.evaluate(()=>window.lastExactTestResult);
   assert.equal(result.exact_table_id,51);
   assert.equal(result.match_id,'51000000-0000-0000-0000-000000000011');
   const receipt=await x.p.evaluate(()=>getExactTestReceipt(window.lastExactTestRequest));
   assert.deepEqual(receipt,result);
   await x.modal.getByRole('button',{name:'Salir',exact:true}).click();
   await resume(x.p);
   return result;
  };
  // Intentionally stale UI diamond hint allows this click; the real local principal stays at 20.
  await a.modal.getByLabel('Saldo que quieres llevar a la mesa (FC)',{exact:true}).fill('1');
  await a.modal.getByLabel('Saldo que quieres llevar a la mesa (diamantes)',{exact:true}).fill('16');
  assert.ok(await a.modal.getByText('Total: 21 diamantes',{exact:true}).isVisible());
  await a.modal.getByRole('button',{name:'Confirmar entrada simulada'}).click();
  await a.modal.getByText('No se confirmó. Reabre la mesa para obtener los importes actuales.').waitFor();
  const rejected=await a.p.evaluate(async()=>({view:await fixtureView(),receipt:await getExactTestReceipt(lastExactTestAttempt)}));
  assert.deepEqual(rejected.view.own_principal,{fc:20,diamonds:20});
  assert.equal(rejected.view.owned_seat_id,null);
  assert.equal(rejected.receipt.state,'not_found');
  assert.equal(rejected.view.scoreboard.live_pot_fc,0);
  assert.equal(rejected.view.scoreboard.live_pot_diamonds,0);
  await a.modal.getByRole('button',{name:'Salir',exact:true}).click();
  await a.p.locator('#dfcPointsSpectatorJoin button[data-action=join]').click();
  const pa=await join(a);assert.equal(pa.state,'waiting');
  const b=await app(1);
  assert.ok(await b.modal.getByText('Bote de la partida: 0.5 FC',{exact:true}).isVisible());
  assert.ok(await b.modal.getByText('Bote de la partida: 5 diamantes',{exact:true}).isVisible());
  const pb=await join(b);assert.equal(pb.state,'playing');
  await b.p.waitForFunction(()=>dominoState?.hand?.id&&['shuffling','playing'].includes(dominoState.hand.status),null,{timeout:12000});
  const old=await b.p.evaluate(async()=>({view:await fixtureView(),request:sessionStorage.getItem('review:exact-seat-request')}));
  const joinsBefore=seen.filter(r=>r.path.endsWith('/join')).length;
  await boot(b.p,1); // Full navigation reload, same isolated browser session/actor.
  assert.equal(await b.p.evaluate(()=>sessionStorage.getItem('review:exact-seat-request')),old.request);
  const recovered=await resume(b.p);
  assert.equal(recovered.id,old.view.owned_seat_id);
  assert.deepEqual(await b.p.evaluate(()=>getExactTestReceipt(sessionStorage.getItem('review:exact-seat-request'))),pb);
  assert.deepEqual((await b.p.evaluate(()=>fixtureView())).own_principal,old.view.own_principal);
  assert.equal(seen.filter(r=>r.path.endsWith('/join')).length,joinsBefore);
  const pot=b.p.locator('#dfcUnifiedPots');
  await pot.locator('.dfc-pot-fc b[aria-label="Bote Flash Coin 1.00"]').waitFor();
  await pot.locator('.dfc-pot-diamonds b[aria-label="Bote de diamantes 10"]').waitFor();
  const joining=seen.filter(r=>r.path.endsWith('/join'));
  assert.deepEqual(joining.map(c=>[c.actor,c.args.fc,c.args.diamonds]),[[0,'1','16'],[0,'1','4'],[1,'1','4']]);
  assert.equal(seen.filter(r=>r.path.endsWith('/receipt')).length,7);
  assert.deepEqual(await a.p.evaluate(()=>fixtureWrongTable),[]);
  assert.deepEqual(await b.p.evaluate(()=>fixtureWrongTable),[]);
  assert.deepEqual(unexpected,[]);
 }finally{await browser?.close();s.kill();}
});
