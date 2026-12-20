import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {chromium,webkit} from 'playwright';
const html=readFileSync('review/monedas-mesa-prototipo.html','utf8');
assert.match(html,/connect-src 'none'/);
for(const engine of [chromium,webkit]) test(engine.name()+' modes, gates, balances and local confirmation',async()=>{
 const b=await engine.launch();
 try{
  const p=await b.newPage({viewport:{width:375,height:667}});
  const errors=[], requests=[];p.on('pageerror',e=>errors.push(e.message));p.on('request',r=>requests.push(r.url()));
  await p.setContent(html);
  const id=x=>p.locator('#'+x), mode=()=>id('currency'), text=x=>id(x).textContent();
  for(const table of ['gane','pintintin','individual','unidos']){
   await id('table').selectOption(table);
   for(const currency of ['fc','diamonds','both']){
    await mode().selectOption(currency);await id('save').click();
    assert.equal(await id('quotes .fc').count(),currency==='diamonds'?0:1);
    assert.equal(await id('quotes .diamonds').count(),currency==='fc'?0:1);
   }
   await id('fee').selectOption('free');await id('save').click();assert.match(await text('pot'),/Mesa gratis/);
   await id('fee').selectOption('paid');await mode().selectOption('both');await id('save').click();
  }
  for(const s of ['seated','playing','pending','unavailable']){
   await id('scenario').selectOption(s);assert.equal(await id('save').isDisabled(),true);assert.equal(await id('join').isDisabled(),true);
  }
  await id('scenario').selectOption('insufficient');
  assert.equal(await id('join').isDisabled(),true);assert.match(await text('join-note'),/No se cobra nada/);
  await id('scenario').selectOption('safe');
  await id('wallet-fc').fill('3');await id('wallet-diamonds').fill('5');
  assert.match(await text('total-fc'),/5 FC/);assert.match(await text('total-diamonds'),/15 diamantes/);
  await id('join').click();assert.match(await text('join-status'),/No se cobró nada/);
  assert.equal(await id('pot .fc').count(),1);assert.equal(await id('pot .diamonds').count(),1);
  assert.deepEqual(errors,[]);assert.deepEqual(requests,[]);
 }finally{await b.close();}
});
