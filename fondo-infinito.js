(()=>{
'use strict';
const title='Enviar Flashcoin Fondo Infinito';
const root=document.getElementById('leaderPanel')?.querySelector('.panel');
if(!root||document.getElementById('dfcInfiniteFcOpen'))return;
const btn=document.createElement('button');btn.id='dfcInfiniteFcOpen';btn.type='button';btn.className='dfc-infinite-fc-orb';btn.setAttribute('aria-label',title);btn.setAttribute('aria-controls','dfcInfiniteFcBox');btn.setAttribute('aria-expanded','false');
const box=document.createElement('section');box.className='section';box.id='dfcInfiniteFcBox';box.hidden=true;

const sheet=document.createElement('style');
sheet.textContent=`
#dfcInfiniteFcOpen{display:block;position:relative;isolation:isolate;width:clamp(86px,18vmin,124px);height:auto;aspect-ratio:1;margin:.55rem auto .25rem;padding:0;min-height:0;border-radius:50%;border:2px solid #fff3a3;background:radial-gradient(circle at 45% 35%,#2c3b75,#201438 55%,#061629 82%);box-shadow:0 0 16px #b675ff8c,inset 0 0 13px #af7be866}
#dfcInfiniteFcLabel{margin:.25rem 0 .65rem;text-align:center;color:#ffe279;font-weight:850}
#dfcInfiniteFcOpen:focus-visible,#dfcInfiniteFcBox :focus-visible{outline:3px solid #ffe496;outline-offset:2px}
#dfcInfiniteFcBox[hidden],#dfcInfiniteFcBox [hidden]{display:none!important}
#dfcInfiniteFcBox{display:grid;gap:.65rem;padding:.65rem;border:1px solid #456cb3;border-radius:14px;background:#08172c;color:#edf4ff}
#dfcInfiniteFcBox .card{margin:0;padding:.75rem;border:1px solid #2b4e86;background:#102646}
#dfcInfiniteFcBox h3{color:#ffdc85;margin:.1rem 0 .55rem}
#dfcInfiniteFcBox label{display:grid;gap:.25rem;margin:0 0 .5rem;color:#edf4ff}
#dfcInfiniteFcBox input,#dfcInfiniteFcBox select{width:100%;min-height:42px;border:1px solid #5a81bb;border-radius:8px;background:#081a33;color:#fff;padding:.35rem .55rem}
#dfcInfiniteFcBox button{min-height:44px;margin:.2rem 0}
#dfcInfiniteFcBox [data-f="config"]{background:#224b94;color:#fff}
#dfcInfiniteFcBox [data-f="grant"]{background:#82520e;color:#fff}
#dfcInfiniteFcBox [data-f="send"]{background:#12613f;color:#fff}
#dfcInfiniteFcBox button:disabled{opacity:.55}
#dfcInfiniteFcBox ol{max-height:13rem;overflow:auto;overflow-wrap:anywhere;padding-inline-start:1.25rem}
`;
sheet.textContent+="\nhtml.dfc39-electric body #leaderPanel.dfc-admin-cashier-live.active{\n --dfc-screen-art:linear-gradient(180deg,#070e236d,#040d20a0),url('./images2/z39/promotores-caja-casino.webp');\n --dfc-screen-size:cover;--dfc-screen-position:center;\n background-color:#071329!important;background-image:var(--dfc-screen-art)!important;background-position:center!important;background-size:cover!important;background-repeat:no-repeat!important;\n background-attachment:scroll!important;\n}\nhtml body #leaderPanel.dfc-admin-cashier-live #dfcAdminIllustration{\n width:min(100%,860px);max-width:100%;height:auto;aspect-ratio:auto;margin:auto;padding:0 .4rem .7rem;\n}\nhtml body #leaderPanel.dfc-admin-cashier-live #dfcAdminIllustration > img{display:none}\nhtml body #leaderPanel.dfc-admin-cashier-live #dfcAdminIllustration > h2{\n position:static;width:auto;height:auto;margin:.3rem 0 .7rem;overflow:visible;clip-path:none;white-space:normal;\n color:#ffe09b;text-align:center;text-shadow:0 2px 6px #071228;\n}\nhtml body #leaderPanel.dfc-admin-cashier-live #dfcAdminIllustration :is(.dfc-admin-primary,.dfc-admin-wallet-summary,.dfc-admin-wallet-actions){\n position:static;inset:auto;pointer-events:auto;margin:auto;background:none!important;box-shadow:none!important;border:0!important;backdrop-filter:none!important\n}\nhtml body #leaderPanel.dfc-admin-cashier-live #dfcAdminIllustration .dfc-admin-primary{\n display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:clamp(6px,1.2vw,13px);width:100%\n}\nhtml body #leaderPanel.dfc-admin-cashier-live #dfcAdminIllustration :is(.dfc-admin-primary,.dfc-admin-wallet-actions)>button{\n --dfc-ink:#f1f8ff;--dfc-top:#216cba;--dfc-base:#0b315d;--dfc-rim:#89caff;\n position:relative!important;inset:auto!important;width:100%!important;height:auto!important;min-height:44px!important;\n padding:8px 5px!important;border:1px solid var(--dfc-rim)!important;border-radius:11px!important;\n color:var(--dfc-ink)!important;background:linear-gradient(145deg,var(--dfc-top),var(--dfc-base))!important;\n box-shadow:0 2px 0 #061120, inset 0 1px #ffffff40!important;text-shadow:0 1px 2px #071326!important;\n overflow-wrap:anywhere;white-space:normal\n}\nhtml body #leaderPanel.dfc-admin-cashier-live #dfcAdminIllustration :is(.dfc-admin-primary,.dfc-admin-wallet-actions)>button>*{color:inherit!important;text-shadow:inherit!important}\nhtml body #leaderPanel.dfc-admin-cashier-live #dfcAdminIllustration :is(#dfcTournamentAdminBtn,#dfc-z15-open-admin,[data-diamond-action=\"history\"]){--dfc-top:#7543a3;--dfc-base:#351954;--dfc-rim:#d6a4ff}\nhtml body #leaderPanel.dfc-admin-cashier-live #dfcAdminIllustration :is([data-admin-section=\"wallet\"],#dfcZ31AdminGiftsBtn,[data-diamond-action=\"recharge\"]){--dfc-top:#90601b;--dfc-base:#513614;--dfc-rim:#ffda88}\nhtml body #leaderPanel.dfc-admin-cashier-live #dfcAdminIllustration :is(#dfc-admin-points,[data-diamond-action=\"send\"]){--dfc-top:#267552;--dfc-base:#134633;--dfc-rim:#8ceabc}\nhtml body #leaderPanel.dfc-admin-cashier-live #dfcAdminIllustration .dfc-admin-wallet-summary{display:grid;gap:6px;margin-top:.9rem}\nhtml body #leaderPanel.dfc-admin-cashier-live #dfcAdminIllustration .dfc-admin-wallet-actions{display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:7px;width:100%}\nhtml body #leaderPanel.dfc-admin-cashier-live #dfcAdminIllustration .dfc-admin-wallet-balance>span{display:inline}\nhtml body #leaderPanel.dfc-admin-cashier-live #dfcAdminIllustration #dfc-z15-admin-balance{position:static;width:auto;height:auto;display:inline-block;margin:.15rem .4rem;padding:0;background:none;font:850 1.05rem system-ui;color:#ffe09b}\nhtml body #leaderPanel.dfc-admin-cashier-live #dfcAdminIllustration > [data-close=\"leaderPanel\"]{position:fixed!important;inset:max(8px,env(safe-area-inset-top)) max(9px,env(safe-area-inset-right)) auto auto!important;width:44px!important;height:44px!important;border:1px solid #ffdd88!important;color:#fff!important;background:#162242!important;z-index:8}\nhtml body #leaderPanel.dfc-admin-cashier-live>.panel>details{background:none!important;border:0!important;box-shadow:none!important;backdrop-filter:none!important}\n@media(max-width:510px){html body #leaderPanel.dfc-admin-cashier-live #dfcAdminIllustration .dfc-admin-primary{grid-template-columns:repeat(2,minmax(0,1fr))}}\n";
document.head.append(sheet);
const admin=root.closest('#leaderPanel');
admin.classList.add('dfc-admin-cashier-live');
const scene=new URL('./images2/z39/promotores-caja-casino.webp',document.currentScript?.src||location.href);
admin.style.setProperty('background-image','linear-gradient(180deg,#070e236d,#040d20a0),url("'+scene.href+'")','important');
root.style.setProperty('background','transparent','important');
root.style.setProperty('box-shadow','none','important');
root.style.setProperty('border','0','important');
sheet.textContent+="\nhtml body #leaderPanel.dfc-admin-cashier-live > .panel > details{\n width:min(100%,860px);margin:10px auto!important;padding:0 .4rem .8rem!important;\n background:none!important;box-shadow:none!important;border:0!important;backdrop-filter:none!important\n}\nhtml body #leaderPanel.dfc-admin-cashier-live > .panel > details > summary{\n min-height:44px;padding:10px;text-align:center;font-weight:850;color:#ffe09b;\n background:none!important;box-shadow:none!important;text-shadow:0 1px 5px #020817;cursor:pointer;\n}\nhtml body #leaderPanel.dfc-admin-cashier-live > .panel > details > .mf-admin-grid{\n display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:clamp(6px,1.2vw,13px);\n background:none!important;box-shadow:none!important;border:0!important;backdrop-filter:none!important;\n margin:0 auto!important;padding:4px 0!important;width:100%;max-width:none;\n}\nhtml body #leaderPanel.dfc-admin-cashier-live > .panel > details > .mf-admin-grid > button{\n min-width:0;min-height:44px!important;overflow-wrap:anywhere;white-space:normal;\n}\nhtml body #leaderPanel.dfc-admin-cashier-live > .panel > details > :is(.stat-grid,.mf-admin-grid) > :is(.stat,.section){\n background:none!important;box-shadow:none!important;border:0!important;backdrop-filter:none!important;\n}\nhtml body #leaderPanel.dfc-admin-cashier-live > .panel > details > summary:focus-visible{outline:2px solid #ffde83;outline-offset:2px}\n@media(max-width:510px){\n html body #leaderPanel.dfc-admin-cashier-live > .panel > details > .mf-admin-grid{grid-template-columns:repeat(2,minmax(0,1fr))}\n}\n";
const sphereHost=document.createElement('span');sphereHost.setAttribute('aria-hidden','true');sphereHost.style.cssText='position:absolute;inset:0;pointer-events:none';btn.append(sphereHost);
const sphere=sphereHost.attachShadow({mode:'open'});
sphere.innerHTML=`<link rel="stylesheet" href="./orbita-art.css"><style>
:host{--art:50%}
.astro{position:absolute;inset:0;border-radius:50%;mix-blend-mode:screen;pointer-events:none}
.ring{position:absolute;inset:3%;border-radius:50%;pointer-events:none;background:conic-gradient(#fff3a3,#ffda7d,#fff3a3);mask:radial-gradient(closest-side,transparent 94%,black 96%);-webkit-mask:radial-gradient(closest-side,transparent 94%,black 96%)}
.core{position:absolute;inset:27%;border-radius:50%;pointer-events:none;background:radial-gradient(circle,#fff8c1 0%,#ffcf63 30%,#b66afe 58%,transparent 74%);animation:dfcFundPulse 2.8s ease-in-out infinite}
@keyframes dfcFundPulse{0%,100%{opacity:.18;transform:scale(.87)}50%{opacity:1;transform:scale(1.12)}}
@media(prefers-reduced-motion:reduce){.core{animation:none;opacity:.75}}
</style><span class="astro" aria-hidden="true"></span><span class="ring" aria-hidden="true"></span><span class="core" aria-hidden="true"></span>`;
const label=document.createElement('p');label.id='dfcInfiniteFcLabel';label.textContent=title;

box.innerHTML=`<p role="status" aria-live="polite"></p>
<div class="card"><h3>Límite de envíos</h3><label>Modo <select data-f="mode"><option value="paused">En pausa</option><option value="daily">Tope diario</option><option value="manual">Cupo manual</option><option value="unlimited">Envíos ilimitados</option></select></label>
<label data-f="capline">Tope diario en FC <input data-f="cap" inputmode="decimal" placeholder="Ej. 100"></label>
<button type="button" class="action" data-f="config">Guardar modo</button>
<div data-f="grantline"><label>FC adicionales <input data-f="grantamount" inputmode="decimal" placeholder="Ej. 100"></label>
<button type="button" class="action" data-f="grant">Habilitar cupo adicional</button></div></div>
<div class="card"><h3>Enviar Flash Coin</h3><label>Destino <select data-f="destination"><option value="user">Usuario o cartera por ID</option><option value="admin">Cartera administrativa</option></select></label>
<label data-f="idline">ID del destinatario <input data-f="id" inputmode="numeric" autocomplete="off" maxlength="6"></label>
<label>Importe en FC <input data-f="amount" inputmode="decimal"></label>
<button type="button" class="action green" data-f="send">Enviar Flash Coin</button></div>
<div class="card"><h3>Historial del Fondo Infinito</h3><ol></ol><button type="button" class="action" data-f="more">Ver anteriores</button></div>
<button type="button" class="action" data-f="retry" hidden>Comprobar o reintentar operación pendiente</button>`;
const heading=root.querySelector(':scope > h2');
if(heading)heading.after(btn,label,box);
else root.prepend(btn,label,box);
const q=k=>box.querySelector('[data-f="'+k+'"]'), msg=t=>{box.querySelector('[role=status]').textContent=t};
const entries=box.querySelector('ol');let ready=false,busy=false,state=null,cursor=null,pending=null,pendingKey=null;
const modeText={paused:'En pausa',daily:'Tope diario',manual:'Cupo manual',unlimited:'Envíos ilimitados'};
function controls(){
 q('capline').hidden=q('mode').value!=='daily';
 q('grantline').hidden=state?.mode!=='manual';
 q('idline').hidden=q('destination').value!=='user';
 for(const k of ['config','grant','send','more'])q(k).disabled=busy||!ready||!!pending;
 q('send').disabled||=state?.mode==='paused'||(state?.mode!=='unlimited'&&Number(state?.available||0)<=0);
 q('more').disabled||=!cursor;
 q('retry').hidden=!pending;q('retry').disabled=busy;
}
function bindPending(){
 const k=typeof me!=='undefined'&&me?.id?'dfc-infinite-fc:'+me.id:null;
 if(k!==pendingKey){pending=null;pendingKey=k;}
 try{if(k)pending=JSON.parse(localStorage.getItem(k)||'null');}catch(_){}
}
function setPending(value){
 if(value){if(!pendingKey)throw Error('Sesión administrativa no confirmada.');localStorage.setItem(pendingKey,JSON.stringify(value));pending=value;}
 else{pending=null;try{if(pendingKey)localStorage.removeItem(pendingKey);}catch(_){}}
}
async function rpc(name,params){const {data,error}=await sb.rpc(name,params);if(error)throw error;return data;}
function rows(s,append){
 if(!append)entries.replaceChildren();
 const h=s.history||[];
 for(const r of h){
  const li=document.createElement('li');const when=new Date(r.created_at).toLocaleString('es-DO',{timeZone:'America/Santo_Domingo'});
  const what=r.action==='send'?'Envío a '+r.destination:r.action==='grant'?'Cupo habilitado':(modeText[r.mode]||'Modo actualizado');
  li.textContent=when+' · '+what+(r.amount==null?'':' · '+r.amount+' FC')+' · Ref. '+r.request_id;
  entries.append(li);
 }
 if(!entries.children.length)entries.textContent='No hay movimientos.';
 cursor=h.length===30?h.at(-1).seq:null;
}
async function read(append=false){
 const s=await rpc('dfc_infinite_fc_status',{p_before:append?cursor:null});
 if(!append){
  state=s;ready=true;q('mode').value=s.mode;q('cap').value=s.daily_cap||'';
  msg((modeText[s.mode]||s.mode)+' · Disponible: '+(s.unlimited?'Sin límite diario':s.available+' FC')+' · Enviado hoy: '+s.today_used+' FC (hora dominicana).'+(pending?' Hay una operación pendiente de confirmar.':''));
 }
 rows(s,append);
}
function amount(k){
 const v=q(k).value.trim().replace(',','.');
 if(!/^\d{1,15}(?:\.\d{1,3})?$/.test(v)||/^0+(?:\.0+)?$/.test(v))throw Error('Escribe un importe positivo con hasta tres decimales.');
 return v;
}
async function execute(payload){
 busy=true;controls();
 try{
  const r=await rpc('dfc_infinite_fc_action',payload);
  if(!r?.ok)throw Error('Confirmación pendiente');
  setPending(null);
  try{await read(); if(typeof loadLeaderWallets==='function')void loadLeaderWallets().catch(()=>{});}catch(_){ready=false;msg('Operación confirmada. Cierra y vuelve a abrir para actualizar el historial.');}
 }catch(e){
  if(e.code==='P0001')setPending(null);
  msg(e.message||'No se pudo confirmar la operación. Comprueba el historial antes de intentar otra.');
 }finally{busy=false;controls();}
}
async function action(k){
 if(!ready||busy||pending)return;
 busy=true;controls();
 try{
  const p={p_action:k,p_request:crypto.randomUUID()};
  let confirmation;
  if(k==='configure'){p.p_mode=q('mode').value;if(p.p_mode==='daily')p.p_amount=amount('cap');confirmation='¿Guardar «'+modeText[p.p_mode]+'»'+(p.p_amount?' con '+p.p_amount+' FC por día':'')+'?';}
  if(k==='grant'){p.p_amount=amount('grantamount');confirmation='¿Añadir '+p.p_amount+' FC al cupo manual? Esto no envía Flashcoin.';}
  if(k==='send'){
   p.p_amount=amount('amount');p.p_destination=q('destination').value;
   if(p.p_destination==='user'){p.p_public_id=q('id').value.trim();if(!/^\d{6}$/.test(p.p_public_id))throw Error('Escribe el ID de seis dígitos del usuario.');}
   const target=p.p_public_id?await rpc('dfc_infinite_fund_target_r22',{p_currency:'fc',p_public_id:p.p_public_id}):{name:'Cartera administrativa'};
   confirmation='¿Enviar '+p.p_amount+' FC del Fondo Infinito a '+target.name+(p.p_public_id?' (ID '+p.p_public_id+')':'')+'?';
  }
  if(!confirm(confirmation))return;setPending(p);await execute(p);
 }catch(e){msg(e.message);}finally{busy=false;controls();}
}
btn.onclick=async()=>{
 box.hidden=!box.hidden;btn.setAttribute('aria-expanded',String(!box.hidden));
 if(box.hidden||busy)return;
 bindPending();busy=true;controls();msg('Consultando el Fondo Infinito…');
 try{await read();}catch(e){ready=false;msg(e.message||'Fondo Infinito no disponible.');}
 finally{busy=false;controls();}
};
q('mode').onchange=controls;q('destination').onchange=controls;
for(const k of ['config','grant','send'])q(k).onclick=()=>action(k==='config'?'configure':k);
q('retry').onclick=()=>{if(pending&&!busy)void execute(pending);};
q('more').onclick=async()=>{if(!cursor||busy)return;busy=true;controls();try{await read(true);}catch(e){msg(e.message);}finally{busy=false;controls();}};
controls();
})();

