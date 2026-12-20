(()=>{
'use strict';
const title='Enviar Flashcoin Fondo Infinito';
const root=document.getElementById('leaderPanel')?.querySelector('.panel');
if(!root||document.getElementById('dfcInfiniteFcOpen'))return;
const btn=document.createElement('button');btn.id='dfcInfiniteFcOpen';btn.type='button';btn.className='action blue';btn.textContent=title;btn.setAttribute('aria-expanded','false');
const box=document.createElement('section');box.className='section';box.id='dfcInfiniteFcBox';box.hidden=true;

const sheet=document.createElement('style');
sheet.textContent=`
#dfcInfiniteFcOpen{display:block;width:100%;margin:.55rem 0;padding:.75rem .9rem;border:1px solid #ffd36a;border-radius:14px;background:linear-gradient(130deg,#082a64 0%,#154caa 48%,#211846 100%);color:#fff4cb;font-weight:850;letter-spacing:.01em;box-shadow:inset 0 1px #ffffff35,0 4px 16px #060c23ab;text-shadow:0 1px 2px #071326}
#dfcInfiniteFcOpen::before{content:'⚡';margin-inline-end:.45em;color:#ffdc72}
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
document.head.append(sheet);

box.innerHTML=`<p role="status" aria-live="polite"></p>
<div class="card"><h3>Límite de envíos</h3><label>Modo <select data-f="mode"><option value="paused">En pausa</option><option value="daily">Tope diario</option><option value="manual">Cupo manual</option></select></label>
<label data-f="capline">Tope diario en FC <input data-f="cap" inputmode="decimal" placeholder="Ej. 100"></label>
<button type="button" class="action" data-f="config">Guardar modo</button>
<div data-f="grantline"><label>FC adicionales <input data-f="grantamount" inputmode="decimal" placeholder="Ej. 100"></label>
<button type="button" class="action" data-f="grant">Habilitar cupo adicional</button></div></div>
<div class="card"><h3>Nuevo envío</h3><label>Destino <select data-f="destination"><option value="user">Usuario por ID</option><option value="admin">Cartera administrativa</option></select></label>
<label data-f="idline">ID del usuario <input data-f="id" inputmode="numeric" autocomplete="off" maxlength="6"></label>
<label>Importe en FC <input data-f="amount" inputmode="decimal"></label>
<button type="button" class="action green" data-f="send">Confirmar envío</button></div>
<div class="card"><h3>Historial del Fondo Infinito</h3><ol></ol><button type="button" class="action" data-f="more">Ver anteriores</button></div>
<button type="button" class="action" data-f="retry" hidden>Comprobar o reintentar operación pendiente</button>`;
root.querySelector('h2').after(btn,box);
const q=k=>box.querySelector('[data-f="'+k+'"]'), msg=t=>{box.querySelector('[role=status]').textContent=t};
const entries=box.querySelector('ol');let ready=false,busy=false,state=null,cursor=null,pending=null,pendingKey=null;
const modeText={paused:'En pausa',daily:'Tope diario',manual:'Cupo manual'};
function controls(){
 q('capline').hidden=q('mode').value!=='daily';
 q('grantline').hidden=state?.mode!=='manual';
 q('idline').hidden=q('destination').value!=='user';
 for(const k of ['config','grant','send','more'])q(k).disabled=busy||!ready||!!pending;
 q('send').disabled||=state?.mode==='paused'||Number(state?.available||0)<=0;
 q('more').disabled||=!cursor;
 q('retry').hidden=!pending;q('retry').disabled=busy;
}
function bindPending(){
 const k=typeof me!=='undefined'&&me?.id?'dfc-infinite-fc:'+me.id:null;
 if(k!==pendingKey){pending=null;pendingKey=k;}
 try{if(k)pending=JSON.parse(localStorage.getItem(k)||'null');}catch(_){}
}
function setPending(value){
 pending=value;
 try{if(pendingKey){if(value)localStorage.setItem(pendingKey,JSON.stringify(value));else localStorage.removeItem(pendingKey);}}catch(_){}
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
  msg((modeText[s.mode]||s.mode)+' · Disponible: '+s.available+' FC · Enviado hoy: '+s.today_used+' FC (hora dominicana).'+(pending?' Hay una operación pendiente de confirmar.':''));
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
function action(k){
 if(!ready||busy||pending)return;
 try{
  const p={p_action:k,p_request:crypto.randomUUID()};
  let confirmation;
  if(k==='configure'){p.p_mode=q('mode').value;if(p.p_mode==='daily')p.p_amount=amount('cap');confirmation='¿Guardar «'+modeText[p.p_mode]+'»'+(p.p_amount?' con '+p.p_amount+' FC por día':'')+'?';}
  if(k==='grant'){p.p_amount=amount('grantamount');confirmation='¿Añadir '+p.p_amount+' FC al cupo manual? Esto no envía Flashcoin.';}
  if(k==='send'){
   p.p_amount=amount('amount');p.p_destination=q('destination').value;
   if(p.p_destination==='user'){p.p_public_id=q('id').value.trim();if(!/^\d{6}$/.test(p.p_public_id))throw Error('Escribe el ID de seis dígitos del usuario.');}
   confirmation='¿Enviar '+p.p_amount+' FC del Fondo Infinito a '+(p.p_public_id?'usuario '+p.p_public_id:'la cartera administrativa')+'?';
  }
  if(!confirm(confirmation))return;setPending(p);void execute(p);
 }catch(e){msg(e.message);}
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
