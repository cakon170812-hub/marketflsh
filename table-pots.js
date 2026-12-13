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
  v.personal.hidden=!result.personalKnown;
  if(result.personalKnown)put(v.personal,'Tus diamantes: '+gems.format(Number(result.personalValue)));
 }
 function syncState(s,id,uid,hint=false){
  setContext(id,uid);state=s||null;pointHint=!!hint||!!points;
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
 function reset(id=0,uid=''){setContext(id,uid);render();}
 root.dfcTablePots=Object.freeze({syncState,syncPoints,syncCatalog,syncRanking,reset});
 // Do not keep an old tournament snapshot visibly current after prolonged loss of connection.
 root.setInterval(()=>{if(pool&&Date.now()-poolAt>30000){pool=null;poolAt=0;render();}},5000);
 const panel=byId('dominoTablePanel');
 if(panel){new MutationObserver(()=>{if(!panel.classList.contains('active'))reset();}).observe(panel,{attributes:true,attributeFilter:['class']});}
})(typeof window==='undefined'?null:window);
