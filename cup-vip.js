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
#dfc-cup-entry{margin:8px auto;display:block;color:#fff3bd;background:linear-gradient(125deg,#754609,#bd8a26,#50300a);border:1px solid #ffcf55;border-radius:14px;padding:9px 16px;font-weight:800}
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
function attach(){const home=document.getElementById('dfc39-home');if(!home||document.getElementById('dfc-cup-entry'))return;const b=btn('🏆 Copa Flash Coin VIP',open);b.id='dfc-cup-entry';const title=home.querySelector('h1');if(title)title.after(b);else home.prepend(b);}
window.dfcCupVIP=Object.freeze({open,renderAdmin});
attach();const observer=new MutationObserver(attach);observer.observe(document.body,{childList:true,subtree:true});document.addEventListener('keydown',event=>{if(event.key==='Escape'&&overlay)close();});
})();