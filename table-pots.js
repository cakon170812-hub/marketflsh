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
 function confirmedHand(state){
  const tournament=state?.tournament||state?.tournament_visual,p=tournament?.confirmed_hand_pot,h=state?.hand;
  if(!p||!h||String(p.hand_id)!==String(h.id)||!['shuffling','playing'].includes(h.status)||tournament.is_tiebreak)return null;
  const fee=amount(p.fee),total=amount(p.amount),count=Number(p.charged_count);
  if(fee===null||total===null||!Number.isInteger(count)||count<2||count>4||Math.abs(total-fee*count)>1e-8)return null;
  const ids=Array.isArray(p.charged_players)?p.charged_players.map(String):[];
  return {id:String(h.id),fee,total,count,players:ids.length===count&&new Set(ids).size===count?ids:[]};
 }
 function select(state,points,pool,pointHint=false){
  if(state?.tournament_visual?.id||(identity?.isState(state)??(root?.dfcIsTournamentState?.(state)===true))){
   return {kind:'tournament',title:'Bote del torneo',hand:confirmedHand(state),fc:amount(pool?.total_fc),diamonds:amount(pool?.total_diamonds),personalKnown:state?.tournament?.diamonds!=null&&String(state.tournament.diamonds).trim()!==''&&Number.isFinite(Number(state.tournament.diamonds)),personalValue:state?.tournament?.diamonds};
  }
  if(points||pointHint){
   const done=points?.state==='settled';
   return {kind:'points',title:done?'Bote final · Por puntos':'Bote de partida',fc:amount(done?points?.pot_fc:points?.live_pot_fc),diamonds:amount(done?points?.pot_diamonds:points?.live_pot_diamonds)};
  }
  const active=state?.hand&&['playing','shuffling'].includes(String(state.hand.status));
  const hand=active?state.hand:state?.last_result;
  return {kind:state?.config?.mode==='paid_pass'?'paid_pass':'normal',title:active?'Bote de la mesa':hand?'Último bote':'Bote de la mesa',fc:amount(hand?.pot),diamonds:diamondAmount(hand)};
 }
 if(typeof module==='object'&&module.exports){module.exports={select,amount,confirmedHand};return;}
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
  position:absolute!important;left:clamp(8px,3.5cqw,52px)!important;right:auto!important;top:var(--dfc-pot-top,clamp(30px,9%,48px))!important;bottom:auto!important;transform:none!important
 }
 /* The left seat must remain unobstructed even with both tournament pots visible. */
 @media(orientation:landscape){
  #dominoTablePanel #dominoStage[data-dfc-unified-pots][data-table-room] .domino-inside-pot[data-dfc-unified-pot][data-dfc-pot-tournament]{width:min(220px,max(185px,34cqw),calc(45cqw - 12px))!important;padding:3px 5px!important}
  #dominoTablePanel #dominoStage[data-dfc-unified-pots] .domino-inside-pot[data-dfc-pot-tournament]>#dfcUnifiedPots{grid-template-columns:minmax(0,.9fr) minmax(0,1.1fr);gap:2px 5px!important;align-items:start}
  #dfcUnifiedPots> .dfc-pot-title:first-child{grid-column:1/-1}
  #dfcUnifiedPots> .dfc-pot-hand:not([hidden]){grid-column:1;grid-row:2/5;gap:2px;border-bottom:0;padding:0 4px 0 0;border-right:1px solid #4b6f88}
  #dfcUnifiedPots> .dfc-pot-prizes:not([hidden]){grid-column:2;grid-row:2}
  [data-dfc-pot-tournament] #dfcUnifiedPots> .dfc-pot-fc{grid-column:2;grid-row:3}
  [data-dfc-pot-tournament] #dfcUnifiedPots> .dfc-pot-diamonds{grid-column:2;grid-row:4}
  #dominoTablePanel #dominoStage .domino-inside-pot[data-dfc-pot-tournament] #dfcUnifiedPots .dfc-pot-row b{font:850 clamp(9px,2.05vmin,13px)/1.06 system-ui!important}
  #dominoTablePanel #dominoStage .domino-inside-pot[data-dfc-pot-tournament] #dfcUnifiedPots .dfc-pot-title{font:800 clamp(8px,1.65vmin,10px)/1.05 system-ui!important}
  #dominoTablePanel #dominoStage .domino-inside-pot[data-dfc-pot-tournament] #dfcUnifiedPots .dfc-pot-hand-fee{font:700 clamp(8px,1.7vmin,10px)/1.05 system-ui!important}
  #dominoTablePanel #dominoStage .domino-inside-pot[data-dfc-pot-tournament] #dfcUnifiedPots .dfc-pot-hand-value{font:850 clamp(10px,2.2vmin,14px)/1.05 system-ui!important}
 }
 @media(orientation:portrait){
  #dominoTablePanel #dominoStage[data-dfc-unified-pots][data-table-room] .domino-inside-pot[data-dfc-unified-pot]{left:5px!important;width:clamp(80px,26vw,115px)!important;top:var(--dfc-pot-top,clamp(36px,8%,55px))!important;bottom:auto!important;transform:none!important}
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
 style.textContent+=`
 #dfcUnifiedPots .dfc-pot-hand{display:grid;gap:3px;padding-bottom:4px;border-bottom:1px solid #4b6f88}
 #dfcUnifiedPots .dfc-pot-hand-value{color:#9de9ff!important;font:900 clamp(11px,2.5vmin,16px)/1.1 system-ui}
 #dfcUnifiedPots .dfc-pot-hand-fee{color:#cbe6f8;font:700 clamp(8px,1.8vmin,11px)/1.1 system-ui}
 `;
 const fmt={format:v=>root.dfcZ57Amount?root.dfcZ57Amount(v):new Intl.NumberFormat('es-DO',{minimumFractionDigits:2,maximumFractionDigits:6}).format(v)};
 const gems={format:v=>root.dfcZ57Amount?root.dfcZ57Amount(v,0):new Intl.NumberFormat('es-DO',{maximumFractionDigits:6}).format(v)};
 const make=(tag,cls,text)=>{const n=doc.createElement(tag);if(cls)n.className=cls;if(text!=null)n.textContent=text;return n;};
 const put=(el,value)=>{if(root.dfcZ56Credit)root.dfcZ56Credit.write(el,value);else if(el.textContent!==value)el.textContent=value;};
 let context='',state=null,points=null,pointHint=false,pool=null,poolAt=0,account='',table=0,view=null;
 // Layout is measured on resize or a changed seat node, never in the move/drag loop.
 let potStage=null,potBase=null,potSeat=null,potObserver=null,potLayoutFrame=0,potLayoutMode='';
 function schedulePotLayout(){
  if(potLayoutFrame||!potStage||!potBase)return;
  potLayoutFrame=root.requestAnimationFrame(()=>{
   potLayoutFrame=0;
   if(!potStage?.isConnected||!potBase?.isConnected||!byId('dominoTablePanel')?.classList.contains('active')||!potBase.offsetHeight)return;
   const s=potStage.getBoundingClientRect(),scale=s.height/(potStage.offsetHeight||s.height)||1;
   const portrait=root.matchMedia?.('(orientation: portrait)').matches;
   const height=potStage.offsetHeight||s.height;
   const preferred=portrait?Math.max(36,Math.min(55,height*.08)):Math.max(30,Math.min(48,height*.09));
   let top=preferred;
   if(potSeat?.isConnected){const seat=potSeat.getBoundingClientRect();if(seat.width&&seat.height)top=Math.max(4,Math.min(preferred,(seat.top-s.top)/scale-potBase.offsetHeight-8));}
   const value=Math.round(top)+'px';
   if(potBase.style.getPropertyValue('--dfc-pot-top')!==value)potBase.style.setProperty('--dfc-pot-top',value);
  });
 }
 function observePotLayout(stage,base){
  const seat=stage.querySelector('#dominoSeats .domino-seat.s4');
  const mode=String(stage.getAttribute('data-table-room'))+':'+stage.hasAttribute('data-gallery-room');
  if(stage===potStage&&base===potBase&&seat===potSeat&&mode===potLayoutMode)return;potLayoutMode=mode;
  potObserver?.disconnect();potStage=stage;potBase=base;potSeat=seat;
  if(typeof root.ResizeObserver==='function'){
   potObserver=new root.ResizeObserver(schedulePotLayout);potObserver.observe(stage);potObserver.observe(base);if(seat)potObserver.observe(seat);
  }
  schedulePotLayout();
 }
 root.addEventListener('resize',schedulePotLayout,{passive:true});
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
   const message=gems.format(root.dfcZ60Credit?.observe('diamonds',uid,value)??value);
   put(chip,'💎 '+message);
   const title='Saldo de torneo · '+message+' diamantes';
   if(chip.title!==title)chip.title=title;
   if(chip.getAttribute('aria-label')!==title)chip.setAttribute('aria-label',title);
  }
 }
 function schedule(){if(observed&&displayKey&&!frame)frame=root.requestAnimationFrame(paintBalances);}
 root.addEventListener('resize',schedule);
 let observed=null;
 function releaseSeatsObserver(){observer.disconnect();observed=null;if(frame){root.cancelAnimationFrame(frame);frame=0;}}
 function stopEffects(){
  current?.abort();current=null;playingEvent=null;queue=[];seen.clear();root.dfcZ60Credit?.reset();
  doc.querySelectorAll('.dfc-tg45-flight').forEach(el=>{for(const a of el.getAnimations?.()||[])try{a.cancel();}catch(_){}el.remove();});
 }
 const center=n=>{const b=n?.getBoundingClientRect();return b?.width?{x:b.left+b.width/2,y:b.top+b.height/2}:null;};
 function flight(cls,x,y){
  const el=make('span','dfc-tg45-flight '+cls);el.style.left=x+'px';el.style.top=y+'px';el.setAttribute('aria-hidden','true');doc.body.append(el);return el;
 }
 async function drainPasses(){
  if(current||!queue.length||doc.hidden)return;
  const ctrl=current=new AbortController(),signal=ctrl.signal;
  const delay=ms=>new Promise(resolve=>{if(signal.aborted){resolve();return;}let timer;const done=()=>{clearTimeout(timer);signal.removeEventListener('abort',done);resolve();};timer=setTimeout(done,ms);signal.addEventListener('abort',done,{once:true});});
  const shift=(x,y,k)=>'translate(-50%,-50%) translate('+x+'px,'+y+'px) scale('+k+')';
  try{
   while(queue.length&&!signal.aborted){
    const p=queue.shift();playingEvent=p;
    if(String(p.hand)!==handKey||(!p.authoritative&&Date.now()-p.at>18000)){root.dfcZ60Credit?.settle(p.key);continue;}
    if(signal.aborted)break;
    const target=id=>{const s=seatOf(id);return center(p.currency==='points'?s?.querySelector('.dfc-seat-cup'):s?.querySelector('.dfc-tg45,#dfcZ16TableDiamondAmount,.dfc-z163-guest-gems'))||center(s);};
    const src=target(p.from),dst=target(p.to),mid=center(byId('dominoStage'));
    if(!mid){root.dfcZ60Credit?.settle(p.key);continue;}
    const visualGeneration=root.dfcZ58Visuals?.epoch();
    const valid=()=>visualGeneration===root.dfcZ58Visuals?.epoch()&&!signal.aborted&&!doc.hidden&&current===ctrl&&String(p.hand)===handKey;
    const release=root.dfcZ58Visuals?await root.dfcZ58Visuals.acquire(p.currency==='points'?'copa':'diamonds',valid):()=>{};
    if(!release){root.dfcZ60Credit?.settle(p.key);continue;}
    try{if(!valid())continue;
    const origin=src||center(seatOf(p.from))||mid;
    const points=p.currency==='points',symbol=points?'🏆':'💎';
    const labels={pass:points?'PASE · COPA':'PASE DIAMANTES',last_tile:'ÚLTIMA FICHA',hand:'MANO · COPA',capicua:'CAPICÚA',opening_pass:'30 · PASE DE SALIDA',round_pass:'30 · PASE REDONDO'};
    const fast=p.kind==='pass';
    const at=fast?{x:Math.max(55,Math.min(root.innerWidth-55,origin.x)),y:Math.max(55,Math.min(root.innerHeight-55,origin.y))}:mid;
    const orb=flight('dfc-tg45-orb'+(points?' dfc-copa-import':''),at.x,at.y);
    orb.append(make('b','',symbol+' +'+gems.format(p.paid)),make('small','',labels[p.kind]||'IMPORTE'));
    if(p.from&&Number(p.debited)>0){
     const who=seatOf(p.from),name=who?.querySelector('.seat-name,.domino-seat-name,.dfc-profile-name')?.textContent?.trim()||'Jugador';
     orb.append(make('small','dfc-import-debit','−'+gems.format(p.debited)+' · '+name.slice(0,28)));
    }
    root.DFC_Z163Audio?.('gem');
    const motion=!!orb.animate&&!root.matchMedia('(prefers-reduced-motion: reduce)').matches;
    if(motion&&!fast)orb.animate([{transform:shift(origin.x-mid.x,origin.y-mid.y,.45),opacity:.3},{transform:shift(0,0,1.12),offset:.8},{transform:shift(0,0,1)}],{duration:350});
    await delay(fast?400:queue.length>1?550:850);orb.remove();if(!valid()||!motion)continue;
    const end=target(p.to)||center(seatOf(p.to));if(!end)continue;
    const count=Math.min(points?Math.max(1,Math.floor(Number(p.paid))):Number.MAX_SAFE_INTEGER,root.dfcZ58Visuals?.budget(fast?8:12,fast?5:8)??12);let landed=0;
    for(let j=0;j<count;j++){
     const gem=flight('',at.x,at.y);gem.textContent=symbol;
     const a=j*2.39996,r=43+(j%5)*15;
     gem.animate([{transform:shift(0,0,.25),opacity:0},{transform:shift(Math.cos(a)*r,Math.sin(a)*r,1),offset:.34,opacity:1},{transform:shift(end.x-at.x,end.y-at.y,.55),opacity:.6}],{duration:fast?320:710,delay:j*(fast?16:25),fill:'both'}).finished.then(()=>{if(valid()){const amount=Number(p.paid),part=points?Math.floor(amount*(landed+1)/count)-Math.floor(amount*landed/count):(landed===count-1?amount-amount*landed/count:amount/count);landed++;root.dfcZ60Credit?.land(p.key,part);const seat=seatOf(p.to);root.dfcZ56Credit?.pulse(points?seat?.querySelector('.dfc-seat-cup-amount'):seat?.querySelector('.dfc-tg45,#dfcZ16TableDiamondAmount,.dfc-z163-guest-gems'));}},()=>{}).finally(()=>gem.remove());
    }
    await delay(fast?520:1050);
    }finally{root.dfcZ60Credit?.settle(p.key);release();}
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
  const android=doc.documentElement.classList.contains('dfc-android-native')||/Android/i.test(navigator.userAgent||'');
  if(!android||badge.dataset.event!==String(d.id))badge.dataset.event=d.id;
  const css=(prop,value)=>{if(!android||badge.style.getPropertyValue(prop)!==value)badge.style.setProperty(prop,value);};
  css('--art',theme*50+'%');css('--arc',arc+'deg');css('--glow',['#5aeaff','#f2a1ff','#ffd052'][theme]);
  const font=count>=1000?'10px':count>=100?'12px':'';
  if(!android||num.style.fontSize!==font)num.style.fontSize=font;
  put(num,String(count));
  const title=field.champion?'Ganador del torneo':'Quedan '+count+' de '+field.total+' jugadores';
  if(!android||badge.title!==title)badge.title=title;
  if(!android||badge.getAttribute('aria-label')!==title)badge.setAttribute('aria-label',title);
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
  if(!tournament)releaseSeatsObserver();
  if(!key)return;
  const seats=byId('dominoSeats');
  if(tournament&&seats&&observed!==seats){observer.disconnect();observer.observe(seats,{childList:true,subtree:true,attributes:true,attributeFilter:['data-seat-user']});observed=seats;}
  if(tournament)schedule();
  // Only present events belonging to the visible hand; authoritative balances remain untouched.
  if(handKey!==hand){
   handKey=hand;root.dfcZ60Credit?.retire(hand);queue=queue.filter(p=>String(p.hand)===hand);
   if(playingEvent&&String(playingEvent.hand)!==hand){current?.abort();current=null;playingEvent=null;doc.querySelectorAll('.dfc-tg45-flight').forEach(el=>el.remove());}
  }
  const records=[];
  if(authoritative)for(const i of s.diamond_imports)records.push({key:'diamond:'+i.id,from:i.payer,to:i.recipient,paid:i.points,debited:i.debited,kind:i.kind,currency:'diamonds',authoritative:true,hand:i.hand_id});
  else if(tournament)for(const i of d.passes||[])records.push({...i,key:'legacy:'+i.key,kind:'pass',currency:'diamonds'});
  if(copa)for(const i of s.copa_imports)records.push({key:'copa:'+i.id,from:i.payer,to:i.recipient,paid:i.points,debited:i.payer?i.points:0,kind:i.kind,currency:'points',authoritative:true,hand:i.hand_id});
  for(const p of records){
   if(!p.key||p.key.endsWith(':undefined')||seen.has(p.key)||!p.to||!Number.isFinite(Number(p.paid))||Number(p.paid)<=0)continue;
   seen.add(p.key);if(seen.size>512)seen.delete(seen.values().next().value);
   if(!fresh&&!doc.hidden&&String(p.hand||hand)===hand){const event={...p,hand:p.hand||hand,at:Date.now()};root.dfcZ60Credit?.reserve(event);queue.push(event);}
  }
  for(const v of s?.seat_cups||[])root.dfcZ60Credit?.observe('points',v.user_id,v.points);
  if(tournament)for(const [uid,value] of Object.entries(balances))root.dfcZ60Credit?.observe('diamonds',uid,value);
  root.dfcCupVIP?.renderSeatCups?.(s);
  void drainPasses();
 }
 root.dfcCopaImportQueue=Object.freeze({pending(id,hand){return String(id)===String(table)&&[playingEvent,...queue].some(p=>p&&String(p.hand)===String(hand));},recover(id,hand){
  if(String(id)!==String(table)||String(hand)!==handKey)return;
  const events=[playingEvent,...queue].filter(p=>p&&String(p.hand)===String(hand));
  current?.abort();current=null;playingEvent=null;queue=queue.filter(p=>String(p.hand)!==String(hand));
  for(const p of events)root.dfcZ60Credit?.settle(p.key);
  doc.querySelectorAll('.dfc-tg45-flight').forEach(el=>{for(const a of el.getAnimations?.()||[])try{a.cancel()}catch(_){}el.remove();});
  void drainPasses();
 }});
 const observer=new MutationObserver(records=>{
  const android=doc.documentElement.classList.contains('dfc-android-native')||/Android/i.test(navigator.userAgent||'');
  if(!android||!records.every(r=>r.type==='childList'&&r.target?.closest?.('.domino-turn-seconds,.dfc011-count,.dfc011-pass,.domino-seat-back-row,.dfc-seat-cup-amount,.dfc-seat-cup-percent')))schedule();
 });
 doc.addEventListener('visibilitychange',()=>{if(doc.hidden){releaseSeatsObserver();stopEffects();displayKey='';candidateImports=false;resetSeats();balances={};}});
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
   box.append(title);
   const hand=make('div','dfc-pot-hand');hand.hidden=true;
   const handLabel=make('small','dfc-pot-title','Bote de la mano'),handValue=make('b','dfc-pot-hand-value','—'),handFee=make('small','dfc-pot-hand-fee',''),prizeLabel=make('small','dfc-pot-title dfc-pot-prizes','Premios acumulados');prizeLabel.hidden=true;
   hand.append(handLabel,handValue,handFee);box.append(hand,prizeLabel);
   const fc=row('dfc-pot-fc','⚡'),diamonds=row('dfc-pot-diamonds','💎'),personal=make('small','dfc-pot-personal');personal.hidden=true;box.append(personal);
   base.append(box);view={root:box,title,fc,diamonds,personal,hand,handValue,handFee,prizeLabel,base};
  }
  stage.setAttribute('data-dfc-unified-pots','');base.setAttribute('data-dfc-unified-pot','');observePotLayout(stage,base);
  return view;
 }
 function render(){
  const v=mount();if(!v)return;
  const result=select(state,points,pool,pointHint);
  put(v.title,result.title);
  const android=doc.documentElement.classList.contains('dfc-android-native')||/Android/i.test(navigator.userAgent||'');
  const hidden=(el,value)=>{if(!android||el.hidden!==value)el.hidden=value;};
  const title=(el,value)=>{if(!android||el.title!==value)el.title=value;};
  const attr=(el,key,value)=>{if(!android||el.getAttribute(key)!==value)el.setAttribute(key,value);};
  const tournament=result.kind==='tournament';hidden(v.hand,!tournament);hidden(v.prizeLabel,!tournament);if(v.base.hasAttribute('data-dfc-pot-tournament')!==tournament){v.base.toggleAttribute('data-dfc-pot-tournament',tournament);schedulePotLayout();}
  const h=result.hand;
  if(!h||v.handValue.dataset.flightHand!==h.id){if(!android||'flightHand' in v.handValue.dataset)delete v.handValue.dataset.flightHand;put(v.handValue,h?'💎 '+gems.format(h.total):'—');}
  put(v.handFee,h?'Cuota '+gems.format(h.fee)+' × '+h.count:'Esperando aportes');
  title(v.handValue,h?'Bote confirmado de la mano':'Sin cobro confirmado');
  put(v.fc,result.fc===null?'— FC':fmt.format(result.fc)+' FC');
  put(v.diamonds,result.diamonds===null?'— diamantes':gems.format(result.diamonds)+' diamantes');
  title(v.fc,result.fc===null?'El servidor aún no ha informado el bote Flash Coin':'Bote Flash Coin confirmado');
  title(v.diamonds,result.diamonds===null?'El servidor aún no ha informado un bote de diamantes; no es el saldo personal':'Bote de diamantes confirmado');
  attr(v.fc,'aria-label',result.fc===null?'Bote Flash Coin no informado':'Bote Flash Coin '+fmt.format(result.fc));
  attr(v.diamonds,'aria-label',result.diamonds===null?'Bote de diamantes no informado':'Bote de diamantes '+gems.format(result.diamonds));
  hidden(v.personal,true);
 }
 function syncState(s,id,uid,hint=false){
  setContext(id,uid);state=s||null;syncGems(state);pointHint=!!hint||!!points;
  // A tournament balance is not a prize pool. Only consume the pool explicitly published by the server.
  const tournamentId=String((s?.tournament||s?.tournament_visual)?.id||'');
  if(!tournamentId||String(pool?.id||'')!==tournamentId){pool=null;poolAt=0;}
  const published=(s?.tournament||s?.tournament_visual)?.prize_pool;
  if(tournamentId&&published){pool={...published,id:tournamentId};poolAt=Date.now();}
  render();
  root.dfcTournamentTemporal?.sync?.(state,id,uid);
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
 function reset(id=0,uid=''){setContext(id,uid);syncGems(null);render();root.dfcTournamentTemporal?.clear?.();}
 function prepareCredit(s,id,uid){
  if(context!==key(id,uid)||!displayKey||doc.hidden)return;
  const hand=String(s?.hand?.id??s?.last_result?.id??'');
  for(const [currency,records] of [['diamonds',s?.diamond_imports],['points',s?.copa_imports]])for(const i of records||[]){const eventKey=(currency==='points'?'copa:':'diamond:')+i.id;if(i.id==null||seen.has(eventKey)||String(i.hand_id??hand)!==hand)continue;root.dfcZ60Credit?.reserve({key:eventKey,currency,to:i.recipient,paid:i.points,hand});}
 }
 root.dfcTablePots=Object.freeze({syncState,syncPoints,syncCatalog,syncRanking,reset,prepareCredit});
 // Do not keep an old tournament snapshot visibly current after prolonged loss of connection.
 root.setInterval(()=>{if(lastFieldAt&&Date.now()-lastFieldAt>30000)showField(null);if(pool&&Date.now()-poolAt>30000){pool=null;poolAt=0;render();}},5000);
 const panel=byId('dominoTablePanel');
 if(panel){new MutationObserver(()=>{if(!panel.classList.contains('active'))reset();else schedulePotLayout();}).observe(panel,{attributes:true,attributeFilter:['class']});}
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
 function init(){
  let panel=null;const watcher=new MutationObserver(scan);
  const discover=new MutationObserver(()=>bind());
  function bind(){const next=document.getElementById('mfBots17Panel');if(next===panel&&panel)return;watcher.disconnect();panel=next;if(panel){discover.disconnect();watcher.observe(panel,{childList:true,subtree:true});scan();}else discover.observe(document.body,{childList:true,subtree:true});}
  bind();
 }
 if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',init);else init();
})();

