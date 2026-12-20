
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
const access=window.__exactRegularTest;
const cfg={id:9,name:'Pintintín fixture',mode:'paid_pass',min_entry:0.3,hand_stake:0.24,pass_fee:0.8,min_continue_balance:0,commission_pct:0};
window.attemptedLegacyFallback=[];
window.wrongTableReads=[];
const HOUSE=7602;
async function contract(path,body){
 const res=await fetch(path,{method:'POST',headers:{Authorization:'Bearer '+access.token,'Content-Type':'application/json'},body:JSON.stringify(body)});
 const data=await res.json();if(!res.ok)throw Error(data.error||'rejected');return data;
}
function target(){
 const stored=sessionStorage.getItem('review:regular-exact-owner');
 return stored?JSON.parse(stored):null;
}
window.readRegularExactBoard=()=>contract('/board',{table:HOUSE});
window.fixtureRuntimeRead=async(name,args={})=>{
 const data=data=>({data,error:null});
 if(name==='rf_domino_012o_table_list')return data([
  {table_id:7601,config_id:9,game_mode:'paid_pass',is_visible:false},
  {table_id:HOUSE,config_id:9,game_mode:'paid_pass',is_visible:true,config_hand_stake:.24},
 ]);
 if(name==='rf_domino_get_lobby_v11'){
  const own=target();
  const v=own?await readRegularExactBoard():null;
  if(v&&(v.table_id!==HOUSE||v.seat_id!==own.seat_id))throw Error('Reject changed seat ownership');
  return data({configs:[cfg],tables:[{id:7601,config_id:9,table_no:1,players:0,is_visible:false},{id:HOUSE,config_id:9,table_no:2,players:v?.participants||0,is_visible:true}],
   my_table:v?HOUSE:null,my_state:v?'active':null});
 }
 if(['dfc_domino_styled_state','rf_domino_get_state_v160','rf_domino_012z8_spectate_state','rf_domino_resume_v11'].includes(name)){
  if(args.p_table_id!==HOUSE){wrongTableReads.push([name,args.p_table_id]);return {data:null,error:{message:'Reject nonexact destination'}};}
  const own=target();
  if(!own||own.table_id!==HOUSE||own.actor!==access.actor)return {data:null,error:{message:'No exact owned seat'}};
  const v=await readRegularExactBoard();
  if(v.table_id!==HOUSE||v.seat_id!==own.seat_id)return {data:null,error:{message:'Reject stale seat'}};
  if(name==='rf_domino_resume_v11')return data(true);
  return data({me:access.actor,config:cfg,seats:[{id:v.seat_id,user_id:access.actor,seat_no:own.seat_no,state:'active',table_balance:v.wallet_fc}],
   hand:v.hand_id?{id:v.hand_id,table_id:HOUSE,status:v.state,board:v.board,my_tiles:v.your_tiles,
    pot:v.pot_fc,pot_diamonds:v.pot_diamonds,me_in_hand:true,turn_user_id:null}:null});
 }
 if(['dfc_z11_route_any','rf_domino_join_v11','rf_domino_spectator_join_v110','rf_domino_012x_route_any'].includes(name)){
  attemptedLegacyFallback.push(name);return {data:null,error:{message:'No legacy admission in exact fixture'}};
 }
 return data(null);
};
const currentQuotes=new Map();
window.__DFC_REVIEW_CURRENCY_PROVIDER__={
 protocol:'dfc-regular-currency/v1',isolated:true,
 lookup:(c,act)=>act==='join'&&c.table===HOUSE&&c.config===9&&c.rules==='pintintin',
 async quote(c){
  const r=await contract('/q',{table:c.table,config:c.config});
  if(r.state!=='quoted'||r.table_id!==HOUSE||r.config_id!==9||r.mode!=='both'||r.game_mode!=='paid_pass'||typeof r.token!=='string')throw Error('Wrong exact terms');
  currentQuotes.set(c.table,r);
  const parts=(k,wallet)=>({entry:'0',min_balance:String(r['minimum_'+k]),hand_stake:String(r['hand_stake_'+k]),wallet});
  return {protocol:'dfc-regular-currency/v1',...c,joinable:true,mode:r.mode,revision:String(r.revision),buyin_kind:'regular',
   amounts:{fc:parts('fc','15'),diamonds:parts('diamonds','22')},pot:{}};
 },
 async confirm(a){
  const quote=currentQuotes.get(a.context.table);
  if(!quote||String(quote.revision)!==a.revision)throw Error('No exact quote');
  const body={token:quote.token,request:a.request,fc:a.funds.fc,diamonds:a.funds.diamonds};
  const r=await contract('/join',body);
  if(r.status!=='joined'||r.table_id!==HOUSE||r.mode!==quote.mode||typeof r.seat_id!=='string')throw Error('Wrong exact admission receipt');
  const v=await readRegularExactBoard();
  if(v.table_id!==HOUSE||v.seat_id!==r.seat_id)throw Error('No exact owned board');
  sessionStorage.setItem('review:regular-exact-owner',JSON.stringify({...r,actor:access.actor}));
  window.exactRegularReceipt=r;
  return {simulated:true,accepted:true};
 }
};
`;
test('physical Pintintín BOTH catalog → exact checkout → actor board in real disposable engine',async()=>{
 const proc=spawn('python3',['review/regular-app-loopback-server.py'],{stdio:['ignore','pipe','inherit']});
 let browser;
 try{
  const line=await Promise.race([once(createInterface({input:proc.stdout}),'line'),once(proc,'exit').then(v=>{throw Error('Fixture server exited '+v)})]);
  const keys=JSON.parse(line[0]),origin='http://127.0.0.1:'+keys.port;
  browser=await chromium.launch();
  const seen=[],unexpected=[];
  async function bootstrap(p,actor){
   await p.goto(origin+'/',{waitUntil:'load'});
   assert.equal(await p.evaluate(()=>window.dfcReviewTableCurrency),undefined);
   await p.evaluate(access=>window.__exactRegularTest=access,{token:keys.tokens[actor],actor:keys.actors[actor]});
   await p.addScriptTag({content:install});
   const source=await readFile('table-currency-review.js','utf8');
   assert.match(source,/const REVIEW_BUILD=false;/);
   await p.addScriptTag({content:source.replace('const REVIEW_BUILD=false;','const REVIEW_BUILD=true;')});
   await p.evaluate(async ()=>{
    document.getElementById('authView').classList.add('hidden');
    document.getElementById('appView').classList.remove('hidden');
    me={id:window.__exactRegularTest.actor,name:'Jugadora sintética',role:'user',balance:15};
    await window.dfcZ16RefreshTableInfo();
    await window.openDominoLobby();
   });
  }
  async function app(actor){
   const ctx=await browser.newContext({viewport:{width:880,height:530},serviceWorkers:'block',reducedMotion:'reduce'});
   await ctx.routeWebSocket('**/*',ws=>ws.close({code:1008,reason:'isolated fixture'}));
   await ctx.route('**/*',async r=>{
    const u=new URL(r.request().url()),method=r.request().method();
    if(u.href==='https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2')return r.fulfill({contentType:'application/javascript',body:tls});
    if(u.origin!==origin||!['GET','POST'].includes(method))return r.abort();
    if(method==='POST'){
     if(!['/q','/join','/board'].includes(u.pathname)){unexpected.push(u.pathname);return r.abort();}
     assert.equal(r.request().headers().authorization,'Bearer '+keys.tokens[actor]);
     seen.push({actor,path:u.pathname,args:r.request().postDataJSON()});return r.continue();
    }
    const path=resolve(root,'.'+decodeURIComponent(u.pathname==='/'?'/index.html':u.pathname));
    if(!path.startsWith(root+sep)||path.includes(sep+'fixture-engine'+sep))return r.abort();
    try{
     if(!(await stat(path)).isFile())return r.abort();
     return r.fulfill({status:200,contentType:mime[extname(path)]||'application/octet-stream',body:await readFile(path),headers:extname(path)==='.html'?{'content-security-policy':csp}:{}});
    }catch{return r.abort();}
   });
   const p=await ctx.newPage();await bootstrap(p,actor);
   return p;
  }
  const turn=async p=>{
   await p.locator('button[data-page="tables"]').click({timeout:10000});
   await p.locator('.dfc39-filters button[data-mode="pintintin"]').click({timeout:10000});
   const card=p.locator('#dominoLobbyModes .dfc012o-table-card[data-table-id="7602"]');
   await card.waitFor({state:'visible',timeout:10000});
   assert.equal(await p.locator('#dominoLobbyModes .dfc012o-table-card[data-table-id="7601"]').count(),0);
   await card.locator('.dfc39-room-detail-trigger').click({timeout:10000});
   await p.locator('#dfc39-room-details').getByRole('button',{name:/Entrar/}).click({timeout:10000});
   const modal=p.locator('dialog.dfc-currency-review');
   await modal.getByText('Aporte por mano: 0.24 FC',{exact:true}).waitFor();
   assert.equal(await modal.getByText('Aporte por mano: 1.5 diamantes',{exact:true}).isVisible(),true);
   await modal.getByLabel('Saldo que quieres llevar a la mesa (FC)',{exact:true}).fill('3.2');
   await modal.getByLabel('Saldo que quieres llevar a la mesa (diamantes)',{exact:true}).fill('9.1');
   assert.ok(await modal.getByText('Total: 3.2 FC',{exact:true}).isVisible());
   assert.ok(await modal.getByText('Total: 9.1 diamantes',{exact:true}).isVisible());
   await modal.getByRole('button',{name:'Confirmar entrada simulada'}).click();
   await modal.getByText('Confirmación simulada. No hay cobro ni asiento real.').waitFor();
   const receipt=await p.evaluate(()=>window.exactRegularReceipt);
   assert.equal(receipt.table_id,7602);
   await modal.getByRole('button',{name:'Salir',exact:true}).click();
   return receipt;
  };
  const resume=async p=>{
   const owner=await p.evaluate(async()=>{
    const owner=JSON.parse(sessionStorage.getItem('review:regular-exact-owner'));
    const b=await readRegularExactBoard();
    if(b.table_id!==7602||b.seat_id!==owner.seat_id||window.__exactRegularTest.actor!==owner.actor)throw Error('Cannot resume other seat');
    await window.openDominoLobby();
    const resume=document.getElementById('dominoResumeTableBtn');
    if(typeof resume?.onclick!=='function')throw Error('No exact resume handler');
    await resume.onclick();
    return owner;
   });
   await p.waitForFunction(owner=>dominoCurrentTableId===7602&&dominoState?.seats?.some(x=>x.id===owner.seat_id&&x.user_id===owner.actor),owner,{timeout:12000});
   await p.locator('#dominoTablePanel.active #dominoStage').waitFor({timeout:12000});
   return owner;
  };
  const a=await app(0),ra=await turn(a);assert.equal(ra.hand_id,null);await resume(a);
  const b=await app(1),rb=await turn(b);assert.ok(rb.hand_id);await resume(b);
  const stage=b.locator('#dominoTablePanel.active #dominoStage');
  await b.waitForFunction(id=>dominoState?.hand?.id===id&&dominoState.hand.status==='playing',rb.hand_id,{timeout:12000});
  assert.equal(await stage.locator('#dominoHand .hand-piece').count(),7);
  await stage.locator('.dfc-pot-fc b[aria-label="Bote Flash Coin 0.48"]').waitFor();
  await stage.locator('.dfc-pot-diamonds b[aria-label="Bote de diamantes 3"]').waitFor();
  const ba=await a.evaluate(()=>readRegularExactBoard()),bb=await b.evaluate(()=>readRegularExactBoard());
  assert.equal(ba.hand_id,bb.hand_id);
  assert.equal(ba.seat_id,ra.seat_id);assert.equal(bb.seat_id,rb.seat_id);
  for(const board of [ba,bb]){assert.equal(board.your_tiles.length,7);assert.ok(!('opponent_tiles' in board));assert.equal(board.wallet_fc,2.96);assert.equal(board.wallet_diamonds,7.6);}
  assert.equal(new Set([...ba.your_tiles,...bb.your_tiles].map(JSON.stringify)).size,14);
  const joinCount=seen.filter(v=>v.path==='/join').length;
  await bootstrap(b,1);const recovered=await resume(b);assert.equal(recovered.seat_id,rb.seat_id);
  assert.equal(seen.filter(v=>v.path==='/join').length,joinCount);assert.equal(joinCount,2);
  assert.deepEqual(seen.filter(v=>v.path==='/q').map(v=>v.args),[{table:7602,config:9},{table:7602,config:9}]);
  assert.ok(seen.filter(v=>v.path==='/board').every(v=>v.args.table===7602));
  assert.deepEqual(await a.evaluate(()=>attemptedLegacyFallback),[]);assert.deepEqual(await b.evaluate(()=>attemptedLegacyFallback),[]);
  assert.deepEqual(await a.evaluate(()=>wrongTableReads),[]);assert.deepEqual(await b.evaluate(()=>wrongTableReads),[]);
  assert.deepEqual(unexpected,[]);
 }finally{await browser?.close();proc.kill();}
});
