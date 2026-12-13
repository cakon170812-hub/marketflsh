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
function homeTrophy(){
 const icon=el('span',null,'dfc-cup-glass');icon.setAttribute('aria-hidden','true');
 icon.innerHTML='<svg viewBox="0 0 60 64" width="100%" height="100%" xmlns="http://www.w3.org/2000/svg"><defs><linearGradient id="dfcHomeCupGold" x2="1" y2="1"><stop stop-color="#fff9c6"/><stop offset=".43" stop-color="#d89827"/><stop offset=".74" stop-color="#ffec9c"/><stop offset="1" stop-color="#92550f"/></linearGradient><linearGradient id="dfcHomeCupGlass"><stop stop-color="#e4faff" stop-opacity=".5"/><stop offset=".48" stop-color="#b5eaff" stop-opacity=".07"/><stop offset="1" stop-color="#98c5ff" stop-opacity=".3"/></linearGradient><linearGradient id="dfcHomeCupWater" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#7df6ff"/><stop offset=".45" stop-color="#23a8f5"/><stop offset="1" stop-color="#1854d3"/></linearGradient><clipPath id="dfcHomeCupBowl"><path d="M15 8H45L42 25Q39 37 30 43Q21 37 18 25Z"/></clipPath></defs><path d="M15 12H7Q2 12 4 21Q7 30 20 32M45 12H53Q58 12 56 21Q53 30 40 32" fill="none" stroke="url(#dfcHomeCupGold)" stroke-width="3" stroke-linecap="round"/><path d="M15 8H45L42 25Q39 37 30 43Q21 37 18 25Z" fill="url(#dfcHomeCupGlass)" stroke="url(#dfcHomeCupGold)" stroke-width="2"/><g clip-path="url(#dfcHomeCupBowl)"><rect class="dfc-cup-liquid" x="12" y="8" width="36" height="35" fill="url(#dfcHomeCupWater)"/><path d="M20 12L23 28" stroke="#fff" stroke-opacity=".6" stroke-width="2" stroke-linecap="round"/></g><path d="M14 7H46M30 43V54M21 57H39" fill="none" stroke="url(#dfcHomeCupGold)" stroke-width="4" stroke-linecap="round"/><rect x="18" y="58" width="24" height="3" rx="1.5" fill="url(#dfcHomeCupGold)"/></svg>';
 return icon;
}
function syncHomeTrophy(button,snapshot){
 const icon=button.querySelector('.dfc-cup-glass');if(!icon)return;
 const target=Number(snapshot?.target),progress=Number(snapshot?.progress);
 const fraction=target>0&&Number.isFinite(progress)?Math.max(0,Math.min(1,progress/target)):0;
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
 const original=document.querySelector('#dfc-z9-open .dfc-z9-jar');
 if(jar&&original&&!jar.querySelector('.dfc-z9-jar[data-cup-mirror]')){
  const clone=original.cloneNode(true);clone.removeAttribute('id');clone.querySelectorAll('[id]').forEach(n=>n.removeAttribute('id'));clone.dataset.cupMirror='1';clone.setAttribute('aria-hidden','true');
  jar.querySelector('.dfc-z9-jar')?.replaceWith(clone);
 }
 const liquid=jar?.querySelector('.dfc-z9-gem-liquid');const percent=cupUid?Math.max(0,Math.min(100,parseFloat(source?.style.height)||0)):0;
 if(liquid){const height=percent+'%';if(liquid.style.height!==height)liquid.style.height=height;liquid.dataset.debt=cupUid?(source?.dataset.debt||'0'):'0';liquid.dataset.positive=String(percent>0);}
 if(jar){const amount=cupUid&&value?value.textContent.trim():'—';put(jar.querySelector('.dfc-cup-marker-value'),amount);
  put(jar.querySelector('.dfc-cup-marker-detail'),cupUid&&source?(source.dataset.debt==='1'?'Deuda · ':'')+percent.toLocaleString('es-DO',{maximumFractionDigits:3})+' %':'—');
  jar.setAttribute('aria-label','Abrir tarro de diamantes · '+amount);
 }
 const fc=strip.querySelector('[data-kind="fc"]');const balance=document.getElementById('balanceTop');
 if(fc){const amount=cupUid&&balance?balance.textContent.trim():'—';put(fc.querySelector('.dfc-cup-marker-value'),amount.replace(/\s*FC\s*$/i,''));put(fc.querySelector('.dfc-cup-marker-detail'),'Saldo Flash Coin');fc.setAttribute('aria-label','Abrir cartera Flash Coin · '+amount);}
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
  strip.hidden=home.hidden;syncHeaderAssets(strip);
 }
 const stage=document.getElementById('dominoStage');
 // Reuse the existing table control strip, never paint another overlay over the tiles.
 const controls=stage?.querySelector('.domino-live-top-controls');
 let meter=document.getElementById('dfc-cup-table-counter');
 if(controls&&!meter){meter=btn('🏆 — pts',open);meter.id='dfc-cup-table-counter';meter.hidden=true;controls.append(meter);}
 if(b){
  const ready=!!cupSnapshot&&cupSnapshot.enabled!==false&&!!cupUid;
  b.hidden=false;b.disabled=!cupUid;
  if(ready){syncHomeTrophy(b,cupSnapshot);put(b.querySelector('.dfc-cup-home-name'),'Copa VIP '+cupSnapshot.vip);
   put(b.querySelector('.dfc-cup-home-total'),fmt(cupSnapshot.total_points)+' pts');
   put(b.querySelector('.dfc-cup-home-progress'),fmt(cupSnapshot.progress)+' / '+fmt(cupSnapshot.target));
   b.setAttribute('aria-label','Abrir Copa Flash Coin, '+fmt(cupSnapshot.total_points)+' puntos acumulados, VIP '+cupSnapshot.vip);
  }else{put(b.querySelector('.dfc-cup-home-name'),'Puntos Copa');put(b.querySelector('.dfc-cup-home-total'),'— pts');put(b.querySelector('.dfc-cup-home-progress'),cupSnapshot?.enabled===false?'Próximamente':'Consultando');syncHomeTrophy(b,null);}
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