
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {chromium,webkit} from 'playwright';
const index=readFileSync('index.html','utf8'), ui=readFileSync('z37-ui.js','utf8'), admin=readFileSync('z37-admin.js','utf8');
const adapter=readFileSync('table-currency-review.js','utf8');
assert.match(index,/table-currency-review\.js\?v=1/);
const regular=index.split('\n').find(l=>l.includes('currencyReview.beginJoin('));
const points=ui.split('\n').find(l=>l.includes('await review.beginJoin('));
const adminPoint=admin.split('\n').find(l=>l.includes('if(table&&')&&l.includes('attachAdmin'));
const adminRegular=index.split('\n').find(l=>l.includes('attachAdmin(card.querySelector'));
assert.ok(regular&&points&&adminPoint&&adminRegular);
const hooks=[
"window.regular=async (t,info,tournament=false)=>{const tid=t.id,currencyReview=window.dfcReviewTableCurrency;"+regular+"return 'legacy'};",
"window.points=async (config,viewedTable)=>{const review=window.dfcReviewTableCurrency;"+points+"return 'legacy'};",
"window.adminPoint=(form,table)=>{"+adminPoint+"};",
"window.adminRegular=(card,t)=>{"+adminRegular+"};"
].join('\n');
for(const engine of [chromium,webkit])test(engine.name()+' actual entry hook expressions and synthetic only',async()=>{
 const b=await engine.launch();
 try{
  const p=await b.newPage({viewport:{width:375,height:667}});
  await p.route('http://127.0.0.1:7777/**',r=>r.fulfill({body:'<!doctype html><title>tables</title><main id="main"><div class="dfc012v-inside"></div></main><form></form>',contentType:'text/html'}));
  await p.goto('http://127.0.0.1:7777/');
  await p.addScriptTag({content:hooks});
  await p.addScriptTag({content:String.raw`
let me={role:'leader'};
window.transactions=[];
const makeQuote=ctx=>({protocol:'dfc-regular-currency/v1',...ctx,revision:'test.1',mode:'both',canEdit:ctx.config!=='30000000-0000-0000-0000-000000000001',joinable:true,
  amounts:{fc:{entry:'2',pass:'0.04',min_balance:'1',wallet:'15'},diamonds:{entry:'10',pass:'1',min_balance:'0',wallet:ctx.rules==='unidos'?'3':'100'}},pot:{fc:'4',diamonds:'20'}});
window.__DFC_REVIEW_CURRENCY_PROVIDER__={protocol:'dfc-regular-currency/v1',isolated:true,lookup:ctx=>ctx.config!==99,
 quote:async ctx=>makeQuote(ctx),admin:async ctx=>makeQuote(ctx),
 confirm:async args=>{transactions.push(args);return {simulated:true,accepted:true};},
 save:async args=>{transactions.push(args);return {simulated:true,accepted:true};}};
`});
  await p.addScriptTag({content:adapter});assert.equal(await p.evaluate(()=>typeof dfcReviewTableCurrency),'undefined');
  assert.equal(await p.evaluate(()=>regular({id:1,config_id:1},{game_mode:'normal'})),'legacy');
  assert.equal(await p.evaluate(()=>points({id:'10000000-0000-0000-0000-000000000001',terms:{scoring_mode:'individual'}},1)),'legacy');
  await p.addScriptTag({content:adapter.replace('const REVIEW_BUILD=false;','const REVIEW_BUILD=true;')});
  assert.equal(await p.evaluate(()=>regular({id:5,config_id:99},{game_mode:'normal'})),'legacy');
  assert.equal(await p.evaluate(()=>regular({id:5,config_id:1},{game_mode:'normal'},true)),'legacy');
  async function ready(){await p.getByText('Los dos importes se confirmarían juntos.').waitFor();}
  async function close(){await p.getByRole('button',{name:'Salir'}).click();}
  await p.evaluate(()=>regular({id:5,config_id:1},{game_mode:'normal'}));await ready();
  await p.getByText('Bote de la partida: 4 FC').waitFor();await p.getByText('Bote de la partida: 20 diamantes').waitFor();
  await p.getByLabel('Saldo que quieres llevar a la mesa (diamantes)',{exact:true}).fill('0.125');
  await p.getByRole('button',{name:'Confirmar entrada simulada'}).click();
  const {request,...payload}=await p.evaluate(()=>transactions[0]);
  assert.match(request,/^[0-9a-f-]{36}$/);
  assert.deepEqual(payload,{context:{config:1,table:5,rules:'gane'},revision:'test.1',mode:'both',funds:{fc:'1',diamonds:'0.125'}});
  await close();
  await p.evaluate(()=>regular({id:5,config_id:1},{game_mode:'paid_pass'}));await ready();await close();
  await p.evaluate(()=>points({id:'10000000-0000-0000-0000-000000000001',terms:{scoring_mode:'individual'}},7));await ready();await close();
  await p.evaluate(()=>points({id:'10000000-0000-0000-0000-000000000001',terms:{scoring_mode:'unido'}},7));
  await p.getByText('Importe o saldo insuficiente. No se confirma ninguna moneda.').waitFor();
  assert.equal(await p.getByRole('button',{name:'Confirmar entrada simulada'}).isDisabled(),true);
  await close();assert.equal(await p.evaluate(()=>transactions.length),1);
  await p.evaluate(()=>adminRegular(document.querySelector('#main'),{table_id:1,config_id:1,game_mode:'paid_pass'}));
  await p.evaluate(()=>adminPoint(document.querySelector('form'),{id:'30000000-0000-0000-0000-000000000001',scoring_mode:'unido'}));
  const triggers=p.getByRole('button',{name:'Moneda de mesa · revisión'});
  assert.equal(await triggers.count(),2);await triggers.first().click();
  await p.getByLabel('Moneda de la mesa').selectOption('diamonds');
  await p.getByRole('button',{name:'Guardar configuración simulada'}).click();
  assert.equal(await p.evaluate(()=>transactions[1].mode),'diamonds');await close();
  await triggers.last().click();await p.getByText('El cambio requiere una mesa vacía, sin partida activa ni bote pendiente.').waitFor();
 }finally{await b.close();}
});
