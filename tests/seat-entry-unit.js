'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const root = path.resolve(__dirname, '..');
const ui = fs.readFileSync(path.join(root,'z37-ui.js'),'utf8');
const html = fs.readFileSync(path.join(root,'index.html'),'utf8');
const between = (s,a,b) => {
  const i=s.indexOf(a),j=s.indexOf(b,i);
  assert.ok(i>=0&&j>i,'source anchors'); return s.slice(i,j);
};
const drawSource=between(ui,' function drawPoints(){',' function allowPanelGesture');
const joinSource=between(ui,' async function joinPoints(',' function pointIdControls');
const regularSource=between(html,"$('dominoConfirmJoinBtn').onclick=async()=>{",'// Distribución clásica fija:');
const config={id:'config',name:'MEDUZA',players:4,target_points:200,entry_fc:1,entry_diamonds:10,terms:{players:4}};
const boards=[{config_id:'config',table_id:398,state:'playing'},{config_id:'config',table_id:397,state:'waiting'}];
const drawElement={innerHTML:'',querySelectorAll:()=>[]};
const drawContext={state:{pointTables:[config],screen:{addEventListener(){}},catalogStatus:'ready'},pointIds:boards,$:()=>drawElement,esc:x=>String(x??''),catalogNotice:()=>'',pointIdControls:()=>'',allowPanelGesture(){}};
vm.runInNewContext(drawSource+'\ndrawPoints();',drawContext);
assert.match(drawElement.innerHTML,/data-z37-watch="398"/);
assert.match(drawElement.innerHTML,/data-z37-point-config="config" data-seat-table="">Sentarse/);
console.log('PASS: catálogo separa Ver mesa de la entrada general');

async function points({admission,fail=false}={}){
  const calls=[],status={textContent:''},button={disabled:false,nextElementSibling:status};
  const screen={},state={screen},live={config_id:'config',capacity:4,state:'playing',allow_short_start:true,spectator_admission:admission,spectator_terms:config.terms};
  let resumed=0,opened=0,cleaned=0;
  const rpc=async (name,args)=>{
    calls.push({name,args});
    if(name==='dfc_points_scoreboard_victory') return {data:live};
    if(name==='dfc_z37_points_funding_quote') return {data:{minimum_fc:0.1,wallet_fc:20}};
    if(fail) return {error:{message:'Saldo insuficiente'}};
    return {data:admission?{state:'pending',table_id:398,timing:admission}:{state:'waiting',table_id:397}};
  };
  const ctx={state,joiningTrial:false,db:()=>({auth:{getSession:async()=>({data:{session:{user:{id:'test'}}}})},rpc}),
    seatRequest:()=> 'test-request',forgetSeatRequest(){},promptPointsFunding:async (c,q,fn)=>fn(0.1),
    window:{openDominoLobby:async()=>{},enterDominoSpectatorTable:async()=>{opened++;return true;}},
    $:sel=>sel==='#dominoResumeTableBtn'?{onclick:async()=>{resumed++;}}:null,
    seatMessage:timing=>timing,cleanup(){cleaned++;},syncSpectator(){},isWatchingTable:()=>true};
  vm.runInNewContext(joinSource+'\nthis.enter=joinPoints;',ctx);
  await ctx.enter(button,config,admission?398:0,{fromCatalog:!!admission});
  assert.equal(button.disabled,false);
  assert.equal(ctx.joiningTrial,false);
  if(admission){
    const seat=calls.find(c=>c.name==='dfc_points_request_spectator_seat');
    assert.equal(seat.args.p_table,398); assert.equal(opened,1); assert.equal(resumed,0);
  }else{
    const seat=calls.find(c=>c.name==='dfc_z37_points_join_with_balance');
    assert.equal(seat.args.p_table,null); assert.equal(seat.args.p_config,'config');
    if(fail){assert.match(status.textContent,/Saldo insuficiente/);assert.equal(resumed,0);}
    else{assert.equal(resumed,1);assert.equal(cleaned,1);}
  }
  assert.equal(calls.filter(c=>/join_with_balance|request_spectator_seat/.test(c.name)).length,1);
}

