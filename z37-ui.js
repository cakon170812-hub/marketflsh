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
 const tournamentCover=new URL('./images2/z37/trofeo-torneos-z39.webp',scriptUrl).href;
 Object.values(artwork).forEach(src=>{const image=new Image();image.src=src});
 const state={screen:null,slide:0,timer:null,items:[],pointTables:[],mode:'tournament',pointsMode:'unido',lastInteraction:0,infoOpen:false,catalogStatus:'loading',pendingSlide:false};
 const accents={gold_blue:'#cfaf60',purple_neon:'#bb82ef',red_championship:'#e57d6b',emerald_green:'#88d5ac'};
 function style(){
 if($('#dfc-z37-styles'))return;
 const e=document.createElement('style');e.id='dfc-z37-styles';e.textContent=`
 #dfcTournamentHandFee{position:absolute;right:0;top:calc(100% + 4px);padding:3px 7px;border:1px solid #a7d9ff;border-radius:9px;background:#143459;color:#eef8ff;font-size:11px;font-weight:700;line-height:1.15;white-space:nowrap;pointer-events:none}
 #dfcTournamentHandFee.dfc-fee-rising{border-color:#ffd27d;background:#563311;color:#fff2c5}

 #dfc-z37-shortcuts{position:fixed!important;top:31dvh!important;right:max(3.5vw,env(safe-area-inset-right))!important;z-index:2147482001!important;flex-direction:column;align-items:stretch;gap:clamp(6px,2vh,14px)}
 body:has(#dfc-z37-shortcuts[data-dfc-z37-bound="1"]) #dominoLobbyModes > [data-dfc-z36-future]{display:none!important}
 #dfc-z37-shortcuts button{min-height:36px;min-width:clamp(82px,13vw,132px);font:800 clamp(11px,1.5vw,15px) system-ui;color:white;padding:8px 13px;border-radius:12px;border:2px solid #f0d089;box-shadow:0 4px 14px #0008;background:linear-gradient(120deg,#805416,#21162e);cursor:pointer;white-space:nowrap}
 #dfc-z37-shortcuts button[data-z37]{background:linear-gradient(90deg,#080d23f2 5%,#080d2366 75%),var(--z37-art) center 54%/cover no-repeat,#101a2e;text-align:left;text-shadow:0 1px 5px #000;min-height:44px}
 #dfc-z37-shortcuts button:is([data-z37="points"],[data-z37="points-individual"],[data-z37="points-unido"]){border-color:#64dfd1}
 #dfc-z37-screen{position:fixed;inset:0;z-index:2147483650;background:linear-gradient(180deg,#100a239e,#100a235e 35%,#100a23db),var(--z37-art) center/cover no-repeat,#08162d;color:#fff;display:flex;flex-direction:column;gap:12px;font:14px/1.4 system-ui;overflow-x:hidden;overflow-y:auto;overscroll-behavior-y:contain;touch-action:pan-y;box-sizing:border-box;padding:max(12px,env(safe-area-inset-top)) max(12px,3vw,env(safe-area-inset-right)) calc(12px + env(safe-area-inset-bottom)) max(12px,3vw,env(safe-area-inset-left))}
 .dfc-z37-header{display:flex;align-items:center;flex-wrap:wrap;gap:8px 14px}
 .dfc-z37-header h1{margin:0;font-size:clamp(20px,4vw,40px);line-height:1.15;text-shadow:0 2px 10px #000}
 #dfc-z37-screen *{box-sizing:border-box}
 #dfc-z37-screen button,#dfc-z37-screen select,#dfc-z37-screen input{font:inherit}
 #dfc-z37-screen button{cursor:pointer}
 #dfc-z37-content{flex:1 0 auto;min-height:0;width:min(100%,560px);display:flex;flex-direction:column;gap:8px}
 html body #dfc-z37-screen[data-mode="tournament"]{background:linear-gradient(180deg,#050b1ccd,transparent 25%,transparent 70%,#050b1cba),var(--tournament-cover) center 55%/cover no-repeat,#080f24!important;overflow:hidden;overscroll-behavior:none;touch-action:pinch-zoom;gap:6px}
 html body #dfc-z37-screen[data-mode="tournament"] :is(.dfc-z37-header,#dfc-z37-content){width:min(100%,980px);margin-inline:auto}
 #dfc-z37-screen[data-mode="tournament"] #dfc-z37-content{flex:1 1 0;gap:5px}
 #dfc-z37-screen[data-mode="tournament"] .dfc-z37-header{display:grid;grid-template-columns:44px minmax(0,1fr) 44px;align-items:center;gap:8px}
 #dfc-z37-screen[data-mode="tournament"] .dfc-z37-header h1{grid-column:2;text-align:center;font-size:clamp(18px,4vw,36px)}
  #dfc-z37-screen[data-mode=tournament] .dfc-tournament-deck{flex:1 1 0;min-height:0;display:grid;grid-template-columns:minmax(0,1fr) minmax(0,398px) minmax(0,1fr);align-items:center;gap:clamp(4px,1.5vw,16px);perspective:850px;isolation:isolate}
 #dfc-z37-screen[data-mode=tournament] .dfc-tournament-deck[data-single]{grid-template-columns:minmax(0,398px);justify-content:center}
 #dfc-z37-screen[data-mode=tournament] .dfc-tournament-deck:not([data-single]){grid-template-columns:minmax(34px,1fr) minmax(0,min(72%,398px)) minmax(34px,1fr)}
 #dfc-z37-screen .dfc-tournament-peek{height:clamp(74px,31dvh,166px);max-width:120px;min-width:0;justify-self:stretch;display:grid;align-content:end;gap:5px;overflow:hidden;padding:5px;color:#ffe9ba;border:1px solid #dbbb7a;border-radius:13px;background:linear-gradient(0deg,#0c1736ed,transparent),var(--tournament-cover) center/cover;font-size:clamp(9px,1.6vmin,13px);cursor:pointer;box-shadow:0 4px 12px #0008;transform:scale(.87) rotateY(12deg);transform-origin:center right;opacity:.9}
 #dfc-z37-screen .dfc-tournament-peek[data-z37-nav="1"]{transform:scale(.87) rotateY(-12deg);transform-origin:center left;justify-self:end}
 #dfc-z37-screen .dfc-tournament-peek strong{overflow:hidden;display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow-wrap:anywhere}
 #dfc-z37-screen .dfc-tournament-deck .dfc-z37-tournament-card{grid-column:2;width:100%;z-index:2;margin:0 auto;max-height:100%;align-self:center}
 #dfc-z37-screen .dfc-tournament-deck[data-single] .dfc-z37-tournament-card{grid-column:1}
 #dfc-z37-screen[data-mode="tournament"] .dfc-z37-tournament-card{
   width:min(100%,398px);margin-block:auto;border:1px solid #a6c9e078;border-top-color:var(--accent,#cfaf60);border-left-color:#cdeaffb0;border-radius:22px;
   background:linear-gradient(150deg,#cdeaff23 0%,#15294b8c 28%,#051020b8 90%);
   box-shadow:0 16px 35px #02071482,inset 0 1px 0 #ffffff38,inset 0 -1px 0 #88d8ff24;
   -webkit-backdrop-filter:blur(9px) saturate(1.2);backdrop-filter:blur(9px) saturate(1.2)
 }
 .dfc-z37-tournament-body{min-width:0;display:grid;align-content:center;gap:9px;padding:clamp(13px,2vw,19px);text-align:left;overflow-wrap:anywhere}
 .dfc-z37-tournament-body .dfc-z37-title{margin:0;font-size:clamp(24px,4.2vw,36px);font-weight:850;line-height:1.06;letter-spacing:-.035em}
 .dfc-z37-tournament-desc{color:#d8e6f6;font-size:13px;line-height:1.25}
 .dfc-z37-tournament-facts{display:grid;grid-template-columns:minmax(0,.84fr) minmax(0,.63fr) minmax(0,1.4fr);gap:9px;margin:0;padding:9px;border:1px solid #b7e4ff38;border-radius:12px;background:#07122945;font-variant-numeric:tabular-nums}
 .dfc-z37-tournament-facts dt{color:#c4d6ec;font-size:11px;line-height:1.2}
 .dfc-z37-tournament-facts dd{margin:3px 0 0;font-weight:750;font-size:13px;line-height:1.2}
 .dfc-z37-tournament-facts .dfc-z37-tournament-price{color:#ffe19e;font-size:clamp(14px,4vw,19px);letter-spacing:-.025em}
 .dfc-z37-tournament-body .dfc-z37-note{color:#d0def1;line-height:1.3}
 #dfc-z37-screen[data-mode="tournament"] .dfc-z37-tournament-body .dfc-z37-bar{margin:0;color:var(--accent);min-height:0;font-size:13px;justify-content:flex-start}
 #dfc-z37-screen[data-mode="tournament"] #dfc-z37-back{display:grid;place-items:center;width:44px;height:44px;min-height:44px;padding:0;border-radius:50%!important;font-size:23px;--dfc39-button-ink:#fff2ef;--dfc39-button-edge:#ff9a92;--dfc39-button-fill:linear-gradient(#a83a44,#631d32)}
 #dfc-z37-screen[data-mode="tournament"] [data-z37-action="info"]{--dfc39-button-ink:#e8fffa;--dfc39-button-edge:#78e1c5;--dfc39-button-fill:linear-gradient(#165951,#0b363c)}
 #dfc-z37-screen[data-mode="tournament"] .dfc-z37-controls [data-z37-nav="-1"].dfc-z37-btn{--dfc39-button-ink:#f7edff;--dfc39-button-edge:#c7a6f6;--dfc39-button-fill:linear-gradient(#583f86,#362752)}
 #dfc-z37-screen[data-mode="tournament"] .dfc-z37-controls [data-z37-nav="1"].dfc-z37-btn{--dfc39-button-ink:#edf8ff;--dfc39-button-edge:#83caff;--dfc39-button-fill:linear-gradient(#1556a0,#10316b)}
 #dfc-z37-screen[data-mode="tournament"] :is([data-z37-action="join"],[data-entry-action]):not(:disabled){--dfc39-button-ink:#16233e;--dfc39-button-edge:#ffe6a6;--dfc39-button-fill:linear-gradient(#ffe6a6,#e7ad54)}
 #dfc-z37-screen[data-mode="tournament"] :is([data-z37-action="join"],[data-entry-action]):disabled{--dfc39-button-ink:#b7c5da;--dfc39-button-edge:#546581;--dfc39-button-fill:#20304b;opacity:1}
 html #dfc-z37-screen[data-mode="tournament"] .dfc-z37-btn{color:var(--dfc39-button-ink,#edf5ff);background:var(--dfc39-button-fill,#111f3f);border-color:var(--dfc39-button-edge,#5d7dab)}
 html body #dfc-z37-screen[data-mode="tournament"] .dfc-z37-actions>.dfc-z37-btn{min-width:0;min-height:44px;border-radius:13px!important;font-weight:850;text-shadow:none!important;box-shadow:inset 0 1px 0 #ffffff51,0 3px 10px #01061378!important}
 @media(prefers-reduced-motion:no-preference){
   #dfc-z37-screen[data-mode="tournament"] .dfc-z37-actions>.dfc-z37-btn:active:not(:disabled){transform:translateY(1px)}
 }
 #dfc-z37-screen[data-mode="tournament"] .dfc-z37-actions{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));margin-top:0}
 #dfc-z37-screen[data-mode="tournament"] .dfc-z37-actions>button:only-child,
 #dfc-z37-screen[data-mode="tournament"] .dfc-z37-actions:has(>[data-entry-action][hidden])>[data-z37-action="info"]{grid-column:1/-1}
 #dfc-z37-screen[data-mode="tournament"] .dfc-z37-controls{display:grid;grid-template-columns:auto 1fr auto;gap:4px;align-items:center}
 html #dfc-z37-screen[data-mode="tournament"] nav.dfc-z37-controls>.dfc-z37-btn{min-height:44px}
 #dfc-z37-screen[data-mode="tournament"] .dfc-z37-dots{justify-content:center;justify-self:center;flex-wrap:nowrap;max-width:100%;overflow:hidden;gap:2px;padding-inline:4px;border-radius:22px;background:#080f24c9}
 #dfc-z37-screen[data-mode="tournament"] .dfc-z37-dots:has(>button:nth-child(7)) button:not([aria-current="true"]){display:none}
 #dfc-z37-screen[data-mode="tournament"] .dfc-z37-dots button{width:24px}
 #dfc-z37-screen[data-mode="tournament"] .dfc-z37-dots button[aria-current="true"]::before{background:var(--accent,#cfaf60)}
 @media(max-width:560px){
   html body #dfc-z37-screen[data-mode="tournament"]{background-position:center,64% center!important;padding-inline:max(10px,env(safe-area-inset-left)) max(10px,env(safe-area-inset-right))}
   #dfc-z37-screen[data-mode="tournament"] .dfc-z37-tournament-card{margin-inline:auto;margin-block-start:auto;margin-block-end:0;border-radius:18px}
   .dfc-z37-tournament-body{padding:12px;gap:8px}
   html #dfc-z37-screen[data-mode="tournament"] nav.dfc-z37-controls>.dfc-z37-btn{padding-inline:7px;font-size:12px}
 }
 @media(max-height:460px){
   html body #dfc-z37-screen[data-mode="tournament"]{padding-block:max(4px,env(safe-area-inset-top)) max(4px,env(safe-area-inset-bottom));gap:4px}
   .dfc-z37-tournament-body{padding:5px 12px;gap:2px}
   .dfc-z37-tournament-body .dfc-z37-title{font-size:clamp(18px,5.5vmin,25px)}
   .dfc-z37-tournament-facts{padding:5px 8px}
   .dfc-z37-tournament-body .dfc-z37-note{margin:0}
   .dfc-z37-tournament-body .dfc-z37-summary{padding:4px 8px}
   .dfc-z37-tournament-body .dfc-z37-guaranteed-prize{padding:3px 8px;font-size:13px}
   .dfc-z37-tournament-body .dfc-z37-guaranteed-prize span{display:none}
   .dfc-z37-tournament-body :is([data-entry-time],.dfc-z37-signup-status){margin:0;font-size:12px;line-height:1.2}
 }
 .dfc-z37-tournament-body :is(.dfc-z37-tournament-desc,.dfc-z37-note,.dfc-z37-signup-status:not(:empty)){display:-webkit-box;-webkit-box-orient:vertical;-webkit-line-clamp:2;overflow:hidden}
 @media(max-height:460px){.dfc-z37-tournament-body .dfc-z37-tournament-desc{display:none!important}.dfc-z37-tournament-body .dfc-z37-note{-webkit-line-clamp:1}}
 #dfc-z37-screen .dfc-z37-tournament-info{position:fixed;inset:0;width:min(92%,550px);max-height:85dvh;margin:auto;padding:14px;border:1px solid #9cc4ee;overflow-y:auto;overscroll-behavior:contain;touch-action:pan-y}
 .dfc-z37-tournament-info::backdrop{background:#03091bb5}
 .dfc-z37-tournament-body .dfc-z37-title{word-break:normal;overflow-wrap:break-word;white-space:normal;min-width:0;font-size:clamp(18px,3.8vmin,32px)}
 #dfc-z37-screen[data-mode=tournament] .dfc-z37-tournament-card{min-height:0;max-height:100%;overflow-y:auto;overscroll-behavior:contain}
 .dfc-z37-bar{display:flex;align-items:center;justify-content:space-between;gap:10px;min-height:40px}
 #dfc-z37-screen .dfc-z37-btn{min-height:44px;background:linear-gradient(155deg,#4b315d,#22182e 65%);color:#fff4dc;border:1px solid #e7b97794;border-radius:12px;padding:8px 15px;font-weight:750;box-shadow:inset 0 1px #ffdfa12c,0 4px 14px #0e061b7d}
 #dfc-z37-screen .dfc-z37-btn:disabled{opacity:.62;cursor:not-allowed}
 #dfc-z37-screen .dfc-z37-primary{background:linear-gradient(150deg,#ffe0a1,#cb8736);color:#211126;border-color:#ffedbe}
 #dfc-z37-screen button:focus-visible{outline:2px solid #ffda91;outline-offset:3px}
 .dfc-z37-card{display:grid;gap:10px;text-shadow:0 1px 6px #000}
 .dfc-z37-card .dfc-z37-bar{min-height:0;color:var(--accent,#e4ba60)}
 .dfc-z37-card p{margin:4px 0}
 .dfc-z37-guaranteed-prize{display:grid;gap:3px;padding:8px 12px;border:1px solid #b89756;border-radius:10px;background:radial-gradient(ellipse at 76% 0%,#274277,#111a38 68%);color:#ffe2a0}
 .dfc-z37-guaranteed-prize span{font-size:.87em;color:#e1e8f9}
 .dfc-z37-signup-status:empty{display:none}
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
 /* Z40: the legacy normal-table button must never cover the points seat flow. */
 body.domino-spectating #dominoTablePanel.active[data-dfc-points-viewer] > #mf110SpectatorSit{display:none!important}
 #dfcPointsSpectatorJoin[hidden]{display:none!important}
 #dominoTablePanel[data-dfc-points-viewer] > #dfcPointsSpectatorJoin:not([hidden]){
   box-sizing:border-box;position:fixed;right:max(15px,env(safe-area-inset-right));bottom:max(15px,env(safe-area-inset-bottom));
   left:auto;top:auto;z-index:15000;display:flex;flex-direction:column-reverse;align-items:flex-end;gap:5px;
   width:max-content;max-width:min(48vw,300px);color:#fff;pointer-events:none
 }
 #dfcPointsSpectatorJoin > p{margin:0;padding:5px 8px;border-radius:8px;background:#09253be8;font:650 clamp(10px,1.25vw,13px)/1.2 system-ui;text-align:right;max-width:100%;overflow-wrap:anywhere}
 #dfcPointsSpectatorJoin > p:empty{display:none}
 #dominoTablePanel[data-dfc-points-viewer] #dfcPointsSpectatorJoin > button{
   box-sizing:border-box;display:flex;align-items:center;justify-content:center;pointer-events:auto;touch-action:manipulation;
   min-width:174px;max-width:100%;min-height:48px;margin:0;padding:10px 15px;border:2px solid #9bfeb0;border-radius:15px;
   background:linear-gradient(145deg,#238e42,#07642d);color:#fff;font:900 clamp(12px,1.5vw,16px)/1.12 system-ui,sans-serif;
   white-space:normal;text-align:center;cursor:pointer;box-shadow:0 6px 16px #0009;appearance:none
 }
 #dominoTablePanel[data-dfc-points-viewer] #dfcPointsSpectatorJoin > button[data-action="join"]:not(:disabled){animation:dfcPointsSeatPulse 1.65s ease-in-out infinite}
 @keyframes dfcPointsSeatPulse{0%,100%{box-shadow:0 6px 16px #0009,0 0 0 0 #7dff9c40}50%{box-shadow:0 6px 16px #0009,0 0 18px 4px #65ff93a8}}
 #dominoTablePanel[data-dfc-points-viewer] #dfcPointsSpectatorJoin > button:disabled{animation:none;opacity:.7;cursor:default;filter:saturate(.5)}
 #dominoTablePanel[data-dfc-points-viewer] #dfcPointsSpectatorJoin > button[data-action="cancel"]{background:linear-gradient(145deg,#48536d,#283347);border-color:#a5b0c3}
 @media(max-width:700px),(max-height:430px){
   #dominoTablePanel[data-dfc-points-viewer] > #dfcPointsSpectatorJoin:not([hidden]){right:max(11px,env(safe-area-inset-right));bottom:max(11px,env(safe-area-inset-bottom));max-width:min(47vw,260px)}
   #dominoTablePanel[data-dfc-points-viewer] #dfcPointsSpectatorJoin > button{min-width:min(150px,100%);min-height:43px;padding:8px 10px;font-size:12px;border-radius:12px}
 }
 @media(prefers-reduced-motion:reduce){#dominoTablePanel[data-dfc-points-viewer] #dfcPointsSpectatorJoin > button[data-action="join"]:not(:disabled){animation:none}}
 #dfcPointsWaitingStatus:not([hidden]){position:absolute;inset:auto 0 16%;z-index:190;margin:auto;width:max-content;max-width:80%;padding:6px 12px;border-radius:9px;background:#102841;color:#fff;font:700 13px system-ui;text-align:center;pointer-events:none}
 #dominoSeats .domino-seat.empty[data-dfc-reserved-seat]{opacity:1!important}
 #dominoSeats .domino-seat[data-dfc-reserved-seat] > :not(.dfc-reserved-profile){visibility:hidden}
 #dominoSeats .dfc-reserved-profile{position:absolute;inset:0;display:grid;place-content:center;justify-items:center;gap:2px;z-index:1;max-width:100%;overflow:hidden;color:#fff;background:#102841;border:1px solid #d2bc79;border-radius:10px;font:700 clamp(10px,2.8vmin,15px)/1.12 system-ui;text-align:center}
 #dominoSeats .dfc-reserved-profile img{width:clamp(18px,6vmin,40px);aspect-ratio:1;object-fit:cover;border-radius:50%}
 #dominoSeats .dfc-reserved-profile b{max-width:100%;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
 #dominoSeats .dfc-reserved-profile small{color:#ffdf75}
 .dfc-z37-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(160px,1fr));gap:9px;margin-top:12px}
 .dfc-z37-tile{padding:16px;border:1px solid #e7b97769;border-radius:12px;background:#1c132bd1;color:white;text-align:left;min-height:80px}
 .dfc-z37-form{display:grid;grid-template-columns:repeat(auto-fit,minmax(180px,1fr));gap:12px;padding:12px;border:1px solid #607b9d;border-radius:15px}
 .dfc-z37-form label{display:flex;flex-direction:column;gap:5px;font-weight:650}
 .dfc-z37-form input,.dfc-z37-form select{width:100%;min-width:0;border:1px solid #8aa0ba;background:#102841;color:white;border-radius:8px;padding:9px}
 .dfc-z37-note{font-size:12px;color:#b6c8d9}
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
 #dfcTournamentRebuy{min-height:34px;padding:5px 9px;border:1px solid #dbae59;border-radius:10px;color:#fff2cd;background:linear-gradient(#504070,#181c42);font:750 clamp(10px,2.5vmin,14px) system-ui;white-space:nowrap}
 #dfcTournamentRebuy:disabled{opacity:.55}
 #dfcTournamentRebuyDialog{width:min(88vw,440px);max-height:88dvh;overflow:auto;margin:auto;padding:18px;border:1px solid #e2b66a;border-radius:16px;color:#fff0d0;background:#161d41;font:14px system-ui}
 #dfcTournamentRebuyDialog::backdrop{background:#080d22a6}
 #dfcTournamentRebuyDialog h2{margin:0;color:#ffe292;font-size:1.45rem}
 #dfcTournamentRebuyDialog button{display:block;width:100%;min-height:44px;margin-top:8px;padding:8px;border:1px solid #e2b66a;border-radius:9px;background:#343b68;color:#fff4db;font:inherit}
 #dfcTournamentRebuyDialog button[data-packs]{background:#ffe292;color:#29213d;font-weight:750}
 #dfcTournamentRebuyDialog button:disabled{opacity:.55}
 #dfcTournamentRanking{box-sizing:border-box;width:min(94vw,460px);max-height:85dvh;margin:auto;padding:14px;overflow:auto;border:1px solid var(--tournament-accent,#75e4ff);border-radius:16px;color:#f2f6ff;background:linear-gradient(145deg,var(--tournament-surface,#133751),#0b122b 70%);font:14px system-ui}
 #dfcTournamentRanking::backdrop{background:#080d22a6}
 #dfcTournamentRanking header{display:flex;align-items:center;justify-content:space-between;gap:10px}
 #dfcTournamentRanking h2{margin:0;color:var(--tournament-accent,#75e4ff);font-size:clamp(17px,4vw,23px)}
 #dfcTournamentRanking button{min-height:36px;padding:5px 10px;border:1px solid #e2b66a;border-radius:9px;background:#343b68;color:#fff4db;font:inherit}
 #dfcTournamentRanking [data-rows]{max-height:48dvh;overflow:auto;overscroll-behavior:contain;touch-action:pan-y}
 #dfcTournamentRanking table{width:100%;border-collapse:collapse;font-variant-numeric:tabular-nums}
 #dfcTournamentRanking :is(th,td){padding:7px 5px;border-bottom:1px solid #7782aa66;text-align:left;overflow-wrap:anywhere}
 #dfcTournamentRanking :is(th,td):last-child{text-align:right}
 #dfcTournamentRanking tr[data-me]{background:#15374e;color:#b9f3ff;font-weight:750}
 #dfcTournamentRanking [role="status"]:empty{display:none}
 #dfcTournamentRanking [data-position]{font-weight:750;color:#9aeaff}
 #dfcTournamentRanking nav{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:5px;margin:10px 0}
 #dfcTournamentRanking[data-view="ranking"],#dfcTournamentRanking [data-ranking]{--tournament-accent:#75e4ff;--tournament-surface:#15364d;--tournament-ink:#092439}
 #dfcTournamentRanking[data-view="history"],#dfcTournamentRanking [data-history]{--tournament-accent:#ffb1a8;--tournament-surface:#472538;--tournament-ink:#391923}
 #dfcTournamentRanking[data-view="prizes"],#dfcTournamentRanking [data-prizes],.dfc-z39-prize-pool{--tournament-accent:#ffdf87;--tournament-surface:#443321;--tournament-ink:#332309}
 #dfcTournamentRanking nav button{display:grid;place-content:center;justify-items:center;gap:3px;min-width:0;min-height:44px;padding:4px 2px;color:var(--tournament-accent);border-color:var(--tournament-accent);background:var(--tournament-surface);font-size:clamp(11px,3.4vw,14px);font-weight:700;line-height:1.13}
 #dfcTournamentRanking nav [aria-pressed="true"]{background:var(--tournament-accent);color:var(--tournament-ink);font-weight:800}
 #dfcTournamentRanking button:focus-visible{outline:2px solid #fff;outline-offset:2px}
 #dfcRankingHistory th[scope="col"]{color:#ffb1a8}
 #dfcRankingActive th[scope="col"]{color:#75e4ff}
 #dfcTournamentRanking .dfc-eliminated-profile{display:flex;align-items:center;gap:8px}
 #dfcTournamentRanking .dfc-eliminated-avatar{width:30px;height:30px;flex:none;border-radius:50%;object-fit:cover;background:#5e3242;color:#ffd0c9}
 #dfcTournamentRanking .dfc-eliminated-initial{display:grid;place-items:center}
 .dfc-z39-prize-pool:not(:empty){margin-block:8px;padding:10px 12px;border:1px solid #997043;border-radius:12px;background:linear-gradient(145deg,#3f2c21,#1b2038 70%);color:#fff2cf;text-align:left}
 .dfc-z39-prize-pool h3{color:var(--tournament-accent)}
 .dfc-z39-prize-pool h3,.dfc-z39-prize-pool p{margin:6px 0}
 .dfc-z39-prize-pool dl{margin:6px 0 10px;font-variant-numeric:tabular-nums}
 .dfc-z39-prize-pool dl div{display:flex;justify-content:space-between;gap:10px;padding:3px 0}
 .dfc-z39-prize-pool dd{margin:0;white-space:nowrap;font-weight:750}
 .dfc-z39-prize-pool [data-prize-total]{color:#ffe292;font-weight:900;font-size:1.35em}
 .dfc-z39-prize-pool ol{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,84px),1fr));gap:4px 20px;margin:0;padding-inline-start:24px;text-align:left}
 .dfc-z39-prize-pool li{padding:2px 0;font-variant-numeric:tabular-nums}
 .dfc-z39-prize-pool li::marker{color:var(--tournament-accent);font-weight:800}
 .dfc-z39-prize-pool [data-prize-change]:empty{display:none}
 .dfc-z39-prize-pool [data-prize-change="up"]{color:#a0f3b6}
 .dfc-z39-prize-pool [data-prize-change="down"]{color:#ffb1a8}
 #dfcTournamentEliminated{width:min(86vw,420px);margin:auto;padding:22px;border:1px solid #e2b66a;border-radius:16px;color:#fff0d0;background:#161d41;font:15px system-ui}
 #dfcTournamentEliminated::backdrop{background:#080d22b5}
 #dfcTournamentEliminated button{min-height:44px;margin:4px 6px 0 0;padding:6px 14px;border:1px solid #e2b66a;border-radius:9px;background:#343b68;color:#fff4db;font:inherit}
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
 async function refresh(mode,screen,preferredTournament=null){
   const isPoints=mode==='points';
   let result;
   try{
     const results=await Promise.all([
       rpc(isPoints?'dfc_z37_points_catalog_terms':'dfc_z39_tournament_entry_catalog'),
       isPoints?Promise.resolve().then(()=>rpc('dfc_z37_points_live_boards')).catch(()=>null):null
     ]);
     if(state.screen!==screen)return;
     result=results[0];
     pointIds=Array.isArray(results[1]?.data)?[...new Map(results[1].data.filter(row=>row?.table_id&&['waiting','playing'].includes(row.state)).map(row=>[String(row.table_id),row])).values()]:[];
   }catch(error){
     result={error};
   }
   if(!screen || state.screen!==screen)return;
   state.catalogStatus=result.error || !Array.isArray(result.data)?'error':'ready';
   const items=state.catalogStatus==='ready'?[...new Map(result.data.filter(t=>t?.id&&(isPoints||t.state!=='cancelled')).map(t=>[String(t.id),t])).values()]:[];
   if(isPoints){
     state.pointTables=items.filter(row=>(row.terms?.scoring_mode||'unido')===state.pointsMode).map(row=>({...row.terms,id:row.id,name:row.name,terms:row.terms}));
     drawPoints();
   }else{
     const visibleId=preferredTournament||state.items[state.slide]?.id;
     state.items=items.map(t=>({...t,clockOffset:Date.parse(t.server_now)-Date.now()}));
     const confirmed=state.items.find(t=>t.entry_confirmed_at&&!t.entry_missed&&!t.entry_eliminated_at&&!t.entry_engine_table_id&&['open','locked','running'].includes(t.state));
     if(confirmed)startEntryCountdown(confirmed,accountId());
     const currentIndex=items.findIndex(t=>t.id===visibleId);
     if(currentIndex>=0)state.slide=currentIndex;
     if(state.infoOpen){
       state.pendingSlide=true;
       const prizeSummary=$('[data-tournament-prize]',screen);
       const tournament=state.items.find(t=>t.id===prizeSummary?.dataset.tournamentPrize);
       if(tournament)renderPrizePool(prizeSummary,tournament.prize_pool);
     }
     else {
       drawSlide();
       const assigned=state.items.find(t=>(!preferredTournament||t.id===preferredTournament)&&t.entry_engine_table_id&&!t.playing_auto);
       await openAssignedTournamentTable(assigned,screen);
     }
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
   if(!host){host=document.createElement('div');host.id='dfc-z37-shortcuts';host.innerHTML='<button type="button" data-z37="tournament">Torneos</button><button type="button" data-z37="points-individual">Mesa por puntos individual</button><button type="button" data-z37="points-unido">Mesa por puntos unido</button>'; document.body.append(host);}
   if(host.parentElement!==document.body)document.body.append(host);
   ['position','top','right','z-index'].forEach(property=>host.style.removeProperty(property));
   if(host.dataset.dfcZ37Bound!=='1'){
     host.querySelectorAll('button[data-z37]').forEach(button=>{
       button.style.setProperty('--z37-art','url("'+artwork[button.dataset.z37==='tournament'?'tournament':'points']+'")');
       button.textContent=button.dataset.z37==='tournament'?'Torneos':button.dataset.z37==='points-individual'?'Mesa por puntos individual':'Mesa por puntos unido';
     });
   }
   host.dataset.dfcZ37Bound='1';
   host.style.display=home()?'flex':'none';
 }
 let activeEscape;
 function cleanup(){if(activeEscape)window.removeEventListener('keydown',activeEscape);activeEscape=null;if(state.timer)clearInterval(state.timer);state.timer=null;state.screen?.remove();state.screen=null;state.infoOpen=false;buttons()}
 function shell(title,mode){
  cleanup();const e=document.createElement('section');e.id='dfc-z37-screen';e.dataset.mode=mode;e.style.setProperty('--z37-art','url("'+artwork.tournament+'")');e.setAttribute('role','dialog');e.setAttribute('aria-modal','true');e.setAttribute('aria-label',title);
  e.innerHTML='<header class="dfc-z37-header"><button type="button" class="dfc-z37-btn" id="dfc-z37-back">← Volver</button><h1>'+esc(title)+'</h1></header><div id="dfc-z37-content"></div>';
  const back=$('#dfc-z37-back',e);
  if(mode==='tournament'){
    e.style.setProperty('--tournament-cover','url("'+tournamentCover+'")');
    back.textContent='←';back.setAttribute('aria-label','Volver');back.title='Volver';
  }
  // Keep this vertical scroll surface outside the legacy game touch lock.
  e.addEventListener('touchmove',event=>event.stopPropagation(),{passive:true});
  e.addEventListener('scroll',()=>{state.lastInteraction=Date.now()},{passive:true});
  document.body.append(e);state.screen=e;back.addEventListener('click',cleanup);
  activeEscape=event=>{if(event.key==='Escape'&&!state.infoOpen)cleanup()};window.addEventListener('keydown',activeEscape);
  buttons();return $('#dfc-z37-content',e);
 }
 const signupPending = new Set();
 const rechargeQuotes=new Map();const rechargeKey=t=>accountId()+':'+t.id;
 function rechargeQuote(t){return t&&!t.my_registered&&t.can_register?rechargeQuotes.get(rechargeKey(t)):null;}
 function signupButton(t,button,status){if(!button)return;const q=rechargeQuote(t);button.textContent=t.my_registered?'Ver torneo':q?'Recargar con un promotor':t.my_voluntary_cancelled?'Volver a inscribirme':'Registrarse';button.disabled=!t.my_registered&&(!t.can_register||signupPending.has(t.id));if(q&&status)status.textContent='Saldo insuficiente. Recarga para inscribirte.';}
 function openSignupPromoter(t){const btn=$('#promotersInfoBtn');if(!btn)return;const screen=state.screen,owner=accountId();if(!screen){btn.click();return;}const panel=$('#promotersPanel');if(!panel){btn.click();return;}screen.style.display='none';let opened=false,timer;const observer=new MutationObserver(()=>{if(panel.classList.contains('active'))opened=true;else if(opened)restore();});function restore(){observer.disconnect();clearTimeout(timer);if(state.screen===screen&&accountId()===owner){screen.style.removeProperty('display');void refresh('tournament',screen,t.id);}}observer.observe(panel,{attributes:true,attributeFilter:['class']});timer=setTimeout(()=>{if(!opened)restore();},10000);btn.click();}
 async function recheckSignup(t,onClear){const q=rechargeQuote(t);if(!q||q.busy||document.hidden||Date.now()-(q.checked||0)<8000)return;q.busy=true;q.checked=Date.now();const owner=accountId(),key=rechargeKey(t);try{const checks=[];if(q.fc>0)checks.push(Promise.resolve(db().from('rf_profiles').select('balance').eq('id',owner).maybeSingle()).then(r=>!r.error&&r.data?.balance!=null&&Number(r.data.balance)>=q.fc));if(q.diamonds>0)checks.push(Promise.resolve(rpc('dfc_z16_table_diamond_status')).then(r=>!r.error&&r.data?.main_balance!=null&&Number(r.data.main_balance)>=q.diamonds));if(q.points>0)checks.push(Promise.resolve(rpc('dfc_cup_score_status')).then(r=>!r.error&&r.data?.available_points!=null&&Number(r.data.available_points)>=q.points));const ok=await Promise.all(checks);if(owner===accountId()&&rechargeQuotes.get(key)===q&&ok.length&&ok.every(Boolean)){rechargeQuotes.delete(key);onClear?.();}}catch(_){}finally{q.busy=false;}}
 function isSignupFundsError(error){return /(?:saldo|diamantes|puntos|fondos)[^.!]*insuficiente|insuficiente[^.!]*(?:saldo|diamantes|puntos|fondos)/i.test(String(error?.message||error||''));}
 const signupFormat = new Intl.NumberFormat('es-DO',{maximumFractionDigits:3});
 function signupTerms(t,selected){
   const mode=selected||(t.my_registered&&t.my_signup_currency)||t.signup_mode||(Number(t.entry_fc)>0?'fc':Number(t.entry_diamonds)>0?'diamonds':'free');
   const registered=t.my_registered&&t.my_signup_currency===mode;
   const fc=['fc','both','either'].includes(mode)?Number(registered?t.my_signup_amount:t.entry_fc):0;
   const diamonds=['diamonds','both','either'].includes(mode)?Number(registered?(mode==='both'?t.my_signup_both_diamonds:t.my_signup_amount):t.entry_diamonds):0;
   const label=mode==='free'?'Gratis':mode==='fc'?signupFormat.format(fc)+' FC':mode==='diamonds'?signupFormat.format(diamonds)+' diamantes':signupFormat.format(fc)+' FC '+(mode==='either'?'o':'+')+' '+signupFormat.format(diamonds)+' diamantes';
   return {currency:mode,fc,diamonds,label};
 }
 function chooseSignup(t){
   if(t.signup_mode!=='either')return Promise.resolve(signupTerms(t));
   return new Promise(resolve=>{
     const dialog=document.createElement('dialog');dialog.style.cssText='max-width:90%;padding:20px;border-radius:16px;z-index:100000';
     dialog.setAttribute('aria-label','Selecciona moneda de inscripción');
     const title=document.createElement('h3');title.textContent='Elige cómo inscribirte';dialog.append(title);
     let selection=null;
     for(const key of ['fc','diamonds']){
       const term=signupTerms(t,key),button=document.createElement('button');button.type='button';button.className='dfc-z37-btn';button.textContent=term.label;
       button.onclick=()=>{selection=term;dialog.close()};dialog.append(button);
     }
     const cancel=document.createElement('button');cancel.type='button';cancel.className='dfc-z37-btn';cancel.textContent='Cancelar';cancel.onclick=()=>dialog.close();dialog.append(cancel);
     dialog.addEventListener('close',()=>{dialog.remove();resolve(selection)},{once:true});
     document.body.append(dialog);dialog.showModal();
   });
 }
 function signupPanel(t,terms,success=false){
   return new Promise(resolve=>{
     const box=document.createElement('dialog');
     box.style.cssText='width:min(92vw,440px);max-height:84vh;overflow:auto;box-sizing:border-box;padding:20px;border-radius:20px;background:linear-gradient(145deg,#401775,#140b31);border:2px solid #ffd76c;color:white;text-align:center;font:600 15px system-ui';
     const title=success?'✓ Inscripción confirmada':'Confirmar inscripción';
     box.setAttribute('aria-label',title);
     const date=new Date(t.starts_at);
     box.innerHTML='<h2 style="color:#ffda73;margin:0">'+title+'</h2><h3>'+esc(t.name)+'</h3><p>Entrada · '+esc(terms.label)+'</p>'+
       (success?'':'<p>Inscritos · '+esc(t.registered_count??0)+' · Mínimo '+esc(t.min_players??'—')+'</p><p>Inicio · '+esc(isNaN(date)?'Por definir':date.toLocaleString('es-DO'))+'</p><p>Recompras · '+esc(t.rebuy_max??2)+' máximo · '+esc(t.rebuy_fc??'—')+' FC cada una</p><button type="button" style="background:#a81d43;color:white;padding:12px;border:0;border-radius:12px;margin:4px">Cancelar</button>')+
       '<button type="button" style="background:#41ecab;color:#062537;padding:12px;border:0;border-radius:12px;margin:4px;font-weight:bold">'+(success?'Ver torneo':'Confirmar')+'</button>';
     let ok=false,timer;
     box.lastElementChild.onclick=()=>{ok=true;box.close()};
     if(!success)box.querySelector('button').onclick=()=>box.close();
     box.onclose=()=>{clearTimeout(timer);box.remove();resolve(ok)};
     document.body.append(box);box.showModal();
     if(success)timer=setTimeout(()=>{if(box.open){ok=true;box.close()}},1500);
   });
 }
 async function registerTournament(t, control, status){
   if (!t.can_register || t.my_registered || signupPending.has(t.id)) return;
   signupPending.add(t.id);control.disabled=true;
   let terms;const signupOwner=accountId();
   try{
     terms=await chooseSignup(t);
     if(!terms||!await signupPanel(t,terms)||signupOwner!==accountId()||t.my_registered||!t.can_register)return;
     status.textContent='Registrando inscripción…';
     const {data,error}=await rpc('dfc_web_register_tournament_signup_v2',{p_tournament:t.id,p_currency:terms.currency,p_fc:terms.fc,p_diamonds:terms.diamonds,p_expected_cycle:Number(t.signup_cycle||0)});
     if(error)throw Error(error.message);
     if(!['registered','already_registered'].includes(data?.status))throw Error('El servidor no confirmó la inscripción');
     const receipt={my_registered:true,my_voluntary_cancelled:false,entry_declined:false,entry_missed:false,signup_cycle:Number(data.signup_cycle),my_signup_currency:data.currency,my_signup_amount:data.amount,my_signup_both_diamonds:data.signup_both_diamonds??(terms.currency==='both'?terms.diamonds:0)};
     if(signupOwner!==accountId())return;
     rechargeQuotes.delete(rechargeKey(t));Object.assign(t,receipt);
     const current=state.items.find(item=>item.id===t.id);
     if(current)Object.assign(current,receipt);
     if(current&&state.items[state.slide]===current&&!state.infoOpen){
       drawSlide();
       const screen=state.screen;
       if(await signupPanel(current,signupTerms(current),true)&&state.screen===screen&&state.items[state.slide]?.id===t.id){
         info(current);
         void refresh('tournament',screen).catch(()=>{});
       }
     }
   }catch(error){if(signupOwner!==accountId())return;
     if(terms&&isSignupFundsError(error)){rechargeQuotes.set(rechargeKey(t),{fc:terms.fc||0,diamonds:terms.diamonds||0,points:terms.points||0,checked:Date.now()});status.textContent='Saldo insuficiente. Recarga con un promotor.';}
     else status.textContent=error.message||'No se pudo confirmar la inscripción';
     const currentStatus=$('#dfc-z37-screen [data-tournament-id="'+CSS.escape(String(t.id))+'"]')?.closest('.dfc-z37-tournament-body')?.querySelector('.dfc-z37-signup-status');if(currentStatus)currentStatus.textContent=status.textContent;
   }finally{
     signupPending.delete(t.id);
     const currentControl=$('#dfc-z37-screen [data-z37-action="join"]');
     if(currentControl?.dataset.tournamentId===t.id)signupButton(state.items.find(x=>x.id===t.id)||t,currentControl,$('#dfc-z37-screen .dfc-z37-signup-status'));
     if(control.isConnected)control.disabled=!t.can_register&&!t.my_registered;
   }
 }
 const cancelSignupPending=new Set();
 async function prepareTournamentCancel(t,control,status){
   control.hidden=true;
   const owner=accountId();if(!owner||!t?.my_registered||t.state!=='open'||t.preview)return;
   let fresh;
   try{
     const result=await rpc('dfc_web_tournament_signup_cancel_status_v1',{p_tournament:t.id});
     if(result.error)throw result.error;
     fresh=result.data;
     if(owner!==accountId()||!control.isConnected||!canCancelOrbitEntry(fresh,Date.parse(fresh?.server_now||'')))return;
   }catch(_){if(control.isConnected&&owner===accountId())status.textContent='No se pudo comprobar si aún puedes cancelar tu inscripción. Recarga el torneo.';return;}
   const cycle=Number(fresh.signup_cycle);
   if(!Number.isInteger(cycle)||cycle<1||Number(t.signup_cycle)!==cycle)return;
   const offset=Date.parse(fresh.server_now)-Date.now();
   const deadline=Date.parse(fresh.cancel_deadline);
   if(Date.now()+offset>=deadline)return;
   control.hidden=false;
   const expiryTimer=setInterval(()=>{
     if(!control.isConnected||owner!==accountId()||t.entry_declined||Date.now()+offset>=deadline){control.hidden=true;clearInterval(expiryTimer);}
   },1000);
   control.onclick=async()=>{
     if(cancelSignupPending.has(t.id)||owner!==accountId()||!control.isConnected)return;
     if(Date.now()+offset>=deadline){control.hidden=true;status.textContent='Las inscripciones ya cerraron.';return;}
     if(!window.confirm('¿Cancelar tu inscripción a este torneo? Se libera tu plaza y se devuelve lo aportado en la moneda original. Podrás volver a inscribirte si quedan cupos y las inscripciones continúan abiertas.'))return;
     cancelSignupPending.add(t.id);control.disabled=true;status.textContent='Confirmando la cancelación…';
     try{
       const check=await rpc('dfc_web_tournament_signup_cancel_status_v1',{p_tournament:t.id});
       if(check.error)throw check.error;
       if(owner!==accountId())return;
       if(!canCancelOrbitEntry(check.data,Date.parse(check.data?.server_now||''))||Number(check.data?.signup_cycle)!==cycle){control.hidden=true;status.textContent='Las inscripciones cerraron o tu inscripción ya no está activa.';return;}
       const result=await rpc('dfc_web_cancel_tournament_signup_v2',{p_tournament:t.id,p_expected_cycle:cycle});
       if(owner!==accountId())return;
       if(result.error||result.data?.status!=='cancelled')throw result.error||Error('No se confirmó la cancelación');
       Object.assign(t,{my_registered:false,my_voluntary_cancelled:true,entry_declined:false,entry_missed:false,can_register:false,signup_cycle:cycle});
       const current=state.items.find(item=>item.id===t.id);
       if(current)Object.assign(current,{my_registered:false,my_voluntary_cancelled:true,entry_declined:false,entry_missed:false,can_register:false,signup_cycle:cycle});
       control.hidden=true;
       status.textContent='Inscripción cancelada. Si pagaste, revisa la devolución en Notificaciones.';
       if(state.screen){const join=state.screen.querySelector('[data-z37-action="join"][data-tournament-id="'+CSS.escape(String(t.id))+'"]');if(join){join.disabled=true;join.textContent='Comprobando cupo…';}}
       const dialog=control.closest('dialog');if(dialog?.open)dialog.close();
       await refresh('tournament',state.screen);
     }catch(error){if(owner===accountId()&&control.isConnected)status.textContent=error?.message||'No se pudo confirmar la cancelación.';}
     finally{cancelSignupPending.delete(t.id);control.disabled=false;}
   };
 }
 const entryRequests = new Set();
 let openingTournamentTable=false;
 let attemptedTournamentTable=null;
 async function openTiebreakWaitReview(t,screen){
   const account=accountId();if(!account)return;
   const view=document.createElement('dialog');
   view.setAttribute('aria-label','Desempate del torneo');
   view.className='dfc-z37-ranking';
   view.innerHTML='<h2>Desempate · mano gratis</h2><p aria-live="polite"></p><div data-watch-tables></div><p data-board aria-label="Fichas jugadas"></p><button type="button" data-my-tie-table>Entrar a mi mesa</button><button type="button" data-close-watch>Salir</button>';
   const status=view.querySelector('[aria-live]'),boards=view.querySelector('[data-board]'),list=view.querySelector('[data-watch-tables]'),enter=view.querySelector('[data-my-tie-table]');
   let watch=null,timer,request=0;
   enter.hidden=true;
   view.querySelector('[data-close-watch]').onclick=()=>view.close();
   view.addEventListener('close',()=>{clearTimeout(timer);++request;view.remove();},{once:true});
   document.body.append(view);view.showModal();
   async function refresh(){
     clearTimeout(timer);const seq=++request;
     if(!view.open)return;
     if(account!==accountId()){view.close();return;}
     const {data,error}=await rpc('dfc_tournament_tiebreak_view_review',{p_tournament:t.id,p_watch:watch});
     if(!view.open||seq!==request||account!==accountId())return;
     if(error){status.textContent='No se pudo cargar el desempate. Reintentando…';enter.hidden=true;timer=setTimeout(refresh,4000);return;}
     if(!data){status.textContent='No tienes una mano de desempate pendiente.';enter.hidden=true;list.replaceChildren();boards.textContent='';return;}
     status.textContent=data.assigned_table?'Tu mesa de desempate está lista.':(data.tables.length?'Esperando el resultado de la otra mesa. Puedes ver sus jugadas.':'Preparando la próxima mano.');
     enter.hidden=!data.assigned_table;
     enter.onclick=async()=>{
       const {data:latest}=await rpc('dfc_tournament_tiebreak_view_review',{p_tournament:t.id,p_watch:null});
       if(!view.open||account!==accountId())return;
       if(!latest?.assigned_table){void refresh();return;}
       view.close();
       await openAssignedTournamentTable({...t,entry_engine_table_id:latest.assigned_table,playing_auto:false},screen,true,account);
     };
     list.replaceChildren();
     for(const [n,table] of data.tables.entries()){
       const option=document.createElement('button');option.type='button';
       option.textContent='Ver mesa '+(n+1);option.setAttribute('aria-pressed',String(watch===table.table_id));
       option.onclick=()=>{watch=table.table_id;void refresh();};list.append(option);
     }
     boards.textContent=data.board.map(tile=>tile.a+' | '+tile.b).join('   •   ');
     timer=setTimeout(refresh,2500);
   }
   void refresh();
 }
 function tournamentOrbitButtonReview(t,secondsLeft){
   if(!t.my_registered)return t.can_register?'Inscribirme':'Inscripciones cerradas';
   if(secondsLeft>0)return 'Inscrito';
   if(Number(t.entry_engine_table_id)>0)return 'Sentarse en mesa';
   return t.entry_confirmed_at?'Esperando asignación':'Confirmar entrada';
 }
 function assignedTableKey(t){
   return window.dfcTournamentIdentity?.assignedKey(accountId(),t.id,t.entry_engine_table_id)||accountId()+':'+t.id+':'+t.entry_engine_table_id;
 }
 async function openAssignedTournamentTable(t,screen,retry=false,orbitAccount=''){
   const tableId=Number(t?.entry_engine_table_id),account=accountId();
   const canOpen=()=>account&&account===accountId()&&(orbitAccount?orbitAccount===account:screen&&state.screen===screen&&!state.infoOpen)&&!document.hidden&&
     !window.dominoSpectatorMode&&!$('#dominoTablePanel')?.classList.contains('active');
   if(!tableId||openingTournamentTable||!canOpen())return;
   const key=assignedTableKey(t);
   if(!retry&&attemptedTournamentTable?.key===key)return;
   attemptedTournamentTable={key,failed:false};
   openingTournamentTable=true;
   updateTournamentEntry(state.items[state.slide]);
   try{
     const {data,error}=await rpc('rf_domino_resume_v11',{p_table_id:tableId});
     if(error||data===false)throw error||Error('El asiento no está disponible');
     if(!canOpen()){
       if(state.screen===screen)attemptedTournamentTable=null;
       return;
     }
     if(t.playing_auto){
       const control=await rpc('dfc_z29_table_screen',{p_table_id:tableId,p_inside:true});
       if(control.error||!control.data?.ok)throw Error('Comprueba tu mesa asignada e inténtalo otra vez.');
       if(!canOpen())return;
     }
     dominoCurrentTableId=tableId;
     dominoViewAway=false;
     dominoResetTableEffects();
     hide('gamesPanel');
     hide('dominoLobbyPanel');
     show('dominoTablePanel');
     cleanup();
     dominoAcquireWakeLock().catch(()=>{});
     dominoForceLandscape().catch(()=>{});
     dominoStartPolling();
     await dominoHeartbeat(true);
     await dominoStartRealtime();
     await loadDominoState(true);
     finishEntryCountdown(account,t.id);
     return true;
   }catch(error){
     if(state.screen===screen){
       attemptedTournamentTable.failed=true;
       const slide=state.items.findIndex(item=>item.id===t.id&&Number(item.entry_engine_table_id)===tableId);
       if(!retry&&!state.infoOpen&&slide>=0&&slide!==state.slide){
         state.slide=slide;
         drawSlide();
       }
     }
     console.warn('Entrada a la mesa de torneo:',error);
   }finally{
     openingTournamentTable=false;
     if(state.screen===screen)updateTournamentEntry(state.items[state.slide]);
   }
 }
 function tournamentEntry(t){
   return t.my_registered && (t.entry_eliminated_at||t.final_position||(['open','locked','running','settlement_pending','settled'].includes(t.state)&&t.entry_deadline));
 }
 function updateTournamentEntry(t){
   const panel=$('#dfc-z37-content [data-tournament-entry]');
   if(!panel || panel.dataset.tournamentEntry!==t?.id)return;
   const note=panel.querySelector('[data-entry-time]');
   const button=panel.querySelector('[data-entry-action]');
   const now=Date.now()+(t.clockOffset||0);
   const seconds=Math.max(0,Math.ceil((Date.parse(t.entry_deadline)-now)/1000));
   const started=now>=Date.parse(t.starts_at);
   const assigned=Boolean(t.entry_engine_table_id);
   const failed=assigned&&attemptedTournamentTable?.key===assignedTableKey(t)&&attemptedTournamentTable.failed;
   const canRelease=Boolean(t.entry_other_table&&!t.entry_confirmed_at&&!t.entry_missed&&!t.entry_closed_at&&started&&seconds>0);
   const inactive=Boolean((t.entry_confirmed_at&&!canRelease)||t.entry_missed||t.entry_closed_at||t.entry_eliminated_at||['running','settlement_pending','settled'].includes(t.state));
   button.hidden=!assigned&&inactive;
   button.disabled=assigned?openingTournamentTable:inactive||!started||seconds===0||entryRequests.has(t.id);
   button.classList.toggle('dfc41-resume',!!(assigned&&t.playing_auto));
   const label=assigned?(t.playing_auto?'▶ Retomar partida':'Abrir mi mesa'):canRelease?'Confirmar entrada':'Entrar';
   if(button.textContent!==label)button.textContent=label;
   let message;
   if(t.state==='settled'&&t.final_position){
     message='Puesto final: '+signupFormat.format(t.final_position)+'.º'+(Number(t.my_prize_fc)>0?' · Premio: '+signupFormat.format(t.my_prize_fc)+' FC':'')+(Number(t.my_prize_diamonds)>0?' · '+signupFormat.format(t.my_prize_diamonds)+' diamantes acreditados':'');
   }else if(t.state==='settlement_pending'&&t.final_position){
     message='Puesto final: '+signupFormat.format(t.final_position)+'.º · Liquidación pendiente.';
   }else if(t.entry_eliminated_at){
     message='Has perdido. Se liberó tu asiento en el torneo. Consulta tu puesto e historial en Ver información.';
   }else if(t.entry_missed){
     const terms=signupTerms(t);
     message=(t.entry_declined?'Cancelaste la entrada. ':'No entraste a tiempo. ')+(terms.currency==='free'?'Se liberó tu plaza.':refundText(terms));
   }else if(t.entry_engine_table_id){
     message=openingTournamentTable?'Abriendo tu mesa '+t.entry_table_no+'…':
       failed?'Tu asiento sigue asignado. Puedes volver a abrir la mesa.':'Mesa '+t.entry_table_no+' lista.';
   }else if(t.entry_other_table){
     message=t.entry_confirmed_at?'Entrada confirmada. Termina tu partida actual, recibe tus premios y te llevaremos al torneo.':'Estás jugando en otra mesa. Confirma para entrar al torneo cuando finalice tu partida (por puntos, al alcanzar la meta).';
   }else if(t.entry_table_no){
     message='Mesa '+t.entry_table_no+' asignada. Preparando el inicio.';
   }else if(t.entry_confirmed_at&&t.entry_closed_at){
     message='Entrada confirmada. Tu plaza está reservada; entrarás automáticamente cuando tu mesa esté lista.';
   }else if(t.entry_confirmed_at){
     message='Entrada confirmada. Se asignarán las mesas al cerrar la entrada.';
   }else if(seconds===0 || t.entry_closed_at){
     message='Terminó el tiempo para entrar. Verificando tu inscripción…';
   }else if(!started){
     message='Podrás entrar al inicio. Tendrás '+t.entry_minutes+(t.entry_minutes===1?' minuto.':' minutos.');
   }else{
     message='Tiempo para entrar: '+Math.floor(seconds/60)+':'+String(seconds%60).padStart(2,'0');
   }
   if(note.textContent!==message)note.textContent=message;
 }
 async function confirmTournamentEntry(t,button,orbitFeedback=null){
   if((button.disabled&&!orbitFeedback)||entryRequests.has(t.id))return;
   if(t.entry_other_table&&!window.confirm('¿Confirmar entrada al torneo? Terminarás tu partida vigente, recibirás tus premios y pasarás automáticamente al torneo. En Por puntos, terminarás la meta completa.'))return;
   const screen=state.screen;
   const feedback=orbitFeedback||button.closest('[data-tournament-entry]')?.querySelector('[role="status"]');
   const entryAccount=accountId();
   if(!feedback||!entryAccount)return;
   entryRequests.add(t.id);
   updateTournamentEntry(t);
   feedback.textContent='Confirmando entrada…';
   try{
     const {data,error}=await rpc('dfc_z39_confirm_tournament_entry',{p_tournament:t.id});
     if(entryAccount!==accountId())return;
     if(error)throw Error(error.message);
     if(data?.status==='cancelled'){
       if(state.screen===screen)await refresh('tournament',screen);
       return;
     }
     if(data?.status!=='confirmed')throw Error('El servidor no confirmó la entrada');
     t.entry_confirmed_at=data.confirmed_at;
     rememberTournamentEntry(accountId(),true);
     startEntryCountdown(t,entryAccount);
     if(state.screen===screen){
       const current=state.items.find(item=>item.id===t.id);
       if(current){current.entry_confirmed_at=t.entry_confirmed_at;current.entry_other_table=t.entry_other_table;}
     }
     feedback.textContent=t.entry_other_table?'Entrada confirmada. Finaliza tu partida; tu plaza está reservada.':'';
   }catch(error){
     feedback.textContent=error.message||'No se pudo confirmar la entrada';
   }finally{
     entryRequests.delete(t.id);
     updateTournamentEntry(t);
   }
 }
 function refundText(terms){
   if(terms.currency==='diamonds')return 'Se devolvieron '+terms.label+' a tu cartera.';
   if(terms.currency==='free')return 'Se liberó tu plaza.';
   return 'Consulta la devolución de '+signupFormat.format(terms.fc)+' FC en Notificaciones. La tarjeta no vence.'+(terms.currency==='both'?' Los '+signupFormat.format(terms.diamonds)+' diamantes se devolvieron a tu cartera.':'');
 }
 function signupStateNote(t){
   if (t.state==='cancelled') {
     const terms=signupTerms(t);
     return 'El torneo fue cancelado. '+(terms.currency==='free'
       ?'Tu inscripción gratuita quedó cancelada.'
       :refundText(terms));
   }
   if (t.state==='locked') return 'Inscripciones cerradas. Se alcanzó el mínimo de jugadores.';
   if(t.my_voluntary_cancelled&&t.can_register)return 'Cancelaste tu inscripción. Puedes volver a inscribirte mientras haya cupos.';
   if(t.state==='scheduled'||(t.state==='open'&&!t.can_register&&!t.my_registered)){
     const closes=Date.parse(t.registration_closes_at);
     if(closes<=Date.now()+(t.clockOffset||0))return 'Pasó la hora de cierre de inscripción.';
     if(t.state==='scheduled')return 'Administración aún no ha abierto las inscripciones.';
   }
   return '';
 }
function fixedClock(t,host){
 if(!t?.id||t.preview||!['scheduled','open','locked'].includes(t.state)||!Date.parse(t.starts_at))return;
 const title=host.querySelector('.dfc-z37-title'),bar=host.querySelector('.dfc-z37-bar');
 if(!title||!bar)return;
 const group=document.createElement('div');group.style.cssText='display:grid;grid-template-columns:minmax(0,1fr) auto;gap:7px;align-items:center;text-align:left';
 const labels=document.createElement('div'),ball=document.createElement('div');
 bar.before(group);group.append(labels,ball);labels.append(bar,title.parentElement);
 ball.dataset.fixedClock=t.id;ball.style.cssText='width:clamp(56px,13vmin,82px);aspect-ratio:1;display:block';
 const root=ball.attachShadow({mode:'open'});
 root.innerHTML='<link rel="stylesheet" href="./orbita-art.css"><style>section{border-radius:50%;height:100%;background:conic-gradient(#50edff var(--arc),#374561 0);display:grid;place-items:center;box-shadow:0 0 9px #26d3ff66}div{width:92%;height:92%;border-radius:50%;display:grid;place-items:center;background:#101439;position:relative}i{position:absolute;inset:0;border-radius:50%;opacity:.78}time{position:relative;font:800 clamp(10px,2.2vmin,14px)/1.08 system-ui;text-align:center;white-space:pre;color:white;text-shadow:0 1px 3px black;background:#050c28aa;border-radius:7px;padding:2px}</style><section><div><i class="astro"></i><time></time></div></section>';
 root.querySelector('i').style.setProperty('--art',({'Nebulosa':0,'Órbita':50,'Eclipse':100}[t.orbit_design]??50)+'%');
 refreshClock(t,host);
}
function refreshClock(t,host){
 const el=host?.querySelector('[data-fixed-clock]');if(!el||el.dataset.fixedClock!==t?.id)return;
 const end=Date.parse(t.starts_at),left=Math.max(0,Math.ceil((end-Date.now()-(t.clockOffset||0))/1000));
 const total=Math.max(1,(end-Date.parse(t.orbit_created))/1000||left),pad=v=>String(Math.floor(v)).padStart(2,'0');
 el.style.setProperty('--arc',Math.min(360,360*left/total)+'deg');
 el.shadowRoot.querySelector('time').textContent=!left?'Inicio':(left>=86400?Math.floor(left/86400)+' d\n':'')+(left>=3600?pad(left%86400/3600)+':':'')+pad(left%3600/60)+':'+pad(left%60);
}
 function drawSlide(){
  const host=$('#dfc-z37-content');if(!host)return;
  if(!state.items.length){
   host.ontouchstart=host.ontouchmove=host.ontouchend=host.ontouchcancel=null;
   host.innerHTML=state.catalogStatus==='ready'?'<p role="status">No hay torneos disponibles en este momento.</p>':catalogNotice();
   return;
  }
  const slides=state.items;
  state.slide=(state.slide+slides.length)%slides.length;
  const t=slides[state.slide],accent=Object.hasOwn(accents,t.artwork_key)?accents[t.artwork_key]:accents.gold_blue;
  host.style.setProperty('--accent',accent);
  if(t.id&&!t.preview)queueMicrotask(()=>{
   if(!host.isConnected||state.items[state.slide]?.id!==t.id||host.querySelector('[data-roster]'))return;
   const show=document.createElement('button');show.type='button';show.dataset.roster='';show.className='dfc41-roster';
   show.textContent='Jugadores inscritos · '+(t.registered_count||0);
   (host.querySelector('.dfc-z37-tournament-body')||host).append(show);
   show.onclick=async()=>{
    const d=document.createElement('dialog');d.className='dfc41-panel dfc-roster-styled';
    if(!document.getElementById('dfcStyledRosterTheme')){
     const style=document.createElement('style');style.id='dfcStyledRosterTheme';
     style.textContent=`
.dfc41-panel.dfc-roster-styled{width:min(92vw,28rem);max-height:87dvh;box-sizing:border-box;overflow:auto;overscroll-behavior:contain;padding:1rem;border:1px solid #7861a2;border-radius:1.2rem;background:linear-gradient(145deg,#231b38,#12192c);color:#f8f0ff}
.dfc-roster-styled .exit41{background:#ac2843;color:white;border:1px solid #ff9eaf;min-height:44px;padding:.4rem .85rem;border-radius:.7rem;font-weight:750}
.dfc-roster-styled h2{margin:.6rem 0 .2rem;font-size:1.25rem;color:#ffe4a2}
.dfc-roster-styled .dfc-roster-summary:not([hidden]){display:flex;align-items:center;gap:.65rem;margin:.65rem 0}
.dfc-roster-styled [data-roster-total]{flex:none;width:3.8rem;aspect-ratio:1;display:grid;place-content:center;text-align:center;border-radius:50%;background:radial-gradient(ellipse at 27% 23%,#6a57ad,#29204e 68%,#15132d);border:1px solid #bc9cff;box-shadow:inset 0 0 .65rem #b098ed45;color:#fff}
.dfc-roster-styled [data-roster-total] span:first-child{line-height:1.05;font-size:1.25rem;font-weight:800}
.dfc-roster-styled [data-roster-total] span+span{font-size:.6rem}
.dfc-roster-styled .dfc-roster-counts{flex:1;display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:.27rem}
.dfc-roster-styled .dfc-roster-counts div{display:flex;flex-direction:column;gap:.15rem;text-align:center;border:1px solid #77cbb0;border-radius:.65rem;padding:.3rem .15rem;background:#263c41;color:#c7f7e8;font-size:.68rem;min-width:0;overflow-wrap:anywhere}
.dfc-roster-styled .dfc-roster-counts div:nth-child(2){border-color:#f2cd84;color:#ffe6a7;background:#423326}
.dfc-roster-styled .dfc-roster-counts div:nth-child(3){border-color:#ed92a8;color:#ffd8e1;background:#492a3a}
.dfc-roster-styled .dfc-roster-counts strong{font-size:1rem;font-variant-numeric:tabular-nums}
.dfc-roster-styled ol{list-style:none;margin:.25rem 0 0;padding:0 .2rem 0 0;max-height:min(45dvh,19rem);overflow:auto;overscroll-behavior:contain;scrollbar-width:thin}
.dfc-roster-styled ol li{display:flex;align-items:center;gap:.55rem;padding:.5rem .55rem;margin:.33rem 0;border:1px solid #665781;border-radius:.75rem;background:linear-gradient(135deg,#382953,#272139);min-height:2.5rem}
.dfc-roster-styled ol li img{width:1.9rem;height:1.9rem;object-fit:cover;border-radius:50%}
.dfc-roster-styled .dfc-roster-name{font-weight:750;overflow-wrap:anywhere;flex:1}
.dfc-roster-styled .dfc-roster-phase{background:#21172e;color:#eadbff;border-radius:999px;padding:.13rem .36rem;font-size:.66rem;text-align:center}
@media(max-width:360px){.dfc-roster-styled [data-roster-total]{width:3.15rem}.dfc-roster-styled .dfc-roster-summary{gap:.38rem}}
`;
     document.head.append(style);
    }
    d.setAttribute('aria-label','Jugadores inscritos');
    d.innerHTML='<button type="button" class="exit41">× Salir</button><h2>Jugadores inscritos</h2><strong data-event-name></strong>'+
     '<div class="dfc-roster-summary" hidden><div data-roster-total><span data-count="all">0</span><span>Inscritos</span></div>'+
     '<div class="dfc-roster-counts"><div><strong data-count="play">0</strong><span>En juego</span></div>'+
     '<div><strong data-count="auto">0</strong><span>En automático</span></div><div><strong data-count="out">0</strong><span>Eliminados</span></div></div></div>'+
     '<p role="status">Consultando…</p><ol aria-label="Lista de jugadores inscritos"></ol>';
    d.querySelector('[data-event-name]').textContent=t.name;document.body.append(d);d.showModal();d.querySelector('button').onclick=()=>d.close();
    const user=accountId(),status=d.querySelector('p');let busy=false;
    async function refreshPlayers(){
     if(accountId()!==user){d.close();return}
     if(busy||document.hidden)return;busy=true;
     try{
      const {data,error}=await rpc('dfc_roster_041',{p_event:t.id});if(error||!Array.isArray(data))throw Error();
      if(!d.open||user!==accountId())return;
      const count=(...names)=>data.filter(x=>names.includes(x.phase)).length;
      const counts={all:data.length,play:count('Jugando','Automático','Recompra'),auto:count('Automático'),out:count('Eliminado')};
      for(const [key,value] of Object.entries(counts))d.querySelector('[data-count="'+key+'"]').textContent=String(value);
      d.querySelector('.dfc-roster-summary').hidden=false;
      status.textContent=data.length?'':'Aún no hay jugadores inscritos.';
      const list=d.querySelector('ol');list.replaceChildren();
      for(const p of data){
       const li=document.createElement('li');
       if(/^https:\/\//i.test(p.avatar||'')){const img=document.createElement('img');img.src=p.avatar;img.alt='';img.loading='lazy';img.referrerPolicy='no-referrer';img.onerror=()=>img.remove();li.append(img)}
       const name=document.createElement('span');name.className='dfc-roster-name';
       name.textContent=(p.place?p.place+'.º · ':'')+p.player_name;
       const phase=document.createElement('span');phase.className='dfc-roster-phase';phase.textContent=p.phase;
       li.append(name,phase);list.append(li);
      }
     }catch{status.textContent='No se pudo consultar la lista. Vuelve a abrirla.'}finally{busy=false}
    }
    const timer=t.state==='settled'?null:setInterval(refreshPlayers,12000);d.onclose=()=>{clearInterval(timer);d.remove()};void refreshPlayers();
   };
  });
  const cancelled=t.state==='cancelled',note=signupStateNote(t),entry=tournamentEntry(t);
  const labels={cancelled:'Cancelado',scheduled:'Programado',open:'Inscripciones abiertas',locked:'Grupo confirmado',
    running:'En curso',settlement_pending:'Liquidación pendiente',settled:'Finalizado'};
  const stateLabel=labels[t.state]||t.state;
  const startsOn=t.starts_at?new Date(t.starts_at).toLocaleString('es-DO',{
    timeZone:'America/Santo_Domingo',dateStyle:'short',timeStyle:'short'
  }):'Pendiente';
  const facts=t.preview?'':'<dl class="dfc-z37-tournament-facts"><div><dt>Inscripción</dt><dd class="dfc-z37-tournament-price">'+
    esc(signupTerms(t).label)+'</dd></div><div><dt>Inscritos</dt><dd>'+esc(t.registered_count||0)+
    '</dd></div><div><dt>Inicio</dt><dd>'+esc(startsOn)+'</dd></div></dl>';
  const peek=(n)=>{const other=slides[(state.slide+n+slides.length)%slides.length];return '<button type="button" class="dfc-tournament-peek" data-z37-nav="'+n+'" aria-label="Ver '+esc(other.name)+'"><strong>'+esc(other.name)+'</strong></button>'};
  host.innerHTML=catalogNotice()+'<div class="dfc-tournament-deck" '+(slides.length===1?'data-single':'')+'>'+(slides.length>1?peek(-1):'')+'<article class="dfc-z37-card dfc-z37-tournament-card">'+
   '<div class="dfc-z37-tournament-body"'+(entry?' data-tournament-entry="'+esc(t.id)+'"':'')+'>'+
   '<p class="dfc-z37-bar"><b>'+esc(stateLabel)+'</b></p>'+
   '<div><h2 class="dfc-z37-title">'+esc(t.name)+'</h2>'+(t.description?'<p class="dfc-z37-tournament-desc">'+esc(t.description)+'</p>':'')+'</div>'+
   (!cancelled&&Number(t.guaranteed_fc)>0?'<aside class="dfc-z37-guaranteed-prize"><strong>'+esc(t.prize_funded?'Premio garantizado':'Premio previsto')+' · '+esc(signupFormat.format(t.guaranteed_fc))+' FC</strong><span> '+(t.prize_funded?'Aportado por Administración':'Aporte de Administración pendiente de reserva')+'</span></aside>':'')+
   facts+
   '<div class="dfc-z37-actions">'+(entry?'<button type="button" class="dfc-z37-btn dfc-z37-primary" data-entry-action>Entrar</button>':cancelled?'':'<button class="dfc-z37-btn dfc-z37-primary" data-z37-action="join" data-tournament-id="'+esc(t.id||'')+'" '+(t.my_registered||(t.can_register&&!signupPending.has(t.id))?'':'disabled')+'>'+(t.my_registered?'Ver torneo':t.my_voluntary_cancelled?'Volver a inscribirme':'Registrarse')+'</button>')+'<button class="dfc-z37-btn" data-z37-action="info">Reglas y premios</button></div>'+((!entry&&note)||t.preview?'<p class="dfc-z37-note">'+esc(note||'Inscripciones aún cerradas.')+'</p>':'')+'<p class="dfc-z37-signup-status" role="status"></p>'+
   (entry?'<p data-entry-time></p>':'')+'</div></article>'+(slides.length>1?peek(1):'')+'</div>'+
   '<nav class="dfc-z37-controls" aria-label="Carrusel de torneos"><button type="button" class="dfc-z37-btn" data-z37-nav="-1">❮ Anterior</button><div class="dfc-z37-dots">'+slides.map((slide,i)=>'<button type="button" aria-label="'+esc(slide.name)+'" aria-current="'+(i===state.slide)+'" data-z37-nav="'+(i-state.slide)+'"></button>').join('')+'</div><button type="button" class="dfc-z37-btn" data-z37-nav="1">Siguiente ❯</button></nav>';
  fixedClock(t,host);
  const direction=state.coverDirection;state.coverDirection=0;if(direction&&!matchMedia('(prefers-reduced-motion: reduce)').matches){const card=host.querySelector('.dfc-z37-tournament-card');card?.animate?.([{transform:'translateX('+direction*36+'px) scale(.75)',opacity:.55},{transform:'translateX(0) scale(1)',opacity:1}],{duration:190,easing:'ease-out'});host.querySelector('.dfc-tournament-peek[data-z37-nav="'+(-direction)+'"]')?.animate?.([{transform:'translateX('+direction*20+'px) scale(1.12)'},{transform:'translateX(0) scale(.87)'}],{duration:190,easing:'ease-out'});}
  host.querySelectorAll('.dfc-z37-controls > button').forEach(b=>{b.disabled=slides.length<2});
  host.querySelectorAll('[data-z37-nav]').forEach(b=>b.onclick=()=>{state.lastInteraction=Date.now();if(!state.infoOpen&&slides.length>1&&Number(b.dataset.z37Nav)!==0){window.dfcCarouselTick?.();state.coverDirection=Math.sign(Number(b.dataset.z37Nav));state.slide+=Number(b.dataset.z37Nav);drawSlide()}});
  let start=null,lastX=0,dragTravel=0,dragTicks=0;
  host.ontouchstart=ev=>{start=ev.touches.length===1?ev.touches[0]:null;lastX=start?.clientX||0;dragTravel=0;dragTicks=0;state.lastInteraction=Date.now();if(start&&slides.length>1)window.dfcPrepareCarouselSound?.()};
  host.ontouchmove=ev=>{if(!start||ev.touches.length!==1||slides.length<2||state.infoOpen)return;const p=ev.touches[0];if(Math.abs(p.clientX-start.clientX)<=Math.abs(p.clientY-start.clientY))return;dragTravel+=Math.abs(p.clientX-lastX);lastX=p.clientX;if(dragTravel>=26){dragTravel%=26;dragTicks++;window.dfcCarouselTick?.()}};
  host.ontouchcancel=()=>{start=null};
  host.ontouchend=ev=>{if(!start)return;const end=ev.changedTouches[0];const distance=end.clientX-start.clientX;const vertical=end.clientY-start.clientY;start=null;
    if(slides.length>1&&Math.abs(distance)>45 && Math.abs(distance)>Math.abs(vertical) && !state.infoOpen){if(!dragTicks)window.dfcCarouselTick?.();state.coverDirection=distance<0?1:-1;state.slide+=state.coverDirection;state.lastInteraction=Date.now();drawSlide()}
  };
  const enter=host.querySelector('[data-entry-action]');
  if(enter){
    updateTournamentEntry(t);
    enter.onclick=()=>{
      state.lastInteraction=Date.now();
      if(t.entry_engine_table_id)void openAssignedTournamentTable(t,state.screen,true);
      else void confirmTournamentEntry(t,enter);
    };
  }
  const join=host.querySelector('[data-z37-action=join]');
  if(join){const status=host.querySelector('.dfc-z37-signup-status');signupButton(t,join,status);join.onclick=()=>t.my_registered?info(t):rechargeQuote(t)?openSignupPromoter(t):registerTournament(t,join,status);void recheckSignup(t,()=>{if(join.isConnected){status.textContent='';signupButton(t,join,status);}});}
  host.querySelector('[data-z37-action=info]').onclick=()=>info(t);
  if(t.my_registered&&t.state==='open'&&!t.preview){
    const button=document.createElement('button');button.type='button';button.className='dfc-z37-btn';button.dataset.cancelSignup='';button.textContent='Cancelar inscripción';button.style.cssText='color:#fff;background:#a5324c;border-color:#f596ad';button.hidden=true;
    host.querySelector('.dfc-z37-actions').append(button);
    void prepareTournamentCancel(t,button,host.querySelector('.dfc-z37-signup-status'));
  }
 }
 function info(t){
  if(state.infoOpen)return;
  state.lastInteraction=Date.now();
  state.infoOpen=true;const screen=state.screen;const v=document.createElement('dialog');v.className='dfc-z37-summary dfc-z37-tournament-info dfc-rules-art';v.setAttribute('aria-label','Información del torneo');
  const floor=t.max_negative_diamonds>0?'-'+t.max_negative_diamonds:'0';
  if(!document.getElementById('dfcRulesArtStyle')){
    const style=document.createElement('style');style.id='dfcRulesArtStyle';
    style.textContent=`
.dfc-z37-tournament-info.dfc-rules-art{box-sizing:border-box;width:min(94vw,34rem);max-height:88dvh;overflow:auto;overscroll-behavior:contain;padding:clamp(.75rem,3vw,1.25rem);border-radius:1.55rem;border:1px solid #a382d9;background:radial-gradient(ellipse at 40% 0,#43316e,#231c3c 62%,#14192d);color:#fbf3ff;text-align:left;scrollbar-width:thin}
.dfc-rules-art .dfc-rules-hero{display:flex;align-items:center;gap:.7rem;margin:0 0 .65rem}
.dfc-rules-art .dfc-rules-hero img{width:clamp(48px,15vw,72px);aspect-ratio:1;object-fit:contain;flex:none}
.dfc-rules-art .dfc-rules-hero h3{margin:0;color:#ffe6a2;font-size:clamp(1.15rem,4vw,1.65rem);overflow-wrap:anywhere}
.dfc-rules-art .dfc-rules-hero small{font-weight:750;letter-spacing:.09em;color:#d8c6f4}
.dfc-rules-art .dfc-rules-topics{display:grid;gap:.45rem;grid-template-columns:repeat(2,minmax(0,1fr));margin:.6rem 0}
.dfc-rules-art .dfc-rules-topic{display:grid;align-content:start;grid-template-columns:1.65rem minmax(0,1fr);gap:.42rem;padding:.56rem;border:1px solid var(--tone,#a992d8);border-radius:.82rem;background:#242036;background:linear-gradient(145deg,color-mix(in srgb,var(--tone,#a992d8) 23%,#211b32),#211b32 74%);box-shadow:inset 0 1px #ffffff20,0 2px 0 #0d0d20}
.dfc-rules-art .dfc-rules-topic b{color:var(--tone,#eedfff);display:block;line-height:1.16}
.dfc-rules-art .dfc-rules-topic p{margin:.24em 0 0;line-height:1.32;font-size:.83rem;overflow-wrap:anywhere}
.dfc-rules-art .dfc-rules-topic span[aria-hidden]{display:grid;place-content:center;width:1.65rem;height:1.65rem;border-radius:45%;border:1px solid var(--tone,#a992d8);background:#382c54;background:color-mix(in srgb,var(--tone,#a992d8) 24%,#20183a)}
.dfc-rules-art .dfc-z39-prize-pool{border-color:#efcd79;background:#342742;border-radius:.9rem}

.dfc-rules-art .dfc-rules-topic{width:100%;cursor:pointer;text-align:left;color:#171225;background:linear-gradient(140deg,#ffffff44,transparent 61%),var(--tone);box-shadow:inset 0 1px #ffffff7a,0 3px 0 #08081b;min-height:44px;border-color:#f7ecff65}
.dfc-rules-art .dfc-rules-topic b{color:#1e1032;font-size:.87rem}
.dfc-rules-art .dfc-rules-topic small{display:block;line-height:1.3;margin-top:.15rem;overflow-wrap:anywhere;color:#281c36}
.dfc-rules-art .dfc-rules-topic span[aria-hidden]{border:0;background:#ffffff45}
.dfc-rules-art :is(button,summary):focus-visible{outline:2px solid white;outline-offset:2px}
.dfc-rules-art details[data-prize-disclosure]>summary{padding:.6rem .8rem;margin:.45rem 0;cursor:pointer;color:#221533;background:linear-gradient(130deg,#fff4bb,#e9bd67);border-radius:.62rem;font-weight:800}
.dfc-rules-art .dfc-z39-prize-pool [data-prize-position]{background:#503c65;color:#fff0cd;border:1px solid #cfa971;border-radius:.5rem;padding:.22rem .5rem;min-height:34px;text-align:left}
dialog.dfc-rule-amount[open]{position:fixed;inset:0;margin:auto;width:min(94vw,45rem);height:92dvh;max-width:none;max-height:none;box-sizing:border-box;border:0;background:transparent;padding:.3rem;overflow:visible;color:#fff;box-shadow:none}
.dfc-rule-amount::backdrop{background:#030818a8}
.dfc-rules-art .dfc-z37-btn[data-info-close]{background:#a5324c;color:white;border-color:#f596ad;min-height:44px;margin:.55rem 0 .1rem}
@media(max-width:400px){.dfc-rules-art .dfc-rules-topics{grid-template-columns:minmax(0,1fr)}}
@media (orientation:landscape) and (min-width:620px){
 .dfc-z37-tournament-info.dfc-rules-art[open]{width:min(94vw,52rem);display:grid;grid-template-columns:minmax(8rem,27%) minmax(0,1fr);gap:.85rem;overflow:hidden;padding:.8rem;align-items:stretch}
 .dfc-rules-art .dfc-rules-hero{align-self:center;flex-direction:column;text-align:center;margin:0;gap:.35rem}
 .dfc-rules-art .dfc-rules-hero img{width:clamp(92px,24dvh,155px);max-width:100%;height:auto}
 .dfc-rules-art .dfc-rules-body{min-width:0;max-height:calc(88dvh - 2rem);overflow-y:auto;overscroll-behavior:contain;padding-right:.3rem}
 .dfc-rules-art .dfc-rules-topics{margin-top:.2rem}
}

`;
    document.head.append(style);
  }
  const topic=(icon,label,value,tone)=>'<button type="button" class="dfc-rules-topic" style="--tone:'+tone+'"><span aria-hidden="true">'+icon+'</span><span><b>'+label+'</b><small>'+esc(value)+'</small></span></button>';
  const localTime=value=>{
    if(!value)return '';
    if(!/^\d{4}-\d{2}-\d{2}T/.test(String(value)))return String(value);
    const date=new Date(value);
    return Number.isFinite(date.getTime())?new Intl.DateTimeFormat('es-DO',{dateStyle:'medium',timeStyle:'short',timeZone:'America/Santo_Domingo'}).format(date):'';
  };
  const starts=localTime(t.starts_at), registrationClose=localTime(t.registration_closes_at), entryClose=localTime(t.entry_deadline);
  let topics='';
  if(t.state==='cancelled')topics=topic('⛔','Torneo cancelado',signupStateNote(t),'#ffadb3');
  else if(t.preview)topics=topic('🕓','Próximamente','La fecha, el aporte y los premios aparecerán cuando se publique un torneo.','#bce4ff');
  else topics=[
    topic('🕓','Inicio',[starts?'Inicio: '+starts:'Inicio por confirmar',registrationClose?'Cierre de inscripción: '+registrationClose:'',entryClose?'Cierre de entrada: '+entryClose:''].filter(Boolean).join(' · '),'#c3d9ff'),
    topic('🎟️','Inscripción',signupTerms(t).label+' · Diamantes iniciales: '+t.diamond_initial,'#9ce8d0'),
    topic('💎','Pases y saldo',t.diamond_pass_cost+' diamantes de torneo por pase · Límite: '+floor+' · Mínimo: '+t.diamond_minimum,'#a9e5ff'),
    topic('🔄','Recompra',t.rebuy_diamonds+' diamantes por '+t.rebuy_fc+' FC · Máximo '+(t.rebuy_max??2)+' por jugador','#ffc998'),
    topic('🏆','Puestos premiados',t.paid_places,'#ffe4a3')
  ].join('');
  v.innerHTML='<header class="dfc-rules-hero"><img alt="" width="72" height="72"><div><small>REGLAS Y PREMIOS</small><h3>'+esc(t.name)+'</h3></div></header>'+
    '<div class="dfc-rules-body">'+(t.description?'<p>'+esc(t.description)+'</p>':'')+'<div class="dfc-rules-topics">'+topics+'</div>'+
    '<button type="button" class="dfc-z37-btn" data-info-close>Salir</button></div>';
  const hero=v.querySelector('.dfc-rules-hero img');hero.addEventListener('error',()=>hero.remove());hero.src=tournamentCover;
  const close=v.querySelector('[data-info-close]');
  if(t.my_registered&&t.state==='open'&&!t.preview){
    const button=document.createElement('button');button.type='button';button.className='dfc-z37-btn';button.dataset.cancelSignup='';button.textContent='Cancelar inscripción';button.style.cssText='color:#fff;background:#a5324c;border-color:#f596ad';button.hidden=true;
    const status=document.createElement('p');status.setAttribute('role','status');close.before(status,button);
    queueMicrotask(()=>void prepareTournamentCancel(t,button,status));
  }
  if(t.final_position){
    const result=document.createElement('p');
    result.textContent='Tu puesto final: '+signupFormat.format(t.final_position)+'.º'+
      (Number(t.my_prize_fc)>0?' · Cofre Flash Coin de '+signupFormat.format(t.my_prize_fc)+' FC':'')+(Number(t.my_prize_diamonds)>0?' · '+signupFormat.format(t.my_prize_diamonds)+' diamantes acreditados':'');
    close.before(result);
  }
  if(!t.preview&&t.state!=='cancelled'){
    const summary=document.createElement('section');
    summary.className='dfc-z39-prize-pool';
    summary.dataset.tournamentPrize=t.id;summary.dataset.styledPrizePool='';
    summary.hidden=true;renderPrizePool(summary,t.prize_pool);
    const entry=document.createElement('button');entry.type='button';entry.className='dfc-rules-topic dfc-prize-orb-button';
    entry.style.setProperty('--tone','#f5d488');
    entry.innerHTML='<span aria-hidden="true">🏆</span><span><b>Bote de premios</b><small>Ver el total y el importe por puesto</small></span>';
    entry.onclick=()=>showAmount('Bote de premios',summary.querySelector('[data-prize-total]')?.textContent||'Importe pendiente de confirmar.','#ffe4a3','🏆',entry,summary);
    close.before(entry,summary);
  }
  if(t.entry_confirmed_at&&!t.entry_missed&&['running','settlement_pending','settled'].includes(t.state)){
    const ranking=document.createElement('button');
    ranking.type='button';ranking.className='dfc-z37-btn';
    ranking.textContent='Ver clasificación y eliminados';
    ranking.onclick=()=>{v.close();openTournamentRanking(t.id);};
    close.before(ranking);
  }
  if(t.state==='settlement_pending'){
    const button=document.createElement('button');
    button.type='button';button.className='dfc-z37-btn';button.textContent='Ver desempate';
    button.onclick=()=>{v.close();void openTiebreakWaitReview(t,screen);};
    close.before(button);
  }
  screen.append(v);
  close.onclick=()=>v.close();
  const showAmount=(label,value,tone,symbol,focus,content=null)=>{
    if(!v.open||(!value&&!content))return;
    const orb=document.createElement('dialog');orb.className='dfc-rule-amount';
    orb.setAttribute('aria-label',label);orb.style.setProperty('--tone',tone);
    const surface=document.createElement('div');surface.className='dfc-native-surface';surface.style.height='100%';orb.append(surface);
    const root=surface.attachShadow({mode:'open'});
    const source=document.querySelector('[data-dfc-tournament-orbit="'+CSS.escape(String(t.id||''))+'"]')?.shadowRoot?.querySelector('section[data-tournament-entry]');
    const currentArt=source?.style.getPropertyValue('--art')||'50%';
    root.innerHTML='<link rel="stylesheet"><style></style><div class="dfc-native-frame">'+
      '<button class="dfc-native-exit" type="button">× Salir</button>'+
      '<div class="dfc-native-orb"><div class="astro" aria-hidden="true"></div>'+
      '<div class="dfc-native-content"><h2></h2><p></p></div></div></div>';
    root.querySelector('link').href=new URL('./orbita-art.css',scriptUrl).href;
    const style=root.querySelector('style');
    style.textContent=`
.dfc-native-frame{position:relative;height:100%;display:grid;grid-template-rows:46px minmax(0,1fr);justify-items:center;align-items:center}
.dfc-native-exit{justify-self:end;align-self:start;min-height:44px;padding:.36rem .9rem;border:1px solid #ffbbc6;border-radius:100px;background:#a5324c;color:white;font:800 .94rem system-ui}
.dfc-native-orb{position:relative;isolation:isolate;width:min(80vw,calc(87dvh - 46px),26rem);aspect-ratio:1;display:grid;place-items:center;--arc:360deg}
.dfc-native-orb::after{content:"";position:absolute;inset:1%;pointer-events:none;border-radius:50%;background:conic-gradient(#fff3a3 var(--arc,360deg),#ffffff15 0);mask:radial-gradient(closest-side,transparent 95%,black 96%);-webkit-mask:radial-gradient(closest-side,transparent 95%,black 96%);filter:drop-shadow(0 0 4px gold)}
.astro{position:absolute;inset:0;mix-blend-mode:screen;z-index:0;border-radius:50%;animation:spin 60s linear infinite}
@keyframes spin{to{transform:rotate(360deg)}}@media(prefers-reduced-motion:reduce){.astro{animation:none}}
.dfc-native-content{position:absolute;inset:21% 15%;overflow:auto;overscroll-behavior:contain;scrollbar-width:thin;text-align:center;color:white;text-shadow:0 2px 6px black;display:block}
.dfc-native-content h2{font:750 clamp(13px,2.6dvh,22px) system-ui;margin:.18rem 0;color:#ffe279;overflow-wrap:anywhere}
.dfc-native-content p{font:900 clamp(14px,4.2dvh,29px) system-ui;margin:.3rem 0;overflow-wrap:anywhere}
.dfc-native-content .dfc-z39-prize-pool{text-align:left;font:650 .8rem system-ui}
.dfc-native-content .dfc-z39-prize-pool button{background:#081329;color:white;border:2px solid #ffd775;border-radius:.5rem;padding:.25rem .5rem;min-height:36px}
`;
    root.querySelector('.dfc-native-orb').style.setProperty('--art',currentArt);
    root.querySelector('h2').textContent=label;root.querySelector('p').textContent=value;
    const back=root.querySelector('button');
    back.onclick=()=>orb.close();
    if(content){
      const openList=document.createElement('button');openList.type='button';openList.textContent='Ver premios por puesto';openList.style.cssText='background:#ffdf8b;color:#24162f;border:1px solid #fff3c6;border-radius:12px;padding:8px;min-height:44px;font:800 clamp(12px,2.8vmin,16px) system-ui;cursor:pointer';
      root.querySelector('.dfc-native-content').append(openList);
      openList.onclick=()=>{
        const list=document.createElement('dialog');list.className='dfc-z37-prize-list-dialog';
        list.setAttribute('aria-label','Premios por puesto');
        list.style.cssText='box-sizing:border-box;width:min(94vw,620px);max-height:86dvh;overflow:auto;overscroll-behavior:contain;padding:14px;border:1px solid #f5d488;border-radius:18px;background:#17213d;color:white';
        const closeList=document.createElement('button');closeList.type='button';closeList.textContent='× Salir';closeList.className='dfc-z37-btn';closeList.style.cssText='position:sticky;top:0;float:right;background:#a5324c;color:white;z-index:2';
        const table=content.cloneNode(true);table.hidden=false;table.removeAttribute('data-tournament-prize');
        const positions=table.querySelector('ol');
        if(positions){positions.style.cssText='display:grid;gap:8px;margin:12px 0;padding:0 0 0 32px;max-height:none;overflow:visible';positions.querySelectorAll('button').forEach(b=>{const span=document.createElement('span');span.textContent=b.textContent;span.style.cssText='display:block;padding:10px 12px;border:1px solid #cfad67;border-radius:10px;color:#ffe29b;background:#243052;font-weight:800';b.replaceWith(span);});}
        list.append(closeList,table);closeList.onclick=()=>list.close();
        list.addEventListener('close',()=>{list.remove();if(orb.open)openList.focus();},{once:true});
        screen.append(list);list.showModal();
      };
    }
    orb.addEventListener('close',()=>{orb.remove();if(v.open&&focus?.isConnected)focus.focus()},{once:true});
    screen.append(orb);orb.showModal();
  };
  v.querySelectorAll('.dfc-rules-topic:not(.dfc-prize-orb-button)').forEach(item=>{
    item.onclick=()=>showAmount(item.querySelector('b').textContent,item.querySelector('small').textContent,item.style.getPropertyValue('--tone'),item.querySelector('[aria-hidden]').textContent,item);
  });
  v.addEventListener('close',()=>{
    v.remove();if(state.screen!==screen)return;
    state.infoOpen=false;state.lastInteraction=Date.now();
    if(state.pendingSlide){state.pendingSlide=false;drawSlide()}
    $('[data-z37-action="info"]',state.screen)?.focus();
  },{once:true});
  v.showModal();
 }
 function renderPrizePool(summary,pool){
   if(!pool||!Array.isArray(pool.positions))return false;
   const total=Number(pool.total_fc);
   const hasPrior=summary.dataset.totalFc!==undefined;
   const difference=hasPrior?Math.round((total-Number(summary.dataset.totalFc))*100)/100:0;
   const fc=value=>signupFormat.format(value)+' FC';
   if(!summary.firstElementChild){
     summary.innerHTML='<h3><span aria-hidden="true">🪙</span> Bote de premios</h3><p data-prize-total aria-live="polite"></p><p data-prize-change></p>'+
       '<dl></dl><ol aria-label="Premio por puesto"></ol>';
   }
   const heading=$('[data-prize-total]',summary);
   const diamonds=value=>signupFormat.format(value)+' 💎';
   const label=fc(total)+(Number(pool.total_diamonds)>0?' + '+diamonds(pool.total_diamonds):'')+(pool.settled?' · Repartido':'');
   if(heading.textContent!==label)heading.textContent=label;
   if(difference){
     const change=$('[data-prize-change]',summary);
     change.dataset.prizeChange=difference>0?'up':'down';
     change.textContent=(difference>0?'Subió ':'Bajó ')+fc(Math.abs(difference));
   }
   summary.dataset.totalFc=String(total);
   const breakdown=[['Inscritos',signupFormat.format(pool.registered_count)]];
   for(const [name,rule] of [['Flash Coin',pool.payout_fc],['Diamantes',pool.payout_diamonds]])if(rule)breakdown.push(['Reparto '+name,signupFormat.format(rule.admin_pct)+'% Administración · '+rule.prize_pct.map((v,i)=>(i+1)+'º '+signupFormat.format(v)+'%').join(' / ')]);
   if(Number(pool.signup_fc)>0||!Number(pool.sponsor_fc))breakdown.push(['Inscripciones acumuladas',fc(pool.signup_fc)]);
   if(Number(pool.signup_admin_fc)>0)breakdown.push(['Comisión de inscripción',fc(pool.signup_admin_fc)]);
   if(Number(pool.signup_diamonds)>0)breakdown.push(['Inscripciones en diamantes',diamonds(pool.signup_diamonds)]);
   if(Number(pool.signup_admin_diamonds)>0)breakdown.push(['Comisión de diamantes',diamonds(pool.signup_admin_diamonds)]);
   if(Number(pool.sponsor_fc)>0)breakdown.push(['Premio de Administración',fc(pool.sponsor_fc)]);
   breakdown.push(['Recompras al bote · '+signupFormat.format(pool.rebuy_pct)+' %',fc(pool.rebuy_bonus_fc)]);
   const parts=breakdown.map(([name,value])=>'<div><dt>'+name+'</dt><dd>'+value+'</dd></div>').join('');
   const prizes=pool.positions.map(prize=>{ const pos=Number(prize.position),styled=Object.hasOwn(summary.dataset,'styledPrizePool'),hasDiamonds=Number(prize.amount_diamonds)>0;
     const value=(styled&&hasDiamonds&&Number(prize.amount_fc)===0)?diamonds(prize.amount_diamonds):fc(prize.amount_fc)+(hasDiamonds?' + '+diamonds(prize.amount_diamonds):'');
     return '<li value="'+pos+'">'+(styled?'<button type="button" data-prize-position="'+pos+'">'+value+'</button>':value)+'</li>';
   }).join('');
   const detail=$('dl',summary),positions=$('ol',summary);
   if(detail.innerHTML!==parts)detail.innerHTML=parts;
   if(positions.innerHTML!==prizes)positions.innerHTML=prizes;
   return true;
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
 function syncTournamentHandFee(tournament,stage){
   let badge=$('#dfcTournamentHandFee',stage);
   const next=Number(tournament?.next_hand_fee);
   const current=Number(tournament?.current_hand_fee);
   if(!(next>0)||tournament?.is_tiebreak){
     badge?.remove();
     return;
   }
   const host=$('.domino-live-top-controls',stage);
   if(!host)return;
   if(!badge){
     badge=document.createElement('output');
     badge.id='dfcTournamentHandFee';
     host.append(badge);
   }
   const previous=Number(tournament?.previous_hand_fee);
   const rise=!current&&previous>0&&next>previous;
   const label=(current?'Cuota':rise?'La cuota sube a':'Próxima cuota')+' '+(current||next).toLocaleString('es-DO')+' 💎';
   if(badge.textContent!==label)badge.textContent=label;
   badge.classList.toggle('dfc-fee-rising',rise);
 }
 function syncTournamentRebuy(tournament,user,stage){
   let button=$('#dfcTournamentRebuy',stage);
   if(!tournament?.id||!user){
     button?.remove();
     return;
   }
   const host=$('.domino-live-top-controls',stage);
   if(!host)return;
   if(!button){
     button=document.createElement('button');
     button.id='dfcTournamentRebuy';
     button.type='button';
     host.append(button);
   }
   const left=Number(tournament.rebuys_left)||0;
   const deadline=Date.parse(tournament.rebuy_deadline);
   const seconds=Number.isFinite(deadline)
     ?Math.max(0,Math.ceil((deadline-(typeof mfDominoNow==='function'?mfDominoNow():Date.now()))/1000)):null;
   const label='Recomprar · '+(seconds===null?left:seconds+' s');if(button.textContent!==label)button.textContent=label;
   button.disabled=!tournament.can_rebuy||left<1||seconds===0;
   button.onclick=()=>openTournamentRebuy(tournament,user,button);
 }
 function tournamentEliminationView(detail){
   const dictionary=new Map([
     ['rebuy_expired','Venció el plazo de recompra.'],
     ['rebuy_unavailable','Ya no tienes recompras disponibles.'],
     ['rebuy_declined','Decidiste no seguir en el torneo.'],
     ['seat_released','Tu asiento fue liberado.'],
     ['insufficient_diamonds','No alcanzaron los diamantes para seguir.'],
     ['insufficient_points','No alcanzaron los puntos para seguir.']
   ]);
   const reason=typeof detail?.reason==='string'?dictionary.get(detail.reason):null;
   const finite=value=>typeof value==='number'&&Number.isFinite(value)&&value>=0;
   const unit=detail?.reason==='insufficient_points'?'puntos':'diamantes';
   const threshold=unit==='puntos'?detail?.required_points:detail?.required_diamonds;
   const fee=unit==='diamantes'?detail?.next_hand_fee:undefined;
   const balance=detail?.balance;
   const metrics=[];
   if(reason&&finite(balance))metrics.push(['Saldo al salir',balance,unit,'balance']);
   if(reason&&detail.reason!=='seat_released'&&detail.reason!=='rebuy_declined'){
     if(finite(fee))metrics.push(['Cuota',fee,unit,'requirement']);
     if(finite(threshold)&&(!finite(fee)||threshold!==fee))metrics.push(['Mínimo requerido',threshold,unit,'requirement']);
     const requirement=finite(threshold)?threshold:fee;
     if(finite(balance)&&finite(requirement)&&requirement>balance)
       metrics.push(['Te faltaban',requirement-balance,unit,'shortage']);
   }
   return {message:reason??'No tenemos un motivo confirmado para esta eliminación.',metrics};
 }
 function showTournamentElimination(onClose,detail){
   const view=tournamentEliminationView(detail);
   showTournamentEnd(onClose,'Eliminado del torneo',view.message,view.metrics);
 }
 function renderTournamentEndDetails(dialog,metrics) {
   const root=$('[data-elimination-details]',dialog);
   const isElimination=$('h2',dialog).textContent==='Eliminado del torneo';
   dialog.classList.toggle('dfc-elimination-styled',isElimination);
   let artwork=$('[data-elimination-art]',dialog);
   if(isElimination&&!artwork){
     artwork=document.createElement('img');
     artwork.dataset.eliminationArt='';
     artwork.src=tournamentCover;
     artwork.alt='';
     artwork.width=62; artwork.height=62;
     artwork.addEventListener('load',()=>delete artwork.dataset.failed);
     artwork.addEventListener('error',()=>artwork.dataset.failed='1');
     dialog.prepend(artwork);
   }
   if(artwork)artwork.hidden=!isElimination;
   if(isElimination&&!document.getElementById('dfc-elimination-theme')){
     const theme=document.createElement('style');
     theme.id='dfc-elimination-theme';
     theme.textContent=`
#dfcTournamentEliminated.dfc-elimination-styled{box-sizing:border-box;width:min(92vw,28rem);max-height:86vh;overflow:auto;padding:clamp(.9rem,4vw,1.5rem);border:1px solid #9579cd;border-radius:1.35rem;background:radial-gradient(ellipse at top,#382b61,#201a35 72%);color:#f7f1ff;text-align:left}
.dfc-elimination-styled [data-elimination-art]:not([hidden]){display:block;margin:0 auto .35rem;width:62px;height:62px;object-fit:contain}
.dfc-elimination-styled [data-elimination-art][data-failed]{display:none}
.dfc-elimination-styled h2{font-size:clamp(1.2rem,5vw,1.75rem);line-height:1.12;margin:.15em 0 .55em;letter-spacing:.015em}
.dfc-elimination-styled h2+p{line-height:1.4;color:#eadcff;margin:0 0 .75rem}
.dfc-elimination-styled [data-elimination-details]:not([hidden]){display:grid;gap:.35rem;padding:0;margin:.6rem 0 1rem;list-style:none}
.dfc-elimination-styled [data-elimination-details] li{display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:.2rem .5rem;padding:.28rem .5rem;border-radius:.45rem;background:#362a52;font-size:.91rem}
.dfc-elimination-styled [data-elimination-details] strong{font-variant-numeric:tabular-nums}
.dfc-elimination-styled button[data-confirm]{width:100%;min-height:44px;border-radius:.65rem;font-weight:700}
`;
     document.head.append(theme);
   }
   root.replaceChildren();
   root.hidden=!metrics.length;
   for(const [label,value,unit,kind] of metrics){
     const row=document.createElement('li');
     const name=document.createElement('span');
     name.textContent=label+': ';
     const amount=document.createElement('strong');
     amount.textContent=signupFormat.format(value)+' '+unit;
     const color={balance:'#9ee8ff',requirement:'#ffe3a1',shortage:'#ffadad'}[kind];
     amount.style.cssText='display:inline-block;color:'+color+';background:#211a33;padding:.12em .4em;border-radius:.35em';
     row.append(name,amount);
     root.append(row);
   }
   const confirm=$('[data-confirm]',dialog),back=$('[data-close]',dialog);
   if(confirm)confirm.textContent=isElimination?'Finalizar':'Confirmar';
   if(back)back.hidden=isElimination;
 }
 function showTournamentResult(onClose,result){
   const pending=result.state==='settlement_pending';
   const title=pending?'Liquidación pendiente':Number(result.place)===1?'¡Felicidades, campeón!':'Torneo finalizado';
   const place='Puesto final: '+signupFormat.format(result.place)+'.º';
   const metrics=[];
   if(!pending&&Number(result.amount_diamonds)>0)metrics.push(['Premio de diamantes',Number(result.amount_diamonds),'💎','balance']);
   if(!pending&&Number(result.amount_fc)>0)metrics.push(['Premio Flash Coin',Number(result.amount_fc),'FC','requirement']);
   const message=place+(pending?' · Espera la confirmación de los premios.':' · Consulta tus premios y sus estados en Inicio.');
   showTournamentEnd(onClose,title,message,metrics);
   const panel=$('#dfcTournamentEliminated');
   if(panel&&!pending){
     panel.style.cssText='box-sizing:border-box;width:min(92vw,28rem);max-height:86vh;overflow:auto;padding:1rem;border:1px solid #e0bc6f;border-radius:1.35rem;background:radial-gradient(ellipse at top,#382b61,#201a35 72%);color:#f7f1ff;text-align:center';
     let art=panel.querySelector('[data-winner-art]');
     if(!art){art=document.createElement('img');art.dataset.winnerArt='';art.src=tournamentCover;art.alt='';art.style.cssText='width:86px;height:86px;object-fit:contain';panel.prepend(art);}
     const button=$('[data-confirm]',panel);if(button)button.textContent='Finalizar';
     const back=$('[data-close]',panel);if(back)back.hidden=true;
   }
 }
 function showTournamentEnd(onClose,title,message,metrics=[]){
   const current=$('#dfcTournamentEliminated');
   if(current){
     $('h2',current).textContent=title;
     $('p',current).textContent=message;
     renderTournamentEndDetails(current,metrics);
     current.dfcConfirmExit=onClose;
     return;
   }
   $('#dfcTournamentRanking[open]')?.close();
   const rebuy=$('#dfcTournamentRebuyDialog');
   if(rebuy?.open)rebuy.close();
   const dialog=document.createElement('dialog');
   dialog.id='dfcTournamentEliminated';
   dialog.setAttribute('aria-labelledby','dfcTournamentEliminatedTitle');
   dialog.innerHTML='<h2 id="dfcTournamentEliminatedTitle"></h2><p></p><ul data-elimination-details hidden></ul>'+
     '<p role="status" data-exit-status></p><button type="button" data-confirm>Confirmar</button><button type="button" data-close>Abandonar</button>';
   dialog.dfcConfirmExit=onClose;
   $('h2',dialog).textContent=title;
   $('p',dialog).textContent=message;
   renderTournamentEndDetails(dialog,metrics);
   let exiting=false;
   const exit=async()=>{
     if(exiting)return;
     exiting=true;
     const buttons=Array.from(dialog.querySelectorAll('button'));
     const feedback=$('[data-exit-status]',dialog);
     buttons.forEach(button=>button.disabled=true);
     feedback.textContent='Comprobando la liquidación y el asiento…';
     try{
       await dialog.dfcConfirmExit();
       dialog.close();dialog.remove();
     }catch(error){
       feedback.textContent=error?.message||'No se pudo confirmar la salida. Intenta de nuevo.';
       exiting=false;
       buttons.forEach(button=>button.disabled=false);
     }
   };
   dialog.querySelectorAll('button').forEach(button=>button.onclick=exit);
   dialog.addEventListener('cancel',event=>event.preventDefault());
   document.body.append(dialog);
   dialog.showModal();
 }
 function syncTournamentRanking(tournament,stage){
   let button=$('#dfcTournamentRankingButton',stage);
   const dialog=$('#dfcTournamentRanking[open]');
   if(dialog&&dialog.dataset.tournament!==tournament?.id)dialog.close();
   if(!tournament?.id){
     button?.remove();
     return;
   }
   const host=$('.domino-live-top-controls',stage);
   if(!host)return;
   if(!button){
     button=document.createElement('button');
     button.id='dfcTournamentRankingButton';
     button.type='button';
     button.className='domino-live-icon';
     button.setAttribute('aria-label','Ver clasificación del torneo');
     button.title='Clasificación del torneo';
     button.textContent='🏆';
     host.append(button);
   }
   button.onclick=()=>openTournamentRanking(tournament.id);
 }
 function openTournamentRanking(tournamentId){
   if($('#dfcTournamentRanking'))return;
   const dialog=document.createElement('dialog');
   dialog.id='dfcTournamentRanking';
   dialog.dataset.tournament=tournamentId;
   dialog.dataset.view='ranking';
   dialog.setAttribute('aria-labelledby','dfcTournamentRankingTitle');
   dialog.innerHTML=`<header><h2 id="dfcTournamentRankingTitle">Torneo en vivo</h2>
     <button type="button" data-close autofocus>Cerrar</button></header>
     <nav aria-label="Resultados del torneo">
       <button type="button" data-ranking aria-pressed="true" aria-controls="dfcRankingActive"><span aria-hidden="true">📊</span> Clasificación</button>
       <button type="button" data-history aria-pressed="false" aria-controls="dfcRankingHistory"><span aria-hidden="true">🚪</span> <span data-eliminated-count>Eliminados</span></button>
       <button type="button" data-prizes aria-pressed="false" aria-controls="dfcRankingPrizes"><span aria-hidden="true">🪙</span> Bote y premios</button>
     </nav><p role="status">Cargando clasificación…</p>
     <section id="dfcRankingActive" aria-label="Jugadores en juego">
       <p data-position hidden></p><div data-rows hidden><table><thead><tr><th scope="col">Puesto</th><th scope="col">Jugador</th>
       <th scope="col" data-score hidden>Puntos</th><th scope="col">Diamantes</th></tr></thead><tbody></tbody></table></div>
     </section><section id="dfcRankingHistory" aria-label="Historial de eliminados" hidden>
       <div data-rows hidden><table><thead><tr><th scope="col">Jugador</th><th scope="col">ID público</th>
       <th scope="col">Nivel</th><th scope="col">Puesto final</th></tr></thead><tbody></tbody></table></div>
     </section><section id="dfcRankingPrizes" class="dfc-z39-prize-pool" aria-label="Bote y premios del torneo" hidden></section>`;
   const status=$('[role="status"]',dialog),position=$('[data-position]',dialog);
   const active=$('#dfcRankingActive',dialog),history=$('#dfcRankingHistory',dialog);
   const rankingButton=$('[data-ranking]',dialog),historyButton=$('[data-history]',dialog);
   const eliminatedCount=$('[data-eliminated-count]',historyButton);
   const prizes=$('#dfcRankingPrizes',dialog),prizesButton=$('[data-prizes]',dialog);
   const views={ranking:[active,rankingButton],history:[history,historyButton],prizes:[prizes,prizesButton]};
   const activeRows=$('[data-rows]',active),historyRows=$('[data-rows]',history);
   let timeout,lastRanking,lastHistory,view='ranking',fetching=false;
   $('[data-close]',dialog).onclick=()=>dialog.close();
   function selectView(next){
     if(view===next)return;
     view=next;
     dialog.dataset.view=view;
     for(const [name,[section,button]] of Object.entries(views)){
       section.hidden=name!==view;
       button.setAttribute('aria-pressed',String(name===view));
     }
     status.textContent='Cargando…';
     clearTimeout(timeout);
     void refreshRanking();
   }
   for(const [name,[,button]] of Object.entries(views))button.onclick=()=>selectView(name);
   dialog.addEventListener('close',()=>{
     clearTimeout(timeout);
     dialog.remove();
   },{once:true});
   async function refreshRanking(){
     if(!dialog.open||fetching)return;
     const requestedView=view;
     const requestedHistory=requestedView==='history';
     fetching=true;
     let refresh=true;
     try{
       if(document.hidden)return;
       const {data,error}=await rpc('dfc_z39_tournament_ranking_panel',{p_id:tournamentId,p_history:requestedHistory});
       if(!dialog.open)return;
       if(error?.code==='42501'){
         for(const [section,button] of Object.values(views)){section.hidden=true;button.disabled=true;}
         status.textContent='La clasificación en vivo ya no está disponible para este torneo.';
         refresh=false;
         return;
       }
       if(error||!Array.isArray(data?.ranking)||(requestedHistory&&!Array.isArray(data.history)))throw Error(error?.message);
       window.dfcTablePots?.syncRanking(tournamentId,data,accountId());
       const final=data.state==='settled';
       if(final){$('#dfcTournamentRankingTitle',dialog).textContent='Resultados del torneo';refresh=false;}
       else if(data.state==='settlement_pending')$('#dfcTournamentRankingTitle',dialog).textContent='Clasificación final · liquidación pendiente';
       eliminatedCount.textContent='Eliminados ('+signupFormat.format(data.eliminated)+')';
       if(requestedView!==view)return;
       if(view==='prizes'){
         status.textContent=renderPrizePool(prizes,data.prize_pool)?'':'El bote todavía no está disponible.';
       }else if(view==='history'){
         const entries=data.history;
         status.textContent=entries.length?'':'Todavía no hay jugadores eliminados.';
         const snapshot=JSON.stringify(entries);
         if(snapshot!==lastHistory){
           lastHistory=snapshot;
           historyRows.hidden=!entries.length;
           const body=$('tbody',historyRows);
           body.innerHTML=entries.map(row=>`<tr><th scope="row"><span class="dfc-eliminated-profile">
             <span class="dfc-eliminated-avatar dfc-eliminated-initial" aria-hidden="true">${esc(row.player_name.slice(0,1).toUpperCase())}</span>
             <span>${esc(row.player_name)}</span></span></th><td>${esc(row.public_id??'—')}</td>
             <td>${row.level==null?'—':'Nivel '+signupFormat.format(row.level)}</td><td>${row.position==null?'—':signupFormat.format(row.position)+'.º'}</td></tr>`).join('');
           entries.forEach((row,index)=>{
             if(!/^https:\/\//i.test(row.avatar_url??''))return;
             const initial=$('.dfc-eliminated-initial',body.rows[index]);
             const avatar=new Image();
             avatar.className='dfc-eliminated-avatar';
             avatar.alt='';
             avatar.referrerPolicy='no-referrer';
             avatar.onload=()=>initial.replaceWith(avatar);
             avatar.src=row.avatar_url;
           });
         }
       }else{
         const entries=data.ranking;
         const copa=data.ranking_mode==='copa_points';
         const waiting=entries.some(row=>row.tie_pending===true);
         status.textContent=!entries.length?'Todavía no hay jugadores en la clasificación.':copa?(waiting?(data.state==='running'?'Empate provisional · primero puntos, después diamantes.':'Desempate pendiente · mano gratis.'):(data.state==='running'?'Clasificación provisional · primero puntos, después diamantes.':'')):'';
         $('[data-score]',activeRows).hidden=!copa;
         const snapshot=JSON.stringify(entries);
         if(snapshot!==lastRanking){
           lastRanking=snapshot;
           const player=entries.find(row=>row.is_me);
           position.hidden=!player;
           position.textContent=player?(player.position==null?'Tu puesto está pendiente':(copa&&!player.position_final?'Tu puesto provisional: ':'Tu puesto: ')+signupFormat.format(player.position)+' / '+signupFormat.format(entries.length)):'';
           activeRows.hidden=!entries.length;
           $('tbody',activeRows).innerHTML=entries.map(row=>`<tr${row.is_me?' data-me':''}><td>${row.position==null?'—':signupFormat.format(row.position)+'.'}${row.tie_pending?' · empate':''}</td>
             <th scope="row">${esc(row.player_name)}${row.is_me?' (Tú)':''}${copa&&row.player_status==='rebuy_window'?'<small> · Espera recompra</small>':''}${copa&&row.player_status==='eliminated'?'<small> · Eliminado</small>':''}</th>
             ${copa?'<td>'+signupFormat.format(row.points)+'</td>':''}<td>${signupFormat.format(row.diamonds)}</td></tr>`).join('');
         }
       }
     }catch{
       if(dialog.open&&requestedView===view)status.textContent='No se pudieron actualizar los resultados. Reintentando…';
     }finally{
       fetching=false;
       if(dialog.open&&(refresh||requestedView!==view))timeout=setTimeout(refreshRanking,requestedView===view?3000:0);
     }
   }
   document.body.append(dialog);
   dialog.showModal();
   void refreshRanking();
 }
 function openTournamentRebuy(t,user,button){
   if(button.disabled||$('#dfcTournamentRebuyDialog'))return;
   const dialog=document.createElement('dialog');
   dialog.id='dfcTournamentRebuyDialog';
   dialog.setAttribute('aria-labelledby','dfcTournamentRebuyTitle');
   dialog.innerHTML='<h2 id="dfcTournamentRebuyTitle">Recomprar diamantes de torneo</h2>'+
     '<p>Paquetes disponibles: '+esc(t.rebuys_left)+'</p><div data-options></div>'+
     '<p role="status"></p><button type="button" data-close>Volver</button>';
   const options=$('[data-options]',dialog);
   const status=$('[role="status"]',dialog);
   let pending=false;
   const controls=()=>dialog.querySelectorAll('button');
   const close=()=>dialog.close();
   const refreshTable=()=>Promise.resolve().then(()=>window.loadDominoState?.(true,true)).catch(()=>{});
   $('[data-close]',dialog).onclick=close;
   dialog.addEventListener('cancel',event=>{if(pending)event.preventDefault()});
   dialog.addEventListener('close',()=>dialog.remove(),{once:true});
   for(let packs=1;packs<=Math.min(2,Number(t.rebuys_left));packs++){
     const buy=document.createElement('button');
     buy.type='button';
     buy.dataset.packs=String(packs);
     buy.textContent=(packs===1?'1 paquete':'2 paquetes')+' · '+
       signupFormat.format(Number(t.rebuy_diamonds)*packs)+' diamantes · '+signupFormat.format(Number(t.rebuy_fc)*packs)+' FC';
     buy.onclick=async()=>{
       if(pending)return;
       pending=true;
       for(const control of controls())control.disabled=true;
       status.textContent='Confirmando recompra…';
       const key='dfc-tournament-rebuy:'+user+':'+t.id+':'+t.rebuys_used+':'+packs;
       let stale=false;
       try{
         const {data,error}=await rpc('dfc_z39_buy_tournament_rebuy',{
           p_tournament:t.id,p_packs:packs,p_request:seatRequest(key),
           p_expected_used:t.rebuys_used,p_unit_fc:t.rebuy_fc,p_unit_diamonds:t.rebuy_diamonds
         });
         if(error){
           stale=error.code==='DF011';
           throw Error(error.message);
         }
         if(!data||Number(data.packs)!==packs)throw Error('No se pudo confirmar la recompra');
         forgetSeatRequest(key);
         button.disabled=Number(data.left)===0;
         button.textContent='Recomprar · '+data.left;
         button.onclick=()=>openTournamentRebuy({...t,rebuys_used:data.used,rebuys_left:data.left},user,button);
         close();
         window.mf19Toast?.('Recibiste '+signupFormat.format(data.diamonds_added)+' diamantes de torneo.','success');
         await refreshTable();
         if(typeof loadMe==='function')void loadMe().then(()=>renderMe()).catch(()=>{});
       }catch(error){
         status.textContent=error.message||'No se pudo confirmar la recompra';
         if(stale)void refreshTable();
       }finally{
         pending=false;
         for(const control of controls())control.disabled=stale&&control.hasAttribute('data-packs');
       }
     };
     options.append(buy);
   }
   document.body.append(dialog);
   dialog.showModal();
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
     <p>${esc(config.name)} · ${esc(terms.players)} jugadores · Meta de ${esc(terms.target_points)} puntos · ${terms.scoring_mode==='individual'?'Individual':'Unido'}</p>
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
       <button type="button" data-close-entry>× Salir</button></div>`;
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
       if(![3,4].includes(Number(live.capacity))||(!live.allow_short_start&&!live.spectator_admission&&!['pending','seated'].includes(live.spectator_request?.status))){
         viewedTable=null;
       }else if(['pending','seated'].includes(live.spectator_request?.status)){
         status.textContent=live.spectator_request.status==='pending'
           ?seatMessage(live.spectator_request.timing):'Tu asiento está confirmado.';
         await openReservedTable(live);
         return;
       }else if(live.state==='playing'){
         if(!['next_match','next_hand'].includes(live.spectator_admission)||!live.spectator_terms){
           throw new Error('Esta mesa no tiene un puesto libre para reservar.');
         }
         config={...config,name:live.table_name,terms:live.spectator_terms,admission:live.spectator_admission};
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
     (row.state==='playing'&&row!==primaryBoard&&[3,4].includes(Number(config.players))?' <button type="button" class="dfc-z37-btn" data-z37-point-config="'+esc(config.id)+'" data-seat-table="'+esc(row.table_id)+'">Sentarse #'+esc(row.table_id)+'</button><span role="status"></span>':'')+
     '</p>').join('');
 }
 function drawPoints(){
  const e=$('#dfc-z37-content');
  const previous=$('.dfc39-points-room[data-dfc39-focused]',e)?.dataset.dfc39FocusKey;
  const uniqueTables=[...new Map(state.pointTables.map(t=>[String(t.id),t])).values()];
  const tiles=uniqueTables.map(t=>{
    const boards=pointIds.filter(row=>row.config_id===t.id);
    const watch=boards.find(row=>row.state==='playing')||boards[0];
    return '<article class="dfc-z37-tile dfc39-points-room dfc39-card-size" data-art="points" data-dfc39-focus-key="'+esc(t.id)+'"><span class="dfc39-art dfc39-room-art" aria-hidden="true"></span><h3><button type="button" class="dfc39-room-detail-trigger">'+esc(t.name)+'</button></h3>'+
     '<div class="dfc-z37-actions dfc39-room-actions"><button type="button" class="dfc-z37-btn" data-z37-watch="'+esc(watch?.table_id||'')+'" '+(watch?'':'disabled')+'>Ver mesa</button>'+
     '<button type="button" class="dfc-z37-btn" data-z37-point-config="'+esc(t.id)+'" data-seat-table="">Sentarse</button><p role="status"></p></div>'+
     '<p class="dfc39-point-detail">Meta '+esc(t.target_points)+' puntos</p><p class="dfc39-points-entry dfc39-point-detail">Entrada <strong>'+esc(t.entry_fc)+' FC + '+esc(t.entry_diamonds)+' diamantes</strong></p>'+
     (Number(t.pass_fee_fc)>0?'<p class="dfc39-point-detail">Cada pase: '+esc(t.pass_fee_fc)+' FlashCoin</p>':'')+
     '<p class="dfc39-point-detail">'+esc(t.players)+' jugadores · '+(t.scoring_mode==='individual'?'Individual':'Unido')+'</p>'+pointIdControls(boards,watch,t)+'</article>';
  }).join('');
  e.innerHTML=catalogNotice()+(tiles?'<div class="dfc-z37-points-carousel dfc39-card-carousel" aria-label="Mesas por puntos" tabindex="0">'+tiles+'</div>'+
    (uniqueTables.length>1?'<nav class="dfc-z37-points-nav" aria-label="Cambiar de mesa"><button type="button" class="dfc-z37-btn" data-step="-1">‹ Anterior</button><button type="button" class="dfc-z37-btn" data-step="1">Siguiente ›</button></nav>':''):
    state.catalogStatus==='ready'?'<div class="dfc-z37-summary">No hay mesas por puntos publicadas.</div>':'');
  const carousel=$('.dfc-z37-points-carousel',e);
  const focus=window.dfc39FocusRail?.(carousel,previous);
  state.screen?.addEventListener('touchmove',allowPanelGesture,{passive:true});
  for(const control of e.querySelectorAll('[data-step]')){
    control.onclick=()=>focus?focus.step(Number(control.dataset.step)):carousel.scrollBy({left:Number(control.dataset.step)*(carousel.firstElementChild.offsetWidth+(parseFloat(getComputedStyle(carousel).columnGap)||0)),behavior:matchMedia('(prefers-reduced-motion: reduce)').matches?'auto':'smooth'});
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
        const config=uniqueTables.find(item=>String(item.id)===button.closest('.dfc39-points-room')?.dataset.dfc39FocusKey);
        if(config)pointVisualTerms={tableId,terms:config.terms,name:config.name};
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
 let pointVisualTerms=null;
 function syncPointsVisualInfo(panel,data,tableId,watching){
   const details=$('#dfcZ16TableInfo',panel);if(!details)return;
   let display=$('#dfcPointsVisualTerms',details);
   if(!watching){if(display)display.hidden=true;return;}
   const currentTerms=data?.entry_terms||data?.spectator_terms;
   if(currentTerms&&currentTerms.entry_fc!=null&&currentTerms.entry_diamonds!=null)pointVisualTerms={tableId:Number(tableId),terms:currentTerms,name:data.table_name};
   const matching=pointVisualTerms?.tableId===Number(tableId)?pointVisualTerms:null;
   if(!display){display=document.createElement('div');display.id='dfcPointsVisualTerms';display.className='dfc-z16-table-rates';details.append(display);}
   display.hidden=false;
   const terms=matching?.terms;
   const label=terms?.scoring_mode==='individual'?'Por puntos individual':terms?.scoring_mode==='unido'?'Por puntos unidos':'Por puntos';
   const values=[['Identificación','Mesa #'+tableId],['Modalidad',label]];
   if(matching?.name)values.push(['Mesa',matching.name]);
   if(terms){values.push(['Aporte de partida',terms.entry_fc+' FC + '+terms.entry_diamonds+' diamantes']);if(terms.target_points!=null)values.push(['Meta',terms.target_points+' puntos']);if(terms.pass_fee_fc!=null)values.push(['Por pase',terms.pass_fee_fc+' FC']);if(terms.admin_pct!=null)values.push(['Comisión FC',terms.admin_pct+' %']);if(terms.diamond_admin_pct!=null)values.push(['Comisión diamantes',terms.diamond_admin_pct+' %']);}
   else values.push(['Tarifas','Consultando condiciones de esta mesa…']);
   const markup=values.map(([key,value])=>'<span>'+esc(key)+'<b>'+esc(value)+'</b></span>').join('');if(display.innerHTML!==markup)display.innerHTML=markup;
 }
 function syncSpectator(data,tableId){
   const panel=$('#dominoTablePanel');
   if(!panel)return;
   syncWaitingStatus(panel,data);
   syncReservedProfiles(panel,data?.reserved_profiles||[]);
   let host=$('#dfcPointsSpectatorJoin',panel);
   // Keep the normal-table control hidden during temporary scoreboard gaps on the same points board.
   pointsViewerId=isWatchingTable(tableId)&&(data||Number(pointsViewerId)===Number(tableId))?Number(tableId):0;
   const watching=Boolean(pointsViewerId);
   panel.toggleAttribute('data-dfc-points-viewer',watching);
   syncPointsVisualInfo(panel,data,tableId,watching);
   if(!watching||!data?.config_id){
     if(host)host.hidden=true;
     return;
   }
   if(!host){
     host=document.createElement('div');
     host.id='dfcPointsSpectatorJoin';
     host.innerHTML='<button type="button" data-action="join">SENTARME · CONFIRMAR</button><p role="status"></p>';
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
     button.dataset.action='resume';
     button.textContent='Abrir mi asiento';
     button.onclick=()=>void resumeReservedSeat(status,tableId);
     if(!resumingSeat&&Date.now()>=resumeAfter)void resumeReservedSeat(status,tableId);
     return;
   }
   if(request?.status==='pending'){
     button.disabled=false;
     button.dataset.action='cancel';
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
   button.dataset.action='join';
   button.textContent='SENTARME · CONFIRMAR';
   button.disabled=!(data.can_join||admission);
   const full=Number(data.capacity)>0&&data.players?.length>=Number(data.capacity);
   const message=request?.status==='failed'?'No se pudo conservar el asiento. Revisa tu saldo y vuelve a intentar.':
     admission==='next_match'?'Puedes reservar el puesto y recibir fichas al comenzar la siguiente partida.':
     data.can_join||admission?'':full?'Mesa llena. Espera a que se libere un puesto.':
     data.state==='playing'||data.state==='settled'?'Podrás volver a intentar cuando se habilite un puesto.':'';
   if(message||status.dataset.availability===status.textContent)status.textContent=message;
   status.dataset.availability=message;
   button.onclick=button.disabled?null:()=>joinPoints(button,{
     id:data.config_id,name:data.table_name,terms:admission?data.spectator_terms:data.entry_terms,admission
   },tableId);
 }
 function showTournament(){
  attemptedTournamentTable=null;
  shell('Torneos Flash Coin','tournament');state.slide=0;state.lastInteraction=Date.now();drawSlide();
  let lastRefresh=Date.now(),refreshing=false;
  const screen=state.screen;
  state.timer=setInterval(async ()=>{
    if(state.screen!==screen)return;
    const t=state.items[state.slide];
    updateTournamentEntry(t);
    refreshClock(t,screen);
    if(t&&rechargeQuote(t)&&screen.style.display!=='none')void recheckSignup(t,()=>{const b=screen.querySelector('[data-z37-action=join]'),m=screen.querySelector('.dfc-z37-signup-status');if(b&&m){m.textContent='';signupButton(t,b,m);}});
    const waitingForTable=state.items.some(t=>t.entry_confirmed_at&&!t.entry_missed&&!t.entry_engine_table_id&&
      ['open','locked','running'].includes(t.state)&&Date.now()+(t.clockOffset||0)>=Date.parse(t.entry_deadline));
    const refreshAfter=waitingForTable?5000:15000;
    if(!document.hidden&&!refreshing&&!entryRequests.size&&!signupPending.size&&Date.now()-lastRefresh>=refreshAfter){
      lastRefresh=Date.now();
      refreshing=true;
      try{await refresh('tournament',screen)}finally{refreshing=false}
    }
  },1000);
 }
 function open(mode,preferredTournament=null){
   state.catalogStatus='loading';
   state.pendingSlide=false;
   state.items=[];
   state.pointTables=[];
   pointIds=[];
   if(['points','points-individual','points-unido'].includes(mode)){
     state.pointsMode=mode==='points-individual'?'individual':'unido';
     shell(state.pointsMode==='individual'?'Mesa por puntos individual':'Mesa por puntos unido','points');
     drawPoints();
     return refresh('points',state.screen);
   }
   showTournament();
   return refresh('tournament',state.screen,preferredTournament);
 }

 // Tournament invitations are scoped to the signed-in player and only appear during the entry window.
 let invitationBusy=false, invitationPolling=false, invitationKey='', invitationDone=new Set(), invitationAccount='';
 const tableOpen=()=>$('#dominoTablePanel')?.classList.contains('active')&&!window.dominoSpectatorMode&&
   typeof dominoCurrentTableId!=='undefined'&&!!dominoCurrentTableId;
 function rememberTournamentEntry(account,pending){if(!account)return;try{if(pending)localStorage.setItem('dfc-tournament-pending:'+account,'1');else localStorage.removeItem('dfc-tournament-pending:'+account)}catch(_){}}
 function hasPendingTournamentEntry(account){try{return localStorage.getItem('dfc-tournament-pending:'+account)==='1'}catch(_){return false}}
 let lastAwayInvitationPoll=0,entryClock=null,entryClockHost=null,entryClockTimer=null,entryClockRetry=null;
function entrySeconds(c,mono=performance.now()){return Math.max(0,Math.ceil((c.deadline-c.serverBase-(mono-c.monoBase))/1000));}
function clearEntryCountdown(account,id){
 if(!entryClock||(account&&entryClock.account!==account)||(id&&entryClock.id!==id))return;
 clearInterval(entryClockTimer);clearTimeout(entryClockRetry);entryClockTimer=entryClockRetry=null;
 entryClockHost?.remove();entryClockHost=null;entryClock=null;
}
function makeEntryClock(){
 const host=document.createElement('div');host.id='dfc-entry-countdown-r18';host.style.cssText='position:fixed;inset:0;z-index:2147483647;pointer-events:none';
 const root=host.attachShadow({mode:'open'});root.innerHTML=`<link rel="stylesheet" href="./orbita-art.css"><style>
 :host{color:#fff;font:700 16px system-ui}*{box-sizing:border-box}
 .wrap{position:absolute;inset:0;display:grid;place-content:center;justify-items:center;gap:7px;text-align:center;pointer-events:none}
 .ball{position:relative;isolation:isolate;display:grid;align-content:center;justify-items:center;gap:6px;width:min(220px,65vw,50dvh);aspect-ratio:1;border:2px solid #ffe3a4;border-radius:50%;overflow:hidden;background:radial-gradient(circle at 30% 20%,#54659c,#100b2d 55%,#050d20);box-shadow:0 0 24px #c086ff99,inset 0 0 25px #ffda8155;text-shadow:0 2px 7px #000;padding:12px}
 .astro{position:absolute;inset:0;border-radius:50%;mix-blend-mode:screen;z-index:-1;opacity:.83}
 .ball:after{content:"";position:absolute;inset:3%;border-radius:50%;background:conic-gradient(#ffdf86 var(--arc,360deg),#ffffff20 0);mask:radial-gradient(closest-side,transparent 94%,#000 96%);-webkit-mask:radial-gradient(closest-side,transparent 94%,#000 96%)}
 .label{font-size:clamp(10px,2.5vmin,16px);color:#ffe8ad}time{font-size:clamp(24px,7vmin,48px);font-variant-numeric:tabular-nums;line-height:1}
 .name{font-size:clamp(10px,2.5vmin,15px);max-width:95%;overflow:hidden;display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow-wrap:anywhere}
 .status{max-width:min(86vw,340px);border-radius:16px;padding:7px 12px;background:#0d1637e8;color:#fff4d8;box-shadow:0 2px 10px #0007;font-size:13px}
 .compact{inset:max(5px,env(safe-area-inset-top)) 0 auto;gap:3px}.compact .ball{width:78px;padding:5px;gap:2px}.compact .label{font-size:8px}.compact time{font-size:19px}.compact .name{display:none}.compact .status{font-size:10px;padding:3px 6px;max-width:70vw}
 .ball.burst{animation:dfcEntryBurst .34s ease-out both}.waiting .ball{display:none}
 @keyframes dfcEntryBurst{0%{transform:scale(1);opacity:1}50%{transform:scale(1.12);box-shadow:0 0 55px #ffdc83}100%{transform:scale(1.4);opacity:0}}
 @media(prefers-reduced-motion:reduce){.ball.burst{animation:none;opacity:0}}
 </style><div class="wrap"><div class="ball" aria-label="Cuenta regresiva para entrar a la mesa"><div class="astro"></div><span class="label">ENTRADA CONFIRMADA</span><time>00:00</time><span class="name"></span></div><div class="status" role="status">Esperando inicio</div></div>`;
 document.body.append(host);return host;
}
function burstEntryCountdown(c){
 if(c.burst)return;c.burst=true;
 const key='dfc-entry-burst:'+c.account+':'+c.id,root=entryClockHost?.shadowRoot;let seen=false;
 try{seen=sessionStorage.getItem(key)==='1';sessionStorage.setItem(key,'1')}catch(_){}
 if(!seen&&c.wasPositive&&root&&!document.hidden){
  root.querySelector('.ball').classList.add('burst');
  try{if(typeof playOscTone==='function'&&typeof webAudioRunning==='function'&&webAudioRunning()&&(typeof dominoSoundIsEnabled!=='function'||dominoSoundIsEnabled())){playOscTone(260,.14,.055,'triangle',110,0,'domino');playOscTone(850,.18,.035,'sine',1550,.04,'domino')}}catch(_){}
  setTimeout(()=>root.querySelector('.wrap')?.classList.add('waiting'),340);
 }else root?.querySelector('.wrap')?.classList.add('waiting');
}
function finishEntryCountdown(account,id){
 const c=entryClock;if(!c||c.account!==account||c.id!==id)return;
 burstEntryCountdown(c);clearTimeout(entryClockRetry);clearInterval(entryClockTimer);entryClockRetry=entryClockTimer=null;
 const host=entryClockHost;entryClockHost=null;entryClock=null;setTimeout(()=>host?.remove(),360);
}
function scheduleEntryPoll(delay){
 if(entryClockRetry!==null||!entryClock||entryClock.account!==accountId()||document.hidden||navigator.onLine===false)return;
 entryClockRetry=setTimeout(()=>{entryClockRetry=null;if(!entryClock||entryClock.account!==accountId()||document.hidden)return;
  void pollTournamentInvitation(true).finally(()=>{if(entryClock&&entrySeconds(entryClock)===0)scheduleEntryPoll(tableOpen()?5000:2000)});
 },delay);
}
function tickEntryCountdown(){
 const c=entryClock;if(!c)return;if(c.account!==accountId()){clearEntryCountdown();return;}
 if(document.hidden){if(entryClockHost)entryClockHost.hidden=true;return;}
 if(!entryClockHost)entryClockHost=makeEntryClock();
 if(entryClockHost.hidden)entryClockHost.hidden=false;
 const root=entryClockHost.shadowRoot,wrap=root.querySelector('.wrap'),ball=root.querySelector('.ball'),compact=!!$('#dominoTablePanel')?.classList.contains('active');
 if(wrap.classList.contains('compact')!==compact)wrap.classList.toggle('compact',compact);
 const n=entrySeconds(c),pad=v=>String(v).padStart(2,'0');if(n>0)c.wasPositive=true;
 if(c.lastSecond!==n){c.lastSecond=n;root.querySelector('time').textContent=pad(Math.floor(n/60))+':'+pad(n%60);ball.style.setProperty('--arc',Math.min(360,360*n/c.total)+'deg')}
 const message=n>0?(compact?'El torneo comenzará. Continúa tu partida.':'Preparando el inicio del torneo'):(compact?'Esperando que finalice tu partida…':'Preparando tu mesa asignada…');
 const status=root.querySelector('.status');if(status.textContent!==message)status.textContent=message;
 if(n===0){burstEntryCountdown(c);scheduleEntryPoll(c.pollStarted?(tableOpen()?5000:2000):0);c.pollStarted=true}
}
function startEntryCountdown(t,account){
 if(!t?.entry_confirmed_at||!account||account!==accountId()||t.entry_missed||t.entry_eliminated_at||t.entry_engine_table_id||!['open','locked','running'].includes(t.state))return;
 const deadline=Date.parse(t.entry_deadline),offset=Number(t.clockOffset);if(!Number.isFinite(deadline)||!Number.isFinite(offset))return;
 rememberTournamentEntry(account,true);
 if(entryClock&&entryClock.account===account&&entryClock.id!==t.id&&entryClock.deadline<=deadline)return;
 if(entryClock&&(entryClock.id!==t.id||entryClock.account!==account))clearEntryCountdown();
 const base=Date.now()+offset,mono=performance.now();
 if(!entryClock)entryClock={account,id:t.id,deadline,serverBase:base,monoBase:mono,total:Math.max(1,Number(t.entry_minutes)*60||Math.ceil((deadline-Date.parse(t.starts_at))/1000)||60),lastSecond:null,createdAt:Date.now(),wasPositive:false,burst:false};
 else if(!entryClock.burst){entryClock.deadline=deadline;entryClock.serverBase=base;entryClock.monoBase=mono}
 if(!entryClockHost&&!document.hidden)entryClockHost=makeEntryClock();
 if(entryClockHost){const root=entryClockHost.shadowRoot,name=root.querySelector('.name'),art=root.querySelector('.astro'),design=({'Nebulosa':0,'Órbita':50,'Eclipse':100}[t.orbit_design??t.config?.design]??50)+'%';if(name.textContent!==t.name)name.textContent=t.name||'Torneo Flash Coin';if(art.style.getPropertyValue('--art')!==design)art.style.setProperty('--art',design)}
 if(!entryClockTimer)entryClockTimer=setInterval(tickEntryCountdown,250);tickEntryCountdown();
}
document.addEventListener('visibilitychange',()=>{if(!document.hidden&&entryClock){tickEntryCountdown();void pollTournamentInvitation(true)}});
window.addEventListener('online',()=>{if(entryClock)void pollTournamentInvitation(true)});
 async function followTournamentSeat(t,account){
   const id=Number(t?.entry_engine_table_id);
   if(!id||openingTournamentTable||account!==accountId()||document.hidden)return;
   if(tableOpen()&&Number(dominoCurrentTableId)===id){rememberTournamentEntry(account,false);finishEntryCountdown(account,t.id);return;}
   openingTournamentTable=true;
   try{
     const {data,error}=await rpc('rf_domino_resume_v11',{p_table_id:id});
     if(error||data===false)throw error||Error('El asiento reservado todavía no está disponible');
     if(account!==accountId()||document.hidden)return;
     dominoStopPolling();
     await dominoStopRealtime();
     if(account!==accountId())return;
     window.dominoSpectatorMode=false;
     dominoCurrentTableId=id;dominoViewAway=false;dominoResetTableEffects();
     hide('dominoMenuPanel');hide('dominoExitConfirmPanel');hide('gamesPanel');hide('dominoLobbyPanel');
     show('dominoTablePanel');cleanup();
     dominoAcquireWakeLock().catch(()=>{});dominoForceLandscape().catch(()=>{});
     dominoStartPolling();await dominoHeartbeat(true);await dominoStartRealtime();await loadDominoState(true);
     rememberTournamentEntry(account,false);finishEntryCountdown(account,t.id);
   }finally{openingTournamentTable=false;}
 }
 const accountId=()=>typeof me!=='undefined'&&me?.id?String(me.id):'';
 function removeInvitation(){ $('#dfc-z40-invitation')?.remove(); invitationKey=''; }
 function showInvitation(t,account){
   const key=account+':'+t.id;
   if(invitationKey===key)return;
   removeInvitation();invitationKey=key;
   const panel=document.createElement('section');panel.id='dfc-z40-invitation';
   panel.setAttribute('role','dialog');panel.setAttribute('aria-label','Entrada al torneo');
   panel.style.cssText='position:fixed;inset:0;z-index:2147483000;display:grid;place-items:center;background:#071329b5;padding:14px;color:#fff;font:600 16px system-ui';
   const card=document.createElement('div');
   card.style.cssText='width:min(100%,420px);box-sizing:border-box;padding:22px;border:2px solid #e7c56c;border-radius:20px;background:linear-gradient(145deg,#253861,#10172e);text-align:center;box-shadow:0 8px 40px #0008';
   card.innerHTML='<h2 style="margin:0;color:#ffe39a;font-size:23px">¿Entrar al torneo?</h2><p data-name></p><p style="font-size:14px">Sí: termina tu mano actual (en Por puntos, la meta completa), recibe tus premios y entra automáticamente al torneo. No: cancela tu inscripción y recibe la devolución correspondiente.</p><div style="display:flex;gap:12px;justify-content:center"><button type="button" data-yes style="background:#147448;color:white;border:1px solid #5ed6a0;border-radius:12px;padding:12px 34px;font:inherit">Sí</button><button type="button" data-no style="background:#a02d42;color:white;border:1px solid #f78b9d;border-radius:12px;padding:12px 34px;font:inherit">No</button></div><p role="status" style="font-size:13px"></p>';
   card.querySelector('[data-name]').textContent=t.name;
   panel.append(card);document.body.append(panel);
   const yes=card.querySelector('[data-yes]'),no=card.querySelector('[data-no]'),status=card.querySelector('[role=status]');
   async function answer(accept){
     if(invitationBusy||accountId()!==account)return;
     invitationBusy=true;yes.disabled=no.disabled=true;status.textContent='Verificando…';
     try{
       const {data,error}=await rpc(accept?'dfc_z39_confirm_tournament_entry':'dfc_z40_decline_tournament_entry',{p_tournament:t.id});
       if(error)throw error;
       if(accountId()!==account)return;
       if(data?.status==='cancelled'){
         invitationDone.add(key);
         if(typeof loadMe==='function'){await loadMe();if(accountId()===account&&typeof renderMe==='function')renderMe()}
         removeInvitation();
         return;
       }
       if(!accept||data?.status!=='confirmed')throw Error('El servidor no confirmó la decisión');
       if(accountId()===account){rememberTournamentEntry(account,true);invitationDone.add(key);t.entry_confirmed_at=data.confirmed_at;startEntryCountdown(t,account);removeInvitation();}
     }catch(error){status.textContent=error?.message||'No se pudo completar la decisión. Inténtalo de nuevo.'}
     finally{invitationBusy=false;yes.disabled=no.disabled=false}
   }
   yes.onclick=()=>void answer(true);no.onclick=()=>void answer(false);
 }
 async function pollTournamentInvitation(force=false){
   const account=accountId(),changed=invitationAccount!==account;
   if(changed){invitationAccount=account;invitationDone.clear();lastAwayInvitationPoll=0;removeInvitation();if(entryClock?.account!==account)clearEntryCountdown()}
   if(invitationBusy||invitationPolling)return;
   if(!account||document.hidden){removeInvitation();return}
   if(!tableOpen()){
     removeInvitation();
     const pending=hasPendingTournamentEntry(account)||entryClock?.account===account;
     if(!force&&!changed&&(!pending||Date.now()-lastAwayInvitationPoll<(entryClock?5000:15000)))return;
     lastAwayInvitationPoll=Date.now();
   }
   invitationPolling=true;
   const started=Date.now();
   try{
     const {data,error}=await rpc('dfc_z40_tournament_invitation_status');
     if(error||!data||account!==accountId())return;
     const clockOffset=Date.parse(data.server_now)-(started+Date.now())/2;
     if(data.pending){rememberTournamentEntry(account,true);startEntryCountdown({...data.pending,clockOffset},account);}
     if(data.active){
       window.dfcTablePots?.syncCatalog([data.active],account);
       if(hasPendingTournamentEntry(account)||tableOpen())await followTournamentSeat(data.active,account);
     }else if(!data.pending&&(!entryClock||entryClock.createdAt<=started)){rememberTournamentEntry(account,false);clearEntryCountdown(account);}
     if(!tableOpen())return;
     const t=data.invitation&&!invitationDone.has(account+':'+data.invitation.id)?{...data.invitation,clockOffset}:null;
     if(t&&!orbitHandles(t.id))showInvitation(t,account);else removeInvitation();
   }catch(error){console.warn('[DFC torneo] No se pudo consultar la invitación',error)}
   finally{invitationPolling=false}
 }
 let orbitHandles=()=>false;
function reminderEditor(anchor){
 const panel=document.createElement('div');panel.style.cssText='width:100%;display:grid;gap:6px';
 panel.innerHTML='<strong>Repetir aviso antes del inicio</strong><small>Si el usuario lo omite, volverá a aparecer en el siguiente horario. Cada valor indica minutos antes de empezar.</small><div></div><button type="button">+ Agregar aviso</button>';
 anchor.after(panel);
 const list=panel.querySelector('div'),emit=()=>panel.dispatchEvent(new Event('change',{bubbles:true}));
 function add(v){
 const line=document.createElement('div');line.style.cssText='display:flex;gap:6px;align-items:center;margin:4px 0';
 line.innerHTML='<input aria-label="Minutos antes del torneo" type="number" min="1" max="10080" step="1" required style="width:90px;color:white;background:#132d49;padding:8px;border:1px solid #54728e;border-radius:8px"> min antes <button type="button">Quitar</button>';
 line.firstChild.value=v;line.lastChild.onclick=()=>{line.remove();emit()};list.append(line);
 }
 panel.lastChild.onclick=()=>{add('');list.lastChild.firstChild.focus();emit()};
 return {load(values){list.replaceChildren();(values||[]).forEach(add)},read(main){return [...new Set(Array.from(list.querySelectorAll('input'),n=>Number(n.value)))].filter(n=>n!==Number(main)).sort((a,b)=>b-a)}};
}
function canCancelOrbitEntry(t, serverNow) {
 const end=Date.parse(t?.cancel_deadline??'');
 return t?.my_registered===true&&t.state==='open'&&Number.isFinite(serverNow)&&Number.isFinite(end)&&serverNow<end;
}
function installOrbitEntryInfo(d){
 const dialog=document.createElement('dialog');dialog.className='dfc-orbit-info';
 dialog.setAttribute('aria-labelledby','dfc-orbit-info-title');
 const theme=document.createElement('style');
 theme.textContent=`
  dialog.dfc-orbit-info[open]{--diameter:min(92vw,88vh,31rem);--diameter:min(92vw,88dvh,31rem);
   position:fixed;inset:0;margin:auto;width:var(--diameter);height:var(--diameter);
   max-width:none;max-height:none;box-sizing:border-box;border:0;padding:0;border-radius:50%;
   background:transparent;box-shadow:none;overflow:hidden;color:#f7f0ff;text-align:center}
  dialog.dfc-orbit-info::backdrop{background:transparent}
  .dfc-orbit-info-art{position:absolute;inset:0;border-radius:50%;pointer-events:none;
   background:radial-gradient(ellipse at 35% 20%,#4d4787,#251f49 52%,#090d24 88%);
   border:2px solid #a884dc;box-shadow:inset 0 0 23px #9463ce70,inset 0 0 60px #100c2b;overflow:hidden}
  .dfc-orbit-info-art .astro{position:absolute;inset:0;opacity:.24}
  .dfc-orbit-info-content{position:absolute;inset:12% 15%;overflow:auto;overscroll-behavior:contain;
   display:block;padding:.35rem .2rem;scrollbar-width:thin;font:650 clamp(.8rem,2.7vmin,1rem)/1.35 system-ui}
  .dfc-orbit-info-content h2{font-size:clamp(1.1rem,4.2vmin,1.7rem);margin:.25rem 0;color:#ffe5a0;overflow-wrap:anywhere}
  .dfc-orbit-info-content p{margin:.4rem 0}
  .dfc-orbit-info-content [data-rules]{white-space:pre-line}
  .dfc-orbit-info-actions{display:flex;flex-wrap:wrap;gap:.4rem;justify-content:center;margin:.6rem 0}
  .dfc-orbit-info-actions button{min-height:44px;max-width:100%;white-space:normal;border-radius:999px}
  .dfc-orbit-info-actions [data-cancel-registration],.dfc-orbit-info-actions [data-confirm-cancellation]{color:#ffe4e9;border-color:#cc8498}
  dialog.dfc-orbit-info[open]{--diameter:min(calc(var(--ow,100vw) - 16px),calc(var(--oh,100vh) - 16px),31rem);inset:auto;left:var(--ox,50vw);top:var(--oy,50vh);margin:0;transform:translate(-50%,-50%)}
  @media(orientation:landscape),(max-height:440px){
   dialog.dfc-orbit-info[open]{width:min(540px,calc(var(--ow,100vw) - 24px));height:auto;max-height:calc(var(--oh,100vh) - 24px);border-radius:20px;background:#171b39;border:1px solid #aa89df;overflow:auto;overscroll-behavior:contain;touch-action:pan-y}
   .dfc-orbit-info-art{border:0;border-radius:20px}
   .dfc-orbit-info-content{position:relative;inset:auto;padding:12px;overflow:visible}
  }
 `;
 d.root.append(theme);
 dialog.innerHTML='<div class="dfc-orbit-info-art" aria-hidden="true"><div class="astro"></div></div>'+
 '<div class="dfc-orbit-info-content"><h2 id="dfc-orbit-info-title"></h2>'+
 '<p data-summary></p><p data-rules></p><p role="status" data-info-status></p><div class="dfc-orbit-info-actions">'+
 '<button type="button" data-ranking>Ver clasificación</button><button type="button" data-cancel-registration>Cancelar inscripción</button>'+
 '<button type="button" data-confirm-cancellation hidden>Sí, cancelar inscripción</button><button type="button" data-back>Volver</button></div></div>';
 const $=q=>dialog.querySelector(q),cancel=$('[data-cancel-registration]'),confirm=$('[data-confirm-cancellation]'),
 back=$('[data-back]'),rank=$('[data-ranking]'),status=$('[data-info-status]');
 let selected,actor,windowStatus,working=false;
 const close=()=>{selected=undefined;actor=undefined;windowStatus=undefined;if(dialog.open)dialog.close()};
 const same=(item,owner)=>selected===item&&actor===owner&&d.account()===owner;
 const setEligibility=()=>{const eligible=canCancelOrbitEntry(windowStatus,d.now());cancel.hidden=!eligible;confirm.hidden=confirm.hidden||!eligible};
 const open=t=>{
   actor=d.account();if(!actor||!t||working)return;selected=t;d.art(dialog,t.config?.design);
   $('h2').textContent=t.name||'Información del torneo';
   $('[data-summary]').textContent=d.summary(t);
   $('[data-rules]').textContent=d.rules(t);
   windowStatus=undefined;
   status.textContent=t.my_registered?'Comprobando el plazo para cancelar…':'';
   confirm.hidden=true;setEligibility();
   if(!dialog.open)dialog.showModal();
   const a=actor;
   if(t.my_registered)void d.getFresh(t.id).then(fresh=>{
     if(!same(t,a)||working)return;
     windowStatus=fresh;setEligibility();
     status.textContent=fresh?'':'Solo puedes cancelar mientras estén abiertas las inscripciones.';
   }).catch(()=>{if(same(t,a)&&!working)status.textContent='No pude comprobar el plazo de cancelación.';});
 };
 dialog.addEventListener('cancel',e=>{e.preventDefault();if(!working)close()});
 back.onclick=()=>{if(!working)close()};
 rank.onclick=()=>{if(!selected||working||actor!==d.account())return;const id=selected.id;close();d.rank(id)};
 cancel.onclick=()=>{if(working||!canCancelOrbitEntry(windowStatus,d.now())||actor!==d.account())return;
   confirm.hidden=false;status.textContent='Si confirmas, pierdes tu plaza y podrás volver a inscribirte mientras haya cupos y no cierre la inscripción. Se devuelve lo pagado en la moneda original.';};
 confirm.onclick=async()=>{
   const t=selected,a=actor;if(!t||!same(t,a)||working||confirm.hidden||!canCancelOrbitEntry(windowStatus,d.now()))return;
   working=true;[cancel,confirm,back,rank].forEach(b=>b.disabled=true);
   status.textContent='Confirmando la cancelación…';
   try{
     const fresh=await d.getFresh(t.id);
     if(!same(t,a))return;
     const serverTime=Date.parse(fresh?.server_now??'');
     if(!fresh||!canCancelOrbitEntry(fresh,serverTime)||Number(fresh.signup_cycle)!==Number(windowStatus?.signup_cycle)){
       cancel.hidden=confirm.hidden=true;status.textContent='Las inscripciones cerraron o tu inscripción ya no está activa.';return;
     }
     const result=await d.cancel(t.id,Number(fresh.signup_cycle));
     if(!same(t,a))return;
     if(result?.error||result?.data?.status!=='cancelled')throw Error('not_confirmed');
     t.my_registered=false;t.my_voluntary_cancelled=true;t.entry_declined=true;
     $('[data-summary]').textContent='Inscripción cancelada';
     cancel.hidden=confirm.hidden=true;
     status.textContent='Inscripción cancelada. Si pagaste, revisa la devolución en tus avisos.';
     d.changed();
   }catch(_){if(same(t,a))status.textContent='No se pudo confirmar la cancelación. Revisa el estado y vuelve a intentarlo.';}
   finally{working=false;[cancel,confirm,back,rank].forEach(b=>b.disabled=false);}
 };
 d.root.append(dialog);
 return {open,close,tick:()=>{if(!selected||actor!==d.account())close();else if(!working)setEligibility()}};
}

function startOrbit(){
 const themes=['Nebulosa','Órbita','Eclipse'];
 const host=document.createElement('div'), root=host.attachShadow({mode:'open'});
 document.body.append(host);
 root.innerHTML=`<link rel="stylesheet" href="./orbita-art.css"><style>
 *{box-sizing:border-box} [hidden]{display:none!important}
 section,dialog{font:700 16px system-ui;color:white;text-align:center;background:#041022;border:1px solid #dca74c;max-width:96vw;border-radius:22px}
 dialog::backdrop{background:#000b}dialog{width:390px}input,select,textarea{font:inherit;max-width:100%;padding:7px;margin:5px}
 section{position:fixed;z-index:2147482999;inset:0;margin:auto;width:min(440px,100vw);height:fit-content;max-height:94dvh;overflow:auto;background:radial-gradient(ellipse at top,#142a46,#040919);padding:12px;box-shadow:0 0 0 200vmax #020918b8}
 h2{color:#ffdb76;font:900 25px Georgia;margin:5px}small{display:block;font:700 11px system-ui;letter-spacing:4px}
 button{font:inherit;background:#081329;color:white;border:2px solid #ffd775;border-radius:15px;min-height:41px;padding:6px 14px;margin:3px;cursor:pointer}
 button:disabled{opacity:.65}#cta,.save{background:linear-gradient(#0ac565,#004428 80%);width:86%;font-size:20px;padding:11px}
 #close{position:absolute;right:5px;top:4px;border-radius:50%}
 #orb::after{content:"";position:absolute;inset:1%;pointer-events:none;border-radius:50%;background:conic-gradient(#fff3a3 var(--arc,360deg),#ffffff15 0);mask:radial-gradient(closest-side,transparent 95%,black 96%);-webkit-mask:radial-gradient(closest-side,transparent 95%,black 96%);filter:drop-shadow(0 0 4px gold)}
 #orb{position:relative;display:grid;place-content:center;width:min(94%,42dvh);aspect-ratio:1;margin:auto;isolation:isolate;touch-action:pan-y}
 .astro{position:absolute;inset:0;mix-blend-mode:screen;z-index:-1;border-radius:50%;animation:spin 60s linear infinite}
 @keyframes spin{to{transform:rotate(360deg)}}@keyframes pulse{50%{filter:brightness(1.6)}}.urgent{animation:pulse 1s infinite}
 @media(prefers-reduced-motion:reduce){.astro,.urgent{animation:none}}
 #name{font-size:clamp(13px,2.6vh,22px);max-width:48vw;margin:auto;color:#ffe279;overflow-wrap:anywhere}
 time{font:900 min(12vw,6vh) system-ui;text-shadow:0 2px 6px black}
 #cost{font-size:21px;color:#ffd064}p{margin:6px;white-space:pre-line;font-size:14px;overflow-wrap:anywhere}
 .mini{inset:auto;padding:0;border:0;width:76px;height:76px;overflow:hidden;border-radius:50%;box-shadow:none;background:#040919dd}
 .mini>:not(.orbit-body),.mini #name{display:none}.mini #orb{width:100%;touch-action:none;cursor:pointer}.mini time{font-size:15px}
 .preview{position:relative;isolation:isolate;width:120px;height:120px;margin:auto}
 section:not(.mini),dialog{border:2px solid transparent;background:linear-gradient(#201438,#061629 65%) padding-box,linear-gradient(125deg,#bb77ff,#ffda7d,#9348ec) border-box;overscroll-behavior:contain;touch-action:pan-y;overflow-x:hidden}
 section:not(.mini){padding:0 8px 8px;box-shadow:0 0 14px #ac64ff88,0 0 0 200vmax #020918b8}
 header{position:sticky;top:0;z-index:4;background:#201438;padding:4px 48px;border-bottom:1px solid #ad78cc}
 header h2{font-size:20px;margin:0}
 dialog{padding:0;position:fixed;inset:var(--ot,0px) 0 auto;margin:auto;transform:translateY(-50%);max-height:none;overflow:hidden;box-shadow:0 0 14px #ac64ff88}
 form{display:flex;flex-direction:column;max-height:calc(var(--oh,100dvh) - 16px);margin:0}
 .fields{overflow:auto;overscroll-behavior:contain;min-height:0;padding:8px;touch-action:pan-y}
 .fields small{letter-spacing:normal;font-size:13px}
 input,select,textarea{max-width:calc(100% - 10px)}
 footer{flex:none;padding:4px;background:#101831;border-top:1px solid #c793ff}
 footer .save{width:auto;font-size:16px;padding:6px 10px}
 #result{margin:0;color:#ffdb76;max-height:2.7em;overflow:auto}
 .mini{touch-action:none;user-select:none;-webkit-user-select:none;-webkit-touch-callout:none}
 .mini #orb{cursor:grab;height:100%}
 @media(max-height:500px){.preview{width:74px;height:74px}form h2{font-size:19px}#cost{font-size:17px}}

 /* R6: la esfera usa el rectángulo visual real, no el alto supuesto del documento. */
 section[data-tournament-entry]:not(.mini){
  inset:auto;left:calc(var(--ox,50vw) + (env(safe-area-inset-left) - env(safe-area-inset-right))/2);top:calc(var(--oy,50vh) + (env(safe-area-inset-top) - env(safe-area-inset-bottom))/2);transform:translate(-50%,-50%);margin:0;
  width:min(440px,calc(var(--ow,100vw) - 16px - env(safe-area-inset-left) - env(safe-area-inset-right)));max-width:none;
  height:auto;max-height:calc(var(--oh,100vh) - 16px - env(safe-area-inset-top) - env(safe-area-inset-bottom));
  display:flex;flex-direction:column;overflow:hidden;min-height:0;gap:4px;
 }
 section[data-tournament-entry]:not(.mini) header{position:relative;flex:0 0 auto;min-height:44px;display:grid;place-items:center}
 section[data-tournament-entry] #close{margin:0;min-width:40px;min-height:40px;padding:0;top:2px}
 .orbit-body{flex:1 1 auto;min-height:0;min-width:0;overflow-y:auto;overflow-x:hidden;overscroll-behavior:contain;touch-action:pan-y;padding:4px;scrollbar-width:thin;-webkit-overflow-scrolling:touch}
 .orbit-copy{min-width:0;overflow-wrap:anywhere;text-align:center}
 .orbit-copy p:empty{display:none}
 section[data-tournament-entry]:not(.mini) #orb{width:min(100%,calc(var(--oh,100vh)*.37),310px);max-height:none;height:auto;aspect-ratio:1;flex:none;overflow:hidden}
 section[data-tournament-entry]:not(.mini) #name{width:85%;max-width:none;font-size:clamp(12px,2.6vmin,20px);line-height:1.12;overflow-wrap:anywhere}
 section[data-tournament-entry]:not(.mini) time{font-size:clamp(18px,5vmin,30px)}
 .orbit-footer{flex:0 0 auto;min-width:0;padding:3px 0 0;border-top:1px solid #ad78cc66}
 .orbit-footer #cta{width:min(100%,350px);min-height:44px;margin:2px auto;padding:7px 12px;font-size:clamp(13px,3.4vmin,18px)}
 .orbit-footer nav{display:flex;flex-wrap:wrap;justify-content:center;gap:4px}
 .orbit-footer nav button{margin:0;min-height:40px;padding:5px 10px;font-size:clamp(12px,3vmin,16px)}
 section.mini .orbit-body{width:100%;height:100%;padding:0;overflow:hidden;display:block;touch-action:none}
 section.mini .orbit-copy,section.mini .orbit-footer{display:none}
 section.mini .orbit-body #orb{width:100%;height:100%}
 section[data-tournament-entry][data-wide]:not(.mini){width:min(650px,calc(var(--ow,100vw) - 16px - env(safe-area-inset-left) - env(safe-area-inset-right)))}
 section[data-tournament-entry][data-wide]:not(.mini) .orbit-body{display:grid;grid-template-columns:minmax(0,42%) minmax(0,1fr);align-items:center;gap:12px}
 section[data-tournament-entry][data-wide]:not(.mini) #orb{width:min(100%,calc(var(--oh,100vh)*.53),250px)}
 section[data-tournament-entry][data-wide]:not(.mini) .orbit-footer{display:flex;align-items:center;justify-content:center;flex-wrap:wrap;gap:6px}
 section[data-tournament-entry][data-wide]:not(.mini) .orbit-footer #cta{width:auto;min-width:130px;margin:0}
 section[data-tournament-entry][data-wide]:not(.mini) .orbit-copy{align-self:safe center}
 section[data-tournament-entry][data-tiny]:not(.mini){overflow-y:auto;touch-action:pan-y}
 section[data-tournament-entry][data-tiny]:not(.mini) .orbit-body{flex:none;overflow:visible}
 section[data-tournament-entry][data-tiny]:not(.mini) .orbit-footer{flex:none}
  </style><section hidden data-tournament-entry><header><button id="close" aria-label="Cerrar">×</button>
 <h2>DOMINÓ<small>FLASH COIN</small></h2></header>
 <div class="orbit-body"><div id="orb" tabindex="0" role="button"><div class="astro"></div><div id="name"></div><time></time></div>
 <div class="orbit-copy"><div id="cost"></div><p id="rules"></p><p role="status"></p></div></div>
 <div class="orbit-footer"><button id="cta"></button><nav><button id="prev">‹</button><button id="skip">Omitir</button><button id="all">Omitir todos</button><button id="next">›</button></nav></div></section>
 <dialog><form><div class="fields"><h2>Diseño de la esfera</h2><select id="event"></select><br><label><input type="checkbox" id="enabled">Activar aviso</label><br>
 <label>Minutos antes<input type="number" min="1" max="10080" required id="minutes"></label>
 <select id="theme"></select><div class="preview"><div class="astro"></div></div>
 <textarea maxlength="240" id="note" placeholder="Información adicional"></textarea>
 </div><footer><button class="save">Guardar cambios</button><button type="button" id="exit">Salir</button><p id="result" role="status"></p></footer></form></dialog>`;
 const get=s=>root.querySelector(s),card=get('section'),orb=get('#orb'),cta=get('#cta'),msg=get('[role=status]'),dlg=get('dialog'),event=get('#event'),theme=get('#theme'),result=get('#result');
 root.addEventListener('touchmove',e=>e.stopPropagation(),{passive:true});
 function fitEditor(){
  const v=window.visualViewport,h=v?.height||innerHeight,w=v?.width||innerWidth;
  host.style.setProperty('--oh',h+'px');host.style.setProperty('--ow',w+'px');
  host.style.setProperty('--ox',((v?.offsetLeft||0)+w/2)+'px');
  host.style.setProperty('--oy',((v?.offsetTop||0)+h/2)+'px');
  card.toggleAttribute('data-wide',w>h&&w>=500);
  card.toggleAttribute('data-tiny',h<215);
  dlg.style.setProperty('--oh',h+'px');
  dlg.style.setProperty('--ot',((v?.offsetTop||0)+h/2)+'px');
  const f=root.activeElement;
  if(dlg.open&&f?.matches('input,textarea'))f.scrollIntoView({block:'nearest'});
 }
 window.visualViewport?.addEventListener('resize',fitEditor);
 window.visualViewport?.addEventListener('scroll',fitEditor);
 window.addEventListener('resize',fitEditor);
 fitEditor();
 const art=(el,d)=>el.style.setProperty('--art',Math.max(0,themes.indexOf(d))*50+'%');
 themes.forEach(x=>theme.add(new Option(x,x)));
 theme.onchange=()=>art(dlg,theme.value);
 get('#exit').onclick=()=>dlg.close();
 const extra=reminderEditor(get('#minutes').parentElement);let settings=[];
 event.onchange=()=>{
  const c=settings.find(x=>x.tournament_id===event.value);
  extra.load(c?.reminders);get('#minutes').value=c?.minutes??30;get('#enabled').checked=!!c?.enabled;get('#note').value=c?.note||'';
  theme.value=c?.design||themes[1];theme.onchange();result.textContent='';
 };
 const admin=document.createElement('button');admin.textContent='Diseño de la esfera';admin.className='action';admin.type='button';
 admin.id='dfcOrbitSettings';admin.hidden=true;document.body.append(admin);
 admin.onclick=async()=>{
  dlg.showModal();event.replaceChildren();result.textContent='Cargando…';
  const [a,b]=await Promise.all([rpc('dfc_z37_admin_tournaments'),db().from('dfc_orbita_config').select('*')]);
  if(a.error||b.error||!a.data?.length){result.textContent=a.error?.message||b.error?.message||'Sin torneos';return}
  settings=b.data;a.data.forEach(t=>event.add(new Option(t.name+' · '+t.id,t.id)));event.onchange();
 };
 get('form').onsubmit=async e=>{
  e.preventDefault();if(!event.value)return;
  const c={reminders:extra.read(get("#minutes").value),tournament_id:event.value,enabled:get('#enabled').checked,minutes:+get('#minutes').value,design:theme.value,note:get('#note').value};
  const {error}=await db().from('dfc_orbita_config').upsert(c);
  result.textContent=error?.message||'Guardado';if(!error){settings=[c,...settings.filter(x=>x.tournament_id!==c.tournament_id)];sync()}
 };
 let rows=[],owner='',current='',busy=false,polling=false,clock=0,ctx,drag,previous='',compact=false;
 const mini=new Set,zero=new Set;
 function tone(from,to,d=.18){
  try{if(typeof dominoSoundIsEnabled==='function'&&!dominoSoundIsEnabled())return;
  ctx??=new AudioContext();const o=ctx.createOscillator(),g=ctx.createGain(),a=ctx.currentTime;
  o.connect(g).connect(ctx.destination);o.frequency.setValueAtTime(from,a);o.frequency.exponentialRampToValueAtTime(to,a+d);g.gain.setValueAtTime(.065,a);g.gain.exponentialRampToValueAtTime(.001,a+d);o.start();o.stop(a+d)}catch{}
 }
 const now=()=>Date.now()+clock,seconds=t=>Math.max(0,Math.ceil((Date.parse(t.starts_at)-now())/1000));
 const active=()=>rows.find(t=>t.id===current);
 const money=v=>'$'+Number(v).toFixed(2);
 let dropped;
 function place(x,y){
  card.style.left=Math.max(0,Math.min(x,innerWidth-card.offsetWidth))+'px';
  card.style.top=Math.max(0,Math.min(y,innerHeight-card.offsetHeight))+'px';
 }
 function position(){
  if(dropped)return place(dropped.x,dropped.y);
  const spots=[ [innerWidth-82,48],[6,48],[innerWidth-82,innerHeight-155],[6,innerHeight-155] ];
  let best=Infinity;
  for(const [x,y] of spots){
   const collisions=[...document.querySelectorAll('button,a,input,canvas,[role=button],[class*=tile],[class*=balance],[class*=avatar]')].filter(el=>{const r=el.getBoundingClientRect();return r.width&&r.height&&r.left<x+76&&r.right>x&&r.top<y+76&&r.bottom>y}).length;
   if(collisions<best){best=collisions;card.style.left=x+'px';card.style.top=y+'px'}if(!best)break;
  }
 }
 function render(){
  const unconfirmed=rows.filter(t=>!t.entry_confirmed_at);
  card.hidden=!unconfirmed.length||owner!==accountId();if(card.hidden)return;
  const full=unconfirmed.filter(t=>!mini.has(t.id));compact=!full.length;
  const list=compact?unconfirmed:full;
  const t=list.find(x=>x.id===current)||list[0];current=t.id;
  card.classList.toggle('mini',compact);card.style.left=card.style.top='';if(compact)position();
  host.dataset.dfcTournamentOrbit=t.id;art(card,t.config.design);get('#name').textContent=t.name;orb.ariaLabel=t.name;
  const f=money(t.entry_fc),d='💎 '+t.entry_diamonds;
  const amount=({both:f+' + '+d,either:f+' o '+d,fc:f,diamonds:d})[t.signup_mode];
  get('#cost').textContent=t.my_registered?'✓ Inscripción confirmada':amount?'Suscríbete con '+amount:'Suscríbete gratis';
  const p=t.prize_pool||{},parts=[];
  if(+p.sponsor_fc>0)parts.push('Aporte del patrocinador '+money(p.sponsor_fc));
  for(const [label,rule] of [['Flash Coin',p.payout_fc],['💎',p.payout_diamonds]]){
   if(Array.isArray(rule?.prize_pct))parts.push(label+' · '+rule.prize_pct.map((v,i)=>v>0?(i+1)+'º '+v+'%':'').filter(Boolean).join(' · '));
  }
  get('#rules').textContent=[...parts,t.config.note].filter(Boolean).join('\n');
  for(const k of ['prev','next','all'])get('#'+k).hidden=list.length<2;
  cta.disabled=busy||(!t.my_registered&&!t.can_register);
  msg.textContent=t.message||'';
  t.recharge=!!rechargeQuote(t);if(t.recharge){cta.disabled=false;cta.textContent='Recargar con un promotor';void recheckSignup(t,()=>{t.recharge=false;t.message='';render()});}
  updateTime(t);
 }
function applyReminder(t){
 const left=seconds(t),c=t.config;
 if(!left)return false;
 const threshold=[c.minutes,...(c.reminders||[])].map(Number).filter(m=>m*60>=left).sort((a,b)=>a-b)[0];
 if(!threshold)return false;
 const key=[t.starts_at,c.schedule_revision||c.minutes,threshold].join('/');
 if(t.noticeKey===key)return false;
 t.noticeKey=key;t.activeMinutes=threshold;mini.delete(t.id);zero.delete(t.id);current=t.id;tone(150,850,.55);return true;
}
 function updateTime(t){
  const s=seconds(t);get('time').textContent=String(Math.floor(s/60)).padStart(2,'0')+':'+String(s%60).padStart(2,'0');
  orb.style.setProperty('--arc',Math.min(360,6*s/(Number(t.activeMinutes||t.config.minutes)||30))+'deg');
  cta.textContent=rechargeQuote(t)?'Recargar con un promotor':tournamentOrbitButtonReview(t,s);
  orb.classList.toggle('urgent',s<=5&&s>0);
  if(s>0&&s<=5&&previous!==t.id+s){tone(850,500,.09);previous=t.id+s}
 }
 function slide(n){
  if(busy)return;const list=rows.filter(t=>!t.entry_confirmed_at&&(compact||!mini.has(t.id)));
  if(list.length){current=list[(list.findIndex(t=>t.id===current)+n+list.length)%list.length].id;render()}
 }
 get('#prev').onclick=()=>slide(-1);get('#next').onclick=()=>slide(1);
 get('#skip').onclick=()=>{if(!busy){mini.add(current);tone(740,140);render()}};
 get('#all').onclick=()=>{if(!busy){rows.forEach(t=>mini.add(t.id));tone(740,140);render()}};
 get('#close').onclick=get('#skip').onclick;
 orb.onpointerdown=e=>{
  if(!e.isPrimary||e.button!==0)return;
  const r=card.getBoundingClientRect();
  drag={id:e.pointerId,x:e.clientX,y:e.clientY,left:r.left,top:r.top,compact,current};
  orb.setPointerCapture(e.pointerId);
 };
 orb.onpointermove=e=>{
  if(drag?.id!==e.pointerId||!compact||!drag.compact)return;
  const dx=e.clientX-drag.x,dy=e.clientY-drag.y;
  if(!drag.moved&&Math.hypot(dx,dy)<8)return;
  if(!drag.moved)tone(290,390,.07);
  drag.moved=true;
  place(drag.left+dx,drag.top+dy);
  dropped={x:card.offsetLeft,y:card.offsetTop};
 };
 orb.onpointercancel=orb.onlostpointercapture=e=>{if(drag?.id===e.pointerId)drag=null};
 orb.onpointerup=e=>{
  if(drag?.id!==e.pointerId)return;
  orb.onpointermove(e);
  const d=drag;drag=null;
  if(busy||d.moved||compact!==d.compact||current!==d.current)return;
  const dx=e.clientX-d.x,dy=e.clientY-d.y;
  if(!compact&&Math.abs(dx)>20&&Math.abs(dx)>Math.abs(dy))return slide(dx<0?1:-1);
  if(Math.hypot(dx,dy)>=8)return;
  activateOrb();
 };
 function activateOrb(){
  if(busy)return;
  tone(440,880);
  if(compact){mini.delete(current);render();card.scrollTop=0;get(".orbit-body").scrollTop=0}entryInfo.open(active());
 }
 orb.onkeydown=e=>{
  if(['Enter',' ','Spacebar'].includes(e.key)){e.preventDefault();if(!e.repeat)activateOrb();}
  else if(e.key==='ArrowRight'||e.key==='ArrowLeft'){e.preventDefault();slide(e.key==='ArrowRight'?1:-1);}
 };
 cta.onclick=async()=>{
  const t=active();if(!t||busy||owner!==accountId())return;
  tone(420,880);busy=true;cta.disabled=true;msg.textContent='';
  try{
   if(rechargeQuote(t)){mini.add(t.id);openSignupPromoter(t)}
   else if(!t.my_registered){
    await registerTournament(t,cta,msg);if(t.my_registered)msg.textContent='';t.recharge=!!rechargeQuote(t);
   }else if(seconds(t)>0){t.message='Tu plaza está reservada. Podrás entrar cuando empiece el torneo.';return}
   else {
    const clickAccount=owner;
    const {data,error}=await rpc('dfc_z39_tournament_entry_catalog');
    if(clickAccount!==accountId())return;
    if(error||!Array.isArray(data)){t.message='No se pudo comprobar tu asiento. Toca Entrar al torneo para reintentar.';return;}
    const fresh=data.find(item=>item.id===t.id);
    if(!fresh||!fresh.my_registered||fresh.entry_missed||fresh.entry_eliminated_at||fresh.state==='cancelled'){
     t.message='No se pudo confirmar una inscripción activa para este torneo. Vuelve a intentarlo desde Torneos.';return;
    }
    Object.assign(t,fresh);
    if(fresh.entry_engine_table_id&&!tableOpen()){
     const selected=Number(fresh.entry_engine_table_id);
     const opened=await openAssignedTournamentTable(fresh,state.screen,true,clickAccount);
     if(clickAccount!==accountId())return;
     if(opened||(tableOpen()&&Number(dominoCurrentTableId)===selected)){mini.add(t.id);t.message='';}
     else t.message='Tu mesa está asignada. Toca Entrar al torneo para reintentar.';
     return;
    }
    if(tableOpen()&&Number(dominoCurrentTableId)===Number(fresh.entry_engine_table_id)){mini.add(t.id);t.message='';return;}
    if(fresh.entry_confirmed_at){
     rememberTournamentEntry(clickAccount,true);startEntryCountdown({...fresh,clockOffset:Date.parse(fresh.server_now)-Date.now()},clickAccount);
     t.message=fresh.entry_other_table||tableOpen()?'Entrada confirmada. Termina tu partida actual; tu plaza está reservada.':'Entrada confirmada. Tu plaza está reservada; espera tu mesa.';
     return;
    }
    // A local table may have opened since the catalog snapshot; require consent before queueing it.
    t.entry_other_table=Boolean(fresh.entry_other_table||tableOpen());
    await confirmTournamentEntry(t,cta,msg);
    if(clickAccount!==accountId())return;
    if(t.entry_confirmed_at&&!msg.textContent)msg.textContent='Entrada confirmada. Tu plaza está reservada; espera tu mesa.';
   }
   t.message=msg.textContent;
  }catch(_){if(owner===accountId())t.message='No se pudo completar la entrada. Toca Entrar al torneo para reintentar.';}
  finally{busy=false;render();void sync()}
 };
 async function sync(){
  const id=accountId();if(!id||document.hidden||polling||busy)return;
  polling=true;
  try{
   const a=await rpc('dfc_orbita_feed');if(a.error)throw a.error;
   const b=a.data.length?await rpc('dfc_z39_tournament_entry_catalog'):{data:[]};
   if(b.error)throw b.error;if(busy||accountId()!==id||owner!==id)return;
   const old=rows;rows=[];
   for(const c of a.data){
    const t=b.data.find(x=>x.id===c.tournament_id);
    if(!t||t.entry_missed||t.entry_declined||t.entry_eliminated_at||t.state==='cancelled'||(!t.my_registered&&!t.can_register))continue;
    clock=Date.parse(t.server_now||c.server_now)-Date.now();
    const prev=old.find(x=>x.id===t.id);
    const next={...t,config:c,noticeKey:prev?.noticeKey,activeMinutes:prev?.activeMinutes,clockOffset:clock,recharge:!!rechargeQuote(t),message:prev?.message};
    if(next.entry_confirmed_at){startEntryCountdown(next,id);continue;}
     rows.push(next);applyReminder(next);
   }
   render();
  }catch(e){if(active()&&seconds(active())===0)card.hidden=true}finally{polling=false}
 }
 orbitHandles=id=>rows.some(t=>t.id===id);
 const entryInfo=installOrbitEntryInfo({
  root,art,account:accountId,now,rank:openTournamentRanking,
  summary:t=>[get('#cost').textContent,t.starts_at?new Date(t.starts_at).toLocaleString('es-DO'):''].filter(Boolean).join(' · '),
  rules:()=>get('#rules').textContent,
  getFresh:async id=>{const r=await rpc('dfc_web_tournament_signup_cancel_status_v1',{p_tournament:id});if(r.error)throw Error('catalog');return r.data;},
  cancel:(id,cycle)=>rpc('dfc_web_cancel_tournament_signup_v2',{p_tournament:id,p_expected_cycle:cycle}),
  changed:()=>{rows=rows.filter(t=>!t.entry_declined);render();void sync()}
 });
 function tick(){
  entryInfo.tick();
  if(owner!==accountId()){owner=accountId();rows=[];dlg.close?.();event.replaceChildren?.();settings=[];mini.clear();zero.clear();render();void sync()}
  if(document.hidden||busy)return;
  let changed=false;for(const t of rows)if(!t.entry_confirmed_at&&applyReminder(t))changed=true;
  if(changed)render();
  const due=rows.filter(t=>!t.entry_confirmed_at&&!seconds(t)&&!zero.has(t.id));
  if(due.length){for(const t of due){zero.add(t.id);mini.delete(t.id)}current=due[0].id;tone(350,1200,.65);render();void sync()}
  if(active()&&!active().entry_confirmed_at)updateTime(active());
 }
 tick();setInterval(tick,500);setInterval(sync,15000);document.addEventListener('visibilitychange',sync);
 addEventListener('resize',()=>{if(compact)position()});
}

 function boot(){style();buttons();startOrbit();setInterval(()=>void pollTournamentInvitation(),5000);void pollTournamentInvitation();document.addEventListener('click',event=>{const button=event.target.closest?.('#dfc-z37-shortcuts button[data-z37]');if(!button)return;event.preventDefault();event.stopImmediatePropagation();void open(button.dataset.z37)},true);const observer=new MutationObserver(buttons);['#appView','#dominoTablePanel','#leaderPanel','#leaderGatePanel','#mfAdmin16_domino'].forEach(id=>{const panel=$(id);if(panel)observer.observe(panel,{attributes:true,attributeFilter:['class']})});}
 if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',boot,{once:true});else boot();
 window.dfcZ37UI=Object.freeze({open,syncSpectator,syncTournamentRebuy,syncTournamentRanking,syncTournamentHandFee,
   showTournamentElimination,showTournamentResult,refresh:()=>refresh(state.screen?.dataset.mode,state.screen)});
})();