/* Enviar módulos: organiza accesos existentes, sin ejecutar envíos al navegar. */
(()=>{
'use strict';
const admin=document.getElementById('leaderPanel'), root=admin?.querySelector(':scope > .panel');
const sphere=document.getElementById('dfcInfiniteFcOpen'), sphereLabel=document.getElementById('dfcInfiniteFcLabel'), sphereBox=document.getElementById('dfcInfiniteFcBox');
if(!root||!sphere||!sphereLabel||!sphereBox||document.getElementById('dfcSendModulesOpen'))return;
const wallet=document.getElementById('adminWalletPanel');
const by=id=>document.getElementById(id);
const make=(tag,label)=>{const n=document.createElement(tag);if(label)n.textContent=label;return n};
const button=(label,run)=>{const n=make('button',label);n.type='button';n.className='action';n.addEventListener('click',run);return n};
const canOpen=()=>admin.classList.contains('active')&&typeof me!=='undefined'&&me?.role==='leader';
const absent=()=>{if(canOpen())status.textContent='Este módulo todavía no ha cargado. Vuelve a abrir Administración.'};
const shell=make('section');
shell.id='dfcSendModules';shell.hidden=true;shell.setAttribute('aria-labelledby','dfcSendModulesTitle');
const heading=make('h3','Enviar módulos');heading.id='dfcSendModulesTitle';
const open=button('✦ Enviar módulos',()=>{
 if(!canOpen())return;
 shell.hidden=!shell.hidden;open.setAttribute('aria-expanded',String(!shell.hidden));
 if(!shell.hidden){status.textContent='';heading.focus();}
});
open.id='dfcSendModulesOpen';open.setAttribute('aria-expanded','false');open.setAttribute('aria-controls',shell.id);
heading.tabIndex=-1;
const close=button('Cerrar módulos',()=>{shell.hidden=true;open.setAttribute('aria-expanded','false');open.focus()});
const status=make('p');status.setAttribute('role','status');
const outgoing=make('div'),incoming=make('div'),infinite=make('div');
outgoing.className=incoming.className='dfc-remit-grid';infinite.className='dfc-remit-infinite';
shell.append(heading,close,make('h4','Enviar'),outgoing,make('h4','Solicitar o recibir'),incoming,infinite,status);
sphere.before(open,shell);
infinite.append(sphere,sphereLabel,sphereBox);
const walletRoute=(mode,kind)=>{
 if(!canOpen())return;
 if(!wallet||!by('adminWalletBtn')||!by('dfcZ40Wallet'))return absent();
 if(kind){
  const picker=by('z40SendKind');
  if(!picker||![...picker.options].some(o=>o.value===kind))return absent();
  picker.value=kind;
  const title=by('dfcZ40ManualTitle');
  if(title)title.textContent={fc:'Enviar Flashcoin',diamond:'Enviar diamantes',chest:'Enviar cofre Flashcoin'}[kind];
 }
 wallet.dataset.dfcRemit=mode;
 by('adminWalletBtn').click();
};
const personalRoute=mode=>{
 if(!canOpen())return;
 const panel=by('mfAdmin16_personal'),launch=root.querySelector('[data-admin-section="personal"]');
 if(!panel||!launch)return absent();
 panel.dataset.dfcRemit=mode;launch.click();
};
const launchCards=()=>{if(!canOpen())return;const trigger=by('dfcZ31AdminGiftsBtn');if(!trigger)return absent();trigger.click();};
outgoing.append(
 button('⚡ Enviar Flashcoin',()=>walletRoute('manual','fc')),
 button('💎 Enviar diamantes',()=>walletRoute('manual','diamond')),
 button('🎁 Enviar cofre Flashcoin',()=>walletRoute('manual','chest')),
 button('🃏 Tarjeta Flashcoin',launchCards),
 button('📅 Regalos programados',()=>walletRoute('scheduled')),
 button('💼 Envío desde mi saldo',()=>personalRoute('send')),
 button('🏦 Envío por cartera (ID)',()=>walletRoute('legacy-send'))
);
incoming.append(
 button('Solicitar desde mi cuenta',()=>personalRoute('request')),
 button('Solicitar desde Cartera Administrativa',()=>walletRoute('request'))
);
admin.dataset.dfcSendMenu='ready';
const walletTitle=root.querySelector('[data-admin-section="wallet"] strong');
if(walletTitle)walletTitle.textContent='Cartera';
const css=make('style');
css.textContent=`
 #leaderPanel[data-dfc-send-menu="ready"] :is(#dfcZ31AdminGiftsBtn,[data-admin-section="personal"],[data-diamond-action="send"],#leaderSendFcBtn,#leaderUsersSendBtn){display:none!important}
 #dfcSendModules[hidden]{display:none!important}
 #dfcSendModules {margin:.5rem auto 1rem;max-width:52rem;padding:.25rem 0;color:#fff4cd;text-shadow:0 1px 4px #060b16}
 #dfcSendModulesOpen{display:block;margin:.55rem auto!important;min-height:44px!important;background:linear-gradient(145deg,#845413,#4a291b)!important;border:1px solid #ffe499!important;color:#fff4cd!important}
 #dfcSendModules h3,#dfcSendModules h4{text-align:center;margin:.5rem 0;color:#ffe09b}
 #dfcSendModules .dfc-remit-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(155px,100%),1fr));gap:.35rem}
 #dfcSendModules .dfc-remit-grid button{min-width:0;margin:0!important;min-height:44px!important}
 #dfcSendModules .dfc-remit-infinite{margin-top:1rem}
 #adminWalletPanel:not([data-dfc-remit="scheduled"]) #dfcZ40Scheduled,
 #adminWalletPanel:not([data-dfc-remit="manual"]) #dfcZ40Manual,
 #adminWalletPanel:not([data-dfc-remit="legacy-send"]) #adminWalletSendBtn,
 #adminWalletPanel:not([data-dfc-remit="request"]) #adminWalletRequestBtn,
 #adminWalletPanel:is([data-dfc-remit="manual"],[data-dfc-remit="scheduled"]) #z40SendKind,
 #adminWalletPanel:is([data-dfc-remit="manual"],[data-dfc-remit="scheduled"]) label[for="z40SendKind"],
 #mfAdmin16_personal[data-dfc-remit="send"] #leaderRequestFcBtn,
 #mfAdmin16_personal[data-dfc-remit="request"] #leaderSendFcBtn,
 html:has(#leaderPanel[data-dfc-send-menu="ready"]) #leaderUsersSendBtn{display:none!important}
`;
document.head.append(css);
})();

