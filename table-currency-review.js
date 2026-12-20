/* Server integration not enabled. Do not remove the compile-time review guard until real contract verification. */
(()=>{
'use strict';
const REVIEW_BUILD=false;
if(!REVIEW_BUILD)return;
const provider=window.__DFC_REVIEW_CURRENCY_PROVIDER__;
if(location.hostname!=='127.0.0.1'||provider?.protocol!=='dfc-regular-currency/v1'||provider?.isolated!==true||typeof provider.lookup!=='function')return;
const modes=['free','fc','diamonds','both'],keys=['fc','diamonds'],terms={fc:'Flashcoin',diamonds:'Diamantes'};
const units={fc:'FC',diamonds:'diamantes'};
const enabled=mode=>mode==='both'?keys:keys.filter(k=>mode===k);
const parse=(value,k)=>{
 if(typeof value!=='string'||!/^\d{1,14}(?:\.\d{1,3})?$/.test(value))return null;
 const [whole,fraction='']=value.split('.');return BigInt(whole)*1000n+BigInt(fraction.padEnd(3,'0'));
};
const format=(n,k)=>{
 const whole=n/1000n, decimal=(n%1000n).toString().padStart(3,'0').replace(/0+$/,'');return whole.toString()+(decimal?'.'+decimal:'');
};
const make=(tag,text,parent)=>{
 const e=document.createElement(tag);if(text)e.textContent=text;if(parent)parent.append(e);return e;
};
const style=make('style','',document.head);
style.textContent='.dfc-currency-review{max-width:min(35rem,90vw);max-height:80vh;overflow:auto;background:#122349;color:#fff;border:1px solid #8fb1dc;border-radius:12px;padding:1rem}.dfc-currency-review::backdrop{background:#000b}.dfc-currency-review button,.dfc-currency-review select,.dfc-currency-review input{font:inherit;min-height:44px;margin:.25rem;color:#fff;background:#234370;border:1px solid #a6b5cf;border-radius:5px}.dfc-currency-review section{padding:.5rem;margin:.35rem 0;border-radius:7px;border:1px solid #a89ac6}.dfc-currency-review section[data-currency=fc]{color:#ffe3a0;border-color:#baa574}.dfc-currency-review section[data-currency=diamonds]{color:#cdf5ff;border-color:#8bc0df}.dfc-currency-review label{display:block}.dfc-currency-review [hidden]{display:none!important}';
let dialog=null;
function modal(title){
 dialog?.remove();
 const node=make('dialog','',document.body);dialog=node;node.className='dfc-currency-review';node.setAttribute('data-dfc-currency-exact','');
 make('h2',title,node);make('p','Entorno de revisión: no se moverán saldos.',node);
 node.addEventListener('close',()=>{node.remove();if(dialog===node)dialog=null;});
 return node;
}
function control(parent,label,callback){
 const b=make('button',label,parent);b.type='button';b.addEventListener('click',callback);return b;
}
function id(ctx){
 if(!ctx||!['gane','pintintin','individual','unidos'].includes(ctx.rules))return null;
 const points=ctx.rules==='individual'||ctx.rules==='unidos';
 const config=points?String(ctx.config??'').toLowerCase():Number(ctx.config),table=ctx.table==null?0:Number(ctx.table);
 const okConfig=points?/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/.test(config):Number.isSafeInteger(config)&&config>0;
 return okConfig&&Number.isSafeInteger(table)&&table>=0?{config,table,rules:ctx.rules}:null;
}
function supports(ctx,act){
 try{return provider.lookup(ctx,act)===true;}catch(_){return false;}
}
function validQuote(q,ctx){
 return q?.protocol===provider.protocol&&q.config===ctx.config&&q.table===ctx.table&&q.rules===ctx.rules&&modes.includes(q.mode)&&typeof q.revision==='string'&&q.revision.length>0&&q.revision.length<200;
}
async function beginJoin(raw){
 const ctx=id(raw);if(!ctx?.table||!supports(ctx,'join'))return false;
 const node=modal('Confirmar y sentarme');const status=make('p','Consultando importes…',node);status.setAttribute('role','status');
 control(node,'Salir',()=>node.close());node.showModal();
 try{
  const q=await provider.quote(ctx);if(dialog!==node||!node.open)return true;
  if(!validQuote(q,ctx)||q.joinable!==true)throw Error('Esta mesa no tiene una cotización válida.');
  const inputs={}, totals={}, limits={};
  if(q.mode==='free')make('p','Entrada gratis',node);
  for(const k of enabled(q.mode)){
   const coin=q.amounts?.[k];
   const [entry,min,wallet]=[parse(coin?.entry,k),parse(coin?.min_balance,k),parse(coin?.wallet,k)];
   if([entry,min,wallet].includes(null))throw Error('Importes no disponibles.');
   limits[k]={entry,min,wallet};
   const card=make('section','',node);card.dataset.currency=k;
   make('h3',terms[k],card);
   if(q.buyin_kind==='regular'){
    const stake=parse(coin?.hand_stake,k);if(stake===null)throw Error('No se pudo leer el aporte por mano.');
    make('p','Aporte por mano: '+format(stake,k)+' '+units[k],card);
   }else make('p','Aporte al bote: '+format(entry,k)+' '+units[k],card);
   make('p','Saldo principal: '+format(wallet,k)+' '+units[k],card);
   const pot=parse(q.pot?.[k],k);make('p',pot===null?'Bote de la partida: sin dato':'Bote de la partida: '+format(pot,k)+' '+units[k],card);
   const label=make('label','Saldo que quieres llevar a la mesa ('+units[k]+')',card);
   const input=make('input','',label);input.inputMode='decimal';input.value=format(min,k);inputs[k]=input;
   totals[k]=make('p','',card);
  }
  let submitting=false;
  const button=control(node,'Confirmar entrada simulada',async()=>{
   if(submitting)return;
   const funds=scan();if(!funds)return;
   submitting=true;button.disabled=true;
   try{
    const request=crypto.randomUUID();
    const result=await provider.confirm({context:ctx,revision:q.revision,mode:q.mode,request,funds});
    if(dialog!==node||!node.open)return;
    if(result?.simulated!==true||result?.accepted!==true)throw Error('La mesa cambió o falta saldo; no se hizo ningún cobro.');
    status.textContent='Confirmación simulada. No hay cobro ni asiento real.';
   }catch(_){if(dialog===node)status.textContent='No se confirmó. Reabre la mesa para obtener los importes actuales.';}
  });
  function scan(){
   let ok=true;const funds={};
   for(const k of Object.keys(inputs)){
    const n=parse(inputs[k].value,k),{entry,min,wallet}=limits[k];
    const total=n===null?null:n+entry;
    totals[k].textContent=total===null?'Revisa el importe':'Total: '+format(total,k)+' '+units[k];
    if(n===null||n<min||total>wallet){ok=false;continue;}
    funds[k]=format(n,k);
   }
   button.disabled=submitting||!ok;
   if(!submitting)status.textContent=ok?(q.mode==='both'?'Los dos importes se confirmarían juntos.':'Revisa el importe antes de confirmar.'):'Importe o saldo insuficiente. No se confirma ninguna moneda.';
   return ok?funds:null;
  }
  for(const input of Object.values(inputs))input.addEventListener('input',scan);
  scan();
 }catch(_){if(dialog===node)status.textContent='Entrada temporalmente no disponible. No se hizo ningún cobro.';}
 return true;
}
function attachAdmin(host,raw){
 const ctx=id(raw);
 if(!ctx||!host?.isConnected||host.querySelector('[data-currency-review-admin]')||!supports(ctx,'admin'))return;
 try{if(typeof me==='undefined'||me?.role!=='leader')return;}catch(_){return;}
 const trigger=control(host,'Moneda de mesa · revisión',async()=>{
  if(typeof me==='undefined'||me?.role!=='leader'||!supports(ctx,'admin'))return;
  const node=modal('Configurar moneda');const status=make('p','Consultando disponibilidad…',node);status.setAttribute('role','status');control(node,'Salir',()=>node.close());node.showModal();
  try{
   const q=await provider.admin(ctx);if(dialog!==node||!node.open)return;
   if(!validQuote(q,ctx))throw Error();
   if(q.canEdit!==true){status.textContent='El cambio requiere una mesa vacía, sin partida activa ni bote pendiente.';return;}
   const select=make('select','',make('label','Moneda de la mesa',node));
   for(const [i,label] of ['Gratis','Solo Flashcoin','Solo diamantes','Ambas monedas'].entries()){const o=make('option',label,select);o.value=modes[i];}
   select.value=q.mode;
   const inputs={};
   for(const k of keys){
    const section=make('section','',node);section.dataset.currency=k;
    make('h3',terms[k],section);
    const entry=make('input','',make('label','Aporte al bote',section)),pass=make('input','',make('label','Costo por pase',section));
    entry.inputMode=pass.inputMode='decimal';
    entry.value=q.amounts?.[k]?.entry??'';pass.value=q.amounts?.[k]?.pass??'';inputs[k]={section,entry,pass};
   }
   let pending=false;
   const save=control(node,'Guardar configuración simulada',async()=>{
    if(pending||typeof me==='undefined'||me?.role!=='leader')return;
    const amounts={};for(const k of enabled(select.value)){
     const entry=parse(inputs[k].entry.value,k),pass=parse(inputs[k].pass.value,k);
     if(entry===null||pass===null){status.textContent='Revisa los importes.';return;}
     amounts[k]={entry:format(entry,k),pass:format(pass,k)};
    }
    pending=true;save.disabled=true;
    try{
     const r=await provider.save({context:ctx,revision:q.revision,mode:select.value,amounts});
     if(dialog!==node)return;
     status.textContent=r?.simulated===true&&r?.accepted===true?'Configuración simulada. No se cambió la mesa real.':'La mesa cambió; cierra y vuelve a abrir.';
    }catch(_){if(dialog===node)status.textContent='No se guardó ningún cambio.';}
   });
   const render=()=>{for(const k of keys){inputs[k].section.hidden=!enabled(select.value).includes(k);}status.textContent='Las reglas de juego no se cambian.';};
   select.addEventListener('change',render);render();
  }catch(_){if(dialog===node)status.textContent='Configuración temporalmente no disponible.';}
 });
 trigger.setAttribute('data-currency-review-admin','');
}
window.dfcReviewTableCurrency=Object.freeze({beginJoin,attachAdmin});
})();
