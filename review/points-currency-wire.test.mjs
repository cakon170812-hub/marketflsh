
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {chromium,webkit} from 'playwright';
const source=readFileSync('table-currency-review.js','utf8');
const demo=source.replace('const REVIEW_BUILD=false;','const REVIEW_BUILD=true;');
assert.notEqual(source,demo);
const host='http://127.0.0.1:7797';
const cfg='11000000-0000-0000-0000-000000000011', match='22000000-0000-0000-0000-000000000022', table=41;
const terms={mode:'both',scoring_mode:'individual',players:4,target_points:200,entry_fc:'2.50',entry_diamonds:'10',pass_fee_fc:'0.125',diamond_pass_fee:'0.375',min_pass_fc:'0.250',min_pass_diamonds:'0.750',fc_admin_pct:'10',diamond_admin_pct:'5'};
const quote={state:'ready',exact_table_id:'41',match_id:match,revision:'7',quote:terms,confirmed_pots:{fc:'4.75',diamonds:'20.25'}};
const adapter=String.raw`
const quoteCache=new Map();
const fixtureWallet={fc:'40.00',diamonds:'55.00'}; // Supplemental fixture data, not part of the verified server contract.
const AUTH='offline-review-session-fixture';
async function wire(name,params){
 const r=await fetch('/rest/v1/rpc/'+name,{method:'POST',headers:{Authorization:'Bearer '+AUTH,'Content-Type':'application/json'},body:JSON.stringify(params)});
 const data=await r.json();if(!r.ok)throw Error(data.code||'Request refused');return data;
}
window.lastWireRequest=null;
window.readReceiptAgain=override=>wire('dfc_points_currency_join_v1',{...window.lastWireRequest,...override});
window.__DFC_REVIEW_CURRENCY_PROVIDER__={
 protocol:'dfc-regular-currency/v1',isolated:true,
 lookup:(ctx,act)=>act==='join'&&ctx.config==='11000000-0000-0000-0000-000000000011'&&ctx.rules==='individual'&&ctx.table===41,
 async quote(ctx){
  const raw=await wire('dfc_points_currency_quote_v1',{p_config:ctx.config,p_table:String(ctx.table),p_match:null});
  if(raw.state!=='ready'||String(raw.exact_table_id)!==String(ctx.table)||typeof raw.match_id!=='string'||typeof raw.revision!=='string'||raw.quote?.scoring_mode!=='individual')throw Error('Exact contract not available');
  quoteCache.set(ctx.config+':'+ctx.table,raw);
  const t=raw.quote;
  return {protocol:'dfc-regular-currency/v1',...ctx,joinable:true,mode:t.mode,revision:raw.revision,pot:raw.confirmed_pots,
   amounts:{fc:{entry:t.entry_fc,min_balance:t.min_pass_fc,wallet:fixtureWallet.fc},diamonds:{entry:t.entry_diamonds,min_balance:t.min_pass_diamonds,wallet:fixtureWallet.diamonds}}};
 },
 async confirm(args){
  const {context:c,revision,request,funds}=args;
  const raw=quoteCache.get(c.config+':'+c.table);
  if(!raw||revision!==raw.revision)throw Error('Quote changed');
  const body={p_config:c.config,p_table:String(c.table),p_match:raw.match_id,p_request:request,p_quote:raw.quote,p_pass_float_fc:funds.fc,p_pass_float_diamonds:funds.diamonds};
  window.lastWireRequest=body;
  const result=await wire('dfc_points_currency_join_v1',body);
  return {simulated:true,accepted:result.fixture_state==='joined'&&result.exact_table_id===body.p_table&&result.match_id===body.p_match};
 }
};
`;
for(const engine of [chromium,webkit])test(engine.name()+' offline network wire contract, not engine integration',async()=>{
 const b=await engine.launch();
 try{
  const ctx=await b.newContext({viewport:{width:414,height:760},serviceWorkers:'block'});
  const seen=[], refused=[], receipts=new Map();
  let opening='ready', joinMode='allow', moneyOps=0;
  await ctx.routeWebSocket('**/*',ws=>ws.close({code:1008}));
  await ctx.route('**/*',async r=>{
   const u=new URL(r.request().url());
   if(u.origin!==host){refused.push(u.href);return r.abort();}
   if(u.pathname==='/'&&r.request().method()==='GET')return r.fulfill({contentType:'text/html',body:'<meta charset=utf-8><title>Wire fixture</title>',headers:{'Content-Security-Policy':"default-src 'none';script-src 'unsafe-inline';style-src 'unsafe-inline';connect-src 'self';form-action 'none';worker-src 'none'"}});
   if(!u.pathname.startsWith('/rest/v1/rpc/')||r.request().method()!=='POST'){
    refused.push(u.href);return r.abort();
   }
   const name=u.pathname.split('/').at(-1), params=r.request().postDataJSON();
   const json=(obj,status=200)=>r.fulfill({status,contentType:'application/json',body:JSON.stringify(obj)});
   seen.push({name,params,auth:r.request().headers().authorization});
   if(r.request().headers().authorization!=='Bearer offline-review-session-fixture')return json({code:'NOT_AUTHORIZED'},401);
   if(name==='dfc_points_currency_quote_v1'){
    assert.deepEqual(params,{p_config:cfg,p_table:'41',p_match:null});
    if(opening==='disabled')return json({state:'not_available',reason:'currency_release_disabled'});
    return json(opening==='wrong-table'?{...quote,exact_table_id:'42'}:quote);
   }
   if(name!=='dfc_points_currency_join_v1')return json({code:'NOT_IMPLEMENTED'},404);
   assert.match(params.p_request,/^[0-9a-f-]{36}$/);
   const prior=receipts.get(params.p_request);
   if(prior)return prior.payload===JSON.stringify(params)?json({...prior.result,fixture_replayed:true}):json({code:'REQUEST_PAYLOAD_CHANGED'},409);
   assert.deepEqual(params,{p_config:cfg,p_table:'41',p_match:match,p_request:params.p_request,p_quote:terms,p_pass_float_fc:'1.125',p_pass_float_diamonds:'2.375'});
   if(joinMode==='stale')return json({code:'REVISION_STALE'},409);
   if(joinMode==='diamonds')return json({code:'INSUFFICIENT_DIAMONDS'},409);
   const result={fixture_state:'joined',exact_table_id:'41',match_id:match};
   receipts.set(params.p_request,{payload:JSON.stringify(params),result});moneyOps++;
   return json(result);
  });
  const p=await ctx.newPage();await p.goto(host+'/');
  await p.addScriptTag({content:adapter});await p.addScriptTag({content:source});assert.equal(await p.evaluate(()=>window.dfcReviewTableCurrency),undefined);
  await p.addScriptTag({content:demo});
  const input=k=>p.getByLabel('Saldo que quieres llevar a la mesa ('+k+')');
  const open=()=>p.evaluate(map=>window.dfcReviewTableCurrency.beginJoin(map),{config:cfg,rules:'individual',table});
  const btn=p.getByRole('button',{name:'Confirmar entrada simulada'});
  const close=()=>p.getByRole('button',{name:'Salir'}).click();
  async function setFunds(){
   await input('FC').fill('1.125');await input('diamantes').fill('2.375');
   assert.ok(await p.getByText('Total: 3.625 FC',{exact:true}).isVisible());
   assert.ok(await p.getByText('Total: 12.375 diamantes',{exact:true}).isVisible());
  }
  opening='disabled';await open();await p.getByText(/temporalmente no disponible/).waitFor();assert.equal(await btn.count(),0);await close();
  opening='wrong-table';await open();assert.equal(await btn.count(),0);await close();
  opening='ready';await open();await setFunds();await btn.click();
  await p.getByText('Confirmación simulada. No hay cobro ni asiento real.').waitFor();
  assert.equal(moneyOps,1);assert.equal(receipts.size,1);
  assert.equal((await p.evaluate(()=>readReceiptAgain())).fixture_replayed,true);
  const rejected=await p.evaluate(()=>readReceiptAgain({p_pass_float_diamonds:'3'}).then(()=>'',e=>e.message));
  assert.equal(rejected,'REQUEST_PAYLOAD_CHANGED');assert.equal(moneyOps,1);await close();
  for(const fail of ['stale','diamonds']){
   joinMode=fail;await open();await setFunds();await btn.click();
   await p.getByText(/No se confirmó/).waitFor();assert.equal(moneyOps,1);assert.equal(receipts.size,1);await close();
  }
  assert.ok(seen.length>=9);assert.ok(seen.every(s=>s.auth==='Bearer offline-review-session-fixture'));
  assert.deepEqual([...new Set(seen.map(s=>s.name))],['dfc_points_currency_quote_v1','dfc_points_currency_join_v1']);
  assert.deepEqual(refused,[]);
 }finally{await b.close();}
});
