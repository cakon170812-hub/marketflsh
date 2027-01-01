/* Copa Flash Coin VIP — draft UI, requires scoring and reward migrations. */
(()=>{'use strict';
if(window.dfcCupVIP)return;
const db=()=>[window.sb,window.dfcSupabase,window.supabaseClient,window.rfSupabase].find(x=>x?.rpc&&x?.auth?.getSession);
const rpc=async(name,args={})=>{const c=db();if(!c)throw Error('Sin conexión');const {data,error}=await c.rpc(name,args);if(error)throw Object.assign(Error(error.message),{code:error.code});return data;};
const rewardLabel=(amount,currency)=>fmt(amount)+(currency==='fc'?' Flash Coin':currency==='fc_chest'?' Flash Coin en cofre':' diamantes');
const fmt=n=>Number(n||0).toLocaleString('es-DO',{maximumFractionDigits:6});
const el=(tag,txt,cls)=>{const e=document.createElement(tag);if(txt!=null)e.textContent=txt;if(cls)e.className=cls;return e;};
const btn=(txt,fn)=>{const e=el('button',txt,'dfc-cup-btn');e.type='button';e.onclick=fn;if(txt==='× Salir')e.classList.add('dfc-cup-exit');return e;};
const style=el('style');style.textContent=`
.dfc-local-cup-catalog{display:grid;gap:12px;margin:16px 0}.dfc-local-cup-card{display:grid;gap:9px;background:radial-gradient(ellipse at 20% 0%,#80571e55,transparent 65%),linear-gradient(145deg,#172941,#101724);border:1px solid #d7a64a;border-radius:18px;padding:12px;color:#fff5da}.dfc-local-cup-head{display:grid;grid-template-columns:100px minmax(0,1fr);align-items:center;gap:10px}.dfc-local-cup-head svg{width:100%;height:auto}.dfc-local-cup-head p{margin:4px 0}.dfc-local-cup-custom{display:flex;gap:8px}.dfc-local-cup-custom input{min-width:0;flex:1;color:white;background:#12253a;border:1px solid #ae976b;border-radius:10px;padding:10px}.dfc-local-cup-card button{min-height:42px}.dfc-local-cup-card button:disabled{opacity:.55}

#dominoSeats .domino-seat-heading .dfc-seat-cup{display:inline-flex!important;align-items:center;gap:1px;flex:0 0 auto;min-width:0;color:#fff3bd;font-size:clamp(8px,1.8vmin,11px);font-weight:900;line-height:1;white-space:nowrap;text-shadow:0 1px 3px #000;pointer-events:none}
#dominoTablePanel #dominoStage #dominoSeats .domino-seat .domino-seat-heading:has(.dfc-seat-cup){display:flex!important;flex-direction:row!important;flex-wrap:nowrap!important;align-items:center!important;justify-content:flex-start!important;gap:2px!important}
#dominoTablePanel #dominoStage #dominoSeats .domino-seat .domino-seat-heading:has(.dfc-seat-cup) .domino-seat-name{width:auto!important;max-width:100%!important;min-width:0!important;flex:1 1 auto!important;overflow:hidden!important;text-overflow:ellipsis!important;white-space:nowrap!important;order:0!important}
#dominoSeats .domino-seat-heading .dfc-seat-cup{order:3!important}
@media(orientation:landscape){#dominoTablePanel #dominoStage[data-table-room][data-gallery-room] #dominoSeats .domino-seat.s1:has(.dfc-seat-cup):is(.mine,.dfc-z161-self,.domino-seat){top:calc(var(--dfc-scene-y,0px) + var(--dfc-scene-height,100cqh) * .80 - 17px)!important}}
@media(orientation:landscape) and (max-height:340px){#dominoTablePanel #dominoStage[data-table-room][data-gallery-room] #dominoSeats .domino-seat.s3:has(.dfc-seat-cup){top:max(36px,calc(var(--dfc-scene-y,0px) + var(--dfc-scene-height,100cqh) * .075))!important}}
@media(orientation:landscape){#dominoTablePanel #dominoStage #dominoSeats :is(.domino-seat.s1,.domino-seat.s2,.domino-seat.s3,.domino-seat.s4) .domino-seat-heading:has(.dfc-seat-cup){flex-wrap:wrap!important}#dominoTablePanel #dominoStage #dominoSeats :is(.domino-seat.s1,.domino-seat.s2,.domino-seat.s3,.domino-seat.s4) .domino-seat-heading:has(.dfc-seat-cup) .domino-seat-name{flex-basis:100%!important}}
@media(orientation:portrait){#dominoTablePanel #dominoStage #dominoSeats :is(.domino-seat.s2,.domino-seat.s4) .domino-seat-heading:has(.dfc-seat-cup){flex-wrap:wrap!important;justify-content:center!important}#dominoTablePanel #dominoStage #dominoSeats :is(.domino-seat.s2,.domino-seat.s4) .domino-seat-heading:has(.dfc-seat-cup) .domino-seat-name{flex-basis:100%!important;text-align:center!important}}
#dominoSeats .dfc-seat-cup .dfc-cup-glass{display:inline-block;width:23px;height:28px;flex:0 0 23px}
@media(orientation:landscape) and (max-width:600px){#dominoTablePanel #dominoStage[data-table-room][data-gallery-room] #dominoSeats .domino-seat.s2:has(.dfc-seat-cup){right:calc(var(--dfc-scene-x,0px) + var(--dfc-scene-width,100cqw) * .025 + 15px)!important}}
#dominoSeats .dfc-seat-cup.negative{color:#ff9da7}
#dominoSeats .dfc-seat-cup .dfc-seat-cup-copy{display:grid!important;min-width:0;gap:0;line-height:1!important;text-align:left!important}
#dominoSeats .dfc-seat-cup .dfc-seat-cup-amount,#dominoSeats .dfc-seat-cup .dfc-seat-cup-percent{font-size:inherit!important;font-variant-numeric:tabular-nums;line-height:1!important}
#dominoSeats .dfc-seat-cup .dfc-seat-cup-percent{color:#a6e8ff;font-size:8px!important}
@media(max-width:400px),(max-height:375px){#dominoSeats .dfc-seat-cup{gap:0;font-size:8px}#dominoSeats .dfc-seat-cup .dfc-cup-glass{width:20px;height:24px;flex-basis:20px}}
#dfc-cup-entry{margin:8px auto;display:flex;align-items:center;justify-content:center;gap:10px;width:min(100%,340px);box-sizing:border-box;color:#fff3bd;background:linear-gradient(125deg,#754609,#bd8a26,#50300a);border:1px solid #ffcf55;border-radius:14px;padding:9px 12px;font-weight:800;text-align:left}
#dfc-cup-entry[hidden],#dfc-cup-table-counter[hidden]{display:none!important}
#dfc-cup-entry .dfc-cup-home-copy{display:grid;flex:1;min-width:0;gap:3px}
#dfc-cup-entry .dfc-cup-home-name{font-size:11px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
#dfc-cup-entry .dfc-cup-home-total{font-size:15px;line-height:1.2;font-variant-numeric:tabular-nums}
#dfc-cup-entry .dfc-cup-home-progress{font-size:10px;line-height:1.1;font-variant-numeric:tabular-nums}
#dominoTablePanel #dominoStage #dfc-cup-table-counter,#dfc-cup-table-counter{display:inline-flex!important;align-items:center;justify-content:center;gap:4px;max-width:min(34vw,185px);min-width:0;color:#fff4ca!important;background:transparent!important;border:0!important;border-radius:0!important;padding:1px 2px!important;font:800 clamp(9px,1.8vmin,12px)/1.1 system-ui!important;font-variant-numeric:tabular-nums;box-shadow:none!important;text-shadow:0 1px 3px #000,0 0 6px #000;cursor:pointer}
#dfc-cup-table-counter::before,#dfc-cup-table-counter::after{content:none!important}
#dfc-cup-table-counter .dfc-cup-glass{width:37px;height:43px;flex:0 0 37px}
#dfc-cup-table-counter .dfc-cup-home-copy{display:grid;text-align:left;gap:1px;min-width:0}
#dfc-cup-table-counter .dfc-cup-home-total{font-size:clamp(10px,2.6vmin,14px)!important}
#dfc-cup-table-counter .dfc-cup-home-progress{font-size:9px!important}
#dfc-cup-table-counter[hidden]{display:none!important}
@media(orientation:landscape) and (max-height:480px){#dfc-cup-table-counter .dfc-cup-glass{width:27px;height:33px;flex-basis:27px}#dfc-cup-table-counter{max-width:140px!important}}
.dfc-cup-shop{display:grid;gap:10px;text-align:left}.dfc-cup-shop label{display:grid;gap:4px;color:#e1efff}.dfc-cup-shop input,.dfc-cup-shop textarea{width:100%;box-sizing:border-box;color:white;background:#102745;border:1px solid #82a8c8;border-radius:8px;padding:8px;font:inherit}
.dfc-cup-shop .dfc-cup-package{display:flex;align-items:center;justify-content:space-between;gap:6px;width:100%;margin:0;background:linear-gradient(145deg,#153f72,#172b51);color:#fff;border-color:#8ddfff}
.dfc-cup-shop .dfc-cup-package[aria-pressed="true"]{border:2px solid #ffe09b;box-shadow:0 0 6px #f8d16a}
.dfc-cup-shop .dfc-cup-points-balance{font-size:24px;color:#f9d575}.dfc-cup-shop h3{color:#8ce6ff;margin:4px 0}
.dfc-cup-fx-ball.dfc-z40-fc-ball{background:radial-gradient(circle at 32% 28%,#e8fcff,#48b5ec 52%,#1c4eb4);border-color:#b5edff;color:#09234c;box-shadow:0 0 24px #4ed8ff}
.dfc-cup-fx-particle.dfc-z40-fc-coin{background:radial-gradient(circle at 35% 25%,#e6fcff,#32b3e5 55%,#2361c7);border-color:#b5edff;box-shadow:0 0 5px #59daff;color:#08335c;display:grid;place-items:center;font-size:16px;font-weight:900}
#dfc-cup-table-counter:focus-visible,#dfc-cup-entry:focus-visible{outline:2px solid #79e7ff;outline-offset:2px}
#dfc-cup-table-counter.dfc-cup-increase{animation:dfcCupScorePulse .65s ease-out}
@keyframes dfcCupScorePulse{50%{color:white;box-shadow:0 0 12px #ffd86b;transform:scale(1.06)}}@media(prefers-reduced-motion:reduce){#dfc-cup-table-counter.dfc-cup-increase{animation:none}}
.dfc-cup-overlay{position:fixed;inset:0;z-index:2147483650;background:#070d20da;display:flex;align-items:center;justify-content:center;box-sizing:border-box;padding:max(8px,env(safe-area-inset-top)) max(8px,env(safe-area-inset-right)) max(8px,env(safe-area-inset-bottom)) max(8px,env(safe-area-inset-left));overflow:hidden;color:#fff;touch-action:pan-y}
.dfc-cup-panel{position:relative;width:min(100%,540px);max-height:min(100%,calc(var(--dfc-visible-height,100dvh) - 18px - env(safe-area-inset-top) - env(safe-area-inset-bottom)));min-height:0;min-width:0;overflow-y:auto!important;overflow-x:hidden!important;overscroll-behavior-y:contain;touch-action:pan-y!important;-webkit-overflow-scrolling:touch;box-sizing:border-box;background:radial-gradient(ellipse at 50% 20%,#213f76,#10172d 70%);border:2px solid #dca641;border-radius:24px;padding:18px;box-shadow:0 8px 28px #0009;text-align:center;font:15px system-ui}
.dfc-cup-panel .dfc-cup-exit{position:sticky;top:0;z-index:4;display:block;margin:0 0 8px auto;width:auto;min-height:34px;background:#a92943;color:#fff;border-color:#f598ae}.dfc-cup-panel .dfc-local-cup-card{min-width:0}.dfc-cup-panel .dfc-local-cup-card :is(h3,p,strong,button){overflow-wrap:anywhere}.dfc-cup-panel h2{color:#ffdb79;margin:8px 0}.dfc-cup-panel svg{display:block;width:min(100%,280px);margin:auto}.dfc-cup-panel strong{display:block;font-size:22px;color:#fff1b7}
.dfc-cup-btn{border:1px solid #e9bf55;background:linear-gradient(155deg,#ffe8a2,#b97914);color:#221707;padding:10px 14px;border-radius:12px;font-weight:800;margin:5px;cursor:pointer}
.dfc-cup-btn:disabled{opacity:.55;cursor:default}.dfc-cup-close{display:block;margin-left:auto;border:0;background:#bd323c;color:white;border-radius:50%;width:34px;height:34px;font-weight:bold}.dfc-cup-reward{padding:10px;margin-top:8px;background:#1c3858;border:1px solid #567797;border-radius:12px}
.dfc-cup-admin{display:grid;gap:12px;max-width:560px}.dfc-cup-admin label{display:flex;gap:8px;align-items:center;flex-wrap:wrap}.dfc-cup-admin input,.dfc-cup-admin select{color:white;background:#173753;border:1px solid #8194a9;border-radius:8px;padding:8px;max-width:100%}
.dfc-cup-full{animation:dfcCupGlow 1.2s ease-in-out 3}.dfc-cup-overflow{animation:dfcCupPour .8s ease-out 3;transform-origin:center top}
@keyframes dfcCupGlow{50%{filter:drop-shadow(0 0 15px #ffdb67)}}@keyframes dfcCupPour{50%{opacity:.5;transform:translateY(8px)}}@media(prefers-reduced-motion:reduce){.dfc-cup-full,.dfc-cup-overflow{animation:none}}
/* Header: exact existing balances, no duplicate wallet operations. */
#dfc39-app .dfc39-header{box-sizing:border-box;display:flex;align-items:center;gap:4px;flex-wrap:wrap}
#dfc39-app .dfc39-header>.dfc39-brand.dfc-cup-modern-brand{background:none!important;display:flex!important;align-items:center;gap:4px;width:auto!important;aspect-ratio:auto!important;flex:0 0 auto;color:#fff3b3;text-shadow:0 1px 3px #000;font-weight:900}
.dfc-cup-modern-brand svg{width:34px;height:34px;flex:none;filter:drop-shadow(0 0 3px #35ccfd)}
.dfc-cup-modern-brand .dfc-cup-logo-text{display:grid;line-height:.95;letter-spacing:.06em;white-space:nowrap;font:900 11px/1.08 system-ui,sans-serif}
.dfc-cup-modern-brand .dfc-cup-logo-text b{color:#f8d35d;font-style:italic;font-size:10px}
#dfc39-app .dfc-cup-header-strip{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:4px;flex:1 1 100%;min-width:0;order:3}
#dfc39-app .dfc-cup-header-strip[hidden]{display:none!important}
/* Floating balances directly on the portal artwork, without card chrome. */
#dfc39-app #dfc-cup-header-strip .dfc-cup-header-marker{
 margin:0!important;display:flex!important;align-items:center;justify-content:center;gap:5px;min-width:0;min-height:44px;
 padding:2px 2px!important;box-sizing:border-box;width:100%!important;border-radius:0!important;border:0!important;
 background:transparent!important;color:#e7faff!important;text-align:left;box-shadow:none!important;cursor:pointer;
 text-shadow:0 1px 2px #000,0 0 5px #071126,0 0 9px #071126;
}
#dfc39-app #dfc-cup-header-strip .dfc-cup-header-marker[data-kind="fc"]{color:#fff0b7!important}
#dfc39-app #dfc-cup-header-strip .dfc-cup-header-marker[data-kind="points"]{color:#f8ecff!important}
#dfc39-app #dfc-cup-header-strip .dfc-cup-header-marker::before,#dfc39-app #dfc-cup-header-strip .dfc-cup-header-marker::after{content:none!important}
#dfc39-app #dfc-cup-header-strip .dfc-cup-header-marker:focus-visible{outline:2px solid #79e7ff!important;outline-offset:2px;border-radius:5px!important}
.dfc-cup-header-marker .dfc-cup-glass{display:block;width:37px;height:43px;flex:0 0 37px;overflow:visible;filter:drop-shadow(0 2px 2px #071126)}
.dfc-cup-glass .dfc-cup-liquid{transform:scaleY(var(--dfc-cup-fill,0));transform-origin:30px 43px;transition:transform .5s ease}
@media(prefers-reduced-motion:reduce){.dfc-cup-glass .dfc-cup-liquid{transition:none}}
#dfc39-app .dfc-cup-header-strip .dfc-cup-header-marker:disabled{opacity:.75!important}
.dfc-cup-header-marker .dfc-cup-marker-copy,.dfc-cup-header-marker .dfc-cup-home-copy{display:grid;gap:1px;min-width:0;flex:1;line-height:1.05}
.dfc-cup-header-marker .dfc-cup-marker-label,.dfc-cup-header-marker .dfc-cup-home-name{font:750 clamp(8px,1.8vmin,11px)/1.12 system-ui!important;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;color:inherit}
.dfc-cup-header-marker .dfc-cup-marker-value,.dfc-cup-header-marker .dfc-cup-home-total{font:850 clamp(10px,2.6vmin,14px)/1.1 system-ui!important;font-variant-numeric:tabular-nums;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;color:inherit}
.dfc-cup-header-marker .dfc-cup-marker-detail,.dfc-cup-header-marker .dfc-cup-home-progress{font:700 clamp(7px,1.6vmin,9px)/1.1 system-ui!important;font-variant-numeric:tabular-nums;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;color:inherit;opacity:.90}
.dfc-cup-header-marker .dfc-cup-coin{display:block;width:36px;height:36px;flex:0 0 36px;background:var(--fc-coin-image) center/contain no-repeat!important;border:0;filter:drop-shadow(0 1px 2px #ffcf64)}
.dfc-cup-header-marker .dfc-z9-jar{width:29px!important;height:39px!important;flex:0 0 29px!important;border-width:1.5px!important;border-radius:5px 5px 7px 7px!important;box-shadow:inset 0 0 5px #fff4!important}
.dfc-cup-header-marker .dfc-z9-jar::before{left:3px!important;width:2px!important;top:2px!important}
.dfc-cup-header-marker .dfc-z9-jar::after{left:3px!important;right:3px!important;top:-1px!important;border-width:1px!important}
.dfc-cup-header-marker .dfc-z9-gem-liquid{background:linear-gradient(#70dfffbb,#1174cae8);min-height:0}
.dfc-cup-header-marker .dfc-z9-gem-liquid[data-positive="true"]{min-height:1px}
.dfc-cup-header-marker .dfc-z9-gem-liquid[data-debt="1"]{background:linear-gradient(#f5707e,#9a1a36)}
.dfc-cup-header-marker .dfc-z9-gem-grid{height:37px!important;padding:1px!important;gap:0!important}
.dfc-cup-header-marker .dfc-z9-gem svg{height:4px!important}
#dfc39-app .dfc39-header-actions{gap:3px!important;flex-wrap:nowrap!important;align-items:center;justify-content:flex-end;min-width:0;order:2}
#dfc39-app .dfc39-header-actions>button,#dfc39-app .dfc39-header>.dfc39-home-access>button{min-height:33px!important;padding:3px 5px!important;font-size:10px!important;white-space:nowrap;margin:0!important}
#dfc39-app .dfc39-header>.dfc39-home-access{order:2;flex:none}
#dfc39-app .dfc39-header>#dfc39-header-actions{margin:0!important}
@media (min-width:1000px),(orientation:landscape) and (min-width:570px){
 #dfc39-app .dfc39-header{width:calc(100vw - max(8px,env(safe-area-inset-left)) - max(8px,env(safe-area-inset-right)))!important;position:relative;left:50%;transform:translateX(-50%);flex-wrap:nowrap;justify-content:space-between;gap:4px;min-height:40px!important}
 #dfc39-app .dfc-cup-header-strip{order:1;flex:1 1 285px;max-width:560px;grid-template-columns:repeat(3,minmax(0,1fr))}
 #dfc39-app .dfc39-header-actions{order:3;flex:none}
 #dfc39-app .dfc-cup-modern-brand svg{width:28px;height:28px}
 #dfc39-app .dfc-cup-modern-brand .dfc-cup-logo-text{font-size:9px}
 #dfc39-app .dfc-cup-modern-brand .dfc-cup-logo-text b{font-size:9px}
}
@media (max-width:620px) and (orientation:landscape){
 #dfc39-app .dfc39-header{gap:2px}
 #dfc39-app .dfc-cup-header-strip{gap:2px}
 #dfc39-app .dfc-cup-header-strip .dfc-cup-header-marker{gap:2px;padding:3px!important}
 #dfc39-app .dfc39-header-actions>button,#dfc39-app .dfc39-header>.dfc39-home-access>button{font-size:9px!important;padding-inline:3px!important}
 #dfc39-app .dfc-cup-modern-brand svg{width:24px;height:24px}
 .dfc-cup-header-marker .dfc-cup-coin{width:25px!important;height:25px!important;flex-basis:25px!important}
 .dfc-cup-header-marker .dfc-cup-glass{width:27px;height:33px;flex-basis:27px}
 .dfc-cup-header-marker .dfc-z9-jar{width:21px!important;height:29px!important;flex-basis:21px!important}
 .dfc-cup-header-marker .dfc-z9-gem-grid{height:27px!important}
}
@media (orientation:portrait),(max-width:569px){
 #dfc39-app .dfc39-header{justify-content:space-between}
 #dfc39-app .dfc-cup-header-strip{width:100%;margin-block:2px}
 #dfc39-app .dfc-cup-header-marker .dfc-cup-marker-value,#dfc39-app .dfc-cup-header-marker .dfc-cup-home-total{font-size:12px!important}
}
@media(orientation:portrait) and (max-width:440px){
 #dfc39-app #dfc-cup-header-strip .dfc-cup-header-marker{flex-direction:column;gap:2px;text-align:center;justify-content:flex-start;padding:1px!important}
 #dfc39-app #dfc-cup-header-strip .dfc-cup-marker-copy,#dfc39-app #dfc-cup-header-strip .dfc-cup-home-copy{width:100%;flex:none;text-align:center}
 #dfc39-app #dfc-cup-header-strip .dfc-cup-marker-value,#dfc39-app #dfc-cup-header-strip .dfc-cup-home-total{white-space:normal;overflow-wrap:anywhere;overflow:visible}
}
 /* Full-width navigation, keep original modality colors and actions. */
#dfc39-app .dfc39-nav{width:100%!important;max-width:none!important;box-sizing:border-box;justify-self:stretch!important;margin:0!important;padding:3px env(safe-area-inset-right) max(2px,env(safe-area-inset-bottom)) env(safe-area-inset-left)!important;gap:2px!important;border-radius:0!important;border-width:1px 0 0!important}
#dfc39-app .dfc39-nav>.dfc39-nav-item{width:100%!important;min-width:0!important;margin:0!important;padding:5px 2px!important;min-height:50px!important;border-radius:8px!important;font-weight:800!important;box-sizing:border-box}
#dfc39-app .dfc39-nav>.dfc39-nav-item:first-child{border-top-left-radius:0!important;border-bottom-left-radius:0!important}
#dfc39-app .dfc39-nav>.dfc39-nav-item:last-child{border-top-right-radius:0!important;border-bottom-right-radius:0!important}
@media(orientation:landscape) and (max-height:480px){#dfc39-app .dfc39-nav>.dfc39-nav-item{min-height:40px!important;padding-block:3px!important}}

`;document.head.append(style);
let overlay=null, panel=null, busy=false, lastFocus=null,viewToken=0,shopNext=0,trophySerial=0;
const sessionUid=async()=>String((await db()?.auth?.getSession())?.data?.session?.user?.id||'');
const pointsBalance=data=>data?.available_points??data?.total_points;
const notifyDiamond=()=>{document.dispatchEvent(new CustomEvent('dfc:diamondStateChanged'));document.dispatchEvent(new CustomEvent('dfc:giftStateChanged'));};
function trophy(progress,full,target){
 const goal=Number(target),fraction=target==null?1:goal>0?Math.max(0,Math.min(1,(Number(progress)||0)/goal)):0,y=168-125*fraction;
 const holder=el('div');holder.className=full?'dfc-cup-full':'';
 holder.innerHTML=`<svg viewBox="0 0 320 270" role="img" aria-label="Copa llena al ${Math.round(fraction*100)} por ciento"><defs><linearGradient id="dfcCupGold"><stop stop-color="#aa6815"/><stop offset=".3" stop-color="#fff2a2"/><stop offset=".6" stop-color="#dca334"/><stop offset="1" stop-color="#fff3ad"/></linearGradient><linearGradient id="dfcCupWater" x2="0" y2="1"><stop stop-color="#55efff"/><stop offset="1" stop-color="#1e57ee"/></linearGradient><clipPath id="dfcCupBowl"><path d="M100 43H220L212 114Q205 150 160 168Q115 150 108 114Z"/></clipPath></defs><path d="M98 55H65Q43 55 48 84Q54 123 115 132M222 55H255Q277 55 272 84Q266 123 205 132" fill="none" stroke="url(#dfcCupGold)" stroke-width="12" stroke-linecap="round"/><path d="M98 42H222L214 115Q208 152 160 172Q112 152 106 115Z" fill="#c9f4ff" fill-opacity=".14" stroke="url(#dfcCupGold)" stroke-width="7"/><g clip-path="url(#dfcCupBowl)"><path d="M95 ${y}Q125 ${y-10} 160 ${y}T225 ${y}V180H95Z" fill="url(#dfcCupWater)"/><path d="M114 48L124 118" stroke="white" stroke-width="5" opacity=".2" stroke-linecap="round"/></g><rect x="94" y="33" width="132" height="12" rx="6" fill="url(#dfcCupGold)"/><path d="M150 167H170V207L196 220H124L150 207Z" fill="url(#dfcCupGold)"/><rect x="114" y="219" width="92" height="14" rx="4" fill="url(#dfcCupGold)"/><rect x="105" y="233" width="110" height="25" rx="5" fill="#26344c" stroke="#daa842" stroke-width="2"/><text x="160" y="249" font-size="10" fill="#ffe497" font-weight="bold" text-anchor="middle">FLASH COIN VIP</text><path d="M160 63L165 76L179 76L168 85L172 99L160 91L148 99L152 85L141 76L155 76Z" fill="#ffd777"/>${full?'<path class="dfc-cup-overflow" d="M99 37Q83 6 68 27M221 37Q237 6 252 27" fill="none" stroke="#52eaff" stroke-width="6" stroke-linecap="round"/>':''}</svg>`;
 const serial=String(++trophySerial);holder.innerHTML=holder.innerHTML.replace(/dfcCup(Gold|Water|Bowl)/g,(_,part)=>'dfcCup'+part+serial);
 return holder;
}
function close(){viewToken++;overlay?.remove();overlay=panel=null;lastFocus?.focus();lastFocus=null;}
async function open(){
 if(overlay)return;lastFocus=document.activeElement;overlay=el('div',null,'dfc-cup-overlay');panel=el('section',null,'dfc-cup-panel');
 panel.setAttribute('role','dialog');panel.setAttribute('aria-modal','true');panel.setAttribute('aria-label','Copa Flash Coin VIP');
 overlay.append(panel);document.body.append(overlay);await refresh();
}

async function renderLocalCupCatalog(host,owner,token){
 const active=()=>panel===owner&&token===viewToken&&host.isConnected;
 const integer=v=>BigInt(String(v??0));
 const f=v=>integer(v).toLocaleString('es-DO');
 const title=el('h2','🏆 Retirar puntos de mesa');host.replaceChildren(title,el('p','Consultando copas...'));
 try{
  const data=await rpc('dfc_web_local_cup_catalog');if(!active())return;
  host.replaceChildren(title,el('p','Al completar VIP 1 puedes retirar puntos a tu Copa principal. El VIP refleja el saldo actual.'));
  if(!Array.isArray(data)||!data.length){host.append(el('p','Administración aún no ha habilitado paquetes de retiro para las mesas. Los paquetes aparecerán aquí al configurarlos.'));return;}
  for(const t of data){
   const card=el('article',null,'dfc-local-cup-card'),art=trophy(t.progress,false,t.target);
   const head=el('div',null,'dfc-local-cup-head'),summary=el('div');
   head.append(art,summary);summary.append(el('h3',t.name),el('strong','VIP '+f(t.vip)),el('p','Saldo de mesa: '+f(t.available)+' pts'),el('p',integer(t.available)<0n?'Deuda: '+f(-integer(t.available))+' puntos · se liquida al abandonar':f(t.available)+' disponibles para retirar'));
   const notice=el('p');notice.setAttribute('role','status');card.append(head,notice);
   let pending=false;
   const enabled=typeof t.withdraw_unlocked==='boolean'?t.withdraw_unlocked:integer(t.vip)>=1n;
   const storageKey='dfc-cup-withdraw:'+String(cupUid)+':'+t.kind+':'+t.key;
   let retry=null;try{retry=JSON.parse(sessionStorage.getItem(storageKey)||'null');}catch{}
   const buttons=[];
   async function withdraw(q,custom){
    if(pending||!active())return;
    const amount=String(q).trim();
    if(!/^[1-9][0-9]{0,17}$/.test(amount)){notice.textContent='Introduce una cantidad entera válida.';return;}
    if(retry&&(retry.amount!==amount||retry.custom!==custom)){notice.textContent='Primero reintenta el retiro pendiente.';return;}
    if(!retry&&(!enabled||integer(amount)<integer(t.minimum)||integer(amount)>integer(t.available))){notice.textContent='Completa VIP 1 y verifica el saldo y el mínimo.';return;}
    if(!retry&&!window.confirm('¿Transferir '+f(amount)+' puntos de '+t.name+' a tu Copa principal?'))return;
    if(!retry){if(!globalThis.crypto?.randomUUID){notice.textContent='El dispositivo no permite confirmar este retiro de forma segura.';return;}retry={id:crypto.randomUUID(),amount,custom};try{sessionStorage.setItem(storageKey,JSON.stringify(retry));}catch{}}
    pending=true;buttons.forEach(b=>b.disabled=true);notice.textContent='Confirmando retiro…';
    try{
     const r=await rpc('dfc_web_local_cup_withdraw',{p_kind:t.kind,p_key:t.key,p_points:amount,p_custom:custom,p_request:retry.id});
     if(!r?.ok)throw Error('El servidor no confirmó el retiro');
     retry=null;try{sessionStorage.removeItem(storageKey);}catch{}
     if(active()){notice.textContent='¡'+f(r.points)+' puntos acreditados!';try{await showCopaReceiptSphere({net_points:r.points,tournament_name:t.name},scoreEpoch,cupUid,owner);}catch{}}
     if(active())await refresh();
     document.dispatchEvent(new CustomEvent('dfc:giftStateChanged'));
    }catch(err){if(active()){const rejected=typeof err.code==='string'&&/^[0-9A-Z]{5}$/.test(err.code);if(rejected){retry=null;try{sessionStorage.removeItem(storageKey);}catch{}card.querySelector('[data-local-retry]')?.remove();notice.textContent=err.message;}else{notice.textContent='No se pudo confirmar: '+err.message+' · Reintenta el mismo retiro.';if(!card.querySelector('[data-local-retry]')){const b=btn('Reintentar '+f(amount)+' puntos',()=>withdraw(amount,custom));b.dataset.localRetry='';card.append(b);}}}}
    finally{pending=false;buttons.forEach(b=>b.disabled=b.dataset.canWithdraw!=='yes');}
   }
   if(retry){const r=retry,b=btn('Reintentar '+f(r.amount)+' puntos',()=>withdraw(r.amount,r.custom));b.dataset.localRetry='';card.append(b);}
   for(const q of t.packages||[]){const b=btn('Retirar '+f(q)+' puntos',()=>withdraw(String(q),false));b.disabled=!enabled||integer(q)>integer(t.available);b.dataset.canWithdraw=b.disabled?'no':'yes';buttons.push(b);card.append(b);}
   if(t.custom){
    const row=el('div',null,'dfc-local-cup-custom'),input=el('input');input.type='text';input.inputMode='numeric';input.placeholder='Cantidad de puntos';input.setAttribute('aria-label','Cantidad de puntos a retirar');const b=btn('Retirar',()=>withdraw(input.value,true));b.disabled=!enabled||integer(t.available)<integer(t.minimum);b.dataset.canWithdraw=b.disabled?'no':'yes';buttons.push(b);row.append(input,b);card.append(el('small','Mínimo: '+f(t.minimum)+' puntos'),row);
   }
   if(!enabled)card.append(el('small','Completa VIP 1 para desbloquear retiros.'));
   for(const r of t.rewards||[]){const b=btn('🎁 Reclamar cofre VIP '+r.level+' · '+rewardLabel(r.amount,r.currency),async()=>{b.disabled=true;try{await rpc('dfc_web_local_cup_reward',{p_kind:t.kind,p_key:t.key,p_level:r.level});document.dispatchEvent(new CustomEvent('dfc:giftStateChanged'));if(active())await refresh();}catch(e){notice.textContent=e.message;b.disabled=false;}});card.append(b);}
   host.append(card);
  }
 }catch(err){if(active())host.replaceChildren(title,el('p','Retiro de mesa no disponible: '+err.message));}
}

async function refresh(){
 if(!panel)return;
 const current=panel,token=++viewToken,restoreTop=current.dataset.cupView==='main'?current.scrollTop:0;
 current.dataset.cupView='main';
 current.replaceChildren(btn('× Salir',close),el('h2','🏆 Copa Flash Coin'),el('p','Consultando progreso…'));
 try{
  const data=await rpc('dfc_cup_score_status');if(panel!==current||token!==viewToken)return;
  if(data.enabled===false){current.replaceChildren(btn('× Salir',close),el('h2','🏆 Copa Flash Coin'),el('p','La Copa estará disponible próximamente.'));return;}
  const pending=data.pending_rewards||[];const full=pending.length>0;
  current.replaceChildren(btn('× Salir',close),el('h2','🏆 Copa Flash Coin'),trophy(data.progress,full,data.target),el('strong','VIP '+data.vip),el('p',data.target==null?'Nivel máximo · '+fmt(data.progress)+' puntos acumulados':fmt(data.progress)+' / '+fmt(data.target)+' puntos hacia la próxima copa'),el('p',fmt(data.completed_cups)+' niveles alcanzados · '+fmt(data.total_points)+' puntos de Copa'));
  const msg=el('p');msg.setAttribute('aria-live','polite');current.append(msg);
  const shop=btn('💎 Tienda de diamantes',renderShop);
  if(Number(data.total_points)<0)current.append(el('strong','Saldo negativo: '+fmt(data.total_points)+' puntos','dfc-cup-points-balance'));
  if(data.available_points!=null)current.append(el('strong',fmt(data.available_points)+' puntos disponibles','dfc-cup-points-balance'));
  current.append(shop);
  const local=el('section',null,'dfc-local-cup-catalog');
  const jump=btn('🏆 Retirar puntos de mesa',()=>{if(panel===current&&local.isConnected)current.scrollTop+=local.getBoundingClientRect().top-current.getBoundingClientRect().top-48;});
  current.append(jump,local);
  void renderLocalCupCatalog(local,current,token).then(()=>{if(panel===current&&token===viewToken&&restoreTop>0&&current.scrollTop===0)current.scrollTop=restoreTop;});

  async function claim(name,args,button){
   if(busy||panel!==current)return;busy=true;button.disabled=true;
   try{const r=await rpc(name,args);if(panel===current){await refresh();const notice=panel?.querySelector('[aria-live]');if(notice)notice.textContent=r.currency==='fc_chest'?'¡Cofre disponible en Cofre Flash Coin!':'¡Recibiste '+rewardLabel(r.amount,r.currency)+'!';}document.dispatchEvent(new CustomEvent('dfc:giftStateChanged'));}
   catch(err){msg.textContent=err.message;button.disabled=false;}finally{busy=false;}
  }
  if(full){const box=el('div',null,'dfc-cup-reward');box.append(el('h3','¡Copa completada!'));
   for(const reward of pending){const b=btn((reward.currency==='fc_chest'?'🎁 ':reward.currency==='fc'?'⚡ ':'💎 ')+'Reclamar '+rewardLabel(reward.amount,reward.currency)+' · Copa '+reward.cycle_no,()=>claim('dfc_cup_claim_cycle',{p_cycle:reward.cycle_no},b));b.disabled=!data.cup_claims_enabled;box.append(b);}
   if(!data.cup_claims_enabled)box.append(el('p','Reclamos pausados por Administración. Tus premios se conservan.'));
   current.append(box);
  }
  const tournamentRewards=Array.isArray(data.tournament_rewards)?data.tournament_rewards:[];
  if(tournamentRewards.length){const box=el('div',null,'dfc-cup-reward');box.append(el('h3','🏆 Premios VIP de torneos'));
   for(const reward of tournamentRewards){const b=btn('Reclamar '+rewardLabel(reward.amount,reward.currency)+' · '+reward.name+' · VIP '+reward.level,()=>claim('dfc_web_copa_tournament_vip_claim_candidate',{p_scope:reward.scope_id,p_level:reward.level},b));b.disabled=!data.cup_claims_enabled;box.append(b);}current.append(box);}
  if(!data.versioned_vip&&Number(data.vip)===10){const box=el('div',null,'dfc-cup-reward');box.append(el('h3','👑 Beneficio VIP 10'));
   if(data.vip_bonus_claimable){let request=null;const b=btn((data.vip_currency==='fc_chest'?'🎁 ':data.vip_currency==='fc'?'⚡ ':'💎 ')+'Reclamar '+rewardLabel(data.vip_bonus,data.vip_currency),()=>{if(!request)request=crypto.randomUUID();return claim('dfc_cup_claim_vip',{p_request:request},b)});box.append(b);}
   else box.append(el('p',data.vip_bonus_enabled&&data.vip_bonus_due?'Disponible: '+new Date(data.vip_bonus_due).toLocaleString('es-DO',{timeZone:'America/Santo_Domingo'}):'Bonificación temporalmente desactivada.'));
   current.append(box);
  }
 }catch(err){if(panel===current)current.append(el('p','No se pudo consultar: '+err.message),btn('Reintentar',refresh));}
}
async function renderShop(){
 if(!panel||busy)return;const current=panel,token=++viewToken,uid=await sessionUid();
 const alive=()=>panel===current&&token===viewToken;
 if(!alive())return;
 current.dataset.cupView='shop';current.scrollTop=0;
 current.replaceChildren(btn('× Salir',()=>{if(!busy)void refresh()}),el('h2','💎 Tienda de diamantes'),el('p','Consultando precios y saldo…'));
 try{
  const state=await rpc('dfc_cup_shop_status');if(!alive()||!uid||uid!==await sessionUid())return;
  const available=Number(state.available_points),rate=Number(state.points_per_diamond),minimum=Number(state.minimum_points);if(!Number.isSafeInteger(available)||!Number.isSafeInteger(rate)||rate<1||!Number.isSafeInteger(minimum)||minimum<1)throw Error('Configuración inválida');
  const content=el('div',null,'dfc-cup-shop'),balance=el('strong',fmt(available)+' pts','dfc-cup-points-balance');
  content.append(el('p','Puntos disponibles'),balance,el('p','Tus puntos históricos y tu nivel VIP no se descuentan.'));
  current.replaceChildren(btn('← Copa Flash Coin',refresh),el('h2','💎 Tienda de diamantes'),content);
  if(!state.enabled){content.append(el('p','La tienda está desactivada por Administración.'));return;}
  if(available<0){content.append(el('p','Tienes un saldo negativo de '+fmt(Math.abs(available))+' puntos. Podrás canjear cuando recuperes saldo suficiente.'));return;}
  if(available<minimum){content.append(el('p','Necesitas al menos '+fmt(minimum)+' puntos disponibles para canjear.'));return;}
  const packages=Array.isArray(state.packages)?state.packages.filter(x=>x&&x.active!==false):[];
  const heading=el('h3','Paquetes de diamantes');content.append(heading);
  const label=el('label','Puntos que deseas canjear'),input=el('input');input.type='number';input.min=String(minimum);input.step='1';input.max=String(available);input.inputMode='numeric';label.append(input);
  let selected=null,request=null,quoted=null;
  const preview=el('strong','0 diamantes'),msg=el('p');msg.setAttribute('aria-live','polite');
  const custom=btn('Canje personalizado',()=>{selected=null;input.disabled=false;input.value='';update(true);input.focus()});
  const purchase=btn('Canjear puntos',async()=>{
   if(busy||purchase.disabled||!quoted||!alive())return;
   const quote={...quoted};if(!request)request=crypto.randomUUID();
   busy=true;purchase.disabled=true;input.disabled=true;for(const x of packageButtons)x.disabled=true;custom.disabled=true;
   try{
    if(uid!==await sessionUid())throw Error('La sesión ha cambiado');
    const receipt=await rpc('dfc_cup_shop_exchange',{p_request:request,p_points:quote.points,p_package_id:quote.package_id,p_expected_diamonds:quote.diamonds});
    if(uid!==await sessionUid())return;
    if(cupSnapshot&&receipt.available_points!=null){cupSnapshot={...cupSnapshot,available_points:receipt.available_points};attach();}notifyDiamond();void syncScore(true);
    if(!alive())return;
    current.replaceChildren(btn('← Copa Flash Coin',refresh),el('h2','🎁 Cofre recibido'),el('strong',fmt(receipt.diamonds)+' diamantes'),el('p',fmt(receipt.points)+' puntos descontados. Abre el cofre desde Inicio o Notificaciones.'),btn('Volver a la tienda',()=>{void renderShop()}));
   }catch(error){if(alive()){msg.textContent=error.message+' · Reintenta el mismo canje o actualiza la tienda.';purchase.disabled=false;/* preserve id and quote after an ambiguous response */}}
   finally{busy=false;}
  });
  const packageButtons=packages.map(p=>{const b=btn(fmt(p.diamonds)+' 💎 · '+fmt(p.points)+' pts',()=>{selected=p;input.value=String(p.points);input.disabled=true;update(true)});b.classList.add('dfc-cup-package');b.setAttribute('aria-pressed','false');content.append(b);return b;});
  content.append(custom,el('p','Precio personalizado: '+fmt(rate)+' pts por diamante'),label,preview,msg,purchase);
  function update(reset){
   if(reset){request=null;msg.textContent='';}
   const points=selected?Number(selected.points):Number(input.value),diamonds=selected?Number(selected.diamonds):points/rate;
   packageButtons.forEach((b,i)=>b.setAttribute('aria-pressed',String(selected===packages[i])));
   const valid=Number.isSafeInteger(points)&&Number.isSafeInteger(diamonds)&&points>0&&diamonds>0&&points>=minimum&&points<=available&&(selected||points%rate===0);
   quoted=valid?{points,diamonds,package_id:selected?.id||null}:null;preview.textContent=valid?'🎁 '+fmt(diamonds)+' diamantes en cofre':'Introduce un importe válido';
   purchase.disabled=!valid||busy;
  }
  input.oninput=()=>{selected=null;update(true)};update(false);
 }catch(error){if(alive())current.replaceChildren(btn('← Copa Flash Coin',refresh),el('h2','💎 Tienda de diamantes'),el('p','Tienda no disponible por el momento.'),btn('Reintentar',renderShop));}
}
async function renderShopAdmin(host){
 const root=el('section',null,'dfc-cup-shop');host.append(root);root.append(el('h3','💎 Tienda de diamantes'));
 try{
  const config=await rpc('dfc_cup_shop_admin');if(!root.isConnected)return;
  const form=el('form',null,'dfc-cup-shop');const mk=(name,type,value)=>{const l=el('label',name),i=el('input');i.type=type;if(type==='checkbox')i.checked=!!value;else{i.value=value;i.required=true;i.min='1';i.step='1';}l.append(i);form.append(l);return i;};
  const enabled=mk('Tienda activa','checkbox',config.enabled),rate=mk('Puntos por diamante','number',config.points_per_diamond),minimum=mk('Canje mínimo en puntos','number',config.minimum_points);
  const box=el('div'),rows=[];form.append(el('h3','Paquetes configurables'),box);
  function add(p={}){const row=el('div',null,'dfc-cup-reward'),pts=el('input'),dia=el('input');pts.type=dia.type='number';pts.min=dia.min='1';pts.step=dia.step='1';pts.required=dia.required=true;pts.value=p.points??1000;dia.value=p.diamonds??1;const a=el('label','Precio en puntos'),b=el('label','Diamantes');a.append(pts);b.append(dia);const item={id:p.id||crypto.randomUUID(),pts,dia};rows.push(item);row.append(a,b,btn('Eliminar paquete',()=>{rows.splice(rows.indexOf(item),1);row.remove()}));box.append(row);}
  for(const p of config.packages||[])add(p);form.append(btn('+ Crear paquete',()=>add()));
  const save=el('button','Guardar tienda','dfc-cup-btn');save.type='submit';const msg=el('p');msg.setAttribute('aria-live','polite');form.append(save,msg);
  form.onsubmit=async e=>{e.preventDefault();save.disabled=true;try{await rpc('dfc_cup_shop_admin',{p_input:{enabled:enabled.checked,points_per_diamond:Number(rate.value),minimum_points:Number(minimum.value),packages:rows.map(x=>({id:x.id,points:Number(x.pts.value),diamonds:Number(x.dia.value)}))}});msg.textContent='Tienda guardada.';}catch(error){msg.textContent=error.message;}finally{save.disabled=false;}};
  root.append(form);
  const history=el('div');root.append(el('h3','Historial de canjes'),history);
  try{const result=await rpc('dfc_cup_shop_history');for(const r of result||[])history.append(el('p',fmt(r.points)+' pts → '+fmt(r.diamonds)+' 💎 · '+r.user_id+' · '+new Date(r.created_at).toLocaleString('es-DO')));if(!result?.length)history.textContent='Sin canjes registrados.';}catch(_){history.textContent='Historial no disponible.';}
 }catch(_){root.append(el('p','Configuración de tienda pendiente de activación del servidor.'));}
}
async function renderAdmin(host){
 host.replaceChildren(el('p','Consultando configuración…'));
 try{
  const cfg=await rpc('dfc_cup_admin_config');if(!host.isConnected)return;
  const form=el('form',null,'dfc-cup-admin');const fields={};
  function field(name,title,type,value){const label=el('label',title);const input=el('input');input.type=type;if(type==='checkbox')input.checked=Boolean(value);else{input.value=value;input.required=true;input.min=type==='number'?'0.001':'';input.step='.001';}fields[name]=input;label.append(input);form.append(label);}
  function currencyField(name,title,value){const label=el('label',title);const select=el('select');for(const [v,t] of [['diamonds','💎 Diamantes'],['fc','⚡ Flash Coin directo'],['fc_chest','🎁 Cofre Flash Coin']]){const o=el('option',t);o.value=v;select.append(o);}select.value=value||'diamonds';fields[name]=select;label.append(select);form.append(label);}
  currencyField('cup_currency','Premio por copa',cfg.cup_currency);
  field('cup_reward','Importe por copa','number',cfg.cup_reward);
  field('cup_claims_enabled','Permitir reclamos de copas','checkbox',cfg.cup_claims_enabled);
  field('vip_bonus_enabled','Activar bonificación VIP 10','checkbox',cfg.vip_bonus_enabled);
  currencyField('vip_currency','Premio VIP 10',cfg.vip_currency);
  field('vip_bonus','Importe por bonificación','number',cfg.vip_bonus);
  const label=el('label','Frecuencia');const unit=el('select');for(const [v,t] of [['day','Días'],['week','Semanas'],['month','Meses']]){const o=el('option',t);o.value=v;unit.append(o);}unit.value=cfg.interval_unit;label.append(unit);form.append(label);
  field('interval_count','Cada cuántas unidades','number',cfg.interval_count);fields.interval_count.min=1;fields.interval_count.max=365;fields.interval_count.step=1;
  const save=el('button','Guardar configuración','dfc-cup-btn');save.type='submit';const message=el('p');message.setAttribute('aria-live','polite');
  form.append(save,message);
  form.onsubmit=async ev=>{ev.preventDefault();save.disabled=true;try{const p={interval_unit:unit.value};for(const [name,input] of Object.entries(fields))p[name]=input.tagName==='SELECT'?input.value:input.type==='checkbox'?input.checked:Number(input.value);await rpc('dfc_cup_admin_config',{p_input:p});message.textContent='Configuración guardada.';}catch(err){message.textContent=err.message;}finally{save.disabled=false;}};
  host.replaceChildren(el('h3','🏆 Copa Flash Coin VIP'),form);void renderShopAdmin(host);
 }catch(err){host.textContent='Configuración no disponible: '+err.message;}
}
let cupSnapshot=null,cupUid='',scoreBusy=false,scoreNext=0,scoreEpoch=0,authClient=null,lastTotal=null,wasTable=false;
const put=(node,value)=>{if(window.dfcZ56Credit)window.dfcZ56Credit.write(node,value);else if(node&&node.textContent!==value)node.textContent=value;};
const attr=(node,key,value)=>{if(node&&node.getAttribute(key)!==String(value))node.setAttribute(key,String(value));};
function tableActive(){return !!document.getElementById('dominoTablePanel')?.classList.contains('active')&&!window.dominoSpectatorMode;}
let cupArtSerial=0;
function homeTrophy(){
 const icon=el('span',null,'dfc-cup-glass');icon.setAttribute('aria-hidden','true');
 icon.innerHTML='<svg viewBox="0 0 60 64" width="100%" height="100%" xmlns="http://www.w3.org/2000/svg"><defs><linearGradient id="dfcHomeCupGold" x2="1" y2="1"><stop stop-color="#fff9c6"/><stop offset=".43" stop-color="#d89827"/><stop offset=".74" stop-color="#ffec9c"/><stop offset="1" stop-color="#92550f"/></linearGradient><linearGradient id="dfcHomeCupGlass"><stop stop-color="#e4faff" stop-opacity=".5"/><stop offset=".48" stop-color="#b5eaff" stop-opacity=".07"/><stop offset="1" stop-color="#98c5ff" stop-opacity=".3"/></linearGradient><linearGradient id="dfcHomeCupWater" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#7df6ff"/><stop offset=".45" stop-color="#23a8f5"/><stop offset="1" stop-color="#1854d3"/></linearGradient><clipPath id="dfcHomeCupBowl"><path d="M15 8H45L42 25Q39 37 30 43Q21 37 18 25Z"/></clipPath></defs><path d="M15 12H7Q2 12 4 21Q7 30 20 32M45 12H53Q58 12 56 21Q53 30 40 32" fill="none" stroke="url(#dfcHomeCupGold)" stroke-width="3" stroke-linecap="round"/><path d="M15 8H45L42 25Q39 37 30 43Q21 37 18 25Z" fill="url(#dfcHomeCupGlass)" stroke="url(#dfcHomeCupGold)" stroke-width="2"/><g clip-path="url(#dfcHomeCupBowl)"><rect class="dfc-cup-liquid" x="12" y="8" width="36" height="35" fill="url(#dfcHomeCupWater)"/><path d="M20 12L23 28" stroke="#fff" stroke-opacity=".6" stroke-width="2" stroke-linecap="round"/></g><path d="M14 7H46M30 43V54M21 57H39" fill="none" stroke="url(#dfcHomeCupGold)" stroke-width="4" stroke-linecap="round"/><rect x="18" y="58" width="24" height="3" rx="1.5" fill="url(#dfcHomeCupGold)"/></svg>';
 const suffix=String(++cupArtSerial);icon.innerHTML=icon.innerHTML.replace(/dfcHomeCup(Gold|Glass|Water|Bowl)/g,(_,part)=>'dfcHomeCup'+part+suffix);
 return icon;
}
const z60CupMeta=new Map();
function renderSeatCups(st){
 const values=new Map(Array.isArray(st?.seat_cups)?st.seat_cups.map(x=>[String(x.user_id),x]):[]);
 for(const node of document.querySelectorAll('#dominoSeats .domino-seat')){
  const val=values.get(node.dataset.seatUser),old=node.querySelector('.dfc-seat-cup');
  if(!val||node.classList.contains('empty')||!/^[-]?\d+$/.test(String(val.points))||!/^\d+$/.test(String(val.target))||BigInt(val.target)<=0n){old?.remove();continue;}
  let cup=old;if(!cup){cup=el('span',null,'dfc-seat-cup');const copy=el('span',null,'dfc-seat-cup-copy');copy.append(el('span',null,'dfc-seat-cup-amount'),el('span',null,'dfc-seat-cup-percent'));cup.append(homeTrophy(),copy);node.querySelector('.domino-seat-heading')?.append(cup);}
  const actual=BigInt(val.points),confirmedTarget=BigInt(val.target),confirmedProgress=val.progress==null?actual:BigInt(val.progress);
  const id=node.dataset.seatUser,key=String(typeof dominoCurrentTableId==='undefined'?'':dominoCurrentTableId)+':'+id;
  const observed=window.dfcZ60Credit?.observe('points',id,val.points),points=Number.isSafeInteger(observed)?BigInt(observed):actual;
  let target=confirmedTarget,progress=confirmedProgress-(actual-points),vip=val.vip;
  const prior=z60CupMeta.get(key);if(prior&&prior.vip===val.vip||!prior||points===actual){z60CupMeta.set(key,{vip:val.vip,points:actual,target:confirmedTarget,progress:confirmedProgress});if(z60CupMeta.size>60)z60CupMeta.delete(z60CupMeta.keys().next().value);}
  if(prior&&prior.vip!==val.vip&&points<actual-confirmedProgress){vip=prior.vip;target=prior.target;progress=prior.progress+(points-prior.points);}
  const fraction=progress<=0n?0:progress>=target?1:Number(progress*10000n/target)/10000;
  const icon=cup.querySelector('.dfc-cup-glass');if(icon.style.getPropertyValue('--dfc-cup-fill')!==String(fraction))icon.style.setProperty('--dfc-cup-fill',String(fraction));
  if(!(document.documentElement.classList.contains('dfc-android-native')||/Android/i.test(navigator.userAgent||''))||cup.classList.contains('negative')!==(points<0n))cup.classList.toggle('negative',points<0n);
  const amount=(points>0n?'+':'')+points.toLocaleString('es-DO')+' pts';
  if(window.dfcZ60Credit)window.dfcZ56Credit?.write(cup.querySelector('.dfc-seat-cup-amount'),amount,true);else put(cup.querySelector('.dfc-seat-cup-amount'),amount);
  put(cup.querySelector('.dfc-seat-cup-percent'),(vip==null?'':'VIP '+vip+' · ')+Math.round(fraction*100)+'%');
  const text='Copa de puntos de esta mesa: '+amount+' de saldo actual · '+(vip==null?'':'VIP '+vip+' · ')+progress.toLocaleString('es-DO')+' / '+target.toLocaleString('es-DO')+' · '+Math.round(fraction*100)+'%';
  attr(cup,'aria-label',text);attr(cup,'title',text);
 }
}
function syncHomeTrophy(button,snapshot){
 const icon=button.querySelector('.dfc-cup-glass');if(!icon)return;
 const target=Number(snapshot?.target),progress=Number(snapshot?.progress);
 const fraction=snapshot&&snapshot.target==null?1:target>0&&Number.isFinite(progress)?Math.max(0,Math.min(1,progress/target)):0;
 const value=String(fraction);
 if(icon.style.getPropertyValue('--dfc-cup-fill')!==value)icon.style.setProperty('--dfc-cup-fill',value);
}
function marker(kind,label,action,icon){
 const b=btn('',action);b.classList.add('dfc-cup-header-marker');b.dataset.kind=kind;
 const copy=el('span',null,'dfc-cup-marker-copy');copy.append(el('small',label,'dfc-cup-marker-label'),el('strong','—','dfc-cup-marker-value'),el('small','—','dfc-cup-marker-detail'));b.append(icon,copy);return b;
}
function modernizeBrand(header){
 const brand=header.querySelector(':scope > .dfc39-brand');if(!brand||brand.classList.contains('dfc-cup-modern-brand'))return;
 brand.classList.add('dfc-cup-modern-brand');brand.setAttribute('aria-label','Dominó Flash Coin');
 brand.innerHTML='<svg viewBox="0 0 52 52" aria-hidden="true"><defs><linearGradient id="dfcLogoGold" x2="1" y2="1"><stop stop-color="#fff9c5"/><stop offset=".55" stop-color="#efb52d"/><stop offset="1" stop-color="#9c5a0a"/></linearGradient></defs><g transform="rotate(-24 20 24)"><rect x="6" y="6" width="20" height="34" rx="5" fill="#f4f8ff" stroke="#55e4ff" stroke-width="2"/><path d="M8 23H24" stroke="#173456" stroke-width="1.5"/><g fill="#18345b"><circle cx="12" cy="12" r="2"/><circle cx="20" cy="18" r="2"/><circle cx="12" cy="29" r="2"/><circle cx="20" cy="35" r="2"/></g></g><circle cx="34" cy="30" r="16" fill="url(#dfcLogoGold)" stroke="#fff1a5" stroke-width="2"/><circle cx="34" cy="30" r="12" fill="none" stroke="#a56818" stroke-width="1.2"/><path d="M37 17L26 32H33L30 43L42 27H35Z" fill="#143b67" stroke="#68eaff" stroke-width=".7"/></svg><span class="dfc-cup-logo-text">DOMINÓ<b>FLASH COIN</b></span>';
}
function syncHeaderAssets(strip){
 const jar=strip.querySelector('[data-kind="diamonds"]');const value=document.getElementById('dfc-z9-total');const source=document.getElementById('dfc-z9-gem-liquid');
 // The diamond is a lightweight mirror of the actual liquid height, not a cloned gem grid.
 const liquid=jar?.querySelector('.dfc-z9-gem-liquid');const percent=cupUid?Math.max(0,Math.min(100,parseFloat(source?.style.height)||0)):0;
 if(source)attr(source,'data-positive',String(percent>0));
 if(liquid){const height=percent+'%';if(liquid.style.height!==height)liquid.style.height=height;attr(liquid,'data-debt',cupUid?(source?.dataset.debt||'0'):'0');attr(liquid,'data-positive',String(percent>0));}
 if(jar){const amount=cupUid&&value?value.textContent.trim():'—';put(jar.querySelector('.dfc-cup-marker-value'),amount);
  put(jar.querySelector('.dfc-cup-marker-detail'),cupUid&&source?(source.dataset.debt==='1'?'Deuda · ':'')+percent.toLocaleString('es-DO',{maximumFractionDigits:3})+' %':'—');
  attr(jar,'aria-label','Abrir diamantes · '+amount);
 }
 const fc=strip.querySelector('[data-kind="fc"]');const balance=document.getElementById('balanceTop');
 if(fc){const amount=cupUid&&balance?balance.textContent.trim():'—';put(fc.querySelector('.dfc-cup-marker-value'),amount.replace(/\s*FC\s*$/i,''));put(fc.querySelector('.dfc-cup-marker-detail'),'Saldo Flash Coin');attr(fc,'aria-label','Abrir cartera Flash Coin · '+amount);}
}
function attach(){
 const home=document.getElementById('dfc39-home');const header=document.querySelector('#dfc39-app .dfc39-header');let b=document.getElementById('dfc-cup-entry');
 if(home&&header){
  modernizeBrand(header);
  let strip=document.getElementById('dfc-cup-header-strip');
  if(!strip){
   strip=el('div',null,'dfc-cup-header-strip');strip.id='dfc-cup-header-strip';strip.setAttribute('role','group');strip.setAttribute('aria-label','Mis diamantes, Flash Coin y puntos');
   const jarIcon=el('span',null,'dfc-z9-jar');jarIcon.setAttribute('aria-hidden','true');jarIcon.append(el('span',null,'dfc-z9-gem-liquid'),el('span',null,'dfc-z9-zero-line'));
   const jar=marker('diamonds','Diamantes',()=>document.getElementById('dfc-z9-open')?.click(),jarIcon);
   const coin=el('span',null,'dfc-cup-coin');coin.setAttribute('aria-hidden','true');
   const fc=marker('fc','Flash Coin',()=>document.getElementById('balanceBtn')?.click(),coin);
   b=btn('',open);b.id='dfc-cup-entry';b.classList.add('dfc-cup-header-marker');b.dataset.kind='points';
   const cupIcon=homeTrophy();
   const copy=el('span',null,'dfc-cup-home-copy');copy.append(el('span','Copa VIP','dfc-cup-home-name'),el('strong','— pts','dfc-cup-home-total'),el('small','—','dfc-cup-home-progress'));
   b.append(cupIcon,copy);strip.append(jar,fc,b);
   const brand=header.querySelector(':scope > .dfc39-brand');if(brand)brand.after(strip);else header.prepend(strip);
  }
  if(strip.hidden!==home.hidden)strip.hidden=home.hidden;syncHeaderAssets(strip);
 }
 const stage=document.getElementById('dominoStage');
 // Reuse the existing table control strip, never paint another overlay over the tiles.
 const controls=stage?.querySelector('.domino-live-top-controls');
 let meter=document.getElementById('dfc-cup-table-counter');
 if(controls&&!meter){meter=btn('',open);meter.id='dfc-cup-table-counter';meter.classList.add('dfc-cup-header-marker');const copy=el('span',null,'dfc-cup-home-copy');copy.append(el('span','Copa VIP','dfc-cup-home-name'),el('strong','— pts','dfc-cup-home-total'),el('small','—','dfc-cup-home-progress'));meter.append(homeTrophy(),copy);meter.hidden=true;controls.append(meter);}
 if(b){
  const ready=!!cupSnapshot&&cupSnapshot.enabled!==false&&!!cupUid;
  if(b.hidden)b.hidden=false;if(b.disabled!==!cupUid)b.disabled=!cupUid;
  if(ready){syncHomeTrophy(b,cupSnapshot);put(b.querySelector('.dfc-cup-home-name'),'Copa VIP '+cupSnapshot.vip);
   put(b.querySelector('.dfc-cup-home-total'),fmt(pointsBalance(cupSnapshot))+' pts');
   put(b.querySelector('.dfc-cup-home-progress'),(cupSnapshot.target==null?'Máximo · '+fmt(cupSnapshot.progress):fmt(cupSnapshot.progress)+' / '+fmt(cupSnapshot.target)));
   attr(b,'aria-label','Abrir Copa Flash Coin, '+fmt(pointsBalance(cupSnapshot))+' puntos disponibles, VIP '+cupSnapshot.vip);
  }else{put(b.querySelector('.dfc-cup-home-name'),'Puntos Copa');put(b.querySelector('.dfc-cup-home-total'),'— pts');put(b.querySelector('.dfc-cup-home-progress'),cupSnapshot?.enabled===false?'Próximamente':'Consultando');syncHomeTrophy(b,null);}
 }
 if(meter){
  if(controls&&meter.parentElement!==controls)controls.append(meter);
  const ready=tableActive()&&!!cupSnapshot&&cupSnapshot.enabled!==false&&!!cupUid;
  if(meter.hidden!==!ready)meter.hidden=!ready;
  if(ready){const label=fmt(pointsBalance(cupSnapshot))+' pts';syncHomeTrophy(meter,cupSnapshot);put(meter.querySelector('.dfc-cup-home-name'),'Copa VIP '+cupSnapshot.vip);put(meter.querySelector('.dfc-cup-home-total'),label);put(meter.querySelector('.dfc-cup-home-progress'),(cupSnapshot.target==null?'Máximo · '+fmt(cupSnapshot.progress):fmt(cupSnapshot.progress)+' / '+fmt(cupSnapshot.target)));
   attr(meter,'title','Copa VIP '+cupSnapshot.vip+' · '+(cupSnapshot.target==null?'Máximo · '+fmt(cupSnapshot.progress):fmt(cupSnapshot.progress)+' / '+fmt(cupSnapshot.target))+' hacia la próxima copa');
   attr(meter,'aria-label',label+' disponibles en la copa; abrir progreso');
  }
 }
}
function clearScore(){
 cupSnapshot=null;cupUid='';lastTotal=null;scoreNext=0;shopNext=0;scoreEpoch++;copaVisualSeen.clear();copaVisualNext=0;attach();
}
function bindAuth(c){
 if(c===authClient)return;authClient=c;
 c.auth?.onAuthStateChange?.((event,session)=>{
  const uid=String(session?.user?.id||'');
  if(uid!==cupUid){clearScore();if(overlay){viewToken++;overlay.remove();overlay=panel=null;lastFocus=null;}}
  if(uid)setTimeout(()=>syncScore(true),0);
 });
}
const sleep=ms=>new Promise(resolve=>setTimeout(resolve,ms));

// Tournament Copa sphere: visual-only queue; ledger entries are already applied
// by the server. Red = deduction, green = credited points. Never call a wallet RPC.
let copaVisualBusy=false,copaVisualNext=0;
const copaVisualSeen=new Set();
function copaHomeVisible(){
 const home=document.getElementById('dfc39-home'),app=document.getElementById('appView');
 return !document.hidden&&!tableActive()&&!!home?.isConnected&&!home.hidden&&home.getClientRects().length>0
  &&!app?.classList.contains('hidden')&&!overlay&&!document.querySelector('dialog[open]')
  &&!document.body.hasAttribute('data-dfc-z40-fc-motion');
}
const copaVisualStyle=el('style');copaVisualStyle.textContent=`
.dfc-copa-settlement-orb{position:fixed;left:50%;top:48%;transform:translate(-50%,-50%);z-index:2147483646;pointer-events:none;width:clamp(132px,48vw,230px);aspect-ratio:1;border-radius:50%;display:grid;align-content:center;text-align:center;gap:5px;padding:15px;box-sizing:border-box;font-family:system-ui;color:#fff;box-shadow:inset 0 0 18px #fff8,0 0 35px #39e78a99;border:3px solid #b9ffd3;background:radial-gradient(circle at 32% 21%,#e4ffed,#2dbd72 38%,#086437 76%,#042b23)}
.dfc-copa-settlement-orb[data-sign="negative"]{border-color:#ffbabd;box-shadow:inset 0 0 18px #fff8,0 0 35px #fa505999;background:radial-gradient(circle at 32% 21%,#ffc6c8,#d63b4c 38%,#791b30 76%,#2f0716)}
.dfc-copa-settlement-orb strong{font-size:clamp(22px,7vw,38px);font-variant-numeric:tabular-nums;text-shadow:0 2px 3px #000}
.dfc-copa-settlement-orb small{font-size:12px;font-weight:700;text-shadow:0 1px 2px #000}
.dfc-copa-settlement-particle{position:fixed;z-index:2147483647;pointer-events:none;text-shadow:0 0 7px currentColor;font-size:19px;font-weight:900}
`;document.head.append(copaVisualStyle);
async function showCopaReceiptSphere(receipt,epoch,uid,localPanel=null){
 if(!/^-?[1-9][0-9]*$/.test(String(receipt.net_points)))return false;
 const amount=BigInt(receipt.net_points),negative=amount<0n,magnitude=negative?-amount:amount;
 const sign=negative?'-':'+',good=()=>epoch===scoreEpoch&&cupUid===uid&&(localPanel?panel===localPanel&&!document.hidden&&!tableActive():copaHomeVisible());
 if(!good())return false;
 const orb=el('div',null,'dfc-copa-settlement-orb');orb.dataset.sign=negative?'negative':'positive';orb.setAttribute('role','status');
 const heading=el('small',negative?'DESCUENTO DE COPA':localPanel?'PUNTOS RETIRADOS':'PUNTOS GANADOS'),counter=el('strong',sign+'0 pts'),name=el('small',String(receipt.tournament_name||'Torneo').slice(0,100));
 orb.append(heading,counter,name);document.body.append(orb);
 const particles=new Set(),reduced=matchMedia('(prefers-reduced-motion: reduce)').matches;
 const color=negative?'#ff777e':'#a4ffb8';
 function particle(from,to,delay){
  if(reduced||!good()||!orb.animate)return;
  const p=el('span','✦','dfc-copa-settlement-particle');p.setAttribute('aria-hidden','true');p.style.cssText='left:'+from.x+'px;top:'+from.y+'px;color:'+color;document.body.append(p);particles.add(p);
  p.animate([{transform:'translate(-50%,-50%) scale(.4)',opacity:0},{opacity:1,offset:.25},{transform:'translate('+(to.x-from.x)+'px,'+(to.y-from.y)+'px) scale(.2)',opacity:0}],{duration:650,delay,fill:'both'}).finished.catch(()=>{}).finally(()=>{p.remove();particles.delete(p);});
 }
 try{
  window.dfcZ32Audio?.play(negative?'pass':'flashcoin');
  const begin=performance.now();let lastBeat=-1;
  while(good()){
   const elapsed=performance.now()-begin,portion=Math.min(1000,Math.floor(elapsed/4.3));
   const value=magnitude*BigInt(portion)/1000n;counter.textContent=sign+value.toLocaleString('es-DO')+' pts';
   const beat=Math.floor(elapsed/380);
   if(beat!==lastBeat&&elapsed<4300){lastBeat=beat;const targets=[document.querySelector('#dfc-cup-entry'),document.querySelector('.dfc-cup-header-marker[data-kind="points"]')],target=targets.map(x=>x?.getBoundingClientRect()).find(x=>x?.width&&x?.height),sphere=orb.getBoundingClientRect();if(target?.width){const a={x:target.left+target.width/2,y:target.top+target.height/2},b={x:sphere.left+sphere.width/2,y:sphere.top+sphere.height/2};particle(negative?a:b,negative?b:a,0);}}
   if(elapsed>=4300)break;
   await sleep(32);
  }
  if(!good())return false;
  counter.textContent=sign+magnitude.toLocaleString('es-DO')+' pts';
  window.dfcZ32Audio?.play('explode');
  if(!reduced&&orb.animate){
   const rect=orb.getBoundingClientRect(),center={x:rect.left+rect.width/2,y:rect.top+rect.height/2};
   for(let i=0;i<14;i++){const a=i*Math.PI*2/14;particle(center,{x:center.x+Math.cos(a)*130,y:center.y+Math.sin(a)*130},0);}
   orb.animate([{transform:'translate(-50%,-50%) scale(1)',opacity:1},{transform:'translate(-50%,-50%) scale(1.25)',opacity:0}],{duration:700,fill:'both'});
  }
  await sleep(Math.max(0,5000-(performance.now()-begin)));
  return good();
 }finally{orb.remove();particles.forEach(p=>p.remove());}
}
async function pollCopaVisuals(force=false){
 if(copaVisualBusy||(!force&&Date.now()<copaVisualNext)||!cupUid||!copaHomeVisible())return;
 const epoch=scoreEpoch,uid=cupUid;copaVisualBusy=true;document.body.dataset.dfcCopaVisualBusy='1';copaVisualNext=Date.now()+12000;
 try{
  const c=db();if(!c)return;
  const session=await c.auth.getSession();if(session?.data?.session?.user?.id!==uid)return;
  const res=await c.rpc('dfc_web_copa_visuals_candidate');
  if(res.error){if(['PGRST202','42883'].includes(res.error.code))copaVisualNext=Date.now()+60000;return;}
  if(!Array.isArray(res.data))return;
  for(const receipt of res.data){
   if(epoch!==scoreEpoch||uid!==cupUid||!copaHomeVisible())break;
   const id=String(receipt.tournament_id||'');
   if(!/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i.test(id))continue;
   if(!copaVisualSeen.has(id)){if(!await showCopaReceiptSphere(receipt,epoch,uid))break;copaVisualSeen.add(id);}
   const current=await c.auth.getSession();if(epoch!==scoreEpoch||current?.data?.session?.user?.id!==uid)break;
   // Acknowledgement is presentation only; retry an ACK without replaying it.
   const ack=await c.rpc('dfc_web_copa_visual_seen_candidate',{p_event:id});
   if(ack.error||ack.data!==true)break;
   await sleep(50);

  }
 }catch(_){}finally{copaVisualBusy=false;delete document.body.dataset.dfcCopaVisualBusy;document.dispatchEvent(new CustomEvent('dfc:tournament-copa-visual-complete'));}
}

async function animatePoints(amount,epoch){
 const stage=document.getElementById('dominoStage'),meter=document.getElementById('dfc-cup-table-counter');
 if(!stage||!meter||meter.hidden||!tableActive()||document.hidden||amount<=0)return;
 const tableId=typeof dominoCurrentTableId==='undefined'?null:dominoCurrentTableId;
 const visualGeneration=window.dfcZ58Visuals?.epoch();
 const good=()=>visualGeneration===window.dfcZ58Visuals?.epoch()&&epoch===scoreEpoch&&tableActive()&&!document.hidden&&meter.isConnected&&!meter.hidden&&(tableId===null||dominoCurrentTableId===tableId);
 // Let the existing FC animation finish; no second ball over a pass.
 for(let i=0;i<20&&good()&&document.body.hasAttribute('data-dfc-z40-fc-motion');i++)await sleep(200);
 if(!good()||document.body.hasAttribute('data-dfc-z40-fc-motion'))return;
 const release=window.dfcZ58Visuals?await window.dfcZ58Visuals.acquire('copa-fallback',good):()=>{};
 if(!release)return;
 if(!good()){release();return;}
 const center=stage.getBoundingClientRect(),dest=meter.getBoundingClientRect(),x=center.left+center.width/2,y=center.top+center.height/2;
 if(!center.width||!dest.width){release();return;}
 const ball=el('span',null,'dfc-z40-fc-ball dfc-cup-fx-ball');ball.setAttribute('aria-hidden','true');ball.append(el('b','+'+fmt(amount)+' pts'),el('small','COPA FLASH COIN'));ball.style.left=x+'px';ball.style.top=y+'px';document.body.append(ball);
 const particles=[];try{
  if(matchMedia('(prefers-reduced-motion: reduce)').matches||!ball.animate){await sleep(400);return;}
  await Promise.race([ball.animate([{transform:'translate(-50%,-50%) scale(.3)',opacity:0},{transform:'translate(-50%,-50%) scale(1.06)',opacity:1}],{duration:550,fill:'both'}).finished.catch(()=>{}),sleep(750)]);
  await sleep(1000);if(!good())return;ball.remove();
  await Promise.all(Array.from({length:window.dfcZ58Visuals?.budget(12,6)??12},async(_,i)=>{if(!good())return;const p=el('span','✦','dfc-z40-fc-coin dfc-cup-fx-particle');p.setAttribute('aria-hidden','true');p.style.left=(x-14)+'px';p.style.top=(y-14)+'px';document.body.append(p);particles.push(p);const a=i*2.39996,r=45+(i%5)*12;
   await Promise.race([p.animate([{transform:'scale(.2)',opacity:0},{transform:'translate('+Math.cos(a)*r+'px,'+Math.sin(a)*r+'px) scale(1)',opacity:1,offset:.36},{transform:'translate('+(dest.left+dest.width/2-x)+'px,'+(dest.top+dest.height/2-y)+'px) scale(.2)',opacity:1}],{duration:950,delay:i*22,fill:'both'}).finished.catch(()=>{}),sleep(1200+i*22)]);if(good())window.dfcZ56Credit?.pulse(meter.querySelector('.dfc-cup-home-total'));p.remove();}));
 }finally{ball.remove();particles.forEach(p=>p.remove());release();}
}
let fxQueue=null,fxRunning=false;
function queuePointsFx(amount,epoch){
 const tid=typeof dominoCurrentTableId==='undefined'?null:dominoCurrentTableId;
 if(fxQueue&&fxQueue.epoch===epoch&&fxQueue.tid===tid)fxQueue.amount+=amount;else fxQueue={amount,epoch,tid};
 if(fxRunning)return;fxRunning=true;
 void (async()=>{try{while(fxQueue){const next=fxQueue;fxQueue=null;
  if(next.epoch===scoreEpoch&&tableActive()&&(next.tid===null||dominoCurrentTableId===next.tid))await animatePoints(next.amount,next.epoch);
 }}catch(e){console.warn('[DFC Copa animación]',e)}finally{fxRunning=false;}})();
}
async function syncScore(force=false){
 if(document.hidden||scoreBusy||(!force&&Date.now()<scoreNext))return;
 const c=db();if(!c){clearScore();return;}bindAuth(c);scoreBusy=true;
 try{
   const {data:auth,error:authError}=await c.auth.getSession();const uid=String(auth?.session?.user?.id||'');
   if(authError||!uid){clearScore();return;}
   if(uid!==cupUid){clearScore();cupUid=uid;}
   const epoch=scoreEpoch;
   const {data,error}=await (window.dfcZ71Read?.(c,'dfc_cup_score_status',{})??c.rpc('dfc_cup_score_status'));
   if(epoch!==scoreEpoch||cupUid!==uid)return;
   if(error||!data){if(error?.code!=='DFC_READ_TIMEOUT')cupSnapshot=null;attach();return;}
   const changed=lastTotal!==null&&Number(data.total_points)>lastTotal;
   if(data.available_points==null&&cupSnapshot?.available_points!=null)data.available_points=cupSnapshot.available_points;
   if(epoch!==scoreEpoch||cupUid!==uid)return;
   const delta=changed?Number(data.total_points)-lastTotal:0;
   if(epoch!==scoreEpoch||cupUid!==uid)return;
   const android=document.documentElement.classList.contains('dfc-android-native')||/Android/i.test(navigator.userAgent||'');
   const same=android&&tableActive()&&cupSnapshot&&['enabled','vip','target','progress','total_points','available_points'].every(k=>Object.is(data[k],cupSnapshot[k]))&&document.getElementById('dfc-cup-table-counter')?.isConnected;
   cupSnapshot=data;lastTotal=Number(data.total_points)||0;
   if(!same)attach();else window.dfcZ62Perf?.note('cupAttachCached');
   // The authoritative per-event cup imports already carry the actual credits. Do not animate a second inferred total.
   const hasImports=typeof dominoState!=='undefined'&&Array.isArray(dominoState?.copa_imports);
   if(delta>0&&tableActive()&&wasTable&&!hasImports)queuePointsFx(delta,epoch);
   if(changed){const meter=document.getElementById('dfc-cup-table-counter');if(meter&&!meter.hidden){window.dfcZ56Credit?.pulse(meter.querySelector('.dfc-cup-home-total'));}}
 }catch(error){cupSnapshot=null;attach();}
 finally{scoreBusy=false;scoreNext=Date.now()+(tableActive()?6000:12000);}
}
window.dfcCupVIP=Object.freeze({open,renderAdmin,refreshScore:()=>syncScore(true),renderSeatCups});
// Module may arrive after an authenticated table snapshot; hydrate its current cups once.
try{if(typeof dominoState!=='undefined'&&dominoState)renderSeatCups(dominoState);}catch(error){console.warn('[DFC Copa mesa]',error);}
// Keep visual maintenance separate from scoring and receipt acknowledgement.
const cupAnchorSelector='#dfc39-home,#dfc39-app .dfc39-header,#dominoStage .domino-live-top-controls,#dfc-z9-open,#dfc-z9-total,#dfc-z9-gem-liquid,#balanceTop';
const cupOwnSelector='#dfc-cup-header-strip,#dfc-cup-table-counter';
let attachFrame=0,attachRetry=0;
function scheduleAttach(){
 if(document.hidden||attachFrame||attachRetry)return;
 attachFrame=requestAnimationFrame(()=>{attachFrame=0;if(document.hidden)return;
   // Only maintenance is deferred; confirmed score changes still attach immediately.
   if(tableActive()&&window.dfcZ61TouchBusy?.()){window.dfcZ62Perf?.note('cupDeferred');attachRetry=setTimeout(()=>{attachRetry=0;scheduleAttach();},120);return;}
   attach();
 });
}
function relevantCupMutation(r){
 const target=r.target.nodeType===1?r.target:r.target.parentElement;
 if(target?.closest(cupOwnSelector))return false;
 if(target?.matches(cupAnchorSelector)||target?.closest('#dfc39-app .dfc39-header,#dominoStage .domino-live-top-controls,#dfc-z9-open,#dfc-z9-total,#dfc-z9-gem-liquid,#balanceTop'))return true;
 return [...r.addedNodes,...r.removedNodes].some(n=>n.nodeType===1&&(n.matches(cupAnchorSelector)||n.querySelector(cupAnchorSelector)));
}
let z80LastPeriodicAttach=0;
function cupVisualTick(){
 if(document.hidden)return;
 const inTable=tableActive(),changed=inTable!==wasTable;if(changed){wasTable=inTable;scoreNext=0;z80LastPeriodicAttach=0;}
 if(inTable&&window.dfcZ61TouchBusy?.()){window.dfcZ62Perf?.note('cupDeferred');return;}
 const android=document.documentElement.classList.contains('dfc-android-native')||/Android/i.test(navigator.userAgent||'');
 const meter=document.getElementById('dfc-cup-table-counter');
 if(!android||!inTable||changed||!meter?.isConnected||Date.now()-z80LastPeriodicAttach>=10000){z80LastPeriodicAttach=Date.now();scheduleAttach();}
 void syncScore();void pollCopaVisuals();
}
attach();
const observer=new MutationObserver(records=>{if(!document.hidden&&records.some(relevantCupMutation))scheduleAttach();});
observer.observe(document.body,{childList:true,subtree:true});
setInterval(cupVisualTick,2500);
document.addEventListener('visibilitychange',()=>{
 if(document.hidden){if(attachFrame){cancelAnimationFrame(attachFrame);attachFrame=0;}if(attachRetry){clearTimeout(attachRetry);attachRetry=0;}return;}
 scheduleAttach();void syncScore(true);void pollCopaVisuals();
});
document.addEventListener('dfc:giftStateChanged',()=>{shopNext=0;void syncScore(true);});
document.addEventListener('dfc:copa-receipt-state',()=>{copaVisualNext=0;void pollCopaVisuals(true);});
document.addEventListener('keydown',event=>{if(event.key==='Escape'&&overlay)close();});
void syncScore(true);
})();