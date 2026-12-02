/* DOMINÓ FLASH COIN Z37 — INTERFAZ AISLADA.
 * NO se incluye en el bundle OTA hasta validar servicios de juego y finanzas.
 * No inventa torneos, costos, participantes ni premios.
 */
(()=>{'use strict';
 if(window.dfcZ37UI)return;
 const $=(s,root=document)=>root.querySelector(s);
 const esc=x=>String(x??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
 const db=()=>[window.sb,window.dfcSupabase,window.supabaseClient,window.rfSupabase].find(s=>s&&typeof s.rpc==='function');
 const scriptUrl=document.currentScript?.src || location.href;
 const artwork={
   tournament:new URL('./images2/z37/torneos.webp',scriptUrl).href,
   points:new URL('./images2/z37/pool.webp',scriptUrl).href
 };
 Object.values(artwork).forEach(src=>{const image=new Image();image.src=src});
 const state={screen:null,slide:0,timer:null,items:[],pointTables:[],mode:'tournament',lastInteraction:0,infoOpen:false,catalogStatus:'loading',pendingSlide:false};
 const previewStyles=[['Azul y oro','gold_blue'],['Morado neón','purple_neon'],['Campeonato rojo','red_championship'],['Verde esmeralda','emerald_green']].map(([name,artwork_key])=>({name,artwork_key,state:'Vista previa',description:'Diseño de torneo',preview:true}));
 const accents={gold_blue:'#cfaf60',purple_neon:'#bb82ef',red_championship:'#e57d6b',emerald_green:'#88d5ac'};
 function style(){
 if($('#dfc-z37-styles'))return;
 const e=document.createElement('style');e.id='dfc-z37-styles';e.textContent=`
 #dfc-z37-shortcuts{position:fixed!important;top:31dvh!important;right:max(3.5vw,env(safe-area-inset-right))!important;z-index:2147482001!important;flex-direction:column;align-items:stretch;gap:clamp(6px,2vh,14px)}
 body:has(#dfc-z37-shortcuts[data-dfc-z37-bound="1"]) #dominoLobbyModes > [data-dfc-z36-future]{display:none!important}
 #dfc-z37-shortcuts button{min-height:36px;min-width:clamp(82px,13vw,132px);font:800 clamp(11px,1.5vw,15px) system-ui;color:white;padding:8px 13px;border-radius:12px;border:2px solid #f0d089;box-shadow:0 4px 14px #0008;background:linear-gradient(120deg,#805416,#21162e);cursor:pointer;white-space:nowrap}
 #dfc-z37-shortcuts button[data-z37]{background:linear-gradient(90deg,#080d23f2 5%,#080d2366 75%),var(--z37-art) center 54%/cover no-repeat,#101a2e;text-align:left;text-shadow:0 1px 5px #000;min-height:44px}
 #dfc-z37-shortcuts button[data-z37="points"]{border-color:#64dfd1}
 #dfc-z37-screen{position:fixed;inset:0;z-index:2147483650;background:linear-gradient(180deg,#100a239e,#100a235e 35%,#100a23db),var(--z37-art) center/cover no-repeat,#08162d;color:#fff;display:flex;flex-direction:column;gap:12px;font:14px/1.4 system-ui;overflow-x:hidden;overflow-y:auto;overscroll-behavior-y:contain;touch-action:pan-y;box-sizing:border-box;padding:max(12px,env(safe-area-inset-top)) max(12px,3vw,env(safe-area-inset-right)) calc(12px + env(safe-area-inset-bottom)) max(12px,3vw,env(safe-area-inset-left))}
 .dfc-z37-header{display:flex;align-items:center;flex-wrap:wrap;gap:8px 14px}
 .dfc-z37-header h1{margin:0;font-size:clamp(20px,4vw,40px);line-height:1.15;text-shadow:0 2px 10px #000}
 #dfc-z37-screen *{box-sizing:border-box}
 #dfc-z37-screen button,#dfc-z37-screen select,#dfc-z37-screen input{font:inherit}
 #dfc-z37-screen button{cursor:pointer}
 #dfc-z37-content{flex:1 0 auto;min-height:0;width:min(100%,560px);display:flex;flex-direction:column;gap:8px}
 .dfc-z37-bar{display:flex;align-items:center;justify-content:space-between;gap:10px;min-height:40px}
 #dfc-z37-screen .dfc-z37-btn{min-height:44px;background:linear-gradient(155deg,#4b315d,#22182e 65%);color:#fff4dc;border:1px solid #e7b97794;border-radius:12px;padding:8px 15px;font-weight:750;box-shadow:inset 0 1px #ffdfa12c,0 4px 14px #0e061b7d}
 #dfc-z37-screen .dfc-z37-btn:disabled{opacity:.62;cursor:not-allowed}
 #dfc-z37-screen .dfc-z37-primary{background:linear-gradient(150deg,#ffe0a1,#cb8736);color:#211126;border-color:#ffedbe}
 #dfc-z37-screen button:focus-visible{outline:2px solid #ffda91;outline-offset:3px}
 .dfc-z37-card{display:grid;gap:10px;text-shadow:0 1px 6px #000}
 .dfc-z37-card .dfc-z37-bar{min-height:0;color:var(--accent,#e4ba60)}
 .dfc-z37-card p{margin:4px 0}
 .dfc-z37-title{font-size:clamp(20px,3vw,34px);font-weight:900}
 .dfc-z37-actions{display:flex;gap:8px;flex-wrap:wrap;margin-top:8px}
 .dfc-z37-dots{display:flex;flex-wrap:wrap;justify-content:center;gap:3px}
 .dfc-z37-dots button{width:28px;height:36px;border:0;border-radius:7px;background:transparent;padding:0}
 .dfc-z37-dots button::before{content:"";display:block;width:9px;height:9px;margin:auto;border-radius:99px;background:#b19bbd}
 .dfc-z37-dots button[aria-current=true]::before{background:#ffce79;width:19px}
 .dfc-z37-controls{display:flex;align-items:center;justify-content:space-between;flex-wrap:wrap;gap:8px}
 .dfc-z37-summary{padding:10px;background:#1c132bd1;border-radius:12px;margin:4px 0;color:#d9e6f4}
 #dfc-z37-screen[data-mode="points"]{touch-action:pan-x pan-y}
 .dfc-z37-points-carousel{display:flex;gap:12px;overflow-x:auto;scroll-snap-type:x mandatory;overscroll-behavior-x:contain;touch-action:pan-x pan-y;padding:5px 2px 12px}
 .dfc-z37-points-carousel>.dfc-z37-tile{flex:0 0 min(82%,360px);scroll-snap-align:start}
 .dfc-z37-points-nav{display:flex;gap:8px}
 #dominoTablePanel[data-dfc-points-viewer] :is(#mf110SpectatorSit,#dominoSpectatorPrev,#dominoSpectatorNext){display:none!important}
 #dfcPointsSpectatorJoin:not([hidden]){position:absolute;right:max(3%,env(safe-area-inset-right));bottom:6%;z-index:190;max-width:44%;color:#fff}
 #dfcPointsWaitingStatus:not([hidden]){position:absolute;inset:auto 0 16%;z-index:190;margin:auto;width:max-content;max-width:80%;padding:6px 12px;border-radius:9px;background:#102841;color:#fff;font:700 13px system-ui;text-align:center;pointer-events:none}
 #dominoSeats .domino-seat.empty[data-dfc-reserved-seat]{opacity:1!important}
 #dominoSeats .domino-seat[data-dfc-reserved-seat] > :not(.dfc-reserved-profile){visibility:hidden}
 #dominoSeats .dfc-reserved-profile{position:absolute;inset:0;display:grid;place-content:center;justify-items:center;gap:2px;z-index:1;max-width:100%;overflow:hidden;color:#fff;background:#102841;border:1px solid #d2bc79;border-radius:10px;font:700 clamp(10px,2.8vmin,15px)/1.12 system-ui;text-align:center}
 #dominoSeats .dfc-reserved-profile img{width:clamp(18px,6vmin,40px);aspect-ratio:1;object-fit:cover;border-radius:50%}
 #dominoSeats .dfc-reserved-profile b{max-width:100%;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
 #dominoSeats .dfc-reserved-profile small{color:#ffdf75}
 #dfcPointsSpectatorJoin{font-size:clamp(13px,3.4vmin,18px)}
 #dfcPointsSpectatorJoin button{font-size:inherit;background:#15345a;color:#fff;border:1px solid #d2bc79;border-radius:9px;padding:8px 12px}
 .dfc-z37-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(160px,1fr));gap:9px;margin-top:12px}
 .dfc-z37-tile{padding:16px;border:1px solid #e7b97769;border-radius:12px;background:#1c132bd1;color:white;text-align:left;min-height:80px}
 .dfc-z37-form{display:grid;grid-template-columns:repeat(auto-fit,minmax(180px,1fr));gap:12px;padding:12px;border:1px solid #607b9d;border-radius:15px}
 .dfc-z37-form label{display:flex;flex-direction:column;gap:5px;font-weight:650}
 .dfc-z37-form input,.dfc-z37-form select{width:100%;min-width:0;border:1px solid #8aa0ba;background:#102841;color:white;border-radius:8px;padding:9px}
 .dfc-z37-note{font-size:12px;color:#b6c8d9}
 #dominoTablePanel[data-z39-tournament] :is(.domino-inside-pot,#dfcZ16DiamondChip,#dfcLuxBalancePlus,#dfcLuxMesasBtn,#dfcZ16TableInfo){display:none!important}
 #dfcTournamentTableRanking{min-height:36px;padding:4px 8px;flex-shrink:0;border:1px solid #e3bd72;border-radius:9px;background:#112845;color:#fff0c6;font:700 clamp(10px,2.7vmin,14px) system-ui;cursor:pointer}
 #dfcTournamentPassRate{padding:5px 8px;flex-shrink:0;border-radius:9px;background:#112845;color:#fff0c6;font:700 clamp(10px,2.7vmin,14px) system-ui;white-space:nowrap}
 #dfcTournamentHandResult{box-sizing:border-box;width:min(92vw,430px);max-height:90dvh;overflow:auto;margin:auto;padding:clamp(16px,4vmin,26px);border:1px solid #d4b573;border-radius:20px;background:linear-gradient(155deg,#183a5e,#08172b 75%);color:#f3f7ff;font:15px/1.45 system-ui;text-align:center;box-shadow:0 16px 48px #030810ba}
 #dfcTournamentHandResult::backdrop{background:#050e20bb}
 #dfcTournamentHandResult h2{font-size:clamp(21px,5vmin,28px);color:#ffe1a1;margin:0}
 #dfcTournamentHandResult [data-avatar]{width:64px;height:64px;border-radius:50%;object-fit:cover;margin:0 auto 10px;border:2px solid #ffdf9b}
 #dfcTournamentHandResult [role="status"]:empty,#dfcTournamentHandResult [data-person]:empty{display:none}
 #dfcTournamentHandResult [data-time]{color:#ffe1a1;font-variant-numeric:tabular-nums}
 #dfcTournamentHandResult button{min-height:44px;padding:8px 20px;font:700 15px system-ui;background:linear-gradient(#ffebaf,#e9ab2d);color:#152035;border:0;border-radius:10px;cursor:pointer}
 #dfcTournamentHandResult button:disabled{opacity:.65;cursor:default}
 #dfcTournamentPacketButton,#dfcTournamentDiamondBalance{flex-shrink:0;padding:5px 8px;background:#112845;color:#fff0c6;border:1px solid #e3bd72;border-radius:9px;font:700 clamp(10px,2.7vmin,14px) system-ui}
 #dfcTournamentPacketButton{min-height:36px;cursor:pointer}
 #dfcTournamentPacketButton:disabled{opacity:.65;cursor:default}
 #dfcTournamentHandResult [data-packets],#dfcTournamentHandResult [data-purchased]{display:flex;justify-content:center;gap:8px;flex-wrap:wrap;margin:10px 0}
 #dfcTournamentHandResult [hidden]{display:none!important}
 #dfcTournamentHandResult .dfc-diamond-wallet{display:inline-grid;place-items:center;min-width:44px;min-height:44px;padding:6px;border-radius:9px;border:1px solid #81d6e9;background:linear-gradient(155deg,#295c82 47%,#164465 48%,#132b48 74%);color:#ddf7ff;box-shadow:inset 0 -3px #07172b80}
 #dfcTournamentHandResult .dfc-diamond-wallet[aria-pressed=true]{outline:2px solid #ffe1a1;outline-offset:2px}
 #dfcTournamentHandResult [data-quantity]{width:5em;padding:5px;color:#f3f7ff;border:1px solid #81d6e9;border-radius:7px;background:#112845;font:inherit}
 #dfcTournamentHandResult[data-flying]{overflow:visible}
 #dfcTournamentHandResult .dfc-packet-flight{position:fixed;left:0;top:0;pointer-events:none;font-size:18px;line-height:1;will-change:transform,opacity}
 #dfcTournamentRanking{box-sizing:border-box;width:min(94vw,540px);max-height:86vh;max-height:86dvh;margin:auto;padding:0;border:1px solid #8ebfe4;border-radius:20px;background:#0a1a32;color:#eff8ff;font:14px/1.4 system-ui;box-shadow:0 24px 80px #020916bb}
 #dfcTournamentRanking::backdrop{background:#050e20bd}
 #dfcTournamentRanking .dfc-ranking-layout{max-height:84vh;max-height:84dvh;display:flex;flex-direction:column;min-height:0}
 #dfcTournamentRanking header,#dfcTournamentRanking footer{display:flex;align-items:center;justify-content:space-between;gap:10px;padding:12px 16px;background:#112845}
 #dfcTournamentRanking footer[hidden],#dfcTournamentRanking [role="status"]:empty{display:none}
 #dfcTournamentRanking h2{margin:0;font-size:clamp(18px,5vw,26px);color:#ffdf9b}
 #dfcTournamentRanking button{min-height:44px;flex-shrink:0;padding:5px 10px;border:1px solid #7399b8;border-radius:10px;background:#1a3a5c;color:#f4faff;font:inherit;cursor:pointer}
 #dfcTournamentRanking button:focus-visible,#dfcTournamentRanking li:focus-visible{outline:2px solid #ffdf9b;outline-offset:-2px}
 #dfcTournamentRanking [role="status"]{margin:0;padding:8px 16px}
 #dfcTournamentRanking ul{margin:0;padding:0 8px;list-style:none;overflow:auto;overscroll-behavior:contain;touch-action:pan-y}
 #dfcTournamentRanking li{display:grid;grid-template-columns:minmax(40px,auto) 36px minmax(0,1fr) auto;gap:8px;align-items:center;padding:8px;margin:4px 0;border:1px solid transparent;border-radius:10px;background:#132842}
 #dfcTournamentRanking li[data-leader]{color:#ffe09b}
 #dfcTournamentRanking li[data-me]{border-color:#82d9ef;background:#163a58}
 #dfcTournamentRanking .dfc-ranking-avatar{width:36px;height:36px;display:grid;place-items:center;border-radius:50%;overflow:hidden;background:#275678;font-weight:800}
 #dfcTournamentRanking .dfc-ranking-avatar>*{grid-area:1/1}
 #dfcTournamentRanking .dfc-ranking-avatar img{width:100%;height:100%;object-fit:cover}
 #dfcTournamentRanking .dfc-ranking-name{overflow-wrap:anywhere}
 #dfcTournamentRanking small{display:block;color:#bcd3e8}
 #dfcTournamentRanking .dfc-ranking-balance{font-variant-numeric:tabular-nums;white-space:nowrap}
 #dfcTournamentRanking .dfc-ranking-unit{position:absolute;width:1px;height:1px;clip-path:inset(50%);overflow:hidden}
 #dfcTournamentRanking footer strong{display:block}
 #dfcPointsEntry{box-sizing:border-box;width:min(92vw,980px);max-height:90dvh;overflow:auto;margin:auto;padding:clamp(12px,2.4vmin,24px);border:2px solid #22c7ed;border-radius:18px;background:radial-gradient(ellipse at top,#143a67,#08152d 75%);color:#edf7ff;font:650 clamp(13px,2.6vmin,17px)/1.35 system-ui;box-shadow:0 0 28px #13b5f45c;text-align:center}
 #dfcPointsEntry::backdrop{background:#0312249c}
 #dfcPointsEntry h2{margin:0;color:#ffe292;font-size:clamp(21px,5vmin,36px)}
 #dfcPointsEntry p{margin:6px 0}
 #dfcPointsEntry dl{margin:0;text-align:left}
 #dfcPointsEntry dl div{display:flex;justify-content:space-between;gap:8px;padding:5px 8px;border-bottom:1px solid #5284a5}
 #dfcPointsEntry dd{margin:0;color:#ffe292;white-space:nowrap}
 #dfcPointsEntry .dfc-entry-total{border-radius:8px;background:linear-gradient(#ffebaf,#e9ab2d);color:#152035}
 #dfcPointsEntry .dfc-entry-total dd{color:inherit}
 #dfcPointsEntry .dfc-entry-grid{display:grid;grid-template-columns:1fr 1fr;gap:clamp(10px,2vw,22px);align-items:center;margin:10px 0}
 #dfcPointsEntry .dfc-entry-strip{display:grid;grid-template-columns:1fr 2fr 1fr;align-items:center;border:1px solid #21bddf;border-radius:12px;background:#0c2948;overflow:hidden}
 #dfcPointsEntry button{min-height:40px;font:inherit;color:#f5fbff;background:linear-gradient(#184c72,#0b233f);border:1px solid #78ceef;border-radius:10px;padding:5px 12px;cursor:pointer}
 #dfcPointsEntry .dfc-entry-strip button{border:0;border-radius:0}
 #dfcPointsEntry button:disabled{opacity:.55;cursor:default}
 #dfcPointsEntry output{color:#ffe292;font-variant-numeric:tabular-nums}
 #dfcPointsEntry .dfc-entry-actions{display:grid;grid-template-columns:2fr 1fr;gap:8px;margin-top:12px}
 #dfcPointsEntry [data-confirm]{background:linear-gradient(#ffebaf,#e9ab2d);border-color:#ffe292;color:#152035}
 @media (max-width:540px) and (orientation:portrait){#dfcPointsEntry .dfc-entry-grid{grid-template-columns:1fr}}
 .dfc-z37-tile .dfc-z37-btn{display:block;margin-inline:auto}
 @media (orientation:landscape){
   .dfc-z37-header{display:grid;grid-template-columns:minmax(84px,1fr) auto minmax(84px,1fr)}
   #dfc-z37-back{justify-self:start}
   .dfc-z37-header h1{text-align:center}
   #dfc-z37-content{width:min(100%,740px);margin-inline:auto}
   #dfc-z37-content > [role="status"],.dfc-z37-card,.dfc-z37-card .dfc-z37-bar{text-align:center;justify-content:center}
   .dfc-z37-actions{justify-content:center}
   .dfc-z37-controls{display:grid;grid-template-columns:1fr minmax(0,auto) 1fr}
   .dfc-z37-controls > button:first-child{justify-self:start}
   .dfc-z37-controls > button:last-child{justify-self:end}
   .dfc-z37-grid:has(> .dfc-z37-summary){justify-items:center}
 }
 @media (orientation:portrait){#dfc-z37-shortcuts{top:28dvh!important;right:8px!important}#dfc-z37-screen{padding:10px}}
 `;document.head.append(e);
 }
 function rpc(fn,args={}){const c=db();if(!c)return Promise.resolve({data:null,error:{message:'Supabase no disponible'}});return c.rpc(fn,args)}
 let pointIds=[];
 let tournamentRequest=false;
 let tournamentPoll=false;
 async function refresh(mode,screen){
   const isPoints=mode==='points';
   let result;
   try{
     const results=await Promise.all([
       isPoints?rpc('dfc_z37_points_catalog_terms'):loadTournamentCatalog(),
       isPoints?Promise.resolve().then(()=>rpc('dfc_z37_points_live_boards')).catch(()=>null):null
     ]);
     if(state.screen!==screen)return;
     result=results[0];
     pointIds=Array.isArray(results[1]?.data)?results[1].data.filter(row=>['waiting','playing'].includes(row.state)):[];
   }catch(error){
     result={error};
   }
   if(!screen || state.screen!==screen)return;
   state.catalogStatus=result.error || !Array.isArray(result.data)?'error':'ready';
   const items=state.catalogStatus==='ready'?result.data:[];
   if(isPoints){
     state.pointTables=items.map(row=>({...row.terms,id:row.id,name:row.name,terms:row.terms}));
     drawPoints();
   }else{
     const currentId=state.items[state.slide]?.id;
     state.items=items;
     const currentIndex=items.findIndex(item=>item.id===currentId);
     if(currentIndex>=0)state.slide=currentIndex;
     if(state.infoOpen||$('#dfcTournamentRanking')?.open)state.pendingSlide=true;
     else drawSlide();
   }
 }
 function catalogNotice(){
   if(state.catalogStatus==='loading')return '<p role="status">Consultando disponibilidad…</p>';
   if(state.catalogStatus==='error')return '<p role="status">No se pudo consultar el catálogo. Vuelve a abrir esta pantalla para reintentar.</p>';
   return '';
 }
 function home(){
   if(state.screen || $('#dominoTablePanel')?.classList.contains('active'))return false;
   const panel=$('#appView');
   if(!panel || panel.classList.contains('hidden'))return false;
   if($('#leaderPanel.active')||$('#leaderGatePanel.active')||$('#mfAdmin16_domino.active'))return false;
   return true;
 }
 function buttons(){
   let host=$('#dfc-z37-shortcuts');
   if(!host){host=document.createElement('div');host.id='dfc-z37-shortcuts';host.innerHTML='<button type="button" data-z37="tournament">Torneos</button><button type="button" data-z37="points">Por puntos</button>'; document.body.append(host);}
   if(host.parentElement!==document.body)document.body.append(host);
   ['position','top','right','z-index'].forEach(property=>host.style.removeProperty(property));
   if(host.dataset.dfcZ37Bound!=='1'){
     host.querySelectorAll('button[data-z37]').forEach(button=>{
       button.style.setProperty('--z37-art','url("'+artwork[button.dataset.z37]+'")');
       button.textContent=button.dataset.z37==='points'?'Por puntos':'Torneos';
     });
   }
   host.dataset.dfcZ37Bound='1';
   host.style.display=home()?'flex':'none';
 }
 let activeEscape;
 function cleanup(){if(activeEscape)window.removeEventListener('keydown',activeEscape);activeEscape=null;$('#dfcTournamentRanking')?.close();if(state.timer)clearInterval(state.timer);state.timer=null;state.screen?.remove();state.screen=null;state.infoOpen=false;state.pendingSlide=false;buttons()}
 function shell(title,mode){
  cleanup();const e=document.createElement('section');e.id='dfc-z37-screen';e.dataset.mode=mode;e.style.setProperty('--z37-art','url("'+artwork.tournament+'")');e.setAttribute('role','dialog');e.setAttribute('aria-modal','true');e.setAttribute('aria-label',title);
  e.innerHTML='<header class="dfc-z37-header"><button type="button" class="dfc-z37-btn" id="dfc-z37-back">← Volver</button><h1>'+esc(title)+'</h1></header><div id="dfc-z37-content"></div>';
  // Keep this vertical scroll surface outside the legacy game touch lock.
  e.addEventListener('touchmove',event=>event.stopPropagation(),{passive:true});
  e.addEventListener('scroll',()=>{state.lastInteraction=Date.now()},{passive:true});
  document.body.append(e);state.screen=e;$('#dfc-z37-back',e).addEventListener('click',cleanup);
  activeEscape=event=>{if(event.key==='Escape'&&!$('#dfcTournamentRanking')?.open)cleanup()};window.addEventListener('keydown',activeEscape);
  buttons();return $('#dfc-z37-content',e);
 }
 async function loadTournamentCatalog(){
  const result=await rpc('dfc_z39_tournament_catalog');
  // Keep the existing catalog available while the web and database are updated separately.
  if(result.error?.code==='PGRST202')return rpc('dfc_z37_public_tournaments');
  return result;
 }
 function tournamentFee(t){
  if(Number(t.entry_fc)>0)return t.entry_fc+' FC';
  if(Number(t.entry_diamonds)>0)return t.entry_diamonds+' diamantes';
  return 'Gratis';
 }
 function tournamentAction(t){
  if(t.refunded)return {label:t.paid_fc>0||t.paid_diamonds>0?'Inscripción devuelta':'Inscripción cerrada'};
  if(t.state==='cancelled')return {label:'Torneo cancelado'};
  if(t.participant_status==='champion')return {label:'Campeón'};
  if(t.participant_status==='eliminated')return {label:'Eliminado'};
  if(t.state==='running'&&t.participant_status==='playing'&&t.assigned_table_no)
    return {label:'Entrar a mi mesa',rpc:'dfc_z39_tournament_enter_table'};
  if(t.assigned_table_no)return {label:'Mesa '+t.assigned_table_no+' asignada'};
  if(t.checked_in)return {label:t.checkin_closed_at?'Esperando mesa':'Asistencia confirmada'};
  const now=Date.parse(t.server_now);
  if(t.registered){
   const canEnter=now>=Date.parse(t.starts_at)&&now<Date.parse(t.checkin_ends_at)&&!t.checkin_closed_at;
   if(canEnter)return {label:'Confirmar asistencia',rpc:'dfc_z39_tournament_checkin'};
   return {label:now>=Date.parse(t.checkin_ends_at)?'Plazo de entrada vencido':'Inscrito'};
  }
  const canRegister=t.state==='open'&&now<Date.parse(t.registration_closes_at);
  return {label:'Registrarse',rpc:canRegister?'dfc_z39_tournament_register':null};
 }
 async function updateTournamentEntry(button,t,action){
  if(tournamentRequest||!action.rpc)return;
  if(!t.registered&&!window.confirm('¿Confirmas la inscripción? '+tournamentFee(t)))return;
  const screen=state.screen;
  tournamentRequest=true;
  button.disabled=true;
  try{
   const entering=action.rpc==='dfc_z39_tournament_enter_table';
   if(entering&&typeof armAudioFromGesture==='function')armAudioFromGesture(false);
   const result=await rpc(action.rpc,{p_id:t.id});
   if(result.error)throw result.error;
   if(entering){
     if(state.screen===screen)await showAssignedTournamentTable(t,result.data);
     return;
   }
   await refresh('tournament',screen);
  }catch(error){
   if(state.screen===screen)window.alert(error.message||'No se pudo completar la solicitud');
  }finally{
   tournamentRequest=false;
   button.disabled=false;
  }
 }
 async function showAssignedTournamentTable(tournament,entry){
   const id=Number(entry?.table_id);
   const panel=$('#dominoTablePanel');
   const controls=$('.domino-live-top-controls',panel??document);
   if(!Number.isSafeInteger(id)||id<1||!panel||!controls)throw Error('No se pudo abrir tu mesa asignada.');
   cleanup();
   dominoCurrentTableId=id;
   dominoViewAway=false;
   window.dominoSpectatorMode=false;
   document.body.classList.remove('domino-spectating');
   dominoResetTableEffects();
   for(const overlay of ['dominoBuyinPanel','dominoLobbyPanel','dominoMenuPanel'])hide(overlay);
   $('#dfcTournamentTableRanking',controls)?.remove();
   $('#dfcTournamentPassRate',controls)?.remove();
   const passRate=document.createElement('span');
   passRate.id='dfcTournamentPassRate';
   passRate.textContent='💎 '+new Intl.NumberFormat('es-DO').format(tournament.diamond_pass_cost)+' por pase';
   passRate.setAttribute('aria-label',tournament.diamond_pass_cost+' diamantes del torneo por pase');
   const ranking=document.createElement('button');
   ranking.id='dfcTournamentTableRanking';
   ranking.type='button';
   ranking.textContent='Clasificación en vivo';
   ranking.onclick=()=>openTournamentRanking(tournament.id);
   controls.prepend(passRate,ranking);
   panel.setAttribute('data-z39-tournament','');
   show('dominoTablePanel');
   const review=watchTournamentHand(tournament.id,panel,id,controls,entry.diamonds);
   const observer=new MutationObserver(()=>{
     if(panel.classList.contains('active')&&dominoCurrentTableId===id)return;
     observer.disconnect();
     panel.removeAttribute('data-z39-tournament');
     passRate.remove();
     ranking.remove();
     review.stop();
     $('#dfcTournamentRanking')?.close();
   });
   observer.observe(panel,{attributes:true,attributeFilter:['class']});
   dominoSetSyncState('Mesa '+entry.table_no+' · '+entry.ready_players+'/'+entry.assigned_players+' jugadores · '+entry.diamonds+' diamantes del torneo','ok');
   dominoAcquireWakeLock().catch(()=>{});
   dominoForceLandscape().catch(()=>{});
   dominoStartPolling();
   const sync=await Promise.allSettled([dominoHeartbeat(true),dominoStartRealtime(),loadDominoState(true)]);
   if(sync.some(result=>result.status==='rejected')&&dominoCurrentTableId===id){
     dominoSetSyncState('Asiento confirmado. Reconectando mesa…','warn');
   }
 }
 function watchTournamentHand(tournamentId,panel,tableId,controls,initialDiamonds){
   const dialog=document.createElement('dialog');
   dialog.id='dfcTournamentHandResult';
   dialog.setAttribute('aria-labelledby','dfc-tournament-result-title');
   dialog.innerHTML='<img data-avatar alt="" hidden><h2 id="dfc-tournament-result-title"></h2><p data-person></p><p data-summary></p><p data-time></p><div class="dfc39-art dfc39-packets-photo" aria-hidden="true" hidden></div><div data-packets></div><label data-quantity-label hidden>Carteritas <input data-quantity type="number" step="1" inputmode="numeric"></label><p data-total></p><div data-purchased hidden></div><p role="status"></p><button type="button" data-confirm></button> <button type="button" data-back>Cerrar</button>';
   const title=$('h2',dialog),person=$('[data-person]',dialog),avatar=$('[data-avatar]',dialog);
   const summary=$('[data-summary]',dialog),timer=$('[data-time]',dialog);
   const status=$('[role="status"]',dialog),action=$('[data-confirm]',dialog),back=$('[data-back]',dialog);
   const packets=$('[data-packets]',dialog),quantity=$('[data-quantity]',dialog),quantityLabel=$('[data-quantity-label]',dialog);
   const total=$('[data-total]',dialog),purchased=$('[data-purchased]',dialog);
   const packetsPhoto=$('.dfc39-packets-photo',dialog);
   const number=new Intl.NumberFormat('es-DO');
   const reasons={
     limit:'Agotaste tus recompras.',
     minimum:'Las carteritas que quedaban no alcanzaban para cubrir el mínimo.',
     expired:'Venció el plazo de recompra.',
   };
   const balance=document.createElement('span'),buy=document.createElement('button');
   balance.id='dfcTournamentDiamondBalance';
   buy.id='dfcTournamentPacketButton';buy.type='button';buy.disabled=true;
   buy.textContent='Recomprar diamantes';
   const showBalance=value=>{
     if(value==null)return;
     balance.textContent='💎 '+number.format(value);
     balance.setAttribute('aria-label','Saldo de la mesa: '+number.format(value)+' diamantes del torneo');
   };
   showBalance(initialDiamonds);
   controls.prepend(balance,buy);
   let poll,stopped=false,buying=false,manual=false,view=null,selectionKey='',request;
   const active=()=>!stopped&&panel.classList.contains('active')&&dominoCurrentTableId===tableId;
   const stop=()=>{stopped=true;clearTimeout(poll);dialog.remove();buy.remove();balance.remove()};
   const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
   const close=()=>{manual=false;dialog.close();status.textContent='';selectionKey=''};
   dialog.addEventListener('cancel',event=>{
     event.preventDefault();
     if(manual&&!buying)close();
   });
   avatar.addEventListener('error',()=>{avatar.hidden=true});
   back.onclick=close;
   document.body.append(dialog);

   function updateButton(data){
     buy.disabled=!data?.can_rebuy||buying;
     const left=data?.rebuys_left;
     buy.textContent=left===0?'Recompras agotadas':left==null?'Recomprar diamantes':'Recomprar · '+number.format(left);
   }

   function open(){
     $('#dfcTournamentRanking')?.close();
     if(!dialog.open)dialog.showModal();
   }

   function updateSelection(){
     const count=quantity.valueAsNumber;
     const valid=quantity.checkValidity()&&Number.isInteger(count)&&view?.can_rebuy;
     total.textContent=valid
       ?number.format(count*view.rebuy_price)+' FlashCoin · '+number.format(count*view.rebuy_diamonds)+' diamantes'
       :'Elige entre '+quantity.min+' y '+quantity.max+' carteritas.';
     for(const card of packets.children)card.setAttribute('aria-pressed',String(Number(card.dataset.count)<=count));
     action.disabled=!valid||buying;
   }

   function selectPackets(data){
     const key=[data.hand_id,data.packets_needed,data.rebuys_left].join(':');
     if(key===selectionKey)return;
     selectionKey=key;
     quantity.min=String(data.packets_needed);
     quantity.max=String(data.rebuys_left);
     quantity.value=quantity.min;
     const cards=[];
     for(let count=1;count<=Math.min(8,Number(data.rebuys_left));count++){
       const card=document.createElement('button');
       card.type='button';card.className='dfc-diamond-wallet';card.dataset.count=String(count);
       card.textContent='💎 '+count;
       card.setAttribute('aria-label',count===1?'Elegir 1 carterita':'Elegir '+count+' carteritas');
       card.disabled=count<Number(quantity.min);
       card.onclick=()=>{
         quantity.value=String(count);
         updateSelection();
       };
       cards.push(card);
     }
     packets.replaceChildren(...cards);
   }

   function exitTournament(){
     stop();
     dominoStopPolling();
     void dominoStopRealtime();
     void dominoReleaseWakeLock();
     window.DFC_Z15?.onExit();
     dominoCurrentTableId=null;dominoViewAway=false;
     dominoResetTableEffects();dominoReleaseLandscape();
     for(const overlay of ['dominoTablePanel','dominoMenuPanel','dominoExitConfirmPanel','dominoLobbyPanel'])hide(overlay);
     void Promise.resolve(loadMe()).then(()=>renderMe()).catch(()=>{});
   }

   function display(data){
     view=data;
     updateButton(data);
     showBalance(data?.diamonds);
     if(!data){if(dialog.open)close();return}
     const eliminated=data.status==='eliminated',timed=data.status==='rebuy_window',tie=data.reason==='tiebreak';
     if(!eliminated&&!timed&&(!manual||!data.can_rebuy)){
       if(dialog.open)close();
       return;
     }
     title.textContent=eliminated?'Eliminado del torneo':tie?'Desempate pendiente':'Carteritas de diamantes';
     person.textContent=eliminated?data.player_name??'':'';
     if(eliminated&&/^https?:\/\//i.test(data.avatar_url??'')&&avatar.getAttribute('src')!==data.avatar_url){
       avatar.referrerPolicy='no-referrer';avatar.src=data.avatar_url;avatar.hidden=false;
     }
     const seconds=Math.max(0,Math.ceil((Date.parse(data.deadline)-Date.parse(data.server_now))/1000))||0;
     summary.textContent=eliminated?(reasons[data.reason]||'Tu saldo quedó por debajo del mínimo del torneo.'):
       tie?'Empataste en diamantes y en puntos de fichas.':
       number.format(data.diamonds)+' diamantes · Mínimo '+number.format(data.minimum);
     timer.textContent=!timed||tie?'':data.purchase_pending?'Compra confirmada. Esperando los diamantes…':
       seconds?seconds+' s · '+number.format(data.rebuys_left)+' disponibles':'Procesando el cierre…';
     action.textContent=eliminated?'Confirmar y cerrar':'Confirmar compra';
     action.hidden=!eliminated&&!data.can_rebuy;
     action.onclick=eliminated?exitTournament:confirm;
     back.hidden=!manual||eliminated||timed;
     packets.hidden=quantityLabel.hidden=total.hidden=!data.can_rebuy;
     purchased.hidden=true;
     packetsPhoto.hidden=!data.can_rebuy||!document.documentElement.classList.contains('dfc39-electric');
     if(eliminated){status.textContent='';action.disabled=false}
     if(data.can_rebuy){
       selectPackets(data);
       updateSelection();
     }
     open();
   }

   async function animatePurchase(order){
     if(!active())return;
     title.textContent='Carteritas compradas';
     summary.textContent='+'+number.format(order.diamonds)+' diamantes del torneo';
     timer.textContent='';
     action.hidden=back.hidden=packets.hidden=quantityLabel.hidden=total.hidden=true;
     const cards=[];
     for(let i=0;i<Math.min(order.packets,8);i++){
       const card=document.createElement('span');
       card.className='dfc-diamond-wallet';card.textContent='💎';
       card.setAttribute('aria-hidden','true');cards.push(card);
     }
     purchased.replaceChildren(...cards);
     packetsPhoto.hidden=true;
     if(order.packets>cards.length){
       const count=document.createElement('strong');
       count.textContent=number.format(order.packets)+' carteritas';purchased.append(count);
     }
     purchased.hidden=false;
     open();
     await wait(2000);
     if(!active())return;
     const target=balance.getBoundingClientRect();
     const layer=[];
     dialog.setAttribute('data-flying','');
     document.dispatchEvent(new Event('dfc:flashcoin:explode'));
     if(!window.matchMedia?.('(prefers-reduced-motion: reduce)').matches&&target.width){
       const amount=Math.min(32,cards.length*8);
       for(let i=0;i<amount;i++){
         const start=cards[i%cards.length].getBoundingClientRect();
         const x=start.left+start.width/2,y=start.top+start.height/2;
         const angle=i*Math.PI*2/8,radius=24+(i%3)*7;
         const diamond=document.createElement('span');
         diamond.className='dfc-packet-flight';diamond.textContent='💎';diamond.setAttribute('aria-hidden','true');
         dialog.append(diamond);layer.push(diamond);
         diamond.animate?.([
           {transform:'translate('+x+'px,'+y+'px) scale(.3)',opacity:0},
           {offset:.26,transform:'translate('+(x+Math.cos(angle)*radius)+'px,'+(y+Math.sin(angle)*radius)+'px)',opacity:1},
           {transform:'translate('+(target.left+target.width/2)+'px,'+(target.top+target.height/2)+'px) scale(.2)',opacity:0}
         ],{duration:650,easing:'ease-in-out',fill:'forwards'});
       }
     }
     purchased.hidden=true;
     await wait(650);
     layer.forEach(element=>element.remove());
     dialog.removeAttribute('data-flying');
   }

   async function confirm(){
     if(!active()||buying||action.disabled||!view?.can_rebuy)return;
     const count=quantity.valueAsNumber;
     if(!request||request.hand!==view.hand_id||request.count!==count)
       request={id:crypto.randomUUID(),hand:view.hand_id,count};
     buying=true;action.disabled=back.disabled=true;updateButton(view);
     action.textContent='Confirmando…';status.textContent='';
     let confirmed=false;
     try{
       const result=await rpc('dfc_z39_tournament_buy_packets',{
         p_id:tournamentId,p_hand_id:request.hand,p_packets:request.count,p_request:request.id
       });
       if(result.error)throw result.error;
       confirmed=true;
       request=null;
       if(!active())return;
       if(!result.data.credited_at)await animatePurchase(result.data);
       if(!active())return;
       const claim=await rpc('dfc_z39_tournament_claim_packets',{p_id:tournamentId,p_request:result.data.id});
       if(claim.error)throw claim.error;
       showBalance(claim.data);
       if(view)view={...view,can_rebuy:false,rebuys_left:result.data.rebuys_left};
       close();
       if(claim.data!=null)dominoShowToast('Diamantes acreditados');
     }catch(error){
       if(active()&&confirmed){
         close();
         dominoShowToast('Compra confirmada. El saldo se actualizará.');
       }else if(active()){
         if(error.code)request=null;
         status.textContent=error.message||'No se pudo confirmar la compra. Intenta de nuevo.';
       }
     }finally{
       buying=false;back.disabled=false;updateButton(view);
     }
   }

   buy.onclick=()=>{
     if(!view?.can_rebuy||buying)return;
     manual=true;
     display(view);
   };
   quantity.oninput=updateSelection;
   async function refresh(){
     if(!active()){stop();return}
     try{
       const {data,error}=await rpc('dfc_z39_tournament_player_status',{p_id:tournamentId});
       if(!error&&active()&&!buying)display(data);
     }catch{}
     if(active())poll=setTimeout(refresh,750);
   }
   void refresh();
   return {stop};
 }
 function drawSlide(){
  const host=$('#dfc-z37-content');if(!host)return;
  const slides=state.items.length?state.items:previewStyles;
  state.slide=(state.slide+slides.length)%slides.length;
  const t=slides[state.slide],accent=Object.hasOwn(accents,t.artwork_key)?accents[t.artwork_key]:accents.gold_blue;
  const action=tournamentAction(t);
  const tableStatus=t.assigned_table_no?'<p class="dfc-z37-note">Mesa '+esc(t.assigned_table_no)+' · '+esc(t.assigned_table_players)+' jugadores asignados</p>':'';
  const rankingButton=t.state==='running'&&['playing','rebuy_window'].includes(t.participant_status)
    ?'<button type="button" class="dfc-z37-btn" data-z37-action="ranking">Clasificación en vivo</button>':'';
  host.innerHTML=catalogNotice()+'<article class="dfc-z37-card" style="--accent:'+accent+'">'+
   '<div class="dfc39-art dfc39-trophy" aria-hidden="true"></div>'+
   '<div class="dfc-z37-bar"><b>'+esc(t.state)+'</b></div>'+
   '<div><div class="dfc-z37-title">'+esc(t.name)+'</div><p>'+esc(t.description)+'</p></div>'+
   '<div><div class="dfc-z37-summary">'+(t.preview?'Inscripciones aún cerradas':(t.state==='scheduled'?'Programado · ':'')+'Inscripción: '+esc(tournamentFee(t))+' · Inscritos: '+esc(t.registered_count||0)+' · Inicio: '+esc(t.starts_at?new Date(t.starts_at).toLocaleString('es-DO',{timeZone:'America/Santo_Domingo',dateStyle:'short',timeStyle:'short'}):'Pendiente'))+'</div>'+
   '<div class="dfc-z37-actions"><button class="dfc-z37-btn dfc-z37-primary" data-z37-action="join"'+(action.rpc?'':' disabled')+'>'+esc(action.label)+'</button><button class="dfc-z37-btn" data-z37-action="info">Ver información</button>'+rankingButton+'</div>'+tableStatus+(t.state==='scheduled'?'<p class="dfc-z37-note">Entrada aún no disponible.</p>':'')+'</div></article>'+
   '<div class="dfc-z37-controls"><button class="dfc-z37-btn" data-z37-nav="-1">❮ Anterior</button><div class="dfc-z37-dots">'+slides.map((_,i)=>'<button aria-label="Torneo '+(i+1)+'" aria-current="'+(i===state.slide)+'" data-z37-nav="'+(i-state.slide)+'"></button>').join('')+'</div><button class="dfc-z37-btn" data-z37-nav="1">Siguiente ❯</button></div>';
  host.querySelectorAll('[data-z37-nav]').forEach(b=>b.onclick=()=>{state.lastInteraction=Date.now();if(!state.infoOpen){state.slide+=Number(b.dataset.z37Nav);drawSlide()}});
  let start=null;
  host.ontouchstart=ev=>{start=ev.touches.length===1?ev.touches[0]:null;state.lastInteraction=Date.now()};
  host.ontouchcancel=()=>{start=null};
  host.ontouchend=ev=>{if(!start)return;const end=ev.changedTouches[0];const distance=end.clientX-start.clientX;const vertical=end.clientY-start.clientY;start=null;
    if(Math.abs(distance)>45 && Math.abs(distance)>Math.abs(vertical) && !state.infoOpen){state.slide+=distance<0?1:-1;state.lastInteraction=Date.now();drawSlide()}
  };
  const join=host.querySelector('[data-z37-action=join]');
  if(action.rpc)join.onclick=()=>void updateTournamentEntry(join,t,action);
  host.querySelector('[data-z37-action=info]').onclick=()=>info(t);
  const ranking=host.querySelector('[data-z37-action=ranking]');
  if(ranking)ranking.onclick=()=>openTournamentRanking(t.id);
 }
 function openTournamentRanking(tournamentId){
   if(!tournamentId||$('#dfcTournamentRanking'))return;
   style();
   const dialog=document.createElement('dialog');
   dialog.id='dfcTournamentRanking';
   dialog.setAttribute('aria-labelledby','dfc-ranking-title');
   dialog.innerHTML='<div class="dfc-ranking-layout"><header><h2 id="dfc-ranking-title">Clasificación en vivo</h2><button type="button" data-close autofocus>Cerrar</button></header><p role="status">Cargando clasificación…</p><ul aria-label="Puestos por diamantes del torneo"></ul><footer hidden><div>Tu puesto actual<strong data-position></strong></div><button type="button" data-jump>Ver mi posición</button></footer></div>';
   const list=$('ul',dialog),status=$('[role="status"]',dialog),footer=$('footer',dialog);
   const numbers=new Intl.NumberFormat('es-DO');
   let busy=false;
   let accessEnded=false;
   let previous='';
   let timeout;
   dialog.addEventListener('touchmove',event=>event.stopPropagation(),{passive:true});
   $('[data-close]',dialog).onclick=()=>dialog.close();
   $('[data-jump]',dialog).onclick=()=>{
     const player=$('[data-me]',list);
     player?.focus({preventScroll:true});
     player?.scrollIntoView({block:'nearest'});
   };
   const schedule=()=>{if(dialog.open&&!accessEnded)timeout=setTimeout(refreshRanking,2000)};
   async function refreshRanking(){
     if(!dialog.open||busy)return;
     if(document.hidden){schedule();return;}
     busy=true;
     try{
       const {data,error}=await rpc('dfc_z39_tournament_leaderboard',{p_id:tournamentId});
       if(!dialog.open)return;
       if(error||!Array.isArray(data)){
         if(error?.code==='42501'){
           accessEnded=true;
           list.replaceChildren();footer.hidden=true;
           status.textContent='La clasificación en vivo ya no está disponible para este torneo.';
           return;
         }
         throw error;
       }
       status.textContent=data.length?'':'Todavía no hay jugadores en la clasificación.';
       const signature=JSON.stringify(data);
       if(signature!==previous){
         previous=signature;
         const focusedOnPlayer=document.activeElement?.hasAttribute('data-me');
         const scroll=list.scrollTop;
         const rows=data.map((player)=>{
           const row=document.createElement('li');
           row.toggleAttribute('data-me',player.is_me);
           row.toggleAttribute('data-leader',Number(player.position)===1);
           if(player.is_me)row.tabIndex=-1;
           row.innerHTML='<strong>'+esc(numbers.format(player.position))+'.º</strong><span class="dfc-ranking-avatar" aria-hidden="true">'+esc(player.player_name.slice(0,1).toUpperCase())+'</span><span class="dfc-ranking-name"><b>'+esc(player.player_name)+'</b><small>'+[Number(player.position)===1?'Líder actual':'',player.is_me?'Tú':''].filter(Boolean).join(' · ')+'</small></span><strong class="dfc-ranking-balance"><span aria-hidden="true">💎</span> '+esc(numbers.format(player.diamonds))+'<span class="dfc-ranking-unit"> diamantes</span></strong>';
           if(/^https?:\/\//i.test(player.avatar_url??'')){
             const avatar=new Image();
             avatar.alt='';avatar.loading='lazy';avatar.referrerPolicy='no-referrer';
             const frame=$('.dfc-ranking-avatar',row);
             const initial=document.createElement('span');
             initial.textContent=frame.textContent;
             avatar.addEventListener('load',()=>{initial.hidden=true},{once:true});
             avatar.addEventListener('error',()=>avatar.remove(),{once:true});
             frame.replaceChildren(avatar,initial);
             avatar.src=player.avatar_url;
           }
           return row;
         });
         list.replaceChildren(...rows);
         list.scrollTop=scroll;
         if(focusedOnPlayer)$('[data-me]',list)?.focus({preventScroll:true});
         const me=data.find(player=>player.is_me);
         footer.hidden=!me;
         if(me)$('[data-position]',footer).textContent=numbers.format(me.position)+'.º · '+numbers.format(me.diamonds)+' diamantes';
       }
     }catch{
       if(dialog.open)status.textContent='No se pudo actualizar. Reintentando…';
     }finally{
       busy=false;
       schedule();
     }
   }
   dialog.addEventListener('close',()=>{
     clearTimeout(timeout);
     dialog.remove();
     if(state.screen?.dataset.mode==='tournament'&&state.pendingSlide&&!state.infoOpen){
       state.pendingSlide=false;
       drawSlide();
       $('[data-z37-action=ranking]',state.screen)?.focus();
     }
   },{once:true});
   document.body.append(dialog);
   dialog.showModal();
   void refreshRanking();
 }
 function info(t){
  if(state.infoOpen)return;
  state.lastInteraction=Date.now();
  state.infoOpen=true;const v=document.createElement('div');v.className='dfc-z37-summary';
  v.innerHTML='<h3>'+esc(t.name)+'</h3><p>'+esc(t.description)+'</p>'+(t.preview?'<p>La fecha, el aporte y los premios aparecerán cuando se publique un torneo.</p>':'<p>Inicio: '+esc(t.starts_at)+'</p><p>Inscripción: '+esc(tournamentFee(t))+' · Diamantes iniciales: '+esc(t.diamond_initial)+'</p><p>Por pase: '+esc(t.diamond_pass_cost)+' · Mínimo: '+esc(t.diamond_minimum)+'</p><p>Carterita: '+esc(t.rebuy_fc)+' FC / '+esc(t.rebuy_diamonds)+' diamantes</p>'+(t.rebuy_max?'<p>Mínimo por compra: '+esc(t.rebuy_min_packets)+' · Máximo por jugador: '+esc(t.rebuy_max)+'</p>':'')+'<p>Puestos premiados: '+esc(t.paid_places)+'</p>')+(t.checkin_minutes?'<p>Minutos para entrar: '+esc(t.checkin_minutes)+' min.</p>':'')+'<button class="dfc-z37-btn">Cerrar información</button>';
  $('#dfc-z37-content').append(v);v.querySelector('button').onclick=()=>{v.remove();state.infoOpen=false;state.lastInteraction=Date.now();if(state.pendingSlide){state.pendingSlide=false;drawSlide()}};
 }


 let joiningTrial=false;
 const pendingSeatRequests=new Map();
 function seatRequest(key){
   let request=pendingSeatRequests.get(key);
   if(!request){
     try{request=sessionStorage.getItem(key);}catch{}
   }
   request ||= crypto.randomUUID();
   pendingSeatRequests.set(key,request);
   try{sessionStorage.setItem(key,request);}catch{}
   return request;
 }
 function forgetSeatRequest(key){
   if(!key)return;
   pendingSeatRequests.delete(key);
   try{sessionStorage.removeItem(key);}catch{}
 }
 function promptPointsFunding(config,quote,confirm){
   const terms=config.terms;
   const units=value=>Math.round(Number(value)*1000);
   const format=new Intl.NumberFormat('es-DO',{minimumFractionDigits:2,maximumFractionDigits:3});
   const fc=value=>format.format(value/1000)+' FC';
   const entry=units(terms.entry_fc);
   const minimum=units(quote.minimum_fc);
   const wallet=units(quote.wallet_fc);
   const maximum=Math.min(10000000,wallet-entry);
   let extra=minimum;
   let busy=false;
   let error='';
   let staleEntry=null;
   const dialog=document.createElement('dialog');
   dialog.id='dfcPointsEntry';
   dialog.setAttribute('aria-labelledby','dfcPointsEntryTitle');
   dialog.innerHTML=`<h2 id="dfcPointsEntryTitle">Nuevo aporte</h2>
     <p>${esc(config.name)} · ${esc(terms.players)} jugadores · Meta de ${esc(terms.target_points)} puntos</p>
     <div class="dfc-entry-grid"><dl>
       <div><dt>Aporte de la partida</dt><dd>${fc(entry)}</dd></div>
       <div><dt>Recarga al saldo de mesa</dt><dd data-recharge></dd></div>
       <div class="dfc-entry-total"><dt>Total a descontar</dt><dd data-total></dd></div>
       <div><dt>Diamantes</dt><dd>${esc(terms.entry_diamonds)}</dd></div>
     </dl><div><strong>Agregar al saldo de mesa</strong>
       <p>Mínimo de mesa · ${fc(minimum)}</p>
       <div class="dfc-entry-strip">
         <button type="button" data-minus aria-label="Reducir recarga">−</button><output></output>
         <button type="button" data-plus aria-label="Aumentar recarga">+</button>
       </div>
       <p>Saldo personal disponible · ${fc(wallet)}</p>
     </div></div>
     <p>${units(terms.pass_fee_fc)>0?fc(units(terms.pass_fee_fc))+' por pase':'Pase normal'} · Comisión ${esc(terms.admin_pct)} % FC / ${esc(terms.diamond_admin_pct)} % diamantes</p>
     ${config.admission?'<p>El aporte se descuenta al incorporarte. Puedes cancelar la solicitud mientras esperas.</p>':''}
     <p role="status"></p>
     <div class="dfc-entry-actions"><button type="button" data-confirm>${config.admission?'Confirmar solicitud':'Confirmar y sentarme'}</button>
       <button type="button" data-close-entry>Cerrar</button></div>`;
   const minus=$('[data-minus]',dialog),plus=$('[data-plus]',dialog);
   const submit=$('[data-confirm]',dialog),close=$('[data-close-entry]',dialog);
   const status=$('[role="status"]',dialog);
   function render(){
     $('[data-recharge]',dialog).textContent=$('output',dialog).textContent=fc(extra);
     $('[data-total]',dialog).textContent=fc(entry+extra);
     minus.disabled=busy||extra<=minimum;
     plus.disabled=busy||extra>=maximum;
     submit.disabled=busy||extra>maximum;
     close.disabled=busy;
     status.textContent=error||(busy?'Confirmando asiento…':extra>maximum?'Te faltan '+fc(extra-maximum)+' en tu saldo personal.':'');
   }
   function adjust(change){
     extra=Math.max(minimum,Math.min(maximum,extra+change));
     error='';
     render();
   }
   return new Promise((resolve,reject)=>{
     minus.onclick=()=>adjust(-100);
     plus.onclick=()=>adjust(100);
     dialog.addEventListener('cancel',event=>event.preventDefault());
     close.onclick=()=>{
       dialog.close();dialog.remove();
       if(staleEntry)reject(staleEntry);
       else resolve(null);
     };
     submit.onclick=async()=>{
       busy=true;error='';staleEntry=null;render();
       try{
         const result=await confirm(extra/1000);
         dialog.close();dialog.remove();resolve(result);
       }catch(reason){
         if(['DF001','DF002'].includes(reason?.code))staleEntry=reason;
         error=reason?.message||'No se pudo confirmar el asiento.';
         busy=false;render();
       }
     };
     render();
     document.body.append(dialog);
     try{dialog.showModal();}
     catch(reason){dialog.remove();reject(reason);}
   });
 }
 function isWatchingTable(tableId){
   return window.dominoSpectatorMode&&typeof dominoCurrentTableId!=='undefined'&&
     Number(dominoCurrentTableId)===Number(tableId);
 }
 async function joinPoints(button,config,viewedTable,{fromCatalog=false}={}){
   if(joiningTrial)return;
   const screen=state.screen;
   const status=button.nextElementSibling;
   joiningTrial=true;
   button.disabled=true;
   status.textContent='Consultando el saldo mínimo…';
   let requestKey;
   const checkWatchedTable=()=>{
     if(viewedTable&&!fromCatalog&&!isWatchingTable(viewedTable))throw new Error('Cambiaste de mesa. Toca Sentarme en la mesa que quieres jugar.');
   };
   const openReservedTable=async data=>{
     if(state.screen!==screen)return;
     if(!await window.enterDominoSpectatorTable?.(viewedTable)){
       status.textContent+=' Puedes recuperar tu reserva desde «Ver mesa».';
       return;
     }
     if(state.screen!==screen)return;
     syncSpectator(data,viewedTable);
     cleanup();
   };
   try{
     checkWatchedTable();
     const client=db();
     if(!client)throw new Error('Espera a que cargue tu sesión y vuelve a intentar.');
     const {data:{session},error:sessionError}=await client.auth.getSession();
     if(sessionError)throw sessionError;
     if(!session)throw new Error('Inicia sesión para sentarte.');
     let live;
     if(fromCatalog){
       const {data,error}=await client.rpc('dfc_points_scoreboard_victory',{p_table_id:viewedTable});
       if(error)throw error;
       if(state.screen!==screen)return;
       if(!data||data.config_id!==config.id)throw new Error('Esta mesa cambió. Actualiza el listado y vuelve a elegirla.');
       live=data;
       if(Number(live.capacity)!==4||!live.allow_short_start){
         viewedTable=null;
       }else if(['pending','seated'].includes(live.spectator_request?.status)){
         status.textContent=live.spectator_request.status==='pending'
           ?seatMessage(live.spectator_request.timing):'Tu asiento está confirmado.';
         await openReservedTable(live);
         return;
       }else if(live.state==='playing'){
         if(live.spectator_admission!=='next_match'||!live.spectator_terms){
           throw new Error('Esta mesa no tiene un puesto libre para reservar.');
         }
         config={...config,name:live.table_name,terms:live.spectator_terms,admission:'next_match'};
       }else if(live.state==='waiting'&&live.can_join){
         config={...config,name:live.table_name,terms:live.entry_terms};
       }else{
         throw new Error('La mesa está cerrando la partida. Vuelve a intentar en esa mesa.');
       }
     }
     const terms=config.terms;
     if(!terms)throw new Error('Vuelve a abrir la mesa para consultar las condiciones.');
     requestKey='dfc-points-seat:'+session.user.id+':'+config.id+':'+(viewedTable||'next');
     const {data:quote,error:quoteError}=await client.rpc('dfc_z37_points_funding_quote',{p_config:config.id});
     if(quoteError)throw quoteError;
     if(!quote)throw new Error('La mesa ya no está disponible.');
     if(state.screen!==screen)return;
     checkWatchedTable();
     status.textContent='';
     const data=await promptPointsFunding(config,quote,async passBalance=>{
       if(state.screen!==screen)throw new Error('Vuelve a abrir la mesa para confirmar el asiento.');
       checkWatchedTable();
       const args={p_request:seatRequest(requestKey),p_terms:terms,
         p_table:viewedTable||null,p_pass_balance:passBalance};
       const {data:seat,error}=config.admission
         ?await client.rpc('dfc_points_request_spectator_seat',args)
         :await client.rpc('dfc_z37_points_join_with_balance',{...args,p_config:config.id});
       if(error){
         if(['DF001','DF002','DF005'].includes(error.code))forgetSeatRequest(requestKey);
         throw error;
       }
       if(!['waiting','playing','settled','pending','seated'].includes(seat?.state)||!seat.table_id){
         throw new Error('La mesa todavía no está disponible.');
       }
       return seat;
     });
     if(!data)return;
     if(state.screen!==screen||(viewedTable&&!fromCatalog&&!isWatchingTable(viewedTable)))return;
     if(data.state==='pending'){
       forgetSeatRequest(requestKey);
       status.textContent=seatMessage(data.timing);
       if(fromCatalog)await openReservedTable({...live,spectator_request:{status:'pending',timing:data.timing}});
       return;
     }
     if(state.screen!==screen)return;
     await window.openDominoLobby();
     if(state.screen!==screen||(viewedTable&&!fromCatalog&&!isWatchingTable(viewedTable)))return;
     const resume=$('#dominoResumeTableBtn');
     if(typeof resume?.onclick!=='function')throw new Error('Vuelve a tocar Abrir partida para recuperar tu asiento.');
     await resume.onclick();
     forgetSeatRequest(requestKey);
     const tableInfo=$('#dfcZ16TableInfo');
     if(tableInfo){
       let tableId=$('#dfc-z37-trial-table-id',tableInfo);
       if(!tableId){
         tableId=document.createElement('div');
         tableId.id='dfc-z37-trial-table-id';
         tableInfo.append(tableId);
       }
       tableId.textContent='ID de mesa: '+data.table_id;
       const panel=$('#dominoTablePanel');
       if(panel){
         const observer=new MutationObserver(()=>{
           if(panel.classList.contains('active'))return;
           observer.disconnect();
           tableId.remove();
         });
         observer.observe(panel,{attributes:true,attributeFilter:['class']});
       }
     }
     if(state.screen===screen)cleanup();
   }catch(error){
     status.textContent=error?.message||'No se pudo entrar a la mesa.';
     if(error?.code==='DF004'){
       status.textContent+=' Puedes usar «Ver mesa» para mirar las partidas disponibles.';
       if(window.dominoSpectatorMode)status.textContent=error.message;
     }
     if(['DF001','DF002','DF005'].includes(error?.code))forgetSeatRequest(requestKey);
     if(error?.code==='DF002'&&viewedTable){
       status.textContent=fromCatalog?'La mesa cambió de estado. Vuelve a abrir el listado y comprueba el puesto.':
         'La disponibilidad cambió. Puedes seguir viendo la mesa y volver a intentar cuando se habilite un puesto.';
     }
     if(error?.code==='DF001'&&screen&&state.screen===screen){
       await refresh('points',screen);
       if(state.screen===screen){
         const notice=document.createElement('p');
         notice.setAttribute('role','status');
         notice.textContent='Cambiaron las condiciones. Revísalas y vuelve a confirmar.';
         $('#dfc-z37-content')?.prepend(notice);
       }
     }
   }finally{
     joiningTrial=false;
     button.disabled=false;
   }
 }
 function pointIdControls(boards,primaryBoard,config){
   return boards.map(row=>'<p>ID de mesa <code style="user-select:all;-webkit-user-select:all">'+esc(row.table_id)+'</code> '+
     '<button type="button" class="dfc-z37-btn" data-copy-table-id="'+esc(row.table_id)+'">Copiar ID</button>'+
     (row.state==='playing'&&row!==primaryBoard?' <button type="button" class="dfc-z37-btn" data-z37-watch="'+esc(row.table_id)+'">Ver mesa #'+esc(row.table_id)+'</button>':'')+
     (row.state==='playing'&&row!==primaryBoard&&Number(config.players)===4?' <button type="button" class="dfc-z37-btn" data-z37-point-config="'+esc(config.id)+'" data-seat-table="'+esc(row.table_id)+'">Sentarse #'+esc(row.table_id)+'</button><span role="status"></span>':'')+
     '</p>').join('');
 }
 function drawPoints(){
  const e=$('#dfc-z37-content');
  const tiles=state.pointTables.map(t=>{
    const boards=pointIds.filter(row=>row.config_id===t.id);
    const watch=boards.find(row=>row.state==='playing')||boards[0];
    return '<article class="dfc-z37-tile"><h3>'+esc(t.name)+'</h3><p>Meta '+esc(t.target_points)+' puntos</p><p>Entrada '+esc(t.entry_fc)+' FC + '+esc(t.entry_diamonds)+' diamantes</p>'+
     (Number(t.pass_fee_fc)>0?'<p>Cada pase: '+esc(t.pass_fee_fc)+' FlashCoin</p>':'')+
     '<p>'+esc(t.players)+' jugadores</p>'+pointIdControls(boards,watch,t)+
     '<div class="dfc-z37-actions"><button type="button" class="dfc-z37-btn" data-z37-watch="'+esc(watch?.table_id||'')+'" '+(watch?'':'disabled')+'>Ver mesa</button>'+
     '<button type="button" class="dfc-z37-btn" data-z37-point-config="'+esc(t.id)+'" data-seat-table="'+esc(Number(t.players)===4&&watch?.state==='playing'?watch.table_id:'')+'">Sentarse</button><p role="status"></p></div></article>';
  }).join('');
  e.innerHTML=catalogNotice()+(tiles?'<div class="dfc-z37-points-carousel" aria-label="Mesas por puntos" tabindex="0">'+tiles+'</div>'+
    (state.pointTables.length>1?'<nav class="dfc-z37-points-nav" aria-label="Cambiar de mesa"><button type="button" class="dfc-z37-btn" data-step="-1">‹ Anterior</button><button type="button" class="dfc-z37-btn" data-step="1">Siguiente ›</button></nav>':''):
    state.catalogStatus==='ready'?'<div class="dfc-z37-summary">No hay mesas por puntos publicadas.</div>':'');
  const carousel=$('.dfc-z37-points-carousel',e);
  state.screen?.addEventListener('touchmove',allowPanelGesture,{passive:true});
  for(const control of e.querySelectorAll('[data-step]')){
    control.onclick=()=>carousel.scrollBy({left:Number(control.dataset.step)*(carousel.firstElementChild.offsetWidth+12),behavior:'smooth'});
  }
  for(const button of e.querySelectorAll('[data-z37-watch]:not(:disabled)')){
    button.onclick=async()=>{
      if(joiningTrial)return;
      const screen=state.screen;
      const status=button.closest('.dfc-z37-tile').querySelector('[role="status"]');
      status.textContent='Abriendo mesa…';
      button.disabled=true;
      try{
        const tableId=Number(button.dataset.z37Watch);
        if(!await window.enterDominoSpectatorTable?.(tableId))throw Error('No se pudo abrir la mesa.');
        syncSpectator({can_join:false},tableId);
        if(state.screen===screen)cleanup();
      }catch(error){status.textContent=error.message;}
      finally{button.disabled=false;}
    };
  }
  e.querySelectorAll('[data-copy-table-id]').forEach(button=>{
    button.onclick=async()=>{
      try{
        await navigator.clipboard.writeText(button.dataset.copyTableId);
        button.textContent='ID copiado';
      }catch{
        button.textContent='Selecciona el ID para copiarlo';
      }
    };
  });
  for(const button of e.querySelectorAll('[data-z37-point-config]')){
    const config=state.pointTables.find(table=>table.id===button.dataset.z37PointConfig);
    const tableId=Number(button.dataset.seatTable);
    button.onclick=()=>void joinPoints(button,config,tableId,{fromCatalog:Boolean(tableId)});
  }
 }
 function allowPanelGesture(event){event.stopPropagation();}
 function syncWaitingStatus(panel,data){
   let status=$('#dfcPointsWaitingStatus',panel);
   const players=data?.players;
   const seated=!window.dominoSpectatorMode && data?.state==='waiting' &&
     Array.isArray(players) && players.some(player=>player.mine);
   if(!seated){
     if(status)status.hidden=true;
     return;
   }
   if(!status){
     status=document.createElement('div');
     status.id='dfcPointsWaitingStatus';
     status.setAttribute('role','status');
     panel.append(status);
   }
   const needed=data.allow_short_start ? 2 : Number(data.capacity);
   const missing=Math.max(0,needed-players.length);
   let message;
   if(data.verifying_contributions)message='Verificando aportes…';
   else if(missing===0)message='Preparando reparto…';
   else message=missing===1?'Esperando 1 jugador':('Esperando '+missing+' jugadores');
   if(status.textContent!==message)status.textContent=message;
   status.hidden=false;
 }
 let pointsViewerId=0, resumingSeat=false, resumeAfter=0;
 const seatMessage=timing=>timing==='next_hand'
   ?'Tu asiento está reservado. Entras en la próxima mano.'
   :'Tu asiento está reservado. Recibirás fichas al terminar esta partida.';
 function syncReservedProfiles(panel,profiles){
   const seats=panel.querySelectorAll('#dominoSeats .domino-seat');
   for(const seat of seats){
     const profile=seat.classList.contains('empty')&&profiles.find(entry=>
       typeof dominoVisualSeatForReal==='function'&&dominoVisualSeatForReal(Number(entry.seat))===Number(seat.dataset.visualSeat));
     let badge=seat.querySelector('.dfc-reserved-profile');
     if(!profile){
       badge?.remove();
       seat.removeAttribute('data-dfc-reserved-seat');
       continue;
     }
     if(badge?.dataset.name===profile.name&&badge.dataset.avatar===String(profile.avatar_url||'')&&
        badge.dataset.timing===String(profile.timing||''))continue;
     badge?.remove();
     badge=document.createElement('div');badge.className='dfc-reserved-profile';
     badge.dataset.name=profile.name;badge.dataset.avatar=profile.avatar_url||'';badge.dataset.timing=profile.timing||'';
     let avatar=null;
     try{avatar=new URL(profile.avatar_url);}catch{}
     if(avatar?.protocol==='https:'){
       const image=document.createElement('img');
       image.src=avatar.href;image.alt='';image.referrerPolicy='no-referrer';badge.append(image);
     }
     const name=document.createElement('b');name.textContent=profile.name;
     const note=document.createElement('small');note.textContent=profile.timing==='next_match'?'Próxima partida':'Próxima mano';
     badge.append(name,note);
     seat.setAttribute('data-dfc-reserved-seat','');seat.append(badge);
   }
 }
 async function resumeReservedSeat(status,tableId){
   if(resumingSeat||Date.now()<resumeAfter)return;
   resumingSeat=true;
   try{
     await window.openDominoLobby();
     if(pointsViewerId!==tableId||!isWatchingTable(tableId))return;
     const resume=$('#dominoResumeTableBtn');
     if(typeof resume?.onclick!=='function')throw Error('No se pudo abrir tu asiento.');
     await resume.onclick();
   }catch{
     status.textContent='Tu asiento está confirmado. Puedes abrirlo desde el listado de mesas.';
     resumeAfter=Date.now()+5000;
   }finally{resumingSeat=false;}
 }
 function syncSpectator(data,tableId){
   const panel=$('#dominoTablePanel');
   if(!panel)return;
   syncWaitingStatus(panel,data);
   syncReservedProfiles(panel,data?.reserved_profiles||[]);
   let host=$('#dfcPointsSpectatorJoin',panel);
   pointsViewerId=data&&isWatchingTable(tableId)?tableId:0;
   const watching=Boolean(pointsViewerId);
   panel.toggleAttribute('data-dfc-points-viewer',watching);
   if(!watching||!data?.config_id){
     if(host)host.hidden=true;
     return;
   }
   if(!host){
     host=document.createElement('div');
     host.id='dfcPointsSpectatorJoin';
     host.innerHTML='<button type="button">Sentarme</button><p role="status"></p>';
     panel.append(host);
   }
   host.hidden=false;
   const button=host.querySelector('button');
   const status=button.nextElementSibling;
   if(joiningTrial)return;
   const request=data.spectator_request;
   const admission=data.spectator_admission;
   if(request?.status==='seated'){
     button.disabled=resumingSeat;
     button.textContent='Abrir mi asiento';
     button.onclick=()=>void resumeReservedSeat(status,tableId);
     if(!resumingSeat&&Date.now()>=resumeAfter)void resumeReservedSeat(status,tableId);
     return;
   }
   if(request?.status==='pending'){
     button.disabled=false;
     button.textContent='Cancelar solicitud';
     status.textContent=seatMessage(request.timing);
     button.onclick=async()=>{
       joiningTrial=true;button.disabled=true;
       try{
         const {data:cancelled,error}=await rpc('dfc_points_cancel_spectator_seat',{p_table:tableId});
         if(error)throw error;
         status.textContent=cancelled?'Solicitud cancelada.':'Comprobando tu asiento…';
       }catch(error){status.textContent=error.message||'No se pudo cancelar. Reintenta.';}
       finally{joiningTrial=false;button.disabled=false;}
     };
     return;
   }
   const fourPlayerReservation=Number(data.capacity)===4&&admission==='next_match';
   button.textContent=admission==='next_match'&&!fourPlayerReservation?'Solicitar asiento':'Sentarme';
   button.disabled=!(data.can_join||admission);
   const full=Number(data.capacity)>0&&data.players?.length>=Number(data.capacity);
   const message=request?.status==='failed'?'No se pudo conservar el asiento. Revisa tu saldo y vuelve a intentar.':
     fourPlayerReservation?'Puedes reservar el puesto y entrar al terminar esta partida.':
     admission==='next_match'?'Hay un puesto de bot disponible al terminar esta partida.':
     data.can_join||admission?'':full?'Mesa llena. Espera a que se libere un puesto.':
     data.state==='playing'||data.state==='settled'?'Podrás volver a intentar cuando se habilite un puesto.':'';
   if(message||status.dataset.availability===status.textContent)status.textContent=message;
   status.dataset.availability=message;
   button.onclick=button.disabled?null:()=>joinPoints(button,{
     id:data.config_id,name:data.table_name,terms:admission?data.spectator_terms:data.entry_terms,admission
   },tableId);
 }
 function showTournament(){
  shell('Torneos FlashCoin','tournament');state.slide=0;state.lastInteraction=Date.now();drawSlide();
  state.timer=setInterval(async()=>{
   if(!state.screen||state.infoOpen||$('#dfcTournamentRanking')?.open||tournamentRequest||tournamentPoll)return;
   tournamentPoll=true;
   try{
    if(state.items.length&&state.items.every(item=>!item.registered)&&Date.now()-state.lastInteraction>=10000){
     state.slide++;state.lastInteraction=Date.now();
    }
    await refresh('tournament',state.screen);
   }finally{tournamentPoll=false}
  },10000);
 }
 function open(mode){
   state.catalogStatus='loading';
   state.pendingSlide=false;
   state.items=[];
   state.pointTables=[];
   pointIds=[];
   if(mode==='points'){
     shell('Mesas por puntos','points');
     drawPoints();
   }else{
     showTournament();
   }
   return refresh(mode,state.screen);
 }
 function boot(){style();buttons();document.addEventListener('click',event=>{const button=event.target.closest?.('#dfc-z37-shortcuts button[data-z37]');if(!button)return;event.preventDefault();event.stopImmediatePropagation();void open(button.dataset.z37)},true);const observer=new MutationObserver(buttons);['#appView','#dominoTablePanel','#leaderPanel','#leaderGatePanel','#mfAdmin16_domino'].forEach(id=>{const panel=$(id);if(panel)observer.observe(panel,{attributes:true,attributeFilter:['class']})});}
 if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',boot,{once:true});else boot();
 window.dfcZ37UI=Object.freeze({open,openTournamentRanking,syncSpectator,refresh:()=>refresh(state.screen?.dataset.mode,state.screen)});
})();