/* Private read-only totals, shown only in Administración. */
(()=>{
'use strict';
const admin=document.getElementById('leaderPanel');
const launcher=document.getElementById('dfcSendModulesOpen'), shell=document.getElementById('dfcSendModules');
if(!admin||!launcher||!shell||document.getElementById('dfcAdminTotalsStyle'))return;
const make=(tag,label)=>{const n=document.createElement(tag);if(label)n.textContent=label;return n};
const style=make('style');style.id='dfcAdminTotalsStyle';
style.textContent=[
'#dfcAdminTotals{color:#f6f5ff;max-width:650px;margin:.5rem auto 1rem;text-shadow:0 1px 3px #080b23}',
'#dfcAdminTotals h3{text-align:center;color:#ffe29e;margin:.25rem 0;font-size:1.05rem}',
'#dfcAdminTotals p{margin:.35rem .3rem;text-align:center;font-size:.76rem;line-height:1.4}',
'#dfcAdminTotals .dfc-admin-totals-grid{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:.5rem}',
'#dfcAdminTotals article{min-width:0;display:flex;align-items:center;flex-direction:column}',
'#dfcAdminTotals .dfc-admin-total-orb{display:grid;place-content:center;gap:.15rem;aspect-ratio:1;width:min(100%,128px);padding:.45rem;border:2px solid #ffdf83;border-radius:50%;background:radial-gradient(circle at 40% 24%,#376db7,#44311e 70%,#101725);color:#fff3c7;box-shadow:0 0 12px #ffcc5770,inset 0 0 12px #e8ba6080;text-align:center;min-height:44px;white-space:normal;margin:.25rem 0;font:800 .9rem system-ui}',
'#dfcAdminTotals article+article .dfc-admin-total-orb{border-color:#b7eaff;background:radial-gradient(circle at 40% 24%,#167289,#473779 70%,#15152b);color:#e2f8ff;box-shadow:0 0 12px #85d6ff75,inset 0 0 12px #b08efc80}',
'#dfcAdminTotals .dfc-admin-total-orb:focus-visible{outline:3px solid white;outline-offset:2px}',
'#dfcAdminTotals .dfc-admin-total-orb span{font-size:.79rem;overflow-wrap:anywhere;font-variant-numeric:tabular-nums}',
'#dfcAdminTotals dl{box-sizing:border-box;margin:.3rem 0 0;padding:.45rem;width:100%;border:1px solid #9caae177;border-radius:10px;background:#101b3ded}',
'#dfcAdminTotals dl[hidden]{display:none!important}',
'#dfcAdminTotals dl div{padding:.15rem 0;font-size:.75rem;overflow-wrap:anywhere}',
'#dfcAdminTotals dd{margin:0;font-weight:800}'
].join('\n');
document.head.append(style);
let view=null,epoch=0;
const db=()=>typeof sb!=='undefined'&&sb?.auth?sb:null;
const owner=()=>typeof me!=='undefined'&&me?.role==='leader'&&me.id?String(me.id):'';
const isOpen=()=>admin.isConnected&&admin.classList.contains('active')&&!admin.hidden&&shell.isConnected&&!shell.hidden;
const clear=()=>{epoch++;view?.node.remove();view=null;};
const authBound=new WeakSet();
const number=new Intl.NumberFormat('es-DO',{maximumFractionDigits:0});
const separator=new Intl.NumberFormat('es-DO').formatToParts(1.5).find(p=>p.type==='decimal')?.value||'.';
function fmt(value,unit){
 if(typeof value!=='string'||! /^-?\d+(?:\.\d+)?$/.test(value))throw Error('Formato no disponible');
 const [whole,tail]=value.replace(/^-/,'').split('.');
 const fraction=(tail||'').replace(/0+$/,'');
 return (value.startsWith('-')?'−':'')+number.format(BigInt(whole))+(fraction?separator+fraction:'')+' '+unit;
}
function badge(label,key){
 const item=make('article'),orb=make('button'),sum=make('span','—'),list=make('dl');
 orb.type='button';orb.className='dfc-admin-total-orb';list.id='dfcAdminTotals-'+key;list.hidden=true;orb.disabled=true;
 orb.setAttribute('aria-expanded','false');orb.setAttribute('aria-controls',list.id);
 orb.append(make('strong',label),sum);item.append(orb,list);
 orb.addEventListener('click',()=>{
  if(!isOpen()||owner()!==view?.id){clear();return;}
  list.hidden=!list.hidden;orb.setAttribute('aria-expanded',String(!list.hidden));
 });
 return {item,orb,sum,list};
}
function fill(target,values,unit){
 target.sum.textContent=fmt(values.total_with_tables,unit);
 for(const [label,key] of [['En carteras','wallet'],['En mesas normales','in_tables'],['Cofres y premios pendientes','claimable']]){
  const row=make('div');row.append(make('dt',label),make('dd',fmt(values[key],unit)));target.list.append(row);
 }
 target.orb.disabled=false;
}
async function refresh(){
 const id=owner();
 if(!isOpen()||!id){if(view)clear();return;}
 if(view?.id===id)return;
 clear();
 const client=db();if(!client)return;
 const count=epoch, current=()=>count===epoch&&isOpen()&&owner()===id;
 if(!authBound.has(client)&&typeof client.auth.onAuthStateChange==='function'){
  authBound.add(client);
  client.auth.onAuthStateChange((event,session)=>{
   if(view&&(event==='SIGNED_OUT'||String(session?.user?.id||'')!==view.id))clear();
  });
 }
 const node=make('section'),h=make('h3','Totales de estas categorías'),grid=make('div'),status=make('p','Consultando totales…');
 node.id='dfcAdminTotals';grid.className='dfc-admin-totals-grid';status.setAttribute('role','status');
 const flash=badge('Flashcoin','fc'),gems=badge('Diamantes','diamonds');
 grid.append(flash.item,gems.item);node.append(h,grid,status,make('p','No incluye botes, reservas, saldos apartados durante una mano ni diamantes exclusivos de torneos.'));
 view={id,node};shell.querySelector('h4')?.before(node);
 try {
  const before=await client.auth.getSession();
  if(!current())return;
  if(String(before?.data?.session?.user?.id||'')!==id){clear();return;}
  const dataReply=await client.rpc('dfc_admin_distributed_totals');
  if(!current())return;
  if(dataReply.error){
   if(dataReply.error.code==='42501'||dataReply.error.status===403){clear();return;}
   throw dataReply.error;
  }
  const after=await client.auth.getSession();
  if(!current())return;
  if(String(after?.data?.session?.user?.id||'')!==id){clear();return;}
  const data=dataReply.data,timestamp=new Date(data?.as_of);
  if(typeof data?.as_of!=='string'||!Number.isFinite(timestamp.getTime()))throw Error('Fecha no disponible');
  fill(flash,data.flashcoin,'FC');fill(gems,data.diamonds,'diamantes');
  const profiles=data.profile_count;
  if(!/^\d+$/.test(String(profiles)))throw Error('Cantidad de perfiles no disponible');
  const people=make('p','Usuarios registrados (incluye promotores): '+number.format(BigInt(profiles)));
  h.after(people);
  status.textContent='Consultado: '+timestamp.toLocaleString('es-DO',{timeZone:'America/Santo_Domingo'})+' (hora RD). Toca una esfera para ver el detalle.';
 }catch(_){
  if(!current())return;
  for(const target of [flash,gems]){target.sum.textContent='—';target.list.replaceChildren();target.orb.disabled=true;}
  status.textContent='Totales no disponibles. Cierra y vuelve a abrir Administración para reintentar.';
 }
}
new MutationObserver(records=>{
 if(records.some(r=>r.attributeName==='class'&&!String(r.oldValue||'').split(/\s+/).includes('active'))&&view)clear();
 void refresh();
}).observe(admin,{attributes:true,attributeOldValue:true,attributeFilter:['class','hidden']});
new MutationObserver(records=>{
 if(records.some(r=>r.oldValue!==null)&&view)clear();
 void refresh();
}).observe(shell,{attributes:true,attributeOldValue:true,attributeFilter:['hidden']});
void refresh();
})();

