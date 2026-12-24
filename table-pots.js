/* Z40.33 · Indicador común de botes. Solo presentación; no mueve fondos. */
(function(root){
 'use strict';
 const amount=value=>{
  if(value===null||value===undefined||typeof value==='boolean'||(typeof value==='string'&&!value.trim()))return null;
  if(typeof value!=='string'&&typeof value!=='number')return null;
  const n=Number(value);return Number.isFinite(n)&&n>=0?n:null;
 };
 const diamondAmount=record=>amount(record?.pot_diamonds??record?.diamond_pot);
 const identity=root?.dfcTournamentIdentity||(typeof module==='object'&&module.exports?require('./tournament-identity.js'):null);
 function select(state,points,pool,pointHint=false){
  if(identity?.isState(state)??(root?.dfcIsTournamentState?.(state)===true)){
   return {kind:'tournament',title:'Bote del torneo',fc:amount(pool?.total_fc),diamonds:amount(pool?.total_diamonds),personalKnown:state?.tournament?.diamonds!=null&&String(state.tournament.diamonds).trim()!==''&&Number.isFinite(Number(state.tournament.diamonds)),personalValue:state?.tournament?.diamonds};
  }
  if(points||pointHint){
   const done=points?.state==='settled';
   return {kind:'points',title:done?'Bote final · Por puntos':'Bote de partida',fc:amount(done?points?.pot_fc:points?.live_pot_fc),diamonds:amount(done?points?.pot_diamonds:points?.live_pot_diamonds)};
  }
  const active=state?.hand&&['playing','shuffling'].includes(String(state.hand.status));
  const hand=active?state.hand:state?.last_result;
  return {kind:state?.config?.mode==='paid_pass'?'paid_pass':'normal',title:active?'Bote de la mesa':hand?'Último bote':'Bote de la mesa',fc:amount(hand?.pot),diamonds:diamondAmount(hand)};
 }
 if(typeof module==='object'&&module.exports){module.exports={select,amount};return;}
 if(!root?.document||root.dfcTablePots)return;
 const doc=root.document,byId=id=>doc.getElementById(id);
 const style=doc.createElement('style');style.id='dfcUnifiedPotStyle';style.textContent=`
 #dominoTablePanel #dominoStage[data-dfc-unified-pots] .domino-inside-pot[data-dfc-unified-pot]{
  display:block!important;visibility:visible!important;opacity:1!important;box-sizing:border-box!important;z-index:64!important;
  width:clamp(88px,16cqw,156px)!important;min-width:0!important;max-width:none!important;padding:4px 6px!important;
  background:linear-gradient(155deg,rgba(8,28,55,.94),rgba(4,16,36,.96))!important;border:1px solid #79ccea!important;border-radius:11px!important;
  box-shadow:0 2px 7px #0008!important;pointer-events:none!important;text-align:center!important;
 }
 #dominoTablePanel #dominoStage[data-dfc-unified-pots][data-table-room] .domino-inside-pot[data-dfc-unified-pot]{
  left:clamp(9px,5.5cqw,78px)!important;right:auto!important;top:min(62%,calc(100% - var(--dfc-points-profile-bottom,48px) - 86px))!important;bottom:auto!important;transform:translateY(-50%)!important
 }
 @media(orientation:portrait){
  #dominoTablePanel #dominoStage[data-dfc-unified-pots][data-table-room] .domino-inside-pot[data-dfc-unified-pot]{top:auto!important;bottom:calc(var(--dfc-points-profile-bottom,54px) + 82px)!important;transform:none!important}
 }
 #dominoTablePanel #dominoStage[data-dfc-unified-pots] .domino-inside-pot[data-dfc-unified-pot]>:not(#dfcUnifiedPots){display:none!important}
 #dominoTablePanel #dominoStage[data-dfc-unified-pots] .domino-inside-pot[data-dfc-unified-pot]>#dfcUnifiedPots{display:grid!important;gap:3px;min-width:0}
 #dominoTablePanel #dominoStage[data-dfc-unified-pots] #dfc012n-scoreboard .dfc012p-pot{display:none!important}
 #dominoTablePanel #dominoStage #dfcUnifiedPots .dfc-pot-title{display:block!important;color:#dcefff!important;text-transform:none!important;font:800 clamp(8px,1.65vmin,11px)/1.15 system-ui!important;letter-spacing:0!important}
 #dominoTablePanel #dominoStage #dfcUnifiedPots .dfc-pot-row{display:grid;grid-template-columns:auto minmax(0,1fr);align-items:center;text-align:left;gap:3px}
 #dominoTablePanel #dominoStage #dfcUnifiedPots .dfc-pot-row span{display:block!important;font:750 clamp(9px,2vmin,13px)/1.2 system-ui!important;color:#ffe29a!important;letter-spacing:0!important}
 #dominoTablePanel #dominoStage #dfcUnifiedPots .dfc-pot-row b{display:block!important;font:900 clamp(10px,2.25vmin,15px)/1.15 system-ui!important;overflow-wrap:anywhere;font-variant-numeric:tabular-nums;color:#ffe29a!important}
 #dominoTablePanel #dominoStage #dfcUnifiedPots .dfc-pot-diamonds :is(b,span){color:#9de9ff!important}
 #dominoTablePanel #dominoStage #dfcUnifiedPots .dfc-pot-personal{font:700 clamp(8px,1.7vmin,11px)/1.2 system-ui!important;text-transform:none!important;color:#bbdfef!important;border-top:1px solid #4b6f88;padding-top:3px}
 #dominoTablePanel #dominoStage #dfcUnifiedPots [hidden]{display:none!important}
 #dominoTablePanel #dominoStage #dfcUnifiedPots b::before{content:none!important}
 `;doc.head.append(style);
 const fmt=new Intl.NumberFormat('es-DO',{minimumFractionDigits:2,maximumFractionDigits:3});
 const gems=new Intl.NumberFormat('es-DO',{maximumFractionDigits:3});
 const make=(tag,cls,text)=>{const n=doc.createElement(tag);if(cls)n.className=cls;if(text!=null)n.textContent=text;return n;};
 const put=(el,value)=>{if(el.textContent!==value)el.textContent=value;};
 let context='',state=null,points=null,pointHint=false,pool=null,poolAt=0,account='',table=0,view=null;
 // Z40.45 · El saldo jugable pertenece al asiento, no al bote.
 style.textContent+=`
 #dominoTablePanel #dominoSeats .domino-seat[data-tg41] .domino-seat-heading{
  grid-column:2!important;grid-row:1!important;align-self:end!important;
 }
 #dominoTablePanel #dominoSeats .domino-seat[data-tg41] .dfc-profile-currency-row{
  grid-column:2!important;grid-row:2!important;align-self:start!important;justify-self:start!important;
  grid-template-areas:none!important;grid-template-rows:auto!important;grid-template-columns:auto!important;
 }
 #dominoTablePanel #dominoSeats .domino-seat[data-tg41] .dfc-profile-currency-row > :not(.dfc-tg45),
 #dominoTablePanel #dominoSeats .domino-seat[data-tg41] .dfc012r-diamond {display:none!important}
 #dominoTablePanel #dominoSeats .domino-seat .dfc-profile-currency-row > .dfc-tg45 {
  grid-area:1/1/2/2;align-self:center;position:static!important;display:inline-flex!important;align-items:center;justify-content:center;
  box-sizing:border-box;white-space:nowrap;pointer-events:none;z-index:165;
  font:850 clamp(10px,2.45vmin,14px)/1.1 system-ui;font-variant-numeric:tabular-nums;
  color:#ebfbff;border:1px solid #60dcff;border-radius:999px;padding:2px 8px;
  min-width:clamp(49px,7cqw,88px);background:linear-gradient(#146499,#062744 60%,#06172f);
  box-shadow:inset 0 1px #c2faff6b,0 0 7px #00b7ff80;text-shadow:0 1px 2px #001;
 }
 #dominoTablePanel #dominoSeats .domino-seat .dfc-profile-currency-row:has(>.dfc-tg45) > #dfcZ16DiamondChip,
 #dominoTablePanel #dominoSeats .domino-seat:has(.dfc-tg45) .dfc-profile-currency-row > :not(.dfc-tg45),
 #dominoTablePanel #dominoSeats .domino-seat:has(.dfc-tg45) .dfc012r-diamond{display:none!important}
 #dfcTournamentField{order:999;position:relative;display:grid;place-items:center;flex:none;width:clamp(34px,10vmin,56px);aspect-ratio:1;border-radius:50%;background:#05081a;color:white;pointer-events:none}
 .dfc-tg45-flight{position:fixed;pointer-events:none;z-index:2147483645;transform:translate(-50%,-50%)}
 .dfc-tg45-flight.dfc-tg45-orb{display:grid;place-content:center;justify-items:center;gap:5px;
  width:clamp(78px,20vmin,120px);aspect-ratio:1;border:3px solid #abf5ff;border-radius:50%;
  background:radial-gradient(circle at 32% 23%,#d4ffff,#27bdef 28%,#0057a1 66%,#001c52);
  color:white;box-shadow:0 0 24px #36caff;font:950 clamp(14px,4vmin,25px)/1 system-ui;text-align:center;text-shadow:0 1px 4px #003155}
 .dfc-tg45-orb small{font:800 clamp(9px,2vmin,12px)/1.1 system-ui}
 .dfc-tg45-orb.dfc-copa-import{border-color:#acffd1;background:radial-gradient(circle at 32% 23%,#defff0,#29c87e 28%,#075d41 66%,#003a2c);box-shadow:0 0 24px #52f9b5}
 .dfc-tg45-orb .dfc-import-debit{color:#fff1ee;font-size:clamp(9px,2vmin,12px);text-shadow:0 1px 4px #6e1022}
 `;
 let displayKey='',handKey='',balances={},frame=0,seen=new Set(),queue=[],current=null,playingEvent=null,candidateImports=false;
 const wrappedLegacy=new WeakSet();
 function guardLegacy(){const legacy=root.DFC_Z163;if(!legacy||typeof legacy.onSync!=='function'||wrappedLegacy.has(legacy))return;const base=legacy.onSync;
  try{legacy.onSync=function(data,tid){if(candidateImports&&String(tid)===String(table)&&Array.isArray(data?.passes))data={...data,passes:data.passes.map(p=>/^z15-pass:[0-9]+:table:sender$/.test(String(p.key))?{...p,key:''}:p)};return base.call(this,data,tid);};wrappedLegacy.add(legacy);}catch(_){}
 }
 function resetSeats(){
  for(const seat of doc.querySelectorAll('#dominoSeats [data-tg41]'))seat.removeAttribute('data-tg41');
  chips().forEach(x=>x.remove());
 }
 const chips=()=>doc.querySelectorAll('#dominoSeats .dfc-tg45');
 const seatOf=id=>Array.from(doc.querySelectorAll('#dominoSeats .domino-seat[data-seat-user]')).find(n=>n.dataset.seatUser===String(id));
 function paintBalances(){
  frame=0;
  for(const seat of doc.querySelectorAll('#dominoSeats .domino-seat')){
   const uid=seat.dataset.seatUser,name=seat.querySelector('.dfc-profile-currency-row');
   let chip=seat.querySelector('.dfc-tg45');
   const value=balances[uid];
   if(!uid||!name||value==null||!Number.isFinite(Number(value))){seat.removeAttribute('data-tg41');chip?.remove();continue;}
   if(!seat.hasAttribute('data-tg41'))seat.setAttribute('data-tg41','');
   if(!chip){chip=make('span','dfc-tg45');name.append(chip);}
   const message=gems.format(value);
   put(chip,'💎 '+message);
   chip.title='Saldo de torneo · '+message+' diamantes';
   chip.setAttribute('aria-label',chip.title);
  }
 }
 function schedule(){if(displayKey&&!frame)frame=root.requestAnimationFrame(paintBalances);}
 root.addEventListener('resize',schedule);
 let observed=null;
 function stopEffects(){
  current?.abort();current=null;playingEvent=null;queue=[];seen.clear();
  doc.querySelectorAll('.dfc-tg45-flight').forEach(el=>el.remove());
 }
 const center=n=>{const b=n?.getBoundingClientRect();return b?.width?{x:b.left+b.width/2,y:b.top+b.height/2}:null;};
 function flight(cls,x,y){
  const el=make('span','dfc-tg45-flight '+cls);el.style.left=x+'px';el.style.top=y+'px';el.setAttribute('aria-hidden','true');doc.body.append(el);return el;
 }
 async function drainPasses(){
  if(current||!queue.length||doc.hidden)return;
  const ctrl=current=new AbortController(),signal=ctrl.signal;
  const delay=ms=>new Promise(resolve=>{const timer=setTimeout(resolve,ms);signal.addEventListener('abort',()=>{clearTimeout(timer);resolve();},{once:true});});
  const shift=(x,y,k)=>'translate(-50%,-50%) translate('+x+'px,'+y+'px) scale('+k+')';
  try{
   while(queue.length&&!signal.aborted){
    const p=queue.shift();playingEvent=p;
    if(!p.authoritative&&Date.now()-p.at>18000)continue;
    await delay(50);if(signal.aborted)break;
    const target=id=>{const s=seatOf(id);return center(p.currency==='points'?s:s?.querySelector('.dfc-tg45,#dfcZ16DiamondChip,.dfc-z163-guest-gems'))||center(s);};
    const src=target(p.from),dst=target(p.to),mid=center(byId('dominoStage'));
    if(!mid)continue;
    const origin=src||center(seatOf(p.from))||mid;
    const points=p.currency==='points',symbol=points?'🏆':'💎';
    const labels={pass:points?'PASE · COPA':'PASE DIAMANTES',last_tile:'ÚLTIMA FICHA',hand:'MANO · COPA',capicua:'CAPICÚA',opening_pass:'30 · PASE DE SALIDA',round_pass:'30 · PASE REDONDO'};
    const orb=flight('dfc-tg45-orb'+(points?' dfc-copa-import':''),mid.x,mid.y);
    orb.append(make('b','',symbol+' +'+gems.format(p.paid)),make('small','',labels[p.kind]||'IMPORTE'));
    if(p.from&&Number(p.debited)>0)orb.append(make('small','dfc-import-debit','−'+gems.format(p.debited)+' al jugador que pasó'));
    root.DFC_Z163Audio?.('gem');
    const motion=!!orb.animate&&!root.matchMedia('(prefers-reduced-motion: reduce)').matches;
    if(motion)orb.animate([{transform:shift(origin.x-mid.x,origin.y-mid.y,.45),opacity:.3},{transform:shift(0,0,1.12),offset:.8},{transform:shift(0,0,1)}],{duration:350});
    await delay(queue.length>2?1000:motion?1750:1500);orb.remove();if(signal.aborted||!motion)continue;
    const end=target(p.to)||center(seatOf(p.to));if(!end)continue;
    for(let j=0;j<16;j++){
     const gem=flight('',mid.x,mid.y);gem.textContent=symbol;
     const a=j*2.39996,r=43+(j%5)*15;
     gem.animate([{transform:shift(0,0,.25),opacity:0},{transform:shift(Math.cos(a)*r,Math.sin(a)*r,1),offset:.34,opacity:1},{transform:shift(end.x-mid.x,end.y-mid.y,.55),opacity:.6}],{duration:710,delay:j*25,fill:'both'}).finished.catch(()=>{}).finally(()=>gem.remove());
    }
    await delay(1100);
   }
  }finally{if(current===ctrl){current=null;playingEvent=null;}}
 }
 let lastFieldAt=0;
 function showField(d){
  const host=byId('dominoStage')?.querySelector('.domino-live-top-controls');
  let badge=byId('dfcTournamentField');
  const field=d?.field;
  if(!host||!field||!field.total){badge?.remove();lastFieldAt=0;return}
  lastFieldAt=Date.now();
  if(!badge){
   badge=make('span');badge.id='dfcTournamentField';badge.setAttribute('role','status');
   const shadow=badge.attachShadow({mode:'open'});
   shadow.innerHTML='<link rel="stylesheet" href="./orbita-art.css"><style>.astro,i{position:absolute;inset:0;border-radius:50%}i{background:conic-gradient(var(--glow) var(--arc),#ffffff17 0);mask:radial-gradient(closest-side,transparent 87%,#000 90%);-webkit-mask:radial-gradient(closest-side,transparent 87%,#000 90%)}b{z-index:1;text-shadow:0 1px 3px #000;font:900 clamp(12px,3.7vmin,21px) system-ui;font-variant-numeric:tabular-nums}</style><span class="astro"></span><i></i><b></b>';
   host.append(badge);
  }
  const count=field.remaining,arc=Math.min(360,360*count/field.total);
  const theme=field.champion?2:({'Nebulosa':0,'Eclipse':2}[d.design]??1);
  const num=badge.shadowRoot.querySelector('b');
  if(badge.dataset.event===d.id&&Number(num.textContent)>count&&!root.matchMedia('(prefers-reduced-motion: reduce)').matches)
   badge.animate?.([{filter:'brightness(2)',transform:'scale(1.12)'},{filter:'brightness(1)',transform:'scale(1)'}],430);
  badge.dataset.event=d.id;
  badge.style.setProperty('--art',theme*50+'%');
  badge.style.setProperty('--arc',arc+'deg');
  badge.style.setProperty('--glow',['#5aeaff','#f2a1ff','#ffd052'][theme]);
  num.style.fontSize=count>=1000?'10px':count>=100?'12px':'';
  put(num,String(count));
  badge.title=field.champion?'Ganador del torneo':'Quedan '+count+' de '+field.total+' jugadores';
  badge.setAttribute('aria-label',badge.title);
 }
 function syncGems(s){
  const d=s?.tournament_display,tournament=!!(d?.id&&String(d.table)===String(table));
  const authoritative=Array.isArray(s?.diamond_imports),copa=Array.isArray(s?.copa_imports);
  const key=table&&(tournament||authoritative||copa)?context+':'+(tournament?d.id:'imports'):'';
  const hand=String(s?.hand?.id??s?.last_result?.id??d?.hand??'');
  showField(tournament?d:null);
  const fresh=key!==displayKey;
  if(fresh){stopEffects();resetSeats();displayKey=key;handKey='';}
  candidateImports=!!key&&authoritative;guardLegacy();
  balances=tournament?d.balances||{}:{};
  if(!key)return;
  const seats=byId('dominoSeats');
  if(tournament&&seats&&observed!==seats){observer.disconnect();observer.observe(seats,{childList:true,subtree:true,attributes:true,attributeFilter:['data-seat-user']});observed=seats;}
  if(tournament)schedule();
  if(handKey!==hand){stopEffects();handKey=hand;}
  const records=[];
  if(authoritative)for(const i of s.diamond_imports)records.push({key:'diamond:'+i.id,from:i.payer,to:i.recipient,paid:i.points,debited:i.debited,kind:i.kind,currency:'diamonds',authoritative:true});
  else if(tournament)for(const i of d.passes||[])records.push({...i,key:'legacy:'+i.key,kind:'pass',currency:'diamonds'});
  if(copa)for(const i of s.copa_imports)records.push({key:'copa:'+i.id,from:i.payer,to:i.recipient,paid:i.points,debited:i.payer?i.points:0,kind:i.kind,currency:'points',authoritative:true});
  for(const p of records){
   if(!p.key||p.key.endsWith(':undefined')||seen.has(p.key)||!p.to||!Number.isFinite(Number(p.paid))||Number(p.paid)<=0)continue;
   seen.add(p.key);
   if(!fresh&&!doc.hidden)queue.push({...p,hand,at:Date.now()});
  }
  void drainPasses();
 }
 root.dfcCopaImportQueue=Object.freeze({pending(id,hand){return String(id)===String(table)&&[playingEvent,...queue].some(p=>p&&String(p.hand)===String(hand));}});
 const observer=new MutationObserver(schedule);
 doc.addEventListener('visibilitychange',()=>{if(doc.hidden){stopEffects();displayKey='';candidateImports=false;resetSeats();balances={};}});
 function key(id,uid){return String(uid||'')+':'+String(id||0);}
 function setContext(id,uid){
  const k=key(id,uid);if(k===context)return;
  context=k;state=points=pool=null;poolAt=0;pointHint=false;account=String(uid||'');table=Number(id)||0;
 }
 function mount(){
  const stage=byId('dominoStage'),base=stage?.querySelector('.domino-inside-pot');if(!base)return null;
  if(!view||!view.root.isConnected){
   const box=make('div');box.id='dfcUnifiedPots';box.setAttribute('role','group');box.setAttribute('aria-label','Botes de la mesa');
   const title=make('small','dfc-pot-title','Bote de la mesa');
   const row=(cls,symbol)=>{const r=make('div','dfc-pot-row '+cls),i=make('span',null,symbol),v=make('b',null,'—');i.setAttribute('aria-hidden','true');r.append(i,v);box.append(r);return v;};
   box.append(title);const fc=row('dfc-pot-fc','⚡'),diamonds=row('dfc-pot-diamonds','💎'),personal=make('small','dfc-pot-personal');personal.hidden=true;box.append(personal);
   base.append(box);view={root:box,title,fc,diamonds,personal};
  }
  stage.setAttribute('data-dfc-unified-pots','');base.setAttribute('data-dfc-unified-pot','');
  return view;
 }
 function render(){
  const v=mount();if(!v)return;
  const result=select(state,points,pool,pointHint);
  put(v.title,result.title);
  put(v.fc,result.fc===null?'— FC':fmt.format(result.fc)+' FC');
  put(v.diamonds,result.diamonds===null?'— diamantes':gems.format(result.diamonds)+' diamantes');
  v.fc.title=result.fc===null?'El servidor aún no ha informado el bote Flash Coin':'Bote Flash Coin confirmado';
  v.diamonds.title=result.diamonds===null?'El servidor aún no ha informado un bote de diamantes; no es el saldo personal':'Bote de diamantes confirmado';
  v.fc.setAttribute('aria-label',result.fc===null?'Bote Flash Coin no informado':'Bote Flash Coin '+fmt.format(result.fc));
  v.diamonds.setAttribute('aria-label',result.diamonds===null?'Bote de diamantes no informado':'Bote de diamantes '+gems.format(result.diamonds));
  v.personal.hidden=true;
 }
 function syncState(s,id,uid,hint=false){
  setContext(id,uid);state=s||null;syncGems(state);pointHint=!!hint||!!points;
  // A tournament balance is not a prize pool. Only consume the pool explicitly published by the server.
  const tournamentId=String(s?.tournament?.id||'');
  if(!tournamentId||String(pool?.id||'')!==tournamentId){pool=null;poolAt=0;}
  const published=s?.tournament?.prize_pool;
  if(tournamentId&&published){pool={...published,id:tournamentId};poolAt=Date.now();}
  render();
 }
 function syncPoints(data,id,uid){
  if(!data?.match_id)return;
  setContext(id,uid);points=data;pointHint=true;render();
 }
 function syncCatalog(items,uid){
  if(!table||String(uid||'')!==account||!state?.tournament?.id||!Array.isArray(items))return;
  const t=items.find(x=>String(x.id)===String(state.tournament.id));
  if(t?.prize_pool){pool={...t.prize_pool,id:String(t.id)};poolAt=Date.now();render();}
 }
 function syncRanking(id,data,uid){if(String(uid||'')!==account||String(id)!==String(state?.tournament?.id||'')||!data?.prize_pool)return;pool={...data.prize_pool,id:String(id)};poolAt=Date.now();render();}
 function reset(id=0,uid=''){setContext(id,uid);syncGems(null);render();}
 root.dfcTablePots=Object.freeze({syncState,syncPoints,syncCatalog,syncRanking,reset});
 // Do not keep an old tournament snapshot visibly current after prolonged loss of connection.
 root.setInterval(()=>{if(lastFieldAt&&Date.now()-lastFieldAt>30000)showField(null);if(pool&&Date.now()-poolAt>30000){pool=null;poolAt=0;render();}},5000);
 const panel=byId('dominoTablePanel');
 if(panel){new MutationObserver(()=>{if(!panel.classList.contains('active'))reset();}).observe(panel,{attributes:true,attributeFilter:['class']});}
})(typeof window==='undefined'?null:window);

