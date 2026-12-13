/* Copa Flash Coin VIP — draft UI, requires scoring and reward migrations. */
(()=>{'use strict';
if(window.dfcCupVIP)return;
const db=()=>[window.sb,window.dfcSupabase,window.supabaseClient,window.rfSupabase].find(x=>x?.rpc&&x?.auth?.getSession);
const rpc=async(name,args={})=>{const c=db();if(!c)throw Error('Sin conexión');const {data,error}=await c.rpc(name,args);if(error)throw Error(error.message);return data;};
const rewardLabel=(amount,currency)=>fmt(amount)+(currency==='fc'?' Flash Coin':currency==='fc_chest'?' Flash Coin en cofre':' diamantes');
const fmt=n=>Number(n||0).toLocaleString('es-DO',{maximumFractionDigits:3});
const el=(tag,txt,cls)=>{const e=document.createElement(tag);if(txt!=null)e.textContent=txt;if(cls)e.className=cls;return e;};
const btn=(txt,fn)=>{const e=el('button',txt,'dfc-cup-btn');e.type='button';e.onclick=fn;return e;};
const style=el('style');style.textContent=`
#dfc-cup-entry{margin:8px auto;display:flex;align-items:center;justify-content:center;gap:10px;width:min(100%,340px);box-sizing:border-box;color:#fff3bd;background:linear-gradient(125deg,#754609,#bd8a26,#50300a);border:1px solid #ffcf55;border-radius:14px;padding:9px 12px;font-weight:800;text-align:left}
#dfc-cup-entry[hidden],#dfc-cup-table-counter[hidden]{display:none!important}
#dfc-cup-entry .dfc-cup-avatar{width:40px;height:40px;display:grid;place-items:center;flex:none;overflow:hidden;border:2px solid #ffdc78;border-radius:50%;background:#263859;font-size:22px}
#dfc-cup-entry .dfc-cup-avatar img{width:100%;height:100%;object-fit:cover}
#dfc-cup-entry .dfc-cup-home-copy{display:grid;flex:1;min-width:0;gap:3px}
#dfc-cup-entry .dfc-cup-home-name{font-size:11px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
#dfc-cup-entry .dfc-cup-home-total{font-size:15px;line-height:1.2;font-variant-numeric:tabular-nums}
#dfc-cup-entry .dfc-cup-home-progress{font-size:10px;line-height:1.1;font-variant-numeric:tabular-nums}
#dfc-cup-table-counter{display:inline-flex!important;align-items:center;gap:3px;max-width:min(28vw,150px);white-space:nowrap;overflow:hidden;color:#fff1ba!important;background:#132340!important;border:1px solid #e5ba59!important;border-radius:999px;padding:3px 6px;font:800 clamp(9px,1.75vmin,12px)/1.1 system-ui!important;font-variant-numeric:tabular-nums;box-shadow:0 2px 6px #0006;cursor:pointer}
#dfc-cup-table-counter:focus-visible,#dfc-cup-entry:focus-visible{outline:2px solid #79e7ff;outline-offset:2px}
#dfc-cup-table-counter.dfc-cup-increase{animation:dfcCupScorePulse .65s ease-out}
@keyframes dfcCupScorePulse{50%{color:white;box-shadow:0 0 12px #ffd86b;transform:scale(1.06)}}@media(prefers-reduced-motion:reduce){#dfc-cup-table-counter.dfc-cup-increase{animation:none}}
.dfc-cup-overlay{position:fixed;inset:0;z-index:2147483650;background:#070d20da;display:grid;place-items:center;padding:12px;overflow:auto;color:#fff}
.dfc-cup-panel{width:min(100%,420px);max-height:calc(100dvh - 24px);overflow:auto;box-sizing:border-box;background:radial-gradient(ellipse at 50% 20%,#213f76,#10172d 70%);border:2px solid #dca641;border-radius:24px;padding:18px;box-shadow:0 8px 28px #0009;text-align:center;font:15px system-ui}
.dfc-cup-panel h2{color:#ffdb79;margin:8px 0}.dfc-cup-panel svg{display:block;width:min(100%,280px);margin:auto}.dfc-cup-panel strong{display:block;font-size:22px;color:#fff1b7}
.dfc-cup-btn{border:1px solid #e9bf55;background:linear-gradient(155deg,#ffe8a2,#b97914);color:#221707;padding:10px 14px;border-radius:12px;font-weight:800;margin:5px;cursor:pointer}
.dfc-cup-btn:disabled{opacity:.55;cursor:default}.dfc-cup-close{display:block;margin-left:auto;border:0;background:#bd323c;color:white;border-radius:50%;width:34px;height:34px;font-weight:bold}.dfc-cup-reward{padding:10px;margin-top:8px;background:#1c3858;border:1px solid #567797;border-radius:12px}
.dfc-cup-admin{display:grid;gap:12px;max-width:560px}.dfc-cup-admin label{display:flex;gap:8px;align-items:center;flex-wrap:wrap}.dfc-cup-admin input,.dfc-cup-admin select{color:white;background:#173753;border:1px solid #8194a9;border-radius:8px;padding:8px;max-width:100%}
.dfc-cup-full{animation:dfcCupGlow 1.2s ease-in-out 3}.dfc-cup-overflow{animation:dfcCupPour .8s ease-out 3;transform-origin:center top}
@keyframes dfcCupGlow{50%{filter:drop-shadow(0 0 15px #ffdb67)}}@keyframes dfcCupPour{50%{opacity:.5;transform:translateY(8px)}}@media(prefers-reduced-motion:reduce){.dfc-cup-full,.dfc-cup-overflow{animation:none}}
`;document.head.append(style);
let overlay=null, panel=null, busy=false, lastFocus=null;
function trophy(progress,full){
 const n=Math.max(0,Math.min(10000,Number(progress)||0)),y=168-125*n/10000;
 const holder=el('div');holder.className=full?'dfc-cup-full':'';
 holder.innerHTML=`<svg viewBox="0 0 320 270" role="img" aria-label="Copa llena al ${Math.round(n/100)} por ciento"><defs><linearGradient id="dfcCupGold"><stop stop-color="#aa6815"/><stop offset=".3" stop-color="#fff2a2"/><stop offset=".6" stop-color="#dca334"/><stop offset="1" stop-color="#fff3ad"/></linearGradient><linearGradient id="dfcCupWater" x2="0" y2="1"><stop stop-color="#55efff"/><stop offset="1" stop-color="#1e57ee"/></linearGradient><clipPath id="dfcCupBowl"><path d="M100 43H220L212 114Q205 150 160 168Q115 150 108 114Z"/></clipPath></defs><path d="M98 55H65Q43 55 48 84Q54 123 115 132M222 55H255Q277 55 272 84Q266 123 205 132" fill="none" stroke="url(#dfcCupGold)" stroke-width="12" stroke-linecap="round"/><path d="M98 42H222L214 115Q208 152 160 172Q112 152 106 115Z" fill="#253d60" stroke="url(#dfcCupGold)" stroke-width="7"/><g clip-path="url(#dfcCupBowl)"><path d="M95 ${y}Q125 ${y-10} 160 ${y}T225 ${y}V180H95Z" fill="url(#dfcCupWater)"/><path d="M114 48L124 118" stroke="white" stroke-width="5" opacity=".2" stroke-linecap="round"/></g><rect x="94" y="33" width="132" height="12" rx="6" fill="url(#dfcCupGold)"/><path d="M150 167H170V207L196 220H124L150 207Z" fill="url(#dfcCupGold)"/><rect x="114" y="219" width="92" height="14" rx="4" fill="url(#dfcCupGold)"/><rect x="105" y="233" width="110" height="25" rx="5" fill="#26344c" stroke="#daa842" stroke-width="2"/><text x="160" y="249" font-size="10" fill="#ffe497" font-weight="bold" text-anchor="middle">FLASH COIN VIP</text><path d="M160 63L165 76L179 76L168 85L172 99L160 91L148 99L152 85L141 76L155 76Z" fill="#ffd777"/>${full?'<path class="dfc-cup-overflow" d="M99 37Q83 6 68 27M221 37Q237 6 252 27" fill="none" stroke="#52eaff" stroke-width="6" stroke-linecap="round"/>':''}</svg>`;
 return holder;
}
function close(){overlay?.remove();overlay=panel=null;lastFocus?.focus();lastFocus=null;}
async function open(){
 if(overlay)return;lastFocus=document.activeElement;overlay=el('div',null,'dfc-cup-overlay');panel=el('section',null,'dfc-cup-panel');
 panel.setAttribute('role','dialog');panel.setAttribute('aria-modal','true');panel.setAttribute('aria-label','Copa Flash Coin VIP');
 overlay.append(panel);document.body.append(overlay);await refresh();
}
async function refresh(){
 if(!panel)return;
 const current=panel;
 current.replaceChildren(btn('✕ Cerrar',close),el('h2','🏆 Copa Flash Coin'),el('p','Consultando progreso…'));
 try{
  const data=await rpc('dfc_cup_score_status');if(panel!==current)return;
  if(data.enabled===false){current.replaceChildren(btn('✕ Cerrar',close),el('h2','🏆 Copa Flash Coin'),el('p','La Copa estará disponible próximamente.'));return;}
  const pending=data.pending_rewards||[];const full=pending.length>0;
  current.replaceChildren(btn('✕ Cerrar',close),el('h2','🏆 Copa Flash Coin'),trophy(full?10000:data.progress,full),el('strong','VIP '+data.vip),el('p',fmt(data.progress)+' / '+fmt(data.target)+' puntos hacia la próxima copa'),el('p',fmt(data.completed_cups)+' copas completadas · '+fmt(data.total_points)+' puntos históricos'));
  const msg=el('p');msg.setAttribute('aria-live','polite');current.append(msg);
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
  if(Number(data.vip)===10){const box=el('div',null,'dfc-cup-reward');box.append(el('h3','👑 Beneficio VIP 10'));
   if(data.vip_bonus_claimable){let request=null;const b=btn((data.vip_currency==='fc_chest'?'🎁 ':data.vip_currency==='fc'?'⚡ ':'💎 ')+'Reclamar '+rewardLabel(data.vip_bonus,data.vip_currency),()=>{if(!request)request=crypto.randomUUID();return claim('dfc_cup_claim_vip',{p_request:request},b)});box.append(b);}
   else box.append(el('p',data.vip_bonus_enabled&&data.vip_bonus_due?'Disponible: '+new Date(data.vip_bonus_due).toLocaleString('es-DO',{timeZone:'America/Santo_Domingo'}):'Bonificación temporalmente desactivada.'));
   current.append(box);
  }
 }catch(err){if(panel===current)current.append(el('p','No se pudo consultar: '+err.message),btn('Reintentar',refresh));}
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
  host.replaceChildren(el('h3','🏆 Copa Flash Coin VIP'),form);
 }catch(err){host.textContent='Configuración no disponible: '+err.message;}
}
let cupSnapshot=null,cupUid='',scoreBusy=false,scoreNext=0,scoreEpoch=0,authClient=null,lastTotal=null,wasTable=false;
const put=(node,value)=>{if(node&&node.textContent!==value)node.textContent=value;};
function tableActive(){return !!document.getElementById('dominoTablePanel')?.classList.contains('active')&&!window.dominoSpectatorMode;}
function syncAvatar(button){
 const avatar=button.querySelector('.dfc-cup-avatar');const photo=document.querySelector('#dfc161Avatar img');const url=photo?.getAttribute('src')||'';
 if(!avatar)return;
 const present=avatar.querySelector('img');
 if(url){if(present?.getAttribute('src')!==url){const img=el('img');img.src=url;img.alt='';avatar.replaceChildren(img);}}
 else if(present||!avatar.textContent)avatar.replaceChildren(document.createTextNode('♙'));
}
function attach(){
 const home=document.getElementById('dfc39-home');let b=document.getElementById('dfc-cup-entry');
 if(home&&!b){
  b=btn('',open);b.id='dfc-cup-entry';b.hidden=true;
  const avatar=el('span','♙','dfc-cup-avatar');avatar.setAttribute('aria-hidden','true');
  const copy=el('span',null,'dfc-cup-home-copy');copy.append(el('span','Copa Flash Coin','dfc-cup-home-name'),el('strong','Consultando…','dfc-cup-home-total'),el('small','','dfc-cup-home-progress'));
  b.append(avatar,copy);const title=home.querySelector('h1');if(title)title.after(b);else home.prepend(b);
 }
 const stage=document.getElementById('dominoStage');
 // Reuse the existing table control strip, never paint another overlay over the tiles.
 const controls=stage?.querySelector('.domino-live-top-controls');
 let meter=document.getElementById('dfc-cup-table-counter');
 if(controls&&!meter){meter=btn('🏆 — pts',open);meter.id='dfc-cup-table-counter';meter.hidden=true;controls.append(meter);}
 if(b){
  const ready=!!cupSnapshot&&cupSnapshot.enabled!==false&&!!cupUid;
  b.hidden=!ready;
  if(ready){syncAvatar(b);put(b.querySelector('.dfc-cup-home-name'),(document.getElementById('dfc161Name')?.textContent?.trim()||'Mi perfil')+' · Copa VIP '+cupSnapshot.vip);
   put(b.querySelector('.dfc-cup-home-total'),'🏆 '+fmt(cupSnapshot.total_points)+' puntos acumulados');
   put(b.querySelector('.dfc-cup-home-progress'),fmt(cupSnapshot.progress)+' / '+fmt(cupSnapshot.target)+' para la próxima copa');
   b.setAttribute('aria-label','Abrir Copa Flash Coin, '+fmt(cupSnapshot.total_points)+' puntos acumulados, VIP '+cupSnapshot.vip);
  }
 }
 if(meter){
  if(controls&&meter.parentElement!==controls)controls.append(meter);
  const ready=tableActive()&&!!cupSnapshot&&cupSnapshot.enabled!==false&&!!cupUid;
  meter.hidden=!ready;
  if(ready){const label='🏆 '+fmt(cupSnapshot.total_points)+' pts';put(meter,label);
   meter.title='Copa VIP '+cupSnapshot.vip+' · '+fmt(cupSnapshot.progress)+' / '+fmt(cupSnapshot.target)+' hacia la próxima copa';
   meter.setAttribute('aria-label',label+' acumulados en la copa; abrir progreso');
  }
 }
}
function clearScore(){
 cupSnapshot=null;cupUid='';lastTotal=null;scoreNext=0;scoreEpoch++;attach();
}
function bindAuth(c){
 if(c===authClient)return;authClient=c;
 c.auth?.onAuthStateChange?.((event,session)=>{
  const uid=String(session?.user?.id||'');
  if(uid!==cupUid){clearScore();if(overlay)close();}
  if(uid)setTimeout(()=>syncScore(true),0);
 });
}
async function syncScore(force=false){
 if(document.hidden||scoreBusy||(!force&&Date.now()<scoreNext))return;
 const c=db();if(!c){clearScore();return;}bindAuth(c);scoreBusy=true;
 try{
   const {data:auth,error:authError}=await c.auth.getSession();const uid=String(auth?.session?.user?.id||'');
   if(authError||!uid){clearScore();return;}
   if(uid!==cupUid){clearScore();cupUid=uid;}
   const epoch=scoreEpoch;
   const {data,error}=await c.rpc('dfc_cup_score_status');
   if(epoch!==scoreEpoch||cupUid!==uid)return;
   if(error||!data){cupSnapshot=null;attach();return;}
   const changed=lastTotal!==null&&Number(data.total_points)>lastTotal;
   cupSnapshot=data;lastTotal=Number(data.total_points)||0;attach();
   if(changed){const meter=document.getElementById('dfc-cup-table-counter');if(meter&&!meter.hidden){meter.classList.remove('dfc-cup-increase');void meter.offsetWidth;meter.classList.add('dfc-cup-increase');}}
 }catch(error){cupSnapshot=null;attach();}
 finally{scoreBusy=false;scoreNext=Date.now()+(tableActive()?3000:12000);}
}
window.dfcCupVIP=Object.freeze({open,renderAdmin,refreshScore:()=>syncScore(true)});
attach();const observer=new MutationObserver(attach);observer.observe(document.body,{childList:true,subtree:true});
setInterval(()=>{const inTable=tableActive();if(inTable!==wasTable){wasTable=inTable;scoreNext=0;}attach();void syncScore();},1000);
document.addEventListener('visibilitychange',()=>{if(!document.hidden)void syncScore(true);});
document.addEventListener('dfc:giftStateChanged',()=>void syncScore(true));
document.addEventListener('keydown',event=>{if(event.key==='Escape'&&overlay)close();});
void syncScore(true);
})();