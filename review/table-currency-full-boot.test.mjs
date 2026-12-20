
import test from 'node:test';
import assert from 'node:assert/strict';
import {resolve,extname,sep} from 'node:path';
import {readFile,stat} from 'node:fs/promises';
import {chromium,webkit} from 'playwright';
const root=resolve('.');
const origin='http://127.0.0.1:7767';
const mime={'.html':'text/html','.js':'application/javascript','.css':'text/css','.png':'image/png','.jpg':'image/jpeg','.jpeg':'image/jpeg','.webp':'image/webp','.svg':'image/svg+xml','.woff2':'font/woff2'};
const fakeSupabase=String.raw`
window.__appMockRPC=[];
{
const data = value=>({data:value,error:null});
const query = ()=>new Proxy({}, {get(_,name){if(name==='then')return resolve=>Promise.resolve(data([])).then(resolve);return ()=>query();}});
const channel=()=>new Proxy({}, {get(_,name){if(name==='then')return undefined;return ()=>channel();}});
window.supabase={createClient(){
 return {
    from:()=>query(),channel,removeChannel:async()=>null,
    rpc:async name=>{window.__appMockRPC.push(name);return data(null);},
    auth:{getSession:async()=>data({session:null}),getUser:async()=>data({user:null}),onAuthStateChange:()=>data({subscription:{unsubscribe(){}}})},
    storage:{from:()=>({getPublicUrl:()=>data({publicUrl:null})})}
 };
}};
}
`;
const csp="default-src 'self' data: blob:; script-src 'self' 'unsafe-inline' 'unsafe-eval' https://cdn.jsdelivr.net; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; font-src 'self' data:; connect-src 'none'; object-src 'none'; frame-src 'none'; form-action 'none'; base-uri 'self'; worker-src 'none'";
for(const engine of [chromium,webkit]) test(engine.name()+' full local page renders in-play pots',async()=>{
 const b=await engine.launch();
 try{
  const context=await b.newContext({viewport:{width:800,height:450},serviceWorkers:'block',reducedMotion:'reduce'});
  // Neither a local HTTP server nor a fall-through route exists; every request is handled here.
  await context.route('**/*',async route=>{
   const url=new URL(route.request().url());
   if(url.href==='https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2'){
    return route.fulfill({status:200,contentType:'application/javascript',body:fakeSupabase});
   }
   if(url.origin!==origin||route.request().method()!=='GET')return route.abort();
   const path=resolve(root,'.'+decodeURIComponent(url.pathname==='/'?'/index.html':url.pathname));
   if(!path.startsWith(root+sep))return route.abort();
   try{
    if(!(await stat(path)).isFile())return route.abort();
    return route.fulfill({status:200,contentType:mime[extname(path)]||'application/octet-stream',body:await readFile(path),headers:extname(path)==='.html'?{'content-security-policy':csp}:{}});
   }catch{return route.abort();}
  });
  await context.routeWebSocket('**/*',ws=>ws.close({code:1008,reason:'offline fixture'}));
  const p=await context.newPage();const errors=[];p.on('pageerror',e=>errors.push(e.message));
  const response=await p.goto(origin+'/',{waitUntil:'load'});
  assert.match(await response.headerValue('content-security-policy'),/connect-src 'none'/);
  try {
   await p.waitForFunction(()=>typeof renderDominoState==='function'&&Boolean(window.dfcTablePots)&&Array.isArray(window.__appMockRPC)&&Boolean(document.getElementById('dfcZ40Wallet')));
   assert.equal(await p.evaluate(()=>typeof window.dfcReviewTableCurrency),'undefined');
   const pot=p.locator('#dfcUnifiedPots');
   await p.evaluate(()=>{
    dominoCurrentTableId=901;
    document.getElementById('dominoTablePanel').classList.add('active');
    renderDominoState({
     me:'mock-spectator',seats:[],config:{id:99,name:'Mesa local',mode:'paid_pass'},
     hand:{id:901,table_id:901,status:'playing',pot:7.25,pot_diamonds:43,board:[],my_tiles:[],turn_user_id:'other'},
    });
   });
   await pot.locator('.dfc-pot-fc').getByText(/^(?:\$7\.25|7\.25 FC)$/).waitFor({timeout:7000});
   await pot.locator('.dfc-pot-diamonds').getByText('43 diamantes').waitFor({timeout:7000});
   assert.equal(await pot.locator('.dfc-pot-fc').isVisible(),true);
   assert.equal(await pot.locator('.dfc-pot-fc b').getAttribute('aria-label'),'Bote Flash Coin 7.25');
   assert.equal(await pot.locator('.dfc-pot-diamonds').isVisible(),true);
   await p.evaluate(()=>{
    const s={...dominoState,config:{id:100,name:'Puntos local',mode:'normal'},hand:{...dominoState.hand,pot:9}};
    dominoCurrentTableId=902;
    document.getElementById('dominoTablePanel').setAttribute('data-dfc-points-mode','');
    renderDominoState(s);
    window.dfcTablePots.syncPoints({match_id:3,state:'playing',live_pot_fc:'3.125',live_pot_diamonds:'19'},902,'');
   });
   await pot.locator('.dfc-pot-fc').getByText(/^(?:\$3\.(?:125|13)|3\.125 FC)$/).waitFor({timeout:7000});
   // Existing global FC formatter can round the visible dollar-style token. The underlying pot reports the exact accessible amount.
   assert.equal(await pot.locator('.dfc-pot-fc b').getAttribute('aria-label'),'Bote Flash Coin 3.125');
   await pot.locator('.dfc-pot-diamonds').getByText('19 diamantes').waitFor({timeout:7000});
   await p.evaluate(()=>window.dfcTablePots.syncPoints({match_id:3,state:'settled',pot_fc:'8'},902,''));
   await pot.locator('.dfc-pot-fc').getByText(/^(?:\$8\.00|8\.00 FC)$/).waitFor({timeout:7000});
   await pot.locator('.dfc-pot-diamonds').getByText('— diamantes').waitFor({timeout:7000});
   await p.evaluate(()=>document.getElementById('dominoTablePanel').classList.remove('active'));
   await pot.locator('.dfc-pot-fc').getByText('— FC').waitFor({state:'attached',timeout:7000});
   await p.evaluate(()=>{
    window.__DFC_REVIEW_CURRENCY_PROVIDER__={protocol:'dfc-regular-currency/v1',isolated:true,lookup:(ctx,act)=>ctx.table===903&&act==='join',
      quote:async ctx=>({protocol:'dfc-regular-currency/v1',...ctx,revision:'test.001',mode:'both',joinable:true,pot:{fc:'3.125',diamonds:'19.125'},
        amounts:{fc:{entry:'0.125',min_balance:'1.125',wallet:'11.125'},diamonds:{entry:'2.125',min_balance:'1.125',wallet:'21.125'}}})};
   });
   const isolatedSource=(await readFile('table-currency-review.js','utf8')).replace('const REVIEW_BUILD=false;','const REVIEW_BUILD=true;');
   await p.addScriptTag({content:isolatedSource});
   await p.evaluate(()=>window.dfcReviewTableCurrency.beginJoin({config:10,table:903,rules:'gane'}));
   await p.evaluate(()=>new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r))));
   const quote=p.locator('dialog[data-dfc-currency-exact]');
   assert.equal(await quote.getByText('Bote de la partida: 3.125 FC',{exact:true}).isVisible(),true);
   assert.equal(await quote.getByText('Total: 1.25 FC',{exact:true}).isVisible(),true);
   assert.equal(await quote.getByText('Bote de la partida: 19.125 diamantes',{exact:true}).isVisible(),true);
   await quote.getByRole('button',{name:'Salir'}).click();
   const rpcs=await p.evaluate(()=>window.__appMockRPC);
   assert.ok(rpcs.every(x=>!/(currency|confirm|buyin|join|pay)/i.test(x)),rpcs.join(','));
  } catch(e){
   const state=await p.evaluate(()=>({pot:document.getElementById('dfcUnifiedPots')?.textContent,table:typeof dominoCurrentTableId==='undefined'?null:dominoCurrentTableId,active:document.getElementById('dominoTablePanel')?.className,lang:new Intl.NumberFormat('es-DO').format(7.25),wrapper:String(window.renderDominoState).slice(-220)}));
   throw Error(e.message+'; DOM: '+JSON.stringify(state)+'; page errors: '+errors.slice(0,10).join(' / '));
  }
 }finally{await b.close();}
});