/* DFC web review: tournament diamond fund */
(()=>{
/* Candidate only. Adapter must enforce admin role and tournament rules on the server. */
function mountDiamondFundReview(box, adapter) {
  if (!box || !adapter || document.getElementById('dfcInfiniteDiamondOpen')) return;
  const original=document.getElementById('dfcInfiniteFcOpen'), originalLabel=document.getElementById('dfcInfiniteFcLabel');
  if(!original||!originalLabel)return;
  const make = (tag, text) => Object.assign(document.createElement(tag), text ? {textContent:text} : {});
  const title='Fondo Infinito de diamantes';
  const diamonds=original.cloneNode(true), label=originalLabel.cloneNode(false), panel=make('section');
  const originalArt=original.firstElementChild?.shadowRoot, art=diamonds.firstElementChild;
  if(!originalArt||!art)return;
  if(!art.shadowRoot)art.attachShadow({mode:'open'}).replaceChildren(...Array.from(originalArt.childNodes,n=>n.cloneNode(true)));
  diamonds.id='dfcInfiniteDiamondOpen';diamonds.setAttribute('aria-label',title);
  diamonds.setAttribute('aria-controls','dfcInfiniteDiamondBox');diamonds.setAttribute('aria-expanded','false');
  label.id='dfcInfiniteDiamondLabel';label.textContent=title;
  panel.id='dfcInfiniteDiamondBox';panel.className=box.className;panel.hidden=true;
  const rules=[...document.querySelectorAll('style')].map(n=>n.textContent.split('\n').filter(l=>l.startsWith('#dfcInfiniteFc')).join('\n')).filter(Boolean);
  const style=make('style');style.textContent=rules.join('\n').replaceAll('dfcInfiniteFc','dfcInfiniteDiamond');
  document.head.append(style);
  panel.innerHTML='<h3>Diamantes · Premios extra de torneos</h3><label>Torneo <select data-role="tournament" required></select></label><form><label>Importe fijo <input name="fixed" type="number" min="0" step="0.001" required disabled></label><label>Tope por torneo <input name="cap" type="number" min="0" step="0.001" required disabled></label><button class="action" type="submit" disabled>Guardar</button></form><p role="status" aria-live="polite"></p><h4>Historial</h4><ol></ol>';
  const tour=panel.querySelector('select'), form=panel.querySelector('form'), msg=panel.querySelector('[role=status]'), history=panel.querySelector('ol');
  const fixed=form.elements.namedItem('fixed'), cap=form.elements.namedItem('cap'), save=form.querySelector('button');
  box.after(diamonds,label,panel);
  if(adapter.status&&adapter.grant&&adapter.owner){
    const budget=make('p'), grantForm=make('form');
    budget.setAttribute('role','status');
    grantForm.innerHTML='<label>Cupo adicional de diamantes <input name="grant" type="number" min="0.001" max="1000000" step="0.001" required></label><button class="action" type="submit">Habilitar cupo</button>';
    panel.prepend(budget,grantForm);
    const input=grantForm.elements.namedItem('grant'), submit=grantForm.querySelector('button');
    let pending=null, sending=false;
    const key=()=>{const owner=adapter.owner();return owner?'dfc-tournament-diamond-grant:'+owner:null};
    const showBudget=async()=>{try{const s=await adapter.status();budget.textContent='Disponible para premios: '+new Intl.NumberFormat('es-DO').format(s.available)+' diamantes';}catch{budget.textContent='Cupo no confirmado.'}};
    diamonds.addEventListener('click',()=>queueMicrotask(()=>{
      if(panel.hidden)return;
      void showBudget();
      try{const k=key();const stored=k?JSON.parse(localStorage.getItem(k)||'null'):null;if(stored){pending=stored;input.value=String(stored.amount);input.readOnly=true;submit.textContent='Confirmar cupo pendiente';}}catch{}
    }));
    grantForm.onsubmit=async e=>{
      e.preventDefault();
      const owner=adapter.owner(), k=key();
      if(!k||sending||!grantForm.reportValidity())return;
      if(pending&&pending.owner!==owner){pending=null;input.readOnly=false;return;}
      if(!pending){
        if(!confirm('¿Habilitar '+input.value+' diamantes solo para premios extra de torneos?'))return;
        pending={owner,amount:input.valueAsNumber,request:crypto.randomUUID()};
        try{localStorage.setItem(k,JSON.stringify(pending));}catch{pending=null;budget.textContent='No se pudo conservar la referencia del cupo.';return;}
      }
      sending=true;input.readOnly=true;submit.disabled=true;
      try{
        const result=await adapter.grant(pending.amount,pending.request);
        if(result?.ok!==true||adapter.owner()!==owner)throw Error();
        localStorage.removeItem(k);pending=null;input.value='';submit.textContent='Habilitar cupo';await showBudget();
      }catch{budget.textContent='Cupo sin confirmar. Usa el mismo botón para comprobarlo sin duplicar.';submit.textContent='Confirmar cupo pendiente';}
      finally{sending=false;submit.disabled=false;input.readOnly=!!pending;}
    };
  }

  // La emisión directa no usa la reserva de premios de los torneos.
  const direct=make('div'), directTitle=make('h3','Enviar diamantes'), directForm=make('form'), directMessage=make('p'), directHistory=make('ol');
  direct.className='card';directMessage.setAttribute('role','status');directMessage.setAttribute('aria-live','polite');
  directForm.innerHTML='<label>ID del destinatario <input name="id" type="text" inputmode="numeric" autocomplete="off" maxlength="6" pattern="[0-9]{6}" required></label><label>Cantidad de diamantes <input name="amount" type="number" inputmode="decimal" min="0.001" max="1000000" step="0.001" required></label><button class="action green" type="submit">Enviar diamantes</button>';
  direct.append(directTitle,make('p','Emisión directa sin tope diario; no descuenta de tus diamantes ni de los premios de torneo.'),directForm,directMessage,make('h4','Últimos envíos directos'),directHistory);panel.prepend(direct);
  const targetInput=directForm.elements.namedItem('id'),amountInput=directForm.elements.namedItem('amount'),directButton=directForm.querySelector('button');
  let directPending=null,directBusy=false;
  const directKey=()=>adapter.owner()?'dfc-infinite-diamonds-r22:'+adapter.owner():null;
  function directControls(){targetInput.readOnly=amountInput.readOnly=!!directPending||directBusy;directButton.disabled=directBusy;directButton.textContent=directPending?'Reintentar confirmación':'Enviar diamantes';}
  async function directRpc(name,params={}){if(!adapter.owner())throw Error('Solo Administración');const r=await sb.rpc(name,params);if(r.error)throw r.error;return r.data;}
  async function directRead(){try{const data=await directRpc('dfc_infinite_diamond_history_r22');directHistory.replaceChildren(...data.map(r=>make('li',new Date(r.created_at).toLocaleString('es-DO')+' · '+r.destination_name+' ('+r.public_id+') · '+r.amount+' 💎 · Ref. '+r.request_id)));if(!data.length)directHistory.append(make('li','No hay envíos.'));}catch(e){directMessage.textContent='No se pudo consultar el historial: '+(e.message||'');}}
  diamonds.addEventListener('click',()=>queueMicrotask(()=>{
   if(panel.hidden||directBusy)return;
   const k=directKey();if(!k)return;
   try{directPending=JSON.parse(localStorage.getItem(k)||'null');}catch{directPending=null;}
   if(directPending){targetInput.value=directPending.id;amountInput.value=directPending.amount;directMessage.textContent='Hay un envío sin confirmar. Reintenta la misma referencia.';}
   directControls();void directRead();
  }));
  directForm.onsubmit=async ev=>{
   ev.preventDefault();const k=directKey();if(!k||directBusy)return;
   directBusy=true;directControls();
   try{
    if(!directPending){
     const id=targetInput.value.trim(),amount=amountInput.valueAsNumber;
     if(!/^\d{6}$/.test(id)||!Number.isFinite(amount)||amount<0.001||amount>1000000||Math.abs(amount*1000-Math.round(amount*1000))>1e-6)throw Error('Revisa ID e importe (hasta 1,000,000 por envío).');
     const target=await directRpc('dfc_infinite_fund_target_r22',{p_currency:'diamonds',p_public_id:id});
     if(!confirm('¿Emitir '+amount+' diamantes desde el Fondo Infinito a '+target.name+' (ID '+id+')?'))return;
     const p={id,amount,request:crypto.randomUUID()};localStorage.setItem(k,JSON.stringify(p));directPending=p;directControls();
    }
    const p=directPending;directMessage.textContent='Confirmando envío…';
    const r=await directRpc('dfc_infinite_diamond_send_r22',{p_public_id:p.id,p_amount:p.amount,p_request:p.request});
    if(!r?.ok)throw Error('Envío no confirmado.');
    localStorage.removeItem(k);directPending=null;targetInput.value=amountInput.value='';
    directMessage.textContent='Envío confirmado: '+r.amount+' 💎 a '+r.destination_name+'.';await directRead();
   }catch(err){
    if(directPending&&/^(P0001|42501|22[0-9A-Z]{3}|23[0-9A-Z]{3})$/.test(err.code||'')){localStorage.removeItem(k);directPending=null;}
    directMessage.textContent=(err.message||'Envío no confirmado')+(directPending?' · Reintenta sin cambiar la referencia.':'');
   }finally{directBusy=false;directControls();}
  };
  let seq=0, ready=false, busy=false;
  const controls=()=>{fixed.disabled=cap.disabled=save.disabled=!ready||busy;tour.disabled=busy};
  async function openSelection(){
    const token=++seq,id=tour.value;ready=false;controls();history.replaceChildren();fixed.value=cap.value='';
    if(!id){msg.textContent='Selecciona un torneo.';return;}
    msg.textContent='Cargando configuración…';
    try {
      const record=await adapter.read(id);
      if(token!==seq||id!==tour.value)return;
      fixed.value=String(record.fixed);cap.value=String(record.cap);
      for(const line of record.history??[])history.append(make('li',String(line)));
      ready=record.editable===true;
      msg.textContent=ready?'Configuración del premio extra.':'El torneo ya no admite cambios.';
    } catch {if(token===seq)msg.textContent='No se pudo cargar la configuración.'}
    finally{if(token===seq)controls()}
  }
  diamonds.onclick=async()=>{
    panel.hidden=!panel.hidden;
    diamonds.setAttribute('aria-expanded',String(!panel.hidden));
    if(panel.hidden||busy)return;
    ready=false;controls();msg.textContent='Buscando torneos…';
    try{
      const tournaments=await adapter.list();
      tour.replaceChildren(new Option('Selecciona un torneo',''),...tournaments.map(t=>new Option(String(t.title),String(t.id))));
      await openSelection();
    }catch{msg.textContent='No se pudieron cargar los torneos.'}
  };
  tour.onchange=openSelection;
  form.onsubmit=async ev=>{
    ev.preventDefault();
    if(!ready||busy||!form.reportValidity())return;
    const id=tour.value;
    busy=true;controls();
    try{
      const result=await adapter.save(id,{fixed:fixed.valueAsNumber,cap:cap.valueAsNumber});
      if(result?.ok!==true)throw Error();
      await openSelection();
      msg.textContent=ready?'Cambios guardados.':msg.textContent;
    }catch{msg.textContent='No se pudo confirmar el guardado. Revisa el torneo antes de reintentar.'}
    finally{busy=false;controls();}
  };
  controls();
}

const box=document.getElementById('dfcInfiniteFcBox');
if(!box)return;
async function call(action,id,values){
 if(typeof me==='undefined'||me?.role!=='leader'||typeof sb==='undefined'||!sb)throw Error('Solo Administración');
 const {data,error}=await sb.rpc('dfc_web_diamond_fund_admin_review',{
   p_action:action,p_tournament:id??null,p_fixed:values?.fixed??null,p_cap:values?.cap??null,p_request:values?.request??null
 });
 if(error)throw error;return data;
}
mountDiamondFundReview(box,{list:()=>call('list'),read:id=>call('read',id),save:(id,values)=>call('save',id,values),status:()=>call('status'),grant:(fixed,request)=>call('grant',null,{fixed,request}),owner:()=>typeof me!=='undefined'&&me?.role==='leader'?String(me.id||''):null});
})();

