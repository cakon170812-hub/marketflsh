'use strict';
const assert=require('node:assert/strict');
const {chromium}=require('playwright');
(async()=>{
 const browser=await chromium.launch({headless:true,args:['--no-sandbox']});
 try{
  const page=await browser.newPage();const errors=[];page.on('pageerror',e=>errors.push(e.message));
  await page.setContent('<main></main>');
  await page.evaluate(()=>{
   window.balance=-15010;window.exchanges=0;
   window.sb={auth:{getSession:async()=>({data:{session:{user:{id:'test-user'}}}})},rpc:async(name)=>{
    if(name==='dfc_cup_score_status')return{data:{enabled:true,total_points:window.balance,available_points:window.balance,progress:window.balance<0?window.balance:window.balance%10000,completed_cups:Math.max(0,Math.floor(window.balance/10000)),vip:Math.max(0,Math.min(10,Math.floor(window.balance/10000))),target:10000,pending_rewards:[]}};
    if(name==='dfc_cup_shop_status')return{data:{enabled:true,available_points:window.balance,minimum_points:100,points_per_diamond:100,packages:[]}};
    if(name==='dfc_cup_shop_exchange'){window.exchanges++;return{data:{}}}
    return{data:[]};
   }};
  });
  await page.addScriptTag({path:__dirname+'/../cup-vip.js'});
  await page.evaluate(()=>window.dfcCupVIP.open());
  await page.getByText('VIP 0',{exact:true}).waitFor();
  assert.match(await page.locator('.dfc-cup-panel').innerText(),/Saldo negativo: -15[,.]010 puntos/);
  await page.getByRole('button',{name:'Tienda de diamantes'}).click();
  await page.getByText(/Tienes un saldo negativo/).waitFor();
  assert.equal(await page.getByRole('button',{name:'Canjear puntos'}).count(),0);
  assert.equal(await page.evaluate(()=>window.exchanges),0);
  await page.evaluate(()=>{window.balance=10100});
  await page.getByRole('button',{name:'Copa Flash Coin'}).click();
  await page.getByText('VIP 1',{exact:true}).waitFor();
  await page.getByRole('button',{name:'Tienda de diamantes'}).click();
  await page.getByRole('button',{name:'Canjear puntos'}).waitFor();
  assert.equal(await page.getByRole('button',{name:'Canjear puntos'}).isDisabled(),true);
  await page.locator('.dfc-cup-shop input').fill('100');
  assert.equal(await page.getByRole('button',{name:'Canjear puntos'}).isEnabled(),true);
  assert.deepEqual(errors,[]);
  console.log('PASS: negative debt is visible, no purchase controls until balance recovers, VIP state updates (mock RPC).');
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