/* Torneo: reutiliza el arte de la esfera temporal; no autoriza ni ejecuta cobros. */
;(()=>{
 if(typeof document==='undefined')return;
 const doc=document,seen=new Set(),active=new Set();
 let context='',waiting=null,ranking=null,rankKey='',stageRef=null,flightKey='',waitTimer=0,rankTimer=0;
 const now=()=>typeof mfDominoNow==='function'?mfDominoNow():Date.now();
 const fmt=new Intl.NumberFormat('es-DO',{maximumFractionDigits:6});
 const stopWait=()=>{if(waitTimer){clearInterval(waitTimer);waitTimer=0;}};
 const stopRank=()=>{if(rankTimer){clearTimeout(rankTimer);rankTimer=0;}};
 const clean=()=>{stopWait();stopRank();for(const el of active)el.remove();active.clear();flightKey='';waiting=null;ranking?.remove();ranking=null;const v=doc.querySelector('#dfcUnifiedPots .dfc-pot-hand-value');if(v?.dataset.flightHand){v.textContent=v.dataset.finalTotal;delete v.dataset.flightHand;}};
 function orb(label,detail,large=false){
  const host=doc.createElement('div');host.dataset.dfcTemporalOrb=large?'wait':'contribution';host.style.cssText='position:fixed;pointer-events:none;z-index:1800;width:'+(large?'clamp(120px,30vmin,210px)':'clamp(48px,13vmin,90px)')+';aspect-ratio:1;left:50%;top:50%;transform:translate(-50%,-50%)';
  const root=host.attachShadow({mode:'open'});
  root.innerHTML='<link rel="stylesheet" href="./orbita-art.css"><style>:host{contain:layout style}.frame{height:100%;border-radius:50%;display:grid;place-items:center;background:conic-gradient(#50edff var(--arc,360deg),#374561 0);box-shadow:0 0 9px #26d3ff66}.inner{width:92%;height:92%;border-radius:50%;display:grid;place-items:center;background:#101439;position:relative}.astro{position:absolute;inset:0;border-radius:50%;opacity:.78;--art:50%}.label{position:relative;text-align:center;color:white;text-shadow:0 1px 3px black;background:#050c28aa;border-radius:7px;padding:3px;max-width:90%;overflow-wrap:anywhere;font:800 clamp(10px,2.5vmin,19px)/1.1 system-ui}.detail{display:block;font-size:.72em;margin-top:3px;color:#c9edff}</style><div class="frame"><div class="inner"><i class="astro"></i><div class="label"><b></b><span class="detail"></span></div></div></div>';
  root.querySelector('b').textContent=label;root.querySelector('.detail').textContent=detail;
  doc.body.append(host);active.add(host);return host;
 }
 const remove=el=>{el?.remove();active.delete(el)};
 const midpoint=n=>{const r=n?.getBoundingClientRect();return r?.width?{x:r.left+r.width/2,y:r.top+r.height/2}:null};
 function animateCharges(s,p,k){
  const ids=p.charged_players,fee=Number(p.fee),total=Number(p.amount),n=Number(p.charged_count);
  if(!Array.isArray(ids)||ids.length!==n||new Set(ids.map(String)).size!==n||n<2||n>4||!Number.isFinite(fee)||fee<=0||Math.abs(fee*n-total)>1e-8)return;
  if(!Array.isArray(s.seats)||!ids.every(id=>s.seats.some(x=>String(x.user_id)===String(id))))return;
  if(seen.has(k))return;
  const remember=()=>{seen.add(k);if(seen.size>300)seen.delete(seen.values().next().value);};
  if(doc.hidden||s.hand.status!=='shuffling'||matchMedia('(prefers-reduced-motion: reduce)').matches){remember();return;}
  const value=doc.querySelector('#dfcUnifiedPots .dfc-pot-hand-value'),target=midpoint(value);
  if(!target||!ids.every(id=>midpoint(Array.from(doc.querySelectorAll('#dominoSeats [data-seat-user]')).find(n=>n.dataset.seatUser===String(id)))))return;
  remember();flightKey=k;value.dataset.flightHand=String(p.hand_id);value.dataset.finalTotal='💎 '+fmt.format(total);value.textContent='💎 0';
  let arrived=0;
  for(const [i,id] of ids.entries()){
   const seat=s.seats.find(x=>String(x.user_id)===String(id));
   const source=midpoint(Array.from(doc.querySelectorAll('#dominoSeats [data-seat-user]')).find(n=>n.dataset.seatUser===String(id)));
   if(!source)continue;
   const el=orb('💎 '+fmt.format(fee),seat.name||'Jugador');
   el.style.left=source.x+'px';el.style.top=source.y+'px';el.style.opacity='0';
   const dx=target.x-source.x,dy=target.y-source.y;
   const motion=el.animate([{opacity:0,transform:'translate(-50%,-50%) scale(.6)'},{opacity:1,transform:'translate(-50%,-50%) scale(1)',offset:.22},{opacity:1,transform:'translate(-50%,-50%) scale(1.06)',offset:.43},{opacity:1,transform:'translate(-50%,-50%) scale(1.22)',filter:'brightness(1.6)',offset:.54},{opacity:0,transform:'translate(calc(-50% + '+dx+'px),calc(-50% + '+dy+'px)) scale(.25)',filter:'brightness(1)'}],{duration:850,delay:i*180,fill:'forwards',easing:'ease-in-out'});
   motion.finished.then(()=>{remove(el);if(value.dataset.flightHand!==String(p.hand_id))return;arrived++;const amount='💎 '+fmt.format(Math.min(total,arrived*fee));if(window.dfcZ56Credit)window.dfcZ56Credit.write(value,amount,true);else value.textContent=amount;if(arrived===n){delete value.dataset.flightHand;flightKey='';}},()=>{remove(el);if(value.dataset.flightHand===String(p.hand_id)){value.textContent=value.dataset.finalTotal;delete value.dataset.flightHand;}});
  }
 }
 function timer(){
  if(!waiting)return;const left=Math.max(0,Math.ceil((waiting.deadline-now())/1000));
  const label=Math.floor(left/60)+':'+String(left%60).padStart(2,'0');const clock=waiting.el.shadowRoot.querySelector('b');if(clock.textContent!==label)clock.textContent=label;
  waiting.el.style.setProperty('--arc',Math.min(360,360*left/30)+'deg');
  if(!left){remove(waiting.el);waiting=null;stopWait();}
  if(ranking&&now()>=ranking.until){ranking.remove();ranking=null;}
 }
 function sync(s,id,uid){
  const stage=doc.getElementById('dominoStage'),t=s?.tournament||s?.tournament_visual;
  const key=String(uid||'')+':'+String(id||'')+':'+String(t?.id||'');
  if(key!==context||stageRef!==stage){clean();context=key;stageRef=stage;rankKey='';}
  if(!t||!stage||doc.hidden)return;
  const p=t.confirmed_hand_pot;
  if(flightKey&&(!p||flightKey!==key+':'+p.hand_id)){for(const el of active){if(el.dataset.dfcTemporalOrb==='contribution')remove(el);}flightKey='';}
  if(p&&String(p.hand_id)===String(s.hand?.id)&&!t.is_tiebreak)animateCharges(s,p,key+':'+p.hand_id);
  const pending=t.rebuy_wait,until=Date.parse(pending?.deadline);
  if(Number(pending?.count)>0&&until>now()&&!s.hand){
   if(!waiting){const el=orb('','',true);waiting={el,deadline:until};waitTimer=setInterval(timer,250);}
   waiting.deadline=until;const detail=waiting.el.shadowRoot.querySelector('.detail'),label='Esperando '+pending.count+' recompra(s)';if(detail.textContent!==label)detail.textContent=label;timer();
  }else if(waiting){remove(waiting.el);waiting=null;stopWait();}
  const tr=t.round_transition,deadline=Date.parse(tr?.until);
  if(tr?.hand_id&&deadline>now()&&Array.isArray(tr.eliminated)&&tr.eliminated.length&&!s.hand){
   const rk=key+':'+tr.hand_id;
   if(rankKey!==rk){
    stopRank();ranking?.remove();rankKey=rk;ranking=doc.createElement('section');ranking.setAttribute('role','status');ranking.dataset.dfcTemporalRanking='';ranking.style.cssText='position:fixed;z-index:1800;left:50%;top:50%;transform:translate(-50%,-50%);width:min(84vw,360px);max-height:70vh;overflow:auto;background:#201a35;color:white;border:1px solid #9579cd;border-radius:18px;padding:12px;pointer-events:none;text-align:center';
    const title=doc.createElement('strong');title.textContent='Eliminaciones del torneo';ranking.append(title);
    for(const player of tr.eliminated){const row=doc.createElement('p');row.textContent=(player.name||'Jugador')+(player.level!=null?' · Nivel '+player.level:'')+' · Eliminado';ranking.append(row);}
    ranking.until=deadline;doc.body.append(ranking);rankTimer=setTimeout(()=>{rankTimer=0;if(rankKey===rk){ranking?.remove();ranking=null;}},Math.max(0,deadline-now()));
   }
  }else if(ranking){stopRank();ranking.remove();ranking=null;}
 }
 // The visual clock exists only during a real rebuy wait; no network calls.
 doc.addEventListener('visibilitychange',()=>{if(doc.hidden)clean();});
 window.dfcTournamentTemporal={sync,clear:()=>{clean();context='';}};
})();