/* Accesos visibles desde Administración, sin recargar ni enviar al tocar. */
(()=>{
 const open=document.getElementById('dfcSendModulesOpen'),shell=document.getElementById('dfcSendModules');
 if(!open||!shell||document.getElementById('dfcInfiniteQuickR22'))return;
 const row=document.createElement('div');row.id='dfcInfiniteQuickR22';row.style.cssText='display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:8px;max-width:640px;margin:8px auto';
 for(const [id,text,color,bg] of [['dfcInfiniteFc','🪙 Enviar Flash Coin · Fondo Infinito','#ffe499','#563c15'],['dfcInfiniteDiamond','💎 Enviar diamantes · Fondo Infinito','#a5edff','#124361']]){
  const b=document.createElement('button');b.type='button';b.className='action';b.textContent=text;b.style.cssText='min-height:44px;white-space:normal;border:1px solid '+color+';color:'+color+';background:'+bg+';border-radius:12px';
  b.onclick=()=>{if(typeof me==='undefined'||me?.role!=='leader')return;if(shell.hidden)open.click();const orb=document.getElementById(id+'Open'),box=document.getElementById(id+'Box');if(box?.hidden)orb?.click();box?.scrollIntoView({block:'nearest',behavior:'instant'});};
  row.append(b);
 }
 open.after(row);
})();
