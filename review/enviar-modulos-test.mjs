import {createServer} from 'node:http';
import {stat,readFile} from 'node:fs/promises';
import {resolve,extname,sep} from 'node:path';
import assert from 'node:assert/strict';
const {chromium}=await import(process.env.DFC_PLAYWRIGHT_MODULE||'playwright');
const base=resolve('.');
const mime={'.html':'text/html; charset=utf-8','.css':'text/css','.js':'text/javascript','.json':'application/json','.webp':'image/webp','.png':'image/png','.jpeg':'image/jpeg','.svg':'image/svg+xml'};
const server=createServer(async(req,res)=>{
 try{
  const url=new URL(req.url,'http://localhost');
  const f=resolve(base,'.'+(url.pathname==='/'?'/index.html':url.pathname));
  if(!f.startsWith(base+sep)||!(await stat(f)).isFile()){res.writeHead(404).end();return;}
  res.writeHead(200,{'content-type':mime[extname(f)]||'application/octet-stream'}).end(await readFile(f));
 }catch{res.writeHead(404).end();}
});
await new Promise(r=>server.listen(0,'127.0.0.1',r));
const origin='http://127.0.0.1:'+server.address().port;
let browser;
try{
 browser=await chromium.launch({headless:true});
 const p=await browser.newPage({viewport:{width:844,height:390},serviceWorkers:'block'});
 await p.route('**/*',r=>r.request().url().startsWith(origin+'/')&&r.request().method()==='GET'?r.continue():r.abort());
 await p.addInitScript(()=>{
  const chain=new Proxy({}, {get:(_,k)=>k==='then'?(ok)=>ok({data:[],error:null}):()=>chain});
  window.testRpc=[];
  window.testSchedule=null;
  window.supabase={createClient:()=>({
   auth:{getSession:async()=>({data:{session:null},error:null}),onAuthStateChange:()=>({data:{subscription:{unsubscribe(){}}}})},
   from:()=>chain, channel:()=>chain,removeChannel:()=>{},
   rpc:async(name,args)=>{
    window.testRpc.push({name,args});
    if(name==='dfc_z40_wallet_status')return {data:{fc:50,diamonds:100,fc_daily:true,diamond_daily:false,fc_amount:1,real_users:1,...(window.testSchedule===null?{}:{fc_schedule:window.testSchedule})}};
    if(name==='dfc_z40_wallet_history'||name==='rf_get_admin_wallet_history')return {data:[]};
    if(name==='dfc_z40_wallet_schedule_config'){window.testSchedule=args.p_fc_schedule;return {data:{ok:true}};}
    if(name==='dfc_z40_wallet_config')return {data:{ok:true}};
    if(name==='dfc_infinite_fc_status')return {data:{mode:'paused',available:0,today_used:0,history:[]}};
    if(/send|action|reserve/.test(name))throw Error('Unexpected mutation attempt: '+name);
    return {data:[]};
   }
  })};
 });
 await p.goto(origin,{waitUntil:'domcontentloaded'});
 await p.waitForFunction(()=>document.getElementById('dfcSendModulesOpen')&&!document.getElementById('dfc-z9-loader'),null,{timeout:25000});
 await p.evaluate(()=>{
  me={id:'11111111-1111-4111-8111-111111111111',role:'leader'};
  document.getElementById('appView').classList.remove('hidden');document.getElementById('authView').classList.add('hidden');show('leaderPanel');
 });
 const open=p.locator('#dfcSendModulesOpen'), shell=p.locator('#dfcSendModules');
 assert.equal(await open.count(),1);
 await open.click();
 assert.equal(await shell.isVisible(),true);
 assert.equal(await shell.locator('#dfcInfiniteFcOpen').count(),1);
 assert.equal(await p.locator('#leaderPanel #dfcZ31AdminGiftsBtn').isVisible(),false);
 await shell.getByRole('button',{name:'Tarjeta Flashcoin'}).click();
 await p.locator('#dfcZ31GiftsModal').waitFor({state:'visible'});
 await p.locator('#dfcZ31Close').click();
 await p.locator('#dfcZ31GiftsModal').waitFor({state:'hidden'});
 const wallet=p.locator('#adminWalletPanel');
 const closeWallet=async()=>{await wallet.locator('[data-close="adminWalletPanel"]').first().click();await p.locator('#leaderPanel.active').waitFor();};
 for(const [label,value] of [['⚡ Enviar Flashcoin','fc'],['💎 Enviar diamantes','diamond'],['🎁 Enviar cofre Flashcoin','chest']]){
  await shell.getByRole('button',{name:label,exact:true}).click();
  await wallet.waitFor();
  assert.equal(await wallet.locator('#z40SendKind').inputValue(),value);
  assert.equal(await wallet.locator('#dfcZ40Manual').isVisible(),true);
  assert.equal(await wallet.locator('#dfcZ40Scheduled').isVisible(),false);
  await closeWallet();
 }
 await shell.getByRole('button',{name:'Regalos programados'}).click();
 await wallet.waitFor();
 await p.waitForFunction(()=>!document.getElementById('z40SaveWallet')?.disabled);
 assert.equal(await p.locator('#z40FcSchedule option[value="weekly"]').isDisabled(),true);
 assert.equal(await p.locator('#z40FcSchedule').inputValue(),'daily');
 await p.locator('#z40SaveWallet').click();
 await p.waitForFunction(()=>window.testRpc.some(x=>x.name==='dfc_z40_wallet_config'));
 assert.equal(await p.evaluate(()=>window.testRpc.find(x=>x.name==='dfc_z40_wallet_config').args.p_fc),true);
 await p.evaluate(()=>{window.testSchedule='daily';});
 await p.locator('#z40RefreshWallet').click();
 await p.waitForFunction(()=>!document.querySelector('#z40FcSchedule option[value="weekly"]').disabled);
 await p.locator('#z40FcSchedule').selectOption('weekly');
 await p.locator('#z40SaveWallet').click();
 await p.waitForFunction(()=>window.testSchedule==='weekly');
 await closeWallet();
 await shell.getByRole('button',{name:'Solicitar desde Cartera Administrativa'}).click();
 await wallet.waitFor();
 await wallet.locator('#adminWalletRequestBtn').waitFor();
 assert.equal(await wallet.locator('#adminWalletSendBtn').isVisible(),false);
 await closeWallet();
 for(const [label,visible,hidden] of [['Envío desde mi saldo','#leaderSendFcBtn','#leaderRequestFcBtn'],['Solicitar desde mi cuenta','#leaderRequestFcBtn','#leaderSendFcBtn']]){
  await shell.getByRole('button',{name:label}).click();
  const personal=p.locator('#mfAdmin16_personal');
  await personal.waitFor();
  await personal.locator(visible).waitFor();
  assert.equal(await personal.locator(hidden).isVisible(),false);
  await personal.locator('.mf-admin-return').click();
  await p.locator('#leaderPanel.active').waitFor();
 }
 await shell.getByRole('button',{name:'Envío por cartera (ID)'}).click();
 await wallet.waitFor();
 await wallet.locator('#adminWalletSendBtn').waitFor();
 assert.equal(await wallet.locator('#adminWalletRequestBtn').isVisible(),false);
 await closeWallet();
 await p.evaluate(()=>document.getElementById('adminWalletBtn').click());
 await wallet.waitFor();
 assert.equal(await wallet.getAttribute('data-dfc-remit'),null);
 assert.equal(await wallet.locator('#adminWalletSendBtn').isVisible(),false);
 assert.equal(await wallet.locator('#dfcZ40Manual').isVisible(),false);
 await closeWallet();
 await shell.locator('#dfcInfiniteFcOpen').click();
 await shell.locator('#dfcInfiniteFcBox').waitFor();
 assert.equal((await p.evaluate(()=>window.testRpc.filter(x=>/(?:_send|_action|_request_fc|_reserve)/.test(x.name)))).length,0);
 await shell.getByRole('button',{name:'Cerrar módulos'}).click();
 assert.equal(await shell.isVisible(),false);
 console.log('PASS: legacy page, one launch, modal returns, routes, weekly compatibility and no sends.');
}finally{await browser?.close();await new Promise(r=>server.close(r));}
