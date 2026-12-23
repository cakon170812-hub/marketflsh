'use strict';
const assert=require('node:assert/strict');
const {chromium}=require('playwright');

(async()=>{
 const browser=await chromium.launch({...(process.env.CHROMIUM_EXECUTABLE_PATH?{executablePath:process.env.CHROMIUM_EXECUTABLE_PATH}:{}),headless:true,args:['--no-sandbox']});
 try{
  const page=await browser.newPage();
  const errors=[];page.on('pageerror',e=>errors.push(e.message));
  await page.setContent('<div id="leaderPanel" class="active"><div class="panel"></div></div>');
  await page.evaluate(()=>{
   window.saved=[];
   window.catalog=[{kind:'normal',id:'1',name:'Gane',editable:true,points_per_pass:null,levels:[]},
    {kind:'points',id:'p1',name:'Meduza',editable:true,points_per_pass:'5',levels:[{target_points:'5000',reward_amount:'5',reward_currency:'diamonds'}]},
    {kind:'tournament',id:'t1',name:'Abierto',editable:false,points_per_pass:'5',levels:[{target_points:'5000',reward_amount:'5',reward_currency:'diamonds'}]}];
   window.sb={auth:{getSession(){}},rpc:async(name,args)=>{
    if(name==='dfc_z37_is_admin')return {data:true};
    if(name==='dfc_z37_admin_points'||name==='dfc_z37_points_table_ids')return {data:[]};
    if(name==='dfc_web_admin_vip_catalog_candidate')return {data:window.catalog};
    if(name==='dfc_web_admin_vip_save_candidate'){
      window.saved.push(args);
      const s=window.catalog.find(x=>x.kind===args.p_kind&&x.id===args.p_id);
      s.points_per_pass=args.p_pass;s.levels=args.p_levels;return {data:1};
    }
    return {data:[]};
   }};
  });
  await page.addScriptTag({path:__dirname+'/../z37-admin.js'});
  await page.evaluate(()=>window.dfcZ37Admin.open('points'));
  await page.getByRole('button',{name:'Metas VIP por mesa'}).click();
  const picker=page.getByRole('combobox',{name:'Modalidad y mesa'});
  await picker.selectOption('points:p1');
  assert.equal(await page.locator('[name=vip_pass]').inputValue(),'5');
  assert.equal(await page.locator('[name=target]').inputValue(),'5000');
  await page.getByRole('button',{name:'Agregar nivel VIP'}).click();
  await page.locator('[name=target]').nth(1).fill('10000');
  await page.locator('[name=reward]').nth(1).fill('10');
  await page.getByRole('button',{name:'Guardar metas VIP'}).click();
  await page.getByText('Metas VIP guardadas.',{exact:false}).waitFor();
  const saved=await page.evaluate(()=>window.saved);
  assert.equal(saved.length,1);assert.equal(saved[0].p_id,'p1');assert.equal(saved[0].p_levels[1].target_points,'10000');
  await picker.selectOption('tournament:t1');
  assert.equal(await page.getByRole('button',{name:'Guardar metas VIP'}).isDisabled(),true);
  assert.equal(await page.locator('[name=vip_pass]').isDisabled(),true);
  await picker.selectOption('normal:1');await page.locator('[name=vip_pass]').fill('7');
  await page.locator('[name=target]').fill('0');await page.locator('[name=reward]').fill('2');
  await page.getByRole('button',{name:'Guardar metas VIP'}).click();
  await page.getByText('Revisa las metas y recompensas de todos los niveles.').waitFor();
  assert.equal((await page.evaluate(()=>window.saved)).length,1);
  assert.deepEqual(errors,[]);
  console.log('PASS: carga de configuración, edición de dos VIP, payload, torneo publicado protegido, meta cero rechazada; RPC simulado.');
 }finally{await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1});