async function spectatorControl(){
  const status={textContent:'',dataset:{}};
  const button={disabled:false,dataset:{},nextElementSibling:status};
  const panel={watching:false,toggleAttribute(name,value){assert.equal(name,'data-dfc-points-viewer');this.watching=value;},append(node){host=node;}};
  let host=null,current=397;
  const calls=[];
  const ctx={pointsViewerId:0,joiningTrial:false,resumingSeat:false,resumeAfter:Infinity,Date,
    $:selector=>selector==='#dominoTablePanel'?panel:host,
    document:{createElement:()=>({hidden:true,querySelector:()=>button})},
    isWatchingTable:id=>current===Number(id),syncWaitingStatus(){},syncReservedProfiles(){},
    joinPoints:(b,c,id)=>calls.push({id,config:c}),seatMessage:timing=>timing,resumeReservedSeat(){},
    rpc:async(name,args)=>{calls.push({name,args});return {data:true};}};
  vm.runInNewContext(between(ui,' function syncSpectator(',' function showTournament(')+'\nthis.sync=syncSpectator;',ctx);
  const live={config_id:'config',table_name:'MEDUZA',capacity:4,state:'playing',players:[{},{}],spectator_admission:'next_match',spectator_terms:config.terms};
  ctx.sync(live,397);
  assert.equal(panel.watching,true);assert.equal(host.hidden,false);
  assert.equal(button.textContent,'SENTARME · CONFIRMAR');assert.equal(button.dataset.action,'join');
  button.onclick();assert.equal(calls[0].id,397);assert.equal(calls[0].config.admission,'next_match');assert.equal(calls[0].config.terms,config.terms);
  ctx.sync({...live,spectator_request:{status:'pending',timing:'next_match'}},397);
  assert.equal(button.dataset.action,'cancel');await button.onclick();assert.equal(calls[1].name,'dfc_points_cancel_spectator_seat');
  ctx.sync({...live,spectator_request:{status:'seated'}},397);assert.equal(button.dataset.action,'resume');
  ctx.sync({...live,state:'waiting',spectator_admission:null,can_join:true,entry_terms:config.terms},397);
  button.onclick();assert.equal(calls[2].id,397);assert.equal(calls[2].config.admission,null);
  ctx.sync({...live,spectator_admission:null,can_join:false},397);assert.equal(button.disabled,true);assert.equal(button.onclick,null);
  ctx.sync(null,397);assert.equal(panel.watching,true);assert.equal(host.hidden,true);
  current=100;ctx.sync(null,100);assert.equal(panel.watching,false);
  assert.ok(ui.includes('body.domino-spectating #dominoTablePanel.active[data-dfc-points-viewer] > #mf110SpectatorSit{display:none!important}'));
  assert.ok(ui.includes('animation:dfcPointsSeatPulse 1.65s ease-in-out infinite'));
  assert.ok(ui.includes('prefers-reduced-motion:reduce'));
}
async function regular({reject=false,refreshFails=false}={}){
  const elements={dominoConfirmJoinBtn:{disabled:false},dominoBuyinInput:{value:'1.000'}};
  const calls=[],visible={},messages=[];
  let poll=0,exits=0;
  const ctx={console,dominoJoinConfig:{id:3,min_entry:1},me:{balance:10},dominoCurrentTableId:null,
    $:key=>elements[key],dfcIsTournamentConfig:()=>false,dominoForceLandscape:async()=>{},
    msg:(key,value)=>messages.push(value),hide:key=>{visible[key]=false;},show:key=>{visible[key]=true;},
    sb:{rpc:async(name,args)=>{calls.push(name);if(name==='rf_domino_join_v11')return reject?{error:new Error('Entrada rechazada')}:{data:53};if(name==='rf_domino_get_lobby_v11')return {data:{my_table:430}};return {data:true};}},
    window:{DFC_Z15:{onTable(){},onExit(){exits++;}},mf19Toast(){}},dominoResetTableEffects(){},dominoAcquireWakeLock:async()=>{},dominoSetSyncState(){},
    loadMe:async()=>{if(refreshFails)throw new Error('Red interrumpida');},renderMe(){},dominoStartPolling(){poll++;},
    dominoHeartbeat:async()=>{},dominoStartRealtime:async()=>{},loadDominoState:async()=>{},errText:e=>e.message};
  vm.runInNewContext(regularSource,ctx);
  await elements.dominoConfirmJoinBtn.onclick();
  assert.equal(calls.filter(n=>n==='rf_domino_join_v11').length,1);
  assert.equal(elements.dominoConfirmJoinBtn.disabled,false);
  if(reject){assert.equal(ctx.dominoCurrentTableId,null);assert.equal(visible.dominoBuyinPanel,true);assert.equal(exits,1);assert.equal(poll,0);}
  else{assert.equal(ctx.dominoCurrentTableId,430);assert.equal(visible.dominoTablePanel,true);assert.equal(visible.dominoBuyinPanel,false);assert.equal(exits,0);assert.equal(poll,1);}
}
(async()=>{
  await spectatorControl();console.log('PASS: control unificado, reserva, cancelación y ocultación del botón antiguo');
  await points();console.log('PASS: entrada general por puntos sin forzar tablero ocupado');
  await points({admission:'next_match'});console.log('PASS: reserva explícita durante partida');
  await points({admission:'next_hand'});console.log('PASS: interfaz conserva admisión de próxima mano del servidor');
  await points({fail:true});console.log('PASS: el rechazo de saldo no abre asiento');
  await regular();console.log('PASS: entrada regular y recuperación de mesa reasignada');
  await regular({refreshFails:true});console.log('PASS: error de red después de confirmar no borra asiento ni repite cobro');
  await regular({reject:true});console.log('PASS: entrada rechazada conserva panel y no muestra asiento');
})().catch(e=>{console.error(e);process.exitCode=1;});
