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
   window.saved=[];window.revisions=[];window.diamondSaved=[];window.diamondCatalog=[{kind:'normal',id:'1',name:'Gane',enabled:true,explicit:false},{kind:'points',id:'p1',name:'Meduza',enabled:true,explicit:false},{kind:'tournament',id:'t1',name:'Abierto',enabled:true,explicit:false},{kind:'engine',id:'12',name:'Mesa 12',enabled:true,explicit:false}];
   window.catalog=[{kind:'normal',id:'1',name:'Gane',editable:true,points_per_pass:null,levels:[]},
    {kind:'points',id:'p1',name:'Meduza',editable:true,points_per_pass:'5',levels:[{target_points:'5000',reward_amount:'5',reward_currency:'diamonds'}]},
    {kind:'tournament',id:'t1',name:'Abierto',editable:false,points_per_pass:'5',levels:[{target_points:'5000',reward_amount:'5',reward_currency:'diamonds'}]},
    {kind:'tournament',id:'t2',name:'Pendiente',editable:false,revision_editable:true,max_players:null,minimum_capacity:3,close_at:new Date(Date.now()+86400000).toISOString(),points_per_pass:'5',levels:[{target_points:'5000',reward_amount:'5',reward_currency:'diamonds'}]}];
   window.sb={auth:{getSession(){}},rpc:async(name,args)=>{
    if(name==='dfc_web_admin_diamond_pass_catalog_candidate')return {data:window.diamondCatalog};
    if(name==='dfc_web_admin_diamond_pass_set_candidate'){window.diamondSaved.push(args);const t=window.diamondCatalog.find(t=>t.kind===args.p_kind&&t.id===args.p_id);t.enabled=args.p_enabled;t.explicit=true;return {data:args.p_enabled};}
    if(name==='dfc_z37_is_admin')return {data:true};
    if(name==='dfc_z37_admin_points'||name==='dfc_z37_points_table_ids')return {data:[]};
    if(name==='dfc_web_admin_vip_catalog_candidate')return {data:window.catalog};
    if(name==='dfc_web_stage_tournament_vip_candidate'){window.revisions.push(args);return {data:'revision-1'};}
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
  page.once('dialog',d=>d.accept());
  await picker.selectOption('tournament:t2');
  await page.locator('[name=vip_pass]').fill('9');
  await page.getByRole('spinbutton',{name:'Cantidad máxima de participantes'}).fill('12');
  const deadline=await page.evaluate(()=>{const d=new Date(Date.now()+3600000);return new Date(d.getTime()-d.getTimezoneOffset()*60000).toISOString().slice(0,16)});
  await page.locator('input[type=datetime-local]').fill(deadline);
  await page.getByRole('button',{name:'Enviar cambios a los inscritos'}).click();
  await page.getByText('Revisión de Copa enviada.',{exact:false}).waitFor();
  const revisions=await page.evaluate(()=>window.revisions);assert.equal(revisions.length,1);assert.equal(revisions[0].p_event,'t2');assert.equal(revisions[0].p_pass,'9');assert.equal(revisions[0].p_capacity,12);
  await page.getByRole('button',{name:'Pases por diamantes'}).click();
  const diamondPicker=page.getByRole('combobox',{name:'Mesa o torneo'}),diamondSwitch=page.getByRole('switch',{name:'Pagar pases con diamantes'});
  const diamondSave=page.getByRole('button',{name:'Guardar configuración'});
  for(const k of ['normal:1','points:p1','tournament:t1','engine:12']){
   await diamondPicker.selectOption(k);
   assert.equal(await diamondSwitch.isChecked(),true);
   assert.equal(await diamondSave.isDisabled(),true);
   await diamondSwitch.uncheck();await diamondSave.click();
   await page.getByText('Guardado. El cambio aplica desde la próxima mano.',{exact:true}).waitFor();
   assert.equal(await diamondSwitch.isChecked(),false);
  }
  await diamondPicker.selectOption('normal:1');await diamondSwitch.check();await diamondSave.click();
  await page.getByText('Guardado. El cambio aplica desde la próxima mano.',{exact:true}).waitFor();
  const diamondSaved=await page.evaluate(()=>window.diamondSaved);
  assert.equal(diamondSaved.length,5);assert.equal(diamondSaved[0].p_enabled,false);assert.equal(diamondSaved[4].p_enabled,true);
  assert.deepEqual(errors,[]);
  console.log('PASS: carga de configuración, edición de dos VIP, payload, torneo publicado protegido, meta cero rechazada; RPC simulado.');
 }finally{await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1});
