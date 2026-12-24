'use strict';
const assert=require('node:assert/strict');const {chromium}=require('playwright');
(async()=>{
 const browser=await chromium.launch({headless:true,args:['--no-sandbox']});
 try{
  const page=await browser.newPage({viewport:{width:390,height:800}});
  await page.route('http://localhost/**',r=>r.fulfill({contentType:'text/html',body:'<div id="leaderPanel" class="active"><div class="panel"></div></div>'}));
  await page.goto('http://localhost/');
  await page.evaluate(()=>{
   window.botCalls=[];
   window.botCatalog={available_identities:3,profiles:[{id:'b1',name:'Carlos',difficulty:80,enabled:true}],tournaments:[{id:'t1',name:'Torneo prueba',state:'open',max_players:8,registered:2,entry_mode:'both',entry_fc:10,entry_diamonds:5,rebuy_max:2,editable:true,ready:true,max_bots:4,currency:'both',bots:[]}]};
   window.provisionCalls=[];window.sb={auth:{async getSession(){return {data:{session:{user:{id:'fake-admin'}}}}}},functions:{async invoke(name,args){window.provisionCalls.push(args.body);if(window.provisionCalls.length===1)return {error:'retry'};window.botCatalog.available_identities+=args.body.count;return {data:{completed:args.body.count,requested:args.body.count}};}},rpc:async(name,args)=>{
    if(name==='dfc_z37_is_admin')return {data:true};
    if(name==='dfc_web_admin_tournament_bot_catalog_candidate')return {data:window.botCatalog};
    if(name==='dfc_web_admin_tournament_bot_enroll_candidate'){window.botCalls.push(args);window.botCatalog.available_identities--;window.botCatalog.tournaments[0].bots=[{profile:'b1',name:'Carlos',status:'registered',rebuy_enabled:args.p_rebuy,rebuy_limit:args.p_limit,rebuys_used:0}];return {data:'instance'};}
    if(name==='dfc_web_admin_tournament_bot_plan_candidate'){window.botCalls.push(args);window.botCatalog.tournaments[0].max_bots=args.p_max;return {data:true};}
    return {data:[]};
   }};
  });
  await page.addScriptTag({path:__dirname+'/../z37-admin.js'});
  await page.evaluate(()=>window.dfcZ37Admin.open('points'));
  await page.getByRole('button',{name:'Bots de torneo'}).click();
  page.on('dialog',dialog=>dialog.accept());
  await page.getByRole('spinbutton',{name:'Identidades nuevas'}).fill('2');
  await page.getByRole('button',{name:'Preparar identidades'}).click();
  await page.getByText('Lote pendiente.',{exact:false}).waitFor();
  await page.getByRole('button',{name:'Preparar identidades'}).click();
  await page.getByText('Identidades preparadas: 2.').waitFor();
  const provisionCalls=await page.evaluate(()=>window.provisionCalls);
  assert.deepEqual(provisionCalls[0],provisionCalls[1]);
  await page.getByRole('combobox',{name:'Torneo',exact:true}).selectOption('t1');
  await page.getByRole('spinbutton',{name:'Cantidad máxima de bots'}).fill('3');
  await page.getByRole('button',{name:'Guardar cupos de bots'}).click();
  await page.getByText('Guardado y verificado.').waitFor();
  await page.getByRole('combobox',{name:'Torneo',exact:true}).selectOption('t1');
  await page.getByRole('combobox',{name:'Bot',exact:true}).selectOption('b1');
  const check=page.getByRole('checkbox',{name:'Permitir recompra a este bot'});await check.check();
  await page.getByRole('spinbutton',{name:'Máximo de recompras'}).fill('2');
  await page.getByRole('button',{name:'Inscribir bot'}).click();
  await page.getByText('Guardado y verificado.').waitFor();
  const calls=await page.evaluate(()=>window.botCalls);
  assert.equal(calls[0].p_max,3);assert.equal(calls[1].p_rebuy,true);assert.equal(calls[1].p_limit,2);assert.equal(calls[1].p_fc,10);assert.equal(calls[1].p_diamonds,5);
  await page.getByRole('combobox',{name:'Torneo',exact:true}).selectOption('t1');
  await page.getByText('Carlos (Bot)',{exact:true}).waitFor();
  assert.equal(await page.getByRole('combobox',{name:'Bot',exact:true}).locator('option[value="b1"]').count(),0);
  console.log('PASS bot administration UI: separate capacity and individual rebuy, labeled bot, duplicate prevention (mock RPC)');
 }finally{await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1});
