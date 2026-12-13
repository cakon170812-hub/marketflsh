'use strict';
const assert=require('node:assert/strict'), fs=require('node:fs'), vm=require('node:vm'), path=require('node:path');
const root=path.resolve(__dirname,'..'), read=n=>fs.readFileSync(path.join(root,n),'utf8');
const ui=read('z37-ui.js'), admin=read('z37-admin.js'), visual=read('z39-visual.js'), script=read('script.js'), html=read('index.html');
function between(s,a,b){const i=s.indexOf(a),j=s.indexOf(b,i);assert.ok(i>=0&&j>i);return s.slice(i,j);}
async function catalog(){
 const individual={id:'i',name:'Individual',terms:{scoring_mode:'individual',players:4}};
 const united={id:'u',name:'Unido',terms:{players:4}};
 const screen={}, state={screen,pointsMode:'individual'};
 let draws=0;
 const ctx={state,pointIds:[],rpc:async name=>({data:name==='dfc_z37_points_catalog_terms'?[individual,united]:[]}),drawPoints(){draws++}};
 vm.runInNewContext(between(ui,' async function refresh(',' function catalogNotice')+'\nthis.f=refresh;',ctx);
 await ctx.f('points',screen);assert.equal(state.pointTables.length,1);assert.equal(state.pointTables[0].id,'i');
 state.pointsMode='unido';await ctx.f('points',screen);assert.equal(state.pointTables.length,1);assert.equal(state.pointTables[0].id,'u');assert.equal(draws,2);
}
async function openModes(){
 const state={},calls=[];
 const ctx={state,pointIds:[],shell:(title,mode)=>{state.screen={};calls.push([title,mode]);},drawPoints(){},showTournament(){state.screen={};calls.push(['Torneos','tournament']);},refresh:async mode=>calls.push(mode)};
 vm.runInNewContext(between(ui,' function open(mode){',' // Tournament invitations')+'\nthis.open=open;',ctx);
 await ctx.open('points-individual');assert.equal(state.pointsMode,'individual');assert.equal(calls[0][0],'Mesa por puntos individual');assert.equal(calls[1],'points');
 await ctx.open('points-unido');assert.equal(state.pointsMode,'unido');assert.equal(calls[2][0],'Mesa por puntos unido');assert.equal(calls[3],'points');
 await ctx.open('tournament');assert.equal(calls[5],'tournament');
 assert.match(html,/data-z37="points-individual"/);assert.match(html,/data-z37="points-unido"/);
}
function adminSwitch(){
 const raw=between(admin,"saveHandler(form,'dfc_z37_admin_save_points',",',async (id,status)=>').split("saveHandler(form,'dfc_z37_admin_save_points',")[1];
 const fn=vm.runInNewContext('('+raw+')',{table:null});
 assert.equal(fn({scoring_unido:'1'}).scoring_mode,'unido');assert.equal(fn({}).scoring_mode,'individual');
 assert.match(admin,/role="switch" name="scoring_unido"/);
}
function visualRoutes(){
 const modes=vm.runInNewContext(between(visual,'  const modes = [','  function button')+'\nmodes;');
 assert.equal(modes.filter(x=>x[0]==='points-individual').length,1);assert.equal(modes.filter(x=>x[0]==='points-unido').length,1);
 let calls=[];const ctx={catalog:m=>calls.push(['catalog',m]),browse:m=>calls.push(['browse',m])};
 vm.runInNewContext(between(visual,'    function openMode(mode) {','    for (const [mode, label, emoji]')+'\nthis.open=openMode;',ctx);
 ctx.open('points-individual');ctx.open('points-unido');ctx.open('gane');ctx.open('tournament');
 assert.equal(JSON.stringify(calls),JSON.stringify([['catalog','points-individual'],['catalog','points-unido'],['browse','gane'],['catalog','tournament']]));
}
function scoreVisuals(){
 const e=script.match(/const teams=(.+);/)[1], r=script.match(/const eligible=String\(p\.seat\)===String\(winner\.seat\)\|\|(.+);/)[0];
 for(const [mode,paired,expected] of [['individual',false,false],['unido',true,true]]){
   const data={capacity:4,players:[{},{},{},{}],scoring_mode:mode,points_are_paired:paired};
   assert.equal(vm.runInNewContext(e,{data}),expected);
   assert.equal(vm.runInNewContext(r+'\neligible;',{data,p:{seat:3,team:1},winner:{seat:1,team:1}}),expected);
 }
 assert.equal(vm.runInNewContext(e,{data:{capacity:4,players:[{},{}],scoring_mode:'unido',points_are_paired:false}}),false);
}
(async()=>{await catalog();console.log('PASS: catálogos excluyentes');await openModes();console.log('PASS: ambos accesos y torneo');adminSwitch();console.log('PASS: interruptor se guarda');visualRoutes();console.log('PASS: rutas del carrusel');scoreVisuals();console.log('PASS: animaciones individuales o de equipo');})().catch(e=>{console.error(e);process.exitCode=1;});