;(() => {
 if(typeof document==='undefined')return;
 function mount(s){
  const id=Number(s.id.slice('mf19Count'.length));
  if(!Number.isSafeInteger(id)||id<1||s.dataset.solo)return;
  s.dataset.solo='1';
  const label=document.createElement('label'),box=document.createElement('input'),msg=document.createElement('small');
  box.type='checkbox';box.disabled=true;box.style.cssText='width:auto;margin-right:8px';
  label.style.cssText='display:block;padding:10px;color:inherit';
  msg.style.display='block';
  label.append(box,'Permitir bots contra bots sin jugadores',msg);s.after(label);
  async function sync(value=null){
   box.disabled=true;msg.textContent=value===null?'Consultando…':'Guardando…';
   try{
    const {data,error}=await (window.dfcSupabase||window.sb).rpc('dfc_bot_solo',{p_table:id,p_allow:value});
    if(error||typeof data!=='boolean')throw Error();
    box.checked=data;box.disabled=false;
    msg.textContent=data?'Activo en esta mesa. Puede consumir saldo de bots.':'Se requiere un jugador para comenzar otra partida.';
   }catch{
    box.checked=false;msg.textContent='Estado sin confirmar. Vuelve a abrir la mesa.';
   }
  }
  box.onchange=()=>sync(box.checked);sync();
 }
 const scan=()=>document.querySelectorAll('#mfBots17Panel select.mf19-count:not([data-solo])').forEach(mount);
 function init(){const p=document.getElementById('mfBots17Panel');new MutationObserver(scan).observe(p||document.body,{childList:true,subtree:true});scan()}
 if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',init);else init();
})();
