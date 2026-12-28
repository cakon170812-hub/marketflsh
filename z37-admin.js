/* Z37 Panel administrativo.
 * Permisos validados por Supabase / dfc_z37_is_admin.
 */
(()=>{'use strict';if(window.dfcZ37Admin)return;
 const esc=v=>String(v??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
 const db=()=>[window.sb,window.dfcSupabase,window.supabaseClient,window.rfSupabase].find(x=>x&&x.rpc&&x.auth?.getSession);
 let view=null,verification=null,activeTab='',tabEpoch=0,preferredVip='';
 let lastAdminCheck=0;
 async function rpc(name,args={}){const c=db();if(!c)throw Error('Supabase no conectado');const {data,error}=await c.rpc(name,args);if(error)throw Error(error.message||'Error de servidor');return data;}
 function e(tag,props={},text=''){const x=document.createElement(tag);Object.entries(props).forEach(([a,v])=>x.setAttribute(a,v));if(text)x.textContent=text;return x;}
 async function verify(){
  if(!verification)verification=rpc('dfc_z37_is_admin').then(result=>result===true).catch(()=>false).finally(()=>{verification=null});
  return verification;
 }
 function setupBotHub(){
  const panel=document.getElementById('mfBots17Panel'),nav=panel?.querySelector('.mf192-nav');
  if(!nav||nav.querySelector('#z37-bot-tournament-entry'))return;
  for(const [id,label,tab] of [['z37-bot-tournament-entry','🏆 Bots de torneo ›','tournament-bots'],['z37-bot-wallet-entry','💎 Carteras y envíos ›','bot-wallets']]){
   const btn=e('button',{type:'button',id,class:'mf192-navbtn'},label);btn.onclick=()=>open(tab);nav.prepend(btn);
  }
  const entry=panel.querySelector('#mfPointsBotRecharge');if(entry){entry.textContent='💎 Recargar diamantes BOTS';entry.addEventListener('click',event=>{event.stopImmediatePropagation();void open('bot-wallets');},true);}
 }
 function setup(){
  setupBotHub();
  const parent=document.querySelector('#leaderPanel > .panel');
  if(!parent)return;
  let b=document.getElementById('dfc-z37-admin-entry');
  if(!b){
   b=e('button',{id:'dfc-z37-admin-entry',type:'button',style:'background:#1b4268;color:#fff;border:2px solid #dbc37d;border-radius:12px;padding:9px 12px;font:700 12px system-ui'},'🏆 Control Z37: Torneos y Puntos');
   b.hidden=true;b.addEventListener('click',()=>open('tournaments'));
   (parent.querySelector('.mf-admin-grid')||parent).append(b);
  }
  if(!parent.closest('#leaderPanel.active')){lastAdminCheck=0;return;}
  if(Date.now()-lastAdminCheck<30000)return;
  lastAdminCheck=Date.now();verify().then(ok=>{if(b.isConnected&&b.hidden===ok)b.hidden=!ok;});
 }
 function close(){tabEpoch++;activeTab='';preferredVip='';view?.remove();view=null;const b=document.getElementById('dfc-z37-admin-entry');if(b)b.hidden=false;}
 async function open(section){
  if(!document.querySelector('#leaderPanel.active,#mfAdmin16_domino.active,#mfBots17Panel.active'))return;
  if(!await verify()){window.alert('No se pudo confirmar el acceso a la administración Z37.');return;}
  close();view=e('div',{id:'dfc-z37-admin-panel',style:'position:fixed;inset:0;background:#09192f;color:#fff;z-index:2147483651;overflow-x:hidden;overflow-y:auto;overscroll-behavior-y:contain;touch-action:pan-y;padding:clamp(12px,3vw,24px);font:14px system-ui'});
  view.addEventListener('touchmove',event=>event.stopPropagation(),{passive:true});
  view.innerHTML='<header style="display:flex;flex-wrap:wrap;justify-content:space-between;align-items:center;gap:10px"><span class="dfc39-art dfc39-brand" aria-hidden="true"></span><h2>Administrador</h2><button type="button" id="z37-admin-exit">✕ Salir</button></header><div style="display:flex;gap:10px;flex-wrap:wrap" id="z37-admin-tabs"></div><div id="z37-admin-body"></div><p style="font-size:12px;color:#acc0d7">Las mesas habilitadas aparecen en su modalidad. Guarda los cambios y usa el botón exclusivo para habilitar, deshabilitar o archivar.</p>';
  document.body.append(view);
  view.querySelector('#z37-admin-exit').onclick=close;
  const orbit=e('button',{type:'button',style:'background:#381c62;color:#ffe6a8;border:1px solid #d4a74a;border-radius:12px;padding:10px'},'Diseño de la esfera');
  orbit.onclick=()=>{const settings=document.getElementById('dfcOrbitSettings');if(settings)settings.click();else alert('La configuración de esferas todavía no está disponible.')};
  view.querySelector('header').append(orbit);
  const tabs=view.querySelector('#z37-admin-tabs');
  function selectTab(id){
   if(activeTab===id&&!preferredVip)return;
   for(const button of tabs.children){const pressed=String(button.dataset.tab===id);if(button.getAttribute('aria-pressed')!==pressed)button.setAttribute('aria-pressed',pressed);}
   return render(id);
  }
  [['points','⚄ Mesas'],['tournaments','🏆 Torneos'],['updates','↻ Actualizaciones'],['funds','💰 Premios y fondos'],['cup','🏆 Copa VIP'],['vip-rules','Metas VIP por mesa'],['diamond-pass','Pases por diamantes'],['tournament-bots','Bots de torneo'],['bot-wallets','Carteras BOTS'],['cards','🎁 Tarjetas'],['status','▤ Supervisión']].forEach(([id,name])=>{
   const button=e('button',{type:'button','data-tab':id,'aria-pressed':'false'},name);
   button.style.cssText='background:#1e486d;color:white;border:1px solid #81a1c5;border-radius:10px;padding:9px 12px';
   button.onclick=()=>selectTab(id);
   tabs.append(button);
  });
  selectTab(['points','tournament-bots','bot-wallets'].includes(section)?section:'tournaments');
 }
 function field(k,label,type='number',val='',other=''){
  return '<label style="display:flex;flex-direction:column;gap:4px;min-width:145px;flex:1 1 160px">'+esc(label)+'<input name="'+esc(k)+'" type="'+type+'" value="'+esc(val)+'" '+other+' style="padding:10px;border-radius:8px;color:#fff;background:#132d49;border:1px solid #8194a9"></label>'
 }
 function sel(k,label,values){
  return '<label style="display:flex;flex-direction:column;min-width:160px;flex:1 1 160px">'+esc(label)+'<select name="'+esc(k)+'" style="padding:10px;border-radius:8px;background:#173753;color:white">'+values.map(x=>'<option value="'+esc(x[0])+'">'+esc(x[1])+'</option>').join('')+'</select></label>'
 }
 function wrap(html){const el=e('div');el.innerHTML=html;el.style.cssText='max-width:1100px;margin:10px auto;display:flex;flex-wrap:wrap;gap:10px';return el}
 const formStyle='width:100%;display:flex;flex-wrap:wrap;gap:10px;border:1px solid #54728e;border-radius:14px;padding:15px';
 // One field per winning position; the hidden CSV is only a compatibility
 // serialization for the existing form/RPC. Never require comma entry.
 function prizePositionList(host,hidden,numberOfPlaces,getAdmin){
   const fields=e('div',{style:'display:grid;grid-template-columns:repeat(auto-fit,minmax(130px,1fr));gap:8px'});
   const heading=e('h4',{},'Reparto por puesto');
   const summary=e('p',{'aria-live':'polite',style:'font-weight:700'});
   const equal=e('button',{type:'button'},'Repartir por igual');
   host.style.cssText+=';width:100%;padding:10px;border:1px solid #54728e;border-radius:10px';
   host.replaceChildren(heading,fields,equal,summary);
   let inputs=[];
   function sync(){
     const values=inputs.map(x=>x.value.trim()===''?'':x.value);
     hidden.value=values.join(',');
     const sum=values.reduce((n,v)=>n+(Number(v)||0),0)+getAdmin();
     const units=Math.round(sum*1000);
     const valid=values.every(v=>v!==''&&Number(v)>=0.001&&Number(v)<=100)&&Math.abs(sum-100)<0.0000001;
     summary.textContent='Premios + Administración: '+(units/1000).toLocaleString('es-DO',{maximumFractionDigits:3})+' %'+(valid?' · Correcto':' · Debe sumar 100%');
     summary.style.color=valid?'#96f0aa':'#ffbf9a';
   }
   function rebuild(n,values=hidden.value.split(',')){
     n=Math.max(1,Math.min(10,Number(n)||1));fields.replaceChildren();inputs=[];
     for(let i=0;i<n;i++){
       const label=e('label',{style:'display:flex;flex-direction:column;gap:4px'},(i+1)+'.º lugar (%)');
       const input=e('input',{type:'number',min:'.001',max:'100',step:'.001',required:'',style:'padding:9px;border-radius:8px;background:#132d49;color:white;border:1px solid #8194a9'});
       input.value=values[i]??'';input.addEventListener('input',sync);
       label.append(input);fields.append(label);inputs.push(input);
     }
     sync();
   }
   equal.onclick=()=>{
     const available=Math.round((100-getAdmin())*1000);
     if(available<inputs.length){summary.textContent='La comisión no deja un porcentaje positivo para cada puesto.';return;}
     const quotient=Math.floor(available/inputs.length),remainder=available%inputs.length;
     inputs.forEach((x,i)=>{x.value=String((quotient+(i<remainder?1:0))/1000);});sync();
   };
   rebuild(numberOfPlaces);
   return {sync,rebuild};
 }
 function formValues(f){return Object.fromEntries(new FormData(f).entries())}
 const actionFeedback=(kind,message)=>{if(!view?.isConnected)window.dfcTableAdminFeedback?.(kind,message);};
 function goVip(eventId){preferredVip='tournament:'+eventId;view?.querySelector('[data-tab="vip-rules"]')?.click();}
 function preserveScroll(host){const container=host.closest('#dfc-z37-admin-panel');const top=container?.scrollTop||0;return ()=>{if(container?.isConnected)container.scrollTop=top;};}
 function saveHandler(f,rpcName,map,onSaved){
   let saving=false;
   f.addEventListener('submit',async ev=>{
    ev.preventDefault();if(saving)return;
    const status=f.querySelector('[data-status]');
    const buttons=Array.from(f.querySelectorAll('[type=submit]:not(:disabled)'));
    saving=true;buttons.forEach(button=>{button.disabled=true});status.textContent='Guardando...';
    let confirmed=false;
    try{
      const payload=map(formValues(f),ev.submitter);
      const id=await rpc(rpcName,{p_input:payload});
      if(!id)throw Error('El servidor no confirmó el cambio');
      confirmed=true;
      actionFeedback('saved',['dfc_web_admin_save_tournament_copa','dfc_web_admin_save_tournament_template_r23'].includes(rpcName)?'Torneo guardado.':'Mesa guardada.');
      const restore=preserveScroll(f);if(onSaved)await onSaved(id,status,payload);else status.textContent='Borrador guardado correctamente.';restore();
    }catch(err){
      status.textContent=(confirmed?'Guardado. No se pudo actualizar el listado: ':'No se guardó: ')+err.message;
      if(!confirmed)actionFeedback('error',status.textContent);
    }
    finally{saving=false;buttons.forEach(button=>{button.disabled=button.hidden});}
   });
 }
 async function renderPoints(host){
   const section=e('section',{'aria-label':'Configuración de mesas por puntos'});
   const list=e('div');
   list.style.cssText='display:flex;flex-wrap:wrap;gap:8px;margin:12px 0';
   const picker=e('select',{'aria-label':'Seleccionar mesa por puntos'});
   const remove=e('button',{type:'button',style:'background:#942536;color:white'},'Eliminar mesa guardada');
   const toggle=e('button',{type:'button'},'Habilitar mesa');toggle.hidden=true;remove.hidden=true;
   const formHost=e('div');
   const notice=e('p',{'aria-live':'polite'});
   const generated=e('section',{'aria-label':'Mesas generadas'});
   section.append(e('h3',{},'Mesas por puntos'),list,notice,formHost,generated);
   host.replaceChildren(section);
   let selected=null;

   function showForm(table){
     selected=table?.id||null;
     picker.value=selected||'';
     remove.hidden=!table;toggle.hidden=!table;
     if(table){toggle.setAttribute('role','switch');toggle.setAttribute('aria-label','Mesa visible para usuarios');toggle.setAttribute('aria-checked',String(!!table.enabled));toggle.classList.add('dfc-public-switch');toggle.textContent=table.enabled?'Visible para usuarios':'Oculta para usuarios';toggle.style.background=table.enabled?'#087653':'#465368';toggle.style.color='white';toggle.onclick=async()=>{if(toggle.disabled||!confirm((table.enabled?'¿Deshabilitar':'¿Habilitar')+' «'+table.name+'»? Los cambios sin guardar no se aplicarán.'))return;toggle.disabled=remove.disabled=true;try{const ok=await rpc('dfc_z405_admin_points_control',{p_config:table.id,p_action:table.enabled?'disable':'enable'});if(ok!==true)throw Error('No se confirmó');notice.textContent=table.enabled?'Mesa deshabilitada.':'Mesa habilitada y visible.';await loadTables(table.id);}catch(error){notice.textContent='No se aplicó: '+error.message;}finally{toggle.disabled=remove.disabled=false;}};}
     remove.onclick=async()=>{
       if(!window.confirm('¿Borrar «'+table.name+'» de Mesas guardadas?'))return;
       remove.disabled=true;
       try{
         const result=await rpc('dfc_z405_admin_points_control',{p_config:table.id,p_action:'archive'});
         if(result!==true)throw Error('El servidor no confirmó el borrado');
         actionFeedback('removed','Mesa retirada del listado.');
         if(!section.isConnected)return;
         notice.textContent='Mesa retirada del listado.';
         if(selected===table.id)selected=null;
         await loadTables();
       }catch(error){
         const message='No se pudo retirar la mesa: '+error.message;
         actionFeedback('error',message);
         if(section.isConnected)notice.textContent=message;
       }finally{remove.disabled=false;}
     };
     const form=e('form',{style:formStyle});
     form.innerHTML='<h3 style="width:100%">'+(table?'Editar mesa por puntos':'Crear mesa por puntos')+'</h3>'+
       field('name','Nombre','text',table?.name??'','required maxlength="160"')+
       sel('players','Cupo máximo',[['2','2 jugadores'],['3','3 jugadores'],['4','4 jugadores']])+
       '<fieldset style="width:100%;box-sizing:border-box;border:1px solid #54728e;border-radius:12px;padding:10px;margin:0"><legend style="font-weight:800">Modalidad de puntuación</legend><label style="display:flex;align-items:center;justify-content:center;gap:10px;flex-wrap:wrap"><span data-score-individual>Individual</span><input type="checkbox" role="switch" name="scoring_unido" aria-label="Puntos por equipos; apagado: individual" value="1" '+((table?.scoring_mode??'unido')==='unido'?'checked':'')+' style="appearance:none!important;-webkit-appearance:none!important;width:52px!important;height:28px!important;flex:0 0 52px;min-width:52px!important;padding:0!important;margin:0!important;border:1px solid #a9c8d7!important;border-radius:20px!important;cursor:pointer;outline-offset:3px"><span data-score-team>Por equipos</span></label><p data-scoring-note aria-live="polite" style="margin:8px 0 0;text-align:center;font-size:12px"></p></fieldset>'+
       field('target_points','Meta de puntos','number',table?.target_points??200,'min="1" required')+
       sel('pot_mode','Tipo de bote',[['free','Gratis'],['fc','Solo FlashCoin'],['diamonds','Solo diamantes'],['both','FlashCoin y diamantes']])+ 
       field('entry_fc','Entrada FC','number',table?.entry_fc??10,'min="0" step=".01" required')+
       field('entry_diamonds','Entrada diamantes','number',table?.entry_diamonds??50,'min="0" required')+
       sel('pass_mode','Tipo de pase',[['normal','Pase normal'],['paid','Pase pagado en FlashCoin']])+
       field('pass_fee_fc','Precio por pase en FlashCoin','number',table?.pass_fee_fc||'','min="0.001" max="999999" step="0.001" required')+
       field('min_pass_balance_fc','Saldo mínimo de mesa (FC)','number',table?.min_pass_balance_fc??0,'min="0" max="10000" step="0.001" required')+
       field('admin_pct','Comisión FlashCoin (%)','number',table?.admin_pct??10,'min="0" max="50" step=".01" required')+
       field('diamond_admin_pct','Comisión diamantes (%)','number',table?.diamond_admin_pct??table?.admin_pct??10,'min="0" max="50" step=".01" required')+
       '<p style="width:100%">'+(table?.enabled?'🟢 Mesa habilitada':'⚪ Mesa deshabilitada')+' · Usa el interruptor para cambiar la visibilidad.</p>'+
       '<label style="width:100%;display:flex;gap:8px;align-items:center"><input type="checkbox" role="switch" name="allow_short_start" value="1" '+(table?.allow_short_start?'checked':'')+'> Permitir inicio con 2 jugadores</label>'+
       '<label style="width:100%;display:flex;gap:8px;align-items:center"><input type="checkbox" name="bots_allowed" value="1" '+(table?.bots_allowed?'checked':'')+'> Permitir un bot asignado</label>'+
       '<label style="width:100%;display:flex;gap:8px;align-items:center"><input type="checkbox" name="seat_cup_enabled" value="1"> Copa de puntos en los perfiles</label><small data-cup-status style="width:100%">Configura la meta en Metas VIP por mesa.</small><div style="width:100%"><button type="submit">Guardar cambios</button><p data-status aria-live="polite"></p></div>';
     form.elements.players.value=String(table?.players??2);
      const scoreSwitch=form.elements.scoring_unido;
      const syncScoring=()=>{
        const team=scoreSwitch.checked;
        scoreSwitch.style.setProperty('background',team?'radial-gradient(circle at 38px 50%, white 0 9px, transparent 10px) #168a46':'radial-gradient(circle at 13px 50%, white 0 9px, transparent 10px) #536780','important');
        form.querySelector('[data-score-individual]').style.color=team?'#b9c6d5':'#9bffb3';
        form.querySelector('[data-score-team]').style.color=team?'#9bffb3':'#b9c6d5';
        form.querySelector('[data-scoring-note]').textContent=team?'Por equipos (unido): con cuatro jugadores, los compañeros suman sus puntos.':'Individual: cada jugador suma sus propios puntos.';
      };
      scoreSwitch.addEventListener('change',syncScoring);syncScoring();
     const {pot_mode,entry_fc,entry_diamonds,pass_mode,pass_fee_fc}=form.elements;
     pass_mode.value=Number(table?.pass_fee_fc)>0?'paid':'normal';
     const syncPass=()=>{pass_fee_fc.disabled=pass_mode.value!=='paid';};
     pass_mode.addEventListener('change',syncPass);
     syncPass();
     pot_mode.value=table?Number(table.entry_fc)>0?(Number(table.entry_diamonds)>0?'both':'fc'):(Number(table.entry_diamonds)>0?'diamonds':'free'):'both';
     const syncPot=()=>{
       entry_fc.disabled=!['fc','both'].includes(pot_mode.value);
       entry_diamonds.disabled=!['diamonds','both'].includes(pot_mode.value);
       entry_fc.min=entry_fc.disabled?'0':'0.01';
       entry_diamonds.min=entry_diamonds.disabled?'0':'1';
     };
     pot_mode.addEventListener('change',syncPot);
     syncPot();
     formHost.replaceChildren(form);
     const cupField=form.elements.seat_cup_enabled,cupStatus=form.querySelector('[data-cup-status]'),submit=form.querySelector('button[type=submit]');
     if(table){
       cupField.disabled=submit.disabled=true;
       void rpc('dfc_web_admin_seat_cup_status_candidate',{p_kind:'points',p_key:String(table.id)}).then(state=>{
         if(!state)throw Error('Mesa no compatible');if(!form.isConnected)return;
         cupField.checked=state.enabled===true;cupField.disabled=submit.disabled=false;
         cupStatus.textContent=state.ready?'Puntos y meta configurados.':'Configura los puntos y la meta en Metas VIP por mesa; la copa espera.';
       }).catch(err=>{cupStatus.textContent='No se pudo consultar la Copa: '+err.message;});
     }
     saveHandler(form,'dfc_web_save_points_seat_cup_candidate',x=>{const payload={...x,seat_cup_enabled:x.seat_cup_enabled==='1',scoring_mode:x.scoring_unido==='1'?'unido':'individual',pass_fee_fc:x.pass_mode==='paid'?Number(x.pass_fee_fc):0,enabled:false,allow_short_start:x.allow_short_start==='1',bots_allowed:x.bots_allowed==='1',...(table?{id:table.id}:{}),players:Number(x.players),
       target_points:Number(x.target_points),entry_fc:Number(x.entry_fc||0),entry_diamonds:Number(x.entry_diamonds||0),
       diamond_admin_pct:Number(x.diamond_admin_pct),admin_pct:Number(x.admin_pct),
       min_pass_balance_fc:Number(x.min_pass_balance_fc)};
       if(!table){const key=JSON.stringify(payload);
         // Same payload after a lost response must retry the same server request.
         if(form.dataset.seatCupRequestKey!==key||!form.dataset.seatCupRequestId){form.dataset.seatCupRequestKey=key;form.dataset.seatCupRequestId=crypto.randomUUID();}
         payload.seat_cup_request_id=form.dataset.seatCupRequestId;
       }
       return payload;
       },async (id,status)=>{
       status.textContent='Cambios guardados.';
       notice.textContent='Reglas guardadas sin cambiar la visibilidad.';
       await loadTables(id);
     });
   }

   async function loadTables(selectedId){
     try{
       const [tables,ids]=await Promise.all([
         rpc('dfc_z37_admin_points'),
         rpc('dfc_z37_points_table_ids').catch(()=>null)
       ]);
       if(!section.isConnected)return;
       if(!Array.isArray(tables))throw Error('Respuesta de catálogo inválida');
       const add=e('button',{type:'button'},'+ Agregar mesa');
       add.onclick=()=>showForm(null);
       picker.replaceChildren(e('option',{value:''},'Mesas guardadas'));
       for(const table of tables){
         picker.append(e('option',{value:table.id},table.name+(table.scoring_mode==='individual'?' · Individual':' · Por equipos (unido)')+(table.enabled?' · Visible':' · Oculta')));
       }
       picker.onchange=()=>showForm(tables.find(table=>table.id===picker.value)||null);
       list.replaceChildren(picker,add,toggle,remove);
       const names=new Map(tables.map(table=>[table.id,table.name]));
       const visibleIds=Array.isArray(ids)?ids.filter(row=>names.has(row.config_id)):null;
       generated.replaceChildren(e('h3',{},'Mesas por puntos generadas'));
       if(!visibleIds){
         generated.append(e('p',{},'No se pudieron consultar los IDs.'));
       }else if(!visibleIds.length){
         generated.append(e('p',{},'Todavía no se han generado tableros.'));
       }else{
         for(const row of visibleIds){
           const entry=e('p');
           const code=e('code',{style:'user-select:all;-webkit-user-select:all'},row.table_id);
           const copy=e('button',{type:'button'},'Copiar ID');
           copy.onclick=async()=>{
             try{
               await navigator.clipboard.writeText(String(row.table_id));
               copy.textContent='ID copiado';
             }catch{
               copy.textContent='Selecciona el ID para copiarlo';
             }
           };
           entry.append(names.get(row.config_id)||'Mesa por puntos',' · ID ',code,' ',copy);
           generated.append(entry);
         }
       }
       const current=tables.find(table=>table.id===(selectedId||selected));
       if(current||tables[0])showForm(current||tables[0]);
       else {remove.hidden=toggle.hidden=true;formHost.textContent='Todavía no hay mesas por puntos.';}
     }catch(error){
       if(section.isConnected)notice.textContent=(selectedId?'Mesa guardada. ':'')+'No se pudo cargar el listado: '+error.message;
     }
   }
   notice.textContent='Consultando mesas…';
   await loadTables();
   if(notice.textContent==='Consultando mesas…')notice.textContent='';
 }
 async function renderTournaments(host){
   const section=e('section'),toolbar=e('div'),formHost=e('div'),notice=e('p',{'aria-live':'polite'});
   const picker=e('select',{'aria-label':'Seleccionar torneo'});
   const add=e('button',{type:'button'},'+ Agregar torneo');
   const remove=e('button',{type:'button',class:'dfc39-tournament-remove',hidden:''},'Eliminar torneo');
   const toggle=e('button',{type:'button',hidden:''},'Habilitar torneo');
   toolbar.style.cssText='display:flex;flex-wrap:wrap;gap:8px;margin:12px 0';
   toolbar.append(picker,add,toggle,remove);
   const templateBar=e('div',{style:'display:flex;flex-wrap:wrap;gap:8px;align-items:center;padding:10px;border:1px solid #54728e;border-radius:12px;margin-bottom:10px'});
   const templateSwitch=e('button',{type:'button',role:'switch','aria-checked':'false','aria-label':'Guardar configuración del torneo como plantilla',class:'dfc-public-switch',hidden:''},'Guardar configuración: No');
   const templatePicker=e('select',{'aria-label':'Plantilla guardada',style:'flex:1;min-width:150px'});
   const templateUse=e('button',{type:'button',disabled:''},'Usar plantilla');
   const templateBlank=e('button',{type:'button',hidden:''},'Nuevo sin plantilla');
   const templateNote=e('p',{role:'status','aria-live':'polite',style:'width:100%;margin:0;font-size:12px'});
   templateBar.append(templateSwitch,templatePicker,templateUse,templateBlank,templateNote);
   section.append(toolbar,templateBar,notice,formHost);
   host.replaceChildren(section);
   let tournaments=[],templates=[],shownTable=null,templateEpoch=0,templateBusy=false;
   let removing=false;
   function drawTemplates(){
    const value=templatePicker.value;templatePicker.replaceChildren(e('option',{value:''},'Configuraciones guardadas'));
    for(const item of templates)templatePicker.append(e('option',{value:item.id},item.name));
    if(templates.some(x=>x.id===value))templatePicker.value=value;
    templateUse.disabled=templateBusy||!templatePicker.value;templateBlank.hidden=!templates.length;templateBlank.disabled=templateBusy;
    const enabled=templates.some(x=>x.id===shownTable?.id);
    templateSwitch.hidden=!shownTable;templateSwitch.disabled=templateBusy;
    templateSwitch.setAttribute('aria-checked',String(enabled));templateSwitch.textContent='Guardar configuración: '+(enabled?'Sí':'No');
    templateSwitch.style.background=enabled?'#087653':'#465368';templateSwitch.style.color='white';
   }
   async function refreshTemplates(){
    try{templates=await rpc('dfc_web_admin_tournament_template_r23',{p_action:'list'})||[];if(section.isConnected){drawTemplates();templateNote.textContent='Las plantillas conservan los ajustes guardados, nunca jugadores ni fondos.';}}
    catch(err){if(section.isConnected){templateNote.textContent='No se pudieron consultar las plantillas: '+err.message;templateUse.disabled=templateSwitch.disabled=true;}}
   }
   templatePicker.onchange=drawTemplates;
   templateSwitch.onclick=async()=>{
    const target=shownTable;if(!target||templateBusy)return;
    const enabled=!templates.some(x=>x.id===target.id);
    templateBusy=true;drawTemplates();
    try{await rpc('dfc_web_admin_tournament_template_r23',{p_action:'toggle',p_source:target.id,p_enabled:enabled});await refreshTemplates();templateNote.textContent=enabled?'Configuración guardada. Incluye los cambios que guardes después.':'Configuración retirada de las plantillas.';}
    catch(err){templateNote.textContent=err.message;}
    finally{templateBusy=false;drawTemplates();}
   };
   async function useTemplate(id){
    if(!id||templateBusy)return;
    const token=++templateEpoch;templateBusy=true;drawTemplates();templateNote.textContent='Consultando toda la configuración…';
    try{const data=await rpc('dfc_web_admin_tournament_template_r23',{p_action:'read',p_source:id});if(!section.isConnected||token!==templateEpoch)return;show(null,data);templateNote.textContent='Plantilla cargada. Elige la nueva fecha y hora; el cierre se calcula automáticamente.';}
    catch(err){if(token===templateEpoch)templateNote.textContent='No se pudo cargar: '+err.message;}
    finally{templateBusy=false;drawTemplates();}
   }
   templateUse.onclick=()=>void useTemplate(templatePicker.value);
   templateBlank.onclick=()=>{picker.value='';show(null);templateNote.textContent='Nuevo torneo sin plantilla.';};
   function payoutEditor(table){
     const host=e('section',{style:formStyle});
     host.innerHTML='<h3 style="width:100%">Reparto por moneda</h3><p style="width:100%">Premios y Administración deben sumar 100%. Los montos son del bote de esa moneda, antes de comisión. Los cambios en vivo se muestran a los jugadores y se liquidan al finalizar.</p>'+
       sel('currency','Bote',[['fc','Flash Coin'],['diamonds','Diamantes']])+sel('mode','Modo',[['manual','Manual'],['automatic','Automático según monto']])+
       '<div data-tiers style="width:100%"></div><button type="button" data-add-tier>+ Agregar escalón</button><button type="button" data-save-rules>Guardar reparto</button><p data-rule-status role="status" style="width:100%"></p><p data-rule-history style="width:100%"></p>';
     const currency=host.querySelector('[name=currency]'),mode=host.querySelector('[name=mode]'),rows=host.querySelector('[data-tiers]'),status=host.querySelector('[data-rule-status]'),add=host.querySelector('[data-add-tier]'),save=host.querySelector('[data-save-rules]');
     let cache=null,loading=false;
     function row(tier){
       const item=e('div',{style:'display:flex;flex-wrap:wrap;gap:8px;margin:8px 0;padding:8px;border:1px solid #54728e'});
       item.innerHTML=field('threshold','Desde monto','number',tier.threshold,'min="0" step=".001" required')+field('admin_pct','Administración %','number',tier.admin_pct,'min="0" max="100" step=".001" required')+
         '<input type="hidden" name="prize_pct" value="'+esc(tier.prize_pct.join(','))+'"><div data-tier-prizes></div>';
       const admin=item.querySelector('[name=admin_pct]');
       const list=prizePositionList(item.querySelector('[data-tier-prizes]'),item.querySelector('[name=prize_pct]'),table.paid_places,()=>Number(admin.value)||0);
       admin.addEventListener('input',list.sync);
       const remove=e('button',{type:'button'},'Quitar');remove.onclick=()=>{if(rows.children.length>1)item.remove()};item.append(remove);rows.append(item);
     }
     function loadCurrency(){
       if(!cache)return;
       const r=cache.rules.find(x=>x.currency===currency.value),active=cache[currency.value];
       mode.value=r?.mode||'manual';rows.replaceChildren();
       for(const tier of r?.tiers||[{threshold:0,admin_pct:active.admin_pct,prize_pct:active.prize_pct}])row(tier);
       add.hidden=mode.value!=='automatic';
       status.textContent='Reparto vigente desde '+active.threshold+' · Administración '+active.admin_pct+' %';
       const recent=cache.history.filter(x=>x.currency===currency.value).slice(0,5);
       host.querySelector('[data-rule-history]').textContent=recent.length?'Últimos cambios: '+recent.map(x=>new Date(x.created_at).toLocaleString('es-DO')+' '+x.source).join(' · '):'Aún no hay cambios registrados.';
     }
     async function load(){
       loading=true;save.disabled=add.disabled=true;status.textContent='Consultando reparto…';
       try{cache=await rpc('dfc_z40_admin_payout_rules',{p_tournament:table.id});if(host.isConnected)loadCurrency();}
       catch(error){status.textContent=error.message;}
       finally{loading=false;save.disabled=add.disabled=!cache;}
     }
     currency.onchange=loadCurrency;
     mode.onchange=()=>{add.hidden=mode.value!=='automatic';if(mode.value==='manual'&&rows.children.length>1){while(rows.children.length>1)rows.lastElementChild.remove();rows.firstElementChild.querySelector('[name=threshold]').value='0';}};
     add.onclick=()=>{if(rows.children.length>=20)return;const r=rows.lastElementChild;row({threshold:Number(r.querySelector('[name=threshold]').value)+100,admin_pct:Number(r.querySelector('[name=admin_pct]').value),prize_pct:r.querySelector('[name=prize_pct]').value.split(',').map(Number)});};
     save.onclick=async()=>{
       if(loading||!cache)return;
       const tiers=Array.from(rows.children,r=>({threshold:Number(r.querySelector('[name=threshold]').value),admin_pct:Number(r.querySelector('[name=admin_pct]').value),prize_pct:r.querySelector('[name=prize_pct]').value.split(',').map(x=>Number(x.trim()))}));
       const limits=tiers.map(x=>x.threshold);
       if(!limits.includes(0)||new Set(limits).size!==limits.length||limits.some(x=>!Number.isFinite(x)||x<0)||Array.from(rows.children).some(r=>!r.querySelector('[name=threshold]').value)){status.textContent='Incluye un monto inicial de cero y evita montos repetidos o negativos.';return;}
       if(tiers.some(x=>x.prize_pct.length!==Number(table.paid_places)||x.prize_pct.some(v=>!Number.isFinite(v)||v<=0)||Math.abs(x.admin_pct+x.prize_pct.reduce((s,v)=>s+v,0)-100)>0.0000001)){status.textContent='Cada escalón debe sumar 100% y tener un porcentaje por puesto.';return;}
       if(table.state!=='draft'&&!confirm('¿Actualizar el reparto provisional de este torneo en curso? Los jugadores verán los nuevos porcentajes.'))return;
       loading=true;save.disabled=true;
       try{await rpc('dfc_z40_admin_set_payout_rules',{p_tournament:table.id,p_currency:currency.value,p_mode:mode.value,p_tiers:tiers});await load();status.textContent+=' · Guardado.';}
       catch(error){status.textContent=error.message;}
       finally{loading=false;save.disabled=false;}
     };
     queueMicrotask(load);return host;
   }
   const refBox=document.createElement('details');
   const refValue=document.createElement('code');
   refValue.style.cssText='display:block;overflow-wrap:anywhere;padding:10px;user-select:all';
   refBox.append(e('summary',{},'Ver ID del torneo'),refValue);
   refBox.hidden=true;
   formHost.before(refBox);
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
function mountCountdown(f,table,initial=null){
 const box=e('fieldset',{style:'width:100%;min-width:0;display:flex;flex-wrap:wrap;gap:10px;border:1px solid #ac88f4;border-radius:14px;padding:12px;background:#131938;color:white'});
 box.innerHTML='<legend style="color:#ffdc77;font-weight:bold">Esfera de cuenta regresiva</legend><label style="width:100%"><input type="checkbox" style="width:auto" data-enable> Activar aviso antes del torneo</label><label>Mostrar la esfera<select data-time>'+[1,5,10,15,30,60].map(v=>'<option value="'+v+'">'+v+(v===1?' minuto antes':' minutos antes')+'</option>').join('')+'<option value="custom">Personalizado</option></select></label><label data-custom>Minutos antes<input type="number" min="1" max="10080" step="1" required></label><label>Diseño<select data-design><option>Nebulosa</option><option>Órbita</option><option>Eclipse</option></select></label><label style="width:100%">Mensaje opcional<input type="text" maxlength="240" style="width:100%"></label><small style="width:100%;color:#9beaff" aria-live="polite"></small>';
 f.elements.entry_minutes.closest('label').before(box);
 for(const n of box.querySelectorAll('select,input:not([type=checkbox])'))n.style.cssText+=';display:block;max-width:100%;background:#132d49;color:white;padding:9px;border:1px solid #54728e;border-radius:8px';
 const q=s=>box.querySelector(s),on=q('[data-enable]'),time=q('[data-time]'),minutes=q('[type=number]'),design=q('[data-design]'),note=q('[type=text]'),tip=q('small'),start=f.elements.starts_at;
 const extra=reminderEditor(q('[data-custom]'));let loaded=false,changed=false;
 function preview(){
 const custom=time.value==='custom';
 q('[data-custom]').style.display=custom?'block':'none';minutes.disabled=!custom;
 if(!custom)minutes.value=time.value;
 const at=Date.parse(start.value)-Number(minutes.value)*60000;
 tip.textContent=!on.checked?'Aviso desactivado.':!minutes.validity.valid?'Elige de 1 a 10 080 minutos.':Number.isFinite(at)?'Aviso previsto para el '+new Date(at).toLocaleString('es-DO',{timeZone:'America/Santo_Domingo'})+' (hora dominicana). Requiere torneo visible e inscripciones abiertas al iniciar el aviso.':'Elige la fecha de inicio para ver la hora del aviso.';
 }
 function fill(c){
 extra.load(c?.reminders);on.checked=!!c?.enabled;minutes.value=c?.minutes??30;time.value=minutes.value;if(!time.value)time.value='custom';design.value=c?.design||'Órbita';note.value=c?.note||'';loaded=true;box.disabled=false;preview();
 }
 for(const ev of ['input','change']){box.addEventListener(ev,()=>{changed=true;preview()});start.addEventListener(ev,()=>{if(loaded)preview()})}
 if(!table)fill(initial);
 else{
 box.disabled=true;tip.textContent='Consultando aviso…';
 (async()=>{try{const {data,error}=await db().from('dfc_orbita_config').select('*').eq('tournament_id',table.id).maybeSingle();if(error)throw error;fill(data)}catch{tip.textContent='No se pudo leer la esfera. Se conservará el aviso anterior. Vuelve a abrir el torneo para editarlo.'}})();
 }
 return ()=>loaded&&(!table||changed)?{orbit_notice:{reminders:extra.read(minutes.value),enabled:on.checked,minutes:Number(minutes.value),design:design.value,note:note.value}}:{};
}
function resultControls(table){
 const panel=e('section',{style:'display:grid;gap:9px;padding:12px;border:1px solid #b18dec;border-radius:14px;background:#171833;color:white'});
 const status=e('strong',{},'Consultando visibilidad…'),select=e('select',{'aria-label':'Duración de visibilidad'}),date=e('input',{type:'datetime-local','aria-label':'Fecha y hora de República Dominicana'}),save=e('button',{type:'button'},'Mostrar y guardar horario'),hide=e('button',{type:'button'},'Ocultar ahora');
 for(const v of ['1','6','12','24','48','date','always'])select.append(e('option',{value:v},v==='date'?'Fecha y hora personalizada':v==='always'?'Hasta que lo oculte':v+' horas'.replace(/^ horas$/,v==='1'?' hora':' horas')));
 select.value='24';date.hidden=true;select.onchange=()=>{date.hidden=select.value!=='date';date.style.display=date.hidden?'none':'block'};select.onchange();
 panel.append(e('b',{},'Visibilidad del resultado'),status,e('small',{},'Plazo desde ahora · Hora de República Dominicana'),select,date,save,hide);
 let offset=0;
 async function sync(mode){
 let until=null;
 if(mode==='until'){
 const ms=select.value==='date'?Date.parse(date.value+'-04:00'):Date.now()+offset+Number(select.value)*3600000;
 if(!Number.isFinite(ms)||ms<=Date.now()+offset){status.textContent='Elige una fecha futura.';return}
 until=new Date(ms).toISOString();
 }
 save.disabled=hide.disabled=true;
 try{
 const r=await rpc('dfc_result_schedule',{p_id:table.id,p_mode:mode,p_until:until});
 offset=Date.parse(r.server)-Date.now();
 status.textContent=!r.shown?'Oculto para todos':r.until?'Visible hasta '+new Date(r.until).toLocaleString('es-DO',{timeZone:'America/Santo_Domingo'}):'Visible sin vencimiento';
 hide.disabled=!r.shown;save.disabled=false;
 }catch(err){status.textContent=err.message;save.disabled=hide.disabled=false}
 }
 save.onclick=()=>sync(select.value==='always'?'always':'until');hide.onclick=()=>sync('hide');void sync('read');return panel;
}
function show(table,template=null){
     templateEpoch++;shownTable=table;drawTemplates();
     const templateData=template?.core?template:null;
     refBox.open=false;
     refBox.hidden=!table?.id;
     refValue.textContent=table?.id||'';
     if(template)picker.value='';
     if(!table&&!tournaments.length){picker.value='';}
     if(table)picker.value=table.id;
     if(table?.archived_at||table?.state==='settled'){
       remove.hidden=toggle.hidden=true;
       const reuse=e('button',{type:'button'},'Reutilizar configuración');
       reuse.onclick=()=>void useTemplate(table.id);
       formHost.replaceChildren(e('p',{},'Torneo archivado. Sus resultados y fondos históricos se conservan. Crea un nuevo torneo con sus reglas y fechas nuevas.'),reuse);
       if(table.state==='settled')formHost.prepend(resultControls(table));
       return;
     }
     remove.hidden=!table||['running','settlement_pending'].includes(table.state);
     remove.onclick=table?()=>removeTournament(table):null;
     toggle.hidden=!table||!['draft','open'].includes(table.state);
     if(table){toggle.setAttribute('role','switch');toggle.setAttribute('aria-label','Torneo visible para usuarios');toggle.setAttribute('aria-checked',String(!!table.visible));toggle.classList.add('dfc-public-switch');toggle.textContent=table.visible?'Visible para usuarios':'Oculto para usuarios';toggle.style.background=table.visible?'#087653':'#465368';toggle.style.color='white';toggle.onclick=async()=>{if(toggle.disabled||!confirm((table.visible?'¿Deshabilitar':'¿Habilitar visibilidad de')+' «'+table.name+'»? No se aplicarán cambios sin guardar.'))return;toggle.disabled=remove.disabled=true;try{const ok=await rpc('dfc_z405_admin_tournament_visibility',{p_tournament:table.id,p_visible:!table.visible});if(ok!==true)throw Error('No se confirmó');notice.textContent=table.visible?'Torneo deshabilitado.':'Torneo visible. Abre las inscripciones cuando corresponda.';await refresh(table.id);}catch(error){notice.textContent='No se aplicó: '+error.message;}finally{toggle.disabled=remove.disabled=false;}};}
     if(table&&table.state!=='draft'){
       formHost.textContent=table.state==='cancelled'?'Torneo cancelado por falta de jugadores. Se completaron las devoluciones y se liberó el premio reservado.'
         :table.state==='locked'?'Inscripciones cerradas. Se alcanzó el mínimo de jugadores.'
         :table.state==='open'?'Inscripciones abiertas.'
         :'Este torneo ya no está en edición.';
       if(['open','locked','running'].includes(table.state))formHost.append(payoutEditor(table));
       return;
     }
   const f=e('form',{style:formStyle});
   f.innerHTML='<h3 style="width:100%">Configuración del torneo</h3>'+
    field('name','Nombre','text','Gran Torneo FlashCoin','required maxlength="160"')+
    field('description','Descripción','text','Campeonato FlashCoin')+
    sel('artwork_key','Diseño', [['gold_blue','Dorado y azul'],['purple_neon','Morado neón'],['red_championship','Campeonato rojo'],['emerald_green','Esmeralda']])+
    field('starts_at','Inicio (fecha y hora)','datetime-local','','required')+
    field('registration_closes_at','Cierre de inscripción','datetime-local','','required')+
    field('entry_minutes','Tiempo para entrar (minutos)','number','3','min="1" step="1" required')+
    field('min_players','Cantidad mínima para iniciar el torneo','number','8','min="2" step="1" required')+
     field('max_players','Cantidad máxima de participantes','number','','min="2" max="999999999" step="1" required')+
    sel('entry_currency','Inscripción',[['fc','Solo Flash Coin'],['diamonds','Solo diamantes'],['both','Flash Coin + diamantes obligatorios'],['either','El jugador elige Flash Coin o diamantes'],['free','Gratis · Premio de Administración']])+
    field('entry_amount','Importe de inscripción (FC)','number','10','min=".01" max="1000000" step=".01" required')+
    field('entry_diamond_amount','Importe en diamantes','number','100','min=".001" max="1000000" step=".001" required')+
    field('guaranteed_fc','Premio de Administración (FC)','number','0','min="0" max="1000000" step=".01" required')+
    '<p data-prize-reserve style="width:100%"></p>'+
    field('signup_admin_pct','Administración inscripción %','number','10','min="0" max="100" step=".01" required')+
    field('diamond_initial','Diamantes iniciales','number','100','min="1" required')+
    field('diamond_pass_cost','Costo por pase','number','1','min="1" required')+
    '<p style="width:100%">Clasificación del 2.º al 10.º: 60% Copa y 40% diamantes. Las metas no recortan puntos.</p>'+
    field('copa_points_per_pass','Puntos de Copa por pase','number','','min="1" max="999999999" step="1" required')+
    field('copa_goal_points','Meta de referencia de la Copa','number','','min="1" max="999999999" step="1" required')+
    field('copa_goal_diamonds','Meta de referencia de diamantes','number','','min="1" max="999999999" step="1" required')+
    field('hand_fee_start','Cuota inicial por mano (diamantes)','number','0','min="0" max="1000000000" step="1" required')+
    field('hand_fee_cap','Cuota máxima por mano (diamantes)','number','0','min="0" max="1000000000" step="1" required')+
    field('hand_fee_step','Aumento de cuota (diamantes)','number','1','min="1" max="1000000000" step="1" required')+
    field('hand_fee_every','Aumentar cada cuántas manos por mesa','number','5','min="1" max="1000000" step="1" required')+
    field('max_negative_diamonds','Límite de diamantes bajo cero','number','0','min="0" max="9007199254740991" step="1" required')+
    field('diamond_minimum','Mínimo de diamantes','number','10','min="0" required')+
    field('rebuy_fc','Precio recompra FC','number','5','min="0" step=".01" required')+
    field('rebuy_prize_pct','Porcentaje de cada recompra para el bote','number','50','min="0" max="100" step=".01" required')+
    field('rebuy_diamonds','Diamantes por recompra','number','100','min="0" required')+
    field('rebuy_max','Máximo de paquetes por jugador','number','2','min="0" max="2" step="1" required')+
    field('card_expiry_days','Vencimiento de cofres (días)','number','30','min="1" required')+
    sel('paid_places','Puestos premiados',Array.from({length:10},(_,i)=>[String(i+1),String(i+1)]))+
    '<input type="hidden" name="prize_pct" value="90"><div data-prize-list></div>'+
    '<p style="width:100%">'+(table?.visible?'🟢 Visible':'⚪ Oculto')+' · Usa el botón exclusivo para cambiar visibilidad.</p>'+
    '<div style="width:100%"><button type="submit">Guardar cambios</button> <button type="submit" data-reserve>Reservar premio</button><p data-status aria-live="polite"></p></div>';
   const source=table||templateData?.core||template;
   if(source){
     for(const control of f.elements){
       if(template&&['starts_at','registration_closes_at'].includes(control.name))continue;
       const value=source[control.name];
       if(value==null)continue;
       if(control.name==='visible'){control.checked=table.visible;continue;}
       if(control.type==='datetime-local'){
         const date=new Date(value);
         control.value=new Date(date.getTime()-date.getTimezoneOffset()*60000).toISOString().slice(0,19);
       }else control.value=Array.isArray(value)?value.join(', '):String(value);
     }
   }
   const currency = f.elements.entry_currency;
   const amount = f.elements.entry_amount;
   const diamondAmount=f.elements.entry_diamond_amount;
   const guarantee = f.elements.guaranteed_fc;
   const commission = f.elements.signup_admin_pct;
   const reserve = f.querySelector('[data-reserve]');
   const reserveStatus = f.querySelector('[data-prize-reserve]');
   const funded = Number(table?.funded_fc)||0;
   const draftId=table?null:crypto.randomUUID();
   currency.value=source?.signup_mode|| (source && !Number(source.entry_fc) && !Number(source.entry_diamonds) ? 'free' : source&&Number(source.entry_diamonds)>0?'diamonds':'fc');
   diamondAmount.value=source?Number(source.entry_diamonds)||'':'100';
   amount.value = source ? Number(source.entry_fc) || '' : '10';
   reserveStatus.textContent=funded>0?'Premio reservado: '+funded.toLocaleString('es-DO')+' FC.':'Reserva el premio desde tu cartera de Administración.';
   const prizeList=prizePositionList(f.querySelector('[data-prize-list]'),f.elements.prize_pct,f.elements.paid_places.value,()=>currency.value==='free'?0:Number(commission.value)||0);
   f.elements.paid_places.addEventListener('change',()=>prizeList.rebuild(f.elements.paid_places.value));
   commission.addEventListener('input',prizeList.sync);
   function syncEntry() {
     const free = currency.value==='free';
     amount.disabled=!['fc','both','either'].includes(currency.value);
     amount.closest('label').style.display=amount.disabled?'none':'flex';
     diamondAmount.disabled=!['diamonds','both','either'].includes(currency.value);
     diamondAmount.closest('label').style.display=diamondAmount.disabled?'none':'flex';
     commission.disabled=free;
     commission.closest('label').style.display=free?'none':'flex';
     guarantee.disabled=!free;
     guarantee.closest('label').style.display=free?'flex':'none';
     reserve.hidden=reserveStatus.hidden=!free;
     reserve.disabled=!free;
   }
   currency.addEventListener('change',()=>{
     syncEntry();
     if(Number(f.elements.paid_places.value)===1)prizeList.rebuild(1,[currency.value==='free'?100:100-Number(commission.value)]);
     else prizeList.sync();
   });
   syncEntry();
   formHost.replaceChildren(f);
   if(table)formHost.append(payoutEditor(table));
   const countdown=mountCountdown(f,table,templateData?.orbit||null);
   const saveTemplate=e('input',{type:'checkbox',role:'switch','aria-label':'Guardar configuración para futuros torneos',style:'width:44px;height:24px;accent-color:#3acda0;flex-shrink:0'});
   if(!table){
    const switchLabel=e('label',{style:'width:100%;display:flex;align-items:center;gap:8px;padding:10px;border:1px solid #63a9ae;border-radius:12px'});
    switchLabel.append(saveTemplate,e('span',{},'Guardar configuración para futuros torneos'));
    f.querySelector('[data-status]').parentElement.before(switchLabel);
   }
   let copyPayout=null,copyBots=null;
   if(templateData){
    const sourceInfo=e('section',{style:'width:100%;display:grid;gap:6px;padding:10px;border:1px solid #63a9ae;border-radius:12px'});
    sourceInfo.append(e('strong',{},'Plantilla: '+source.name),e('small',{},'Copa VIP, esfera de aviso, premios, pagos y plan de bots se copian como configuración. No se inscriben bots ni se reservan premios automáticamente.'));
    if(templateData.payouts?.length){copyPayout=e('input',{type:'checkbox',checked:'',style:'width:auto'});const l=e('label',{style:'display:flex;align-items:center;gap:6px'});l.append(copyPayout,e('span',{},'Copiar reparto avanzado por moneda'));sourceInfo.append(l);}
    if(templateData.bots){copyBots=e('input',{type:'checkbox',checked:'',style:'width:auto'});const l=e('label',{style:'display:flex;align-items:center;gap:6px'});l.append(copyBots,e('span',{},'Copiar plan BOTS: '+templateData.bots.max_bots+' · '+templateData.bots.currency));sourceInfo.append(l);}
    if(Number(templateData.extra?.fixed)>0)sourceInfo.append(e('small',{},'El premio extra de '+templateData.extra.fixed+' diamantes se conserva como importe pendiente de reservar.'));
    f.prepend(sourceInfo);
    const begin=f.elements.starts_at,closeAt=f.elements.registration_closes_at;let autoClose=true;
    closeAt.addEventListener('input',()=>{autoClose=false;});
    function updateClose(){if(!autoClose)return;const time=Date.parse(begin.value);if(!Number.isFinite(time))return;const offset=Math.max(0,Number(templateData.close_offset_seconds)||0)*1000,dt=new Date(time-offset);closeAt.value=new Date(dt.getTime()-dt.getTimezoneOffset()*60000).toISOString().slice(0,19);}
    begin.addEventListener('input',updateClose);begin.addEventListener('change',updateClose);
   }
   saveHandler(f,'dfc_web_admin_save_tournament_template_r23',(x,submitter)=>{
     for(const name of ['copa_points_per_pass','copa_goal_points','copa_goal_diamonds']){
       if(!/^[1-9][0-9]{0,8}$/.test(String(x[name]??'')))throw Error('Indica los puntos por pase y las dos metas de referencia.');
     }
     if(!Number.isSafeInteger(Number(x.max_players))||Number(x.max_players)<Number(x.min_players)||Number(x.max_players)>999999999)throw Error('El cupo máximo debe ser un entero igual o mayor al mínimo de jugadores.');
      if(Number(x.min_players)<Number(x.paid_places))throw Error('El mínimo de jugadores debe ser igual o mayor que los puestos premiados.');
     const p=x.prize_pct.split(',').map(v=>Number(v.trim()));
     if(p.length!==Number(x.paid_places)||p.some(v=>!Number.isFinite(v)||v<=0))throw Error('Introduzca un porcentaje válido por puesto premiado');
     if(Math.abs(p.reduce((sum,v)=>sum+v,0)+(x.entry_currency==='free'?0:Number(x.signup_admin_pct))-100)>0.0000001)throw Error('Premios y Administración deben sumar exactamente 100%');
     const start=new Date(x.starts_at),end=new Date(x.registration_closes_at);
     if(!Number.isFinite(start.getTime())||!Number.isFinite(end.getTime()))throw Error('Fechas inválidas');
     if(end>start)throw Error('El cierre de inscripción debe ser antes del inicio o a la misma hora.');
     if(end.getTime()<=Date.now())throw Error('El cierre de inscripción ya pasó. Elige una fecha y hora futuras.');
     const negativeLimit=Number(x.max_negative_diamonds);
     if(!Number.isSafeInteger(negativeLimit)||negativeLimit<0)throw Error('Indica un límite de diamantes entero y mayor o igual a cero');
     const rebuyMax=Number(x.rebuy_max);
     if(!Number.isInteger(rebuyMax)||rebuyMax<0||rebuyMax>2)throw Error('El máximo de paquetes debe ser 0, 1 o 2');
     const feeStart=Number(x.hand_fee_start),feeCap=Number(x.hand_fee_cap);
     if(feeStart>0&&feeCap===feeStart&&Number(x.hand_fee_step)>0&&!confirm('La cuota máxima es igual a la inicial. La cuota quedará fija en '+feeStart+' diamantes. ¿Guardar así?'))return;
     if(feeStart>Number(x.diamond_initial))throw Error('La cuota inicial debe caber en los diamantes iniciales');
     if(feeCap<feeStart||(!feeStart&&feeCap))throw Error('La cuota máxima debe cubrir la inicial. Usa cero en ambas para desactivar la cuota.');
     const free=x.entry_currency==='free';
     const reserving=free && submitter===reserve;
     const prize=free?Number(x.guaranteed_fc):0;
     if(reserving&&prize<=0)throw Error('Indica el importe del premio en Flash Coin');
     if(templateData&&copyPayout?.checked&&templateData.payouts.some(r=>r.tiers.some(t=>t.prize_pct.length!==Number(x.paid_places)||(free&&Number(t.admin_pct)!==0))))throw Error('El reparto avanzado guardado no admite estos puestos o inscripción. Desactiva su copia o conserva los valores originales.');
     if(templateData&&copyBots?.checked&&(Number(templateData.bots.max_bots)>Number(x.max_players)||!(templateData.bots.currency===x.entry_currency||(x.entry_currency==='either'&&['fc','diamonds'].includes(templateData.bots.currency)))))throw Error('El plan BOTS guardado no coincide con los nuevos cupos o moneda. Desactiva su copia para configurarlo después.');
     return {...x,...countdown(),...(!table?{save_template:saveTemplate.checked}:{}),...(templateData?{template_source_id:templateData.id,template_fingerprint:templateData.fingerprint,template_copy_payout:copyPayout?.checked??true,template_copy_bots:copyBots?.checked??true}:{}),visible:table?.visible??false,...(table?{id:table.id}:{draft_id:draftId}),starts_at:start.toISOString(),registration_closes_at:end.toISOString(),prize_pct:p,
       signup_mode:x.entry_currency,
       entry_fc:['fc','both','either'].includes(x.entry_currency)?Number(x.entry_amount):0,
       entry_diamonds:['diamonds','both','either'].includes(x.entry_currency)?Number(x.entry_diamond_amount):0,
       guaranteed_fc:prize,reserve_prize:free?(reserving?true:null):false,signup_admin_pct:free?0:Number(x.signup_admin_pct),
       entry_minutes:Number(x.entry_minutes),min_players:Number(x.min_players),max_players:Number(x.max_players),diamond_initial:Number(x.diamond_initial),diamond_pass_cost:Number(x.diamond_pass_cost),
       diamond_minimum:Number(x.diamond_minimum),max_negative_diamonds:negativeLimit,
       hand_fee_start:feeStart,hand_fee_cap:feeCap,hand_fee_step:Number(x.hand_fee_step),hand_fee_every:Number(x.hand_fee_every),
       rebuy_fc:Number(x.rebuy_fc),rebuy_prize_pct:Number(x.rebuy_prize_pct),rebuy_diamonds:Number(x.rebuy_diamonds),rebuy_max:rebuyMax,
       paid_places:Number(x.paid_places),card_expiry_days:Number(x.card_expiry_days)};
   },async (id,status,payload)=>{
     notice.textContent=payload.reserve_prize?'Premio reservado: '+payload.guaranteed_fc.toLocaleString('es-DO')+' FC.':payload.visible?'Torneo visible en el listado.':'Torneo guardado y oculto.';
     await refresh(id);
   });
   const publish=e('button',{type:'button'},'Abrir inscripciones');
   const publishNote=e('p',{'aria-live':'polite'},'');
   const status=f.querySelector('[data-status]');
   f.append(publish,publishNote);
   let changed=false, opening=false, copaReady=false, copaVipReady=false, copaTouched=false, savedVipPass=null, savedBasePass=null, extraPending=table?null:false;
   if(table){
    const extraBox=e('section',{style:'width:100%;display:grid;gap:8px;border:1px solid #a888de;border-radius:12px;padding:10px',hidden:''});
    const extraText=e('p',{role:'status'}),extraReserve=e('button',{type:'button'},'Reservar premio adicional'),extraOmit=e('button',{type:'button'},'No aplicar premio adicional');
    extraBox.append(e('strong',{},'Premio de la plantilla'),extraText,extraReserve,extraOmit);f.append(extraBox);
    async function extraAction(action){
     extraReserve.disabled=extraOmit.disabled=true;
     try{const result=await rpc('dfc_web_admin_template_extra_r23',{p_tournament:table.id,p_action:action});if(!f.isConnected)return;extraPending=!!result.pending;extraBox.hidden=!extraPending;extraText.textContent='Pendiente: '+result.fixed+' diamantes · Tope '+result.cap+'.';}
     catch(err){if(f.isConnected){extraBox.hidden=false;extraText.textContent=err.message;}}
     finally{extraReserve.disabled=extraOmit.disabled=false;if(f.isConnected)updatePublish();}
    }
    extraReserve.onclick=()=>{if(confirm('¿Reservar el premio adicional para este torneo nuevo desde su fondo de premios?'))void extraAction('reserve');};
    extraOmit.onclick=()=>{if(confirm('¿Crear este torneo sin el premio adicional de la plantilla?'))void extraAction('omit');};
    void extraAction('status');
   }
   if(table){const configure=e('button',{type:'button'},'Configurar metas VIP de este torneo');configure.onclick=()=>goVip(table.id);f.append(configure);}
   const copaFields=['copa_points_per_pass','copa_goal_points','copa_goal_diamonds'];
   for(const name of copaFields)f.elements.namedItem(name).addEventListener('input',()=>{copaTouched=true;});
   if(table)void(async()=>{
     try{
       const [c,vips]=await Promise.all([rpc('dfc_web_admin_tournament_copa_read',{p_tournament:table.id}),rpc('dfc_web_admin_vip_catalog_candidate')]);
       const vip=Array.isArray(vips)?vips.find(x=>x.kind==='tournament'&&x.id===table.id):null;copaVipReady=!!vip?.config_id&&Array.isArray(vip.levels)&&vip.levels.length>0;savedVipPass=vip?.points_per_pass??null;savedBasePass=c?.points_per_pass??null;
       if(!f.isConnected)return;
       copaReady=Boolean(c&&c.points_per_pass>0&&c.cup_goal>0&&c.diamond_goal>0);
       if(copaReady&&!copaTouched){
         [c.points_per_pass,c.cup_goal,c.diamond_goal].forEach((v,i)=>{f.elements.namedItem(copaFields[i]).value=String(v);});
       }
     }catch(e){if(f.isConnected)status.textContent='No se pudo leer la Copa: '+e.message;}
     if(f.isConnected)updatePublish();
   })();
   function openingBlock(){
     if(!table||changed)return 'Guarda la configuración antes de abrir las inscripciones.';
     if(extraPending===null)return 'Comprueba el premio adicional de la plantilla…';
     if(extraPending)return 'Confirma o elimina el premio adicional de la plantilla antes de abrir.';
     if(!Number.isSafeInteger(Number(table.max_players))||Number(table.max_players)<Number(table.min_players))return 'Configura y guarda la cantidad máxima de participantes.';
     if(!copaReady)return 'Guarda los puntos por pase y ambas metas antes de abrir las inscripciones.';
     if(!copaVipReady)return 'Configura y guarda los niveles VIP antes de abrir las inscripciones.';
      if(savedVipPass!=null&&Number(savedVipPass)>0&&savedBasePass!=null&&Number(savedVipPass)!==Number(savedBasePass))return 'Los puntos por pase no coinciden: torneo '+savedBasePass+' / metas VIP '+savedVipPass+'. Corrige uno de los dos y guarda antes de abrir.';
     if(table.state==='open')return 'Las inscripciones ya están abiertas. Para cambiar las reglas, utiliza Metas VIP de este torneo.';
     if(Math.min(Date.parse(table.registration_closes_at),Date.parse(table.starts_at))<=Date.now())
       return 'Las fechas guardadas ya pasaron. Actualiza el cierre y el inicio y vuelve a guardar.';
     const prize=Number(table.guaranteed_fc)||0;
     if(Number(table.entry_fc)>0||Number(table.entry_diamonds)>0){
       return funded>0||prize>0?'Guarda el torneo con el fondo de inscripciones antes de abrirlo.':'';
     }
     if(prize<=0||funded<prize)return 'Reserva el premio completo desde Administración para abrir el torneo gratis.';
     return '';
   }
   function updatePublish(){
     const block=openingBlock();
     publish.disabled=opening||Boolean(block);
     publishNote.textContent=block;
   }
   f.addEventListener('input',()=>{changed=true;updatePublish();});
   f.addEventListener('change',()=>{changed=true;updatePublish();});
   updatePublish();
   publish.onclick=async()=>{
     if(opening||openingBlock()){updatePublish();return;}
     if(!window.confirm('¿Abrir las inscripciones con la configuración guardada?'))return;
     opening=true;
     updatePublish();
     try{
       await rpc('dfc_web_admin_open_tournament_copa',{p_tournament:table.id});
       notice.textContent='Inscripciones abiertas.';
       await refresh(table.id);
     }catch(error){status.textContent=error.message;}
     finally{opening=false;updatePublish();}
   };
   }
   async function removeTournament(table){
     if(removing)return;
     if(['running','settlement_pending'].includes(table.state)){
       notice.textContent='El torneo está en curso o liquidación. Espera a que termine para archivarlo.';return;
     }
     const effect=table.state==='draft'?'El borrador saldrá del listado y se liberará el premio si está reservado.'
       :['open','locked'].includes(table.state)?'Se cancelará el torneo y se devolverán las inscripciones y el premio reservado.'
       :'Se retirará del listado. Los resultados y los movimientos se conservarán.';
     if(!window.confirm('¿Borrar «'+table.name+'»? '+effect))return;
     removing=true;
     remove.disabled=picker.disabled=add.disabled=true;
     try{
       const result=await rpc('dfc_z39_admin_remove_tournament',{p_tournament:table.id});
       if(!['archived','cancelled'].includes(result))throw Error('El servidor no confirmó el borrado');
       actionFeedback('removed',result==='cancelled'?'Torneo cancelado y retirado.':'Torneo retirado del listado.');
       if(!section.isConnected)return;
       notice.textContent=result==='cancelled'?'Torneo cancelado. Devoluciones y liberación del premio completadas.'
         :'Torneo retirado del listado.';
       await refresh();
     }catch(error){
       const message='No se pudo borrar el torneo: '+error.message;
       actionFeedback('error',message);
       if(section.isConnected)notice.textContent=message;
     }
     finally{removing=false;remove.disabled=picker.disabled=add.disabled=false;}
   }
   add.onclick=()=>{if(templateBusy)return;picker.value='';if(templates.length){templatePicker.value=templatePicker.value||templates[0].id;void useTemplate(templatePicker.value);}else show(null);};
   picker.onchange=()=>show(tournaments.find(table=>table.id===picker.value)||null);
   async function refresh(id){
     try{
       const active=await rpc('dfc_z37_admin_tournaments')??[];
       let archived=[];
       try{archived=await rpc('dfc_z408_admin_archived_tournaments')??[];}catch(error){notice.textContent='No se pudo consultar el archivo de torneos: '+error.message;}
       tournaments=[...active,...archived];
       if(!section.isConnected)return;
       picker.replaceChildren(e('option',{value:''},'Seleccionar torneo'));
       for(const table of active)picker.append(e('option',{value:table.id},table.name+(table.visible?' · Visible':'')));
       if(archived.length){const group=e('optgroup',{label:'Torneos finalizados y ocultos'});for(const table of archived)group.append(e('option',{value:table.id},table.name+' · '+new Date(table.starts_at).toLocaleString('es-DO',{timeZone:'America/Santo_Domingo'})+' · '+(table.state==='settled'?'Finalizado':'Cancelado')));picker.append(group);}
       const current=tournaments.find(table=>table.id===id)??active[0]??archived[0];
       if(current)show(current);else {shownTable=null;remove.hidden=toggle.hidden=true;formHost.textContent='Aún no hay torneos.';}
       await refreshTemplates();
     }catch(err){notice.textContent='No se pudo cargar el listado: '+err.message;}
   }
   await refresh();
 }
 async function renderVipRules(host,preferred){
  host.replaceChildren(e('h3',{},'Metas VIP por mesa'));
  const notice=e('p',{'aria-live':'polite'},'Consultando mesas...');
  const picker=e('select',{'aria-label':'Modalidad y mesa','style':'max-width:100%;padding:10px;color:white;background:#173753'});
  const form=e('form',{style:formStyle});
  const localSettings=e('section',{style:'display:grid;gap:10px;margin-top:16px'});host.append(notice,picker,form,localSettings);picker.disabled=true;
  let catalog=[],selected=null,saving=false,dirty=false,rows=[];
  const labels={normal:'Por gane / Pintintín',points:'Por puntos',tournament:'Torneo'};
  const key=x=>x.kind+':'+x.id;
  async function load(prefer){
   const data=await rpc('dfc_web_admin_vip_catalog_candidate');
   if(!Array.isArray(data))throw Error('Catálogo inválido');
   if(!host.isConnected)return;
   catalog=data;picker.replaceChildren(e('option',{value:''},'Selecciona una mesa'));
   for(const t of catalog)picker.append(e('option',{value:key(t)},(labels[t.kind]||t.kind)+' · '+t.name));
   picker.disabled=false;picker.value=prefer||'';draw(catalog.find(t=>key(t)===picker.value));notice.textContent='';
  }

  async function drawLocalSettings(t){
   const section=e('div',{style:'display:grid;gap:10px;border:1px solid #d7ae60;border-radius:12px;padding:12px'});localSettings.replaceChildren(section);
   const noticeLocal=e('p',{'aria-live':'polite'},'Consultando configuración…');section.append(e('h3',{},'Copas de mesa y retiro de puntos'),noticeLocal);
   try{
    const cfg=await rpc('dfc_web_admin_local_cup_read',{p_kind:t.kind,p_key:String(t.id)});if(!section.isConnected)return;
    const check=e('input',{type:'checkbox'});check.checked=!!cfg.enabled;
    const custom=e('input',{type:'checkbox'});custom.checked=!!cfg.custom_enabled;
    const minimum=e('input',{type:'text',inputmode:'numeric',placeholder:'Mínimo de retiro'});minimum.value=cfg.minimum_points??'';
    const packages=e('input',{type:'text',placeholder:'Ej. 250, 500, 1000'});packages.value=(cfg.packages||[]).join(', ');
    function label(name,input){const l=e('label',{style:'display:flex;flex-wrap:wrap;gap:8px;align-items:center'},name);l.append(input);return l;}
    const saveLocal=e('button',{type:'button'},'Guardar retiros de mesa');
    section.append(label('Activar copa persistente',check),label('Mínimo de puntos',minimum),label('Importes de paquetes (separados por coma)',packages),label('Permitir cantidad personalizada',custom),saveLocal);
    noticeLocal.textContent='Guarda primero las metas VIP. Se aplica desde la próxima mano; no modifica los saldos anteriores.';
    saveLocal.onclick=async()=>{
     const min=minimum.value.trim(),packs=packages.value.split(',').map(x=>x.trim()).filter(Boolean);
     if(!/^[1-9][0-9]{0,12}$/.test(min)||Number(min)>1e12||packs.length>30||packs.some(p=>!/^[1-9][0-9]{0,12}$/.test(p)||Number(p)>1e12||Number(p)<Number(min))||(!custom.checked&&!packs.length)){noticeLocal.textContent='Revisa el mínimo y los paquetes.';return;}
     saveLocal.disabled=true;try{const r=await rpc('dfc_web_admin_local_cup_save',{p_kind:t.kind,p_key:String(t.id),p_enabled:check.checked,p_min:min,p_custom:custom.checked,p_packages:[...new Set(packs)]});if(!r?.ok)throw Error('Sin confirmación');noticeLocal.textContent='Configuración guardada.';}catch(err){noticeLocal.textContent=err.message;}finally{saveLocal.disabled=false;}
    };
   }catch(err){noticeLocal.textContent='No disponible: '+err.message;}
  }
  function draw(t){
   if(t?.revision_editable)t={...t,editable:true};
   selected=t;dirty=false;rows=[];form.replaceChildren();localSettings.replaceChildren();
   if(!t)return;
   if(t.kind==='normal'||t.kind==='points')void drawLocalSettings(t);
   const pass=e('input',{name:'vip_pass',type:'text',inputmode:'numeric',required:'',style:'padding:10px;background:#132d49;color:white;border:1px solid #8194a9'});
   pass.value=t.points_per_pass??'';
   const pLabel=e('label',{style:'width:100%;display:grid;gap:6px'},'Puntos por cada pase');pLabel.append(pass);
   const list=e('div',{style:'display:grid;width:100%;gap:10px'});
   const count=e('p',{'aria-live':'polite',style:'width:100%;font-weight:700'});
   const add=e('button',{type:'button'},'Agregar nivel VIP');const remove=e('button',{type:'button'},'Quitar último nivel');
   const save=e('button',{type:'submit'},'Guardar metas VIP');
   const readiness=e('p',{role:'status',style:'width:100%;color:#ffde9a'},t.kind==='tournament'?(t.config_id?'Metas guardadas. La activación se realiza en Torneos → Abrir inscripciones (o confirmación de inscritos).':'Aún no hay metas guardadas para este torneo.'):'');
    form.append(pLabel,count,list,add,remove,save,readiness);
   let deadline=null,capacity=null;
   if(t.revision_editable){const capLabel=e('label',{style:'width:100%;display:grid;gap:6px'},'Cantidad máxima de participantes');capacity=e('input',{type:'number',name:'max_players',min:String(t.minimum_capacity??2),max:'1000000',step:'1',required:''});capacity.value=t.max_players??'';capLabel.append(capacity);form.insertBefore(capLabel,save);const label=e('label',{style:'width:100%;display:grid;gap:6px'},'Plazo para que los inscritos confirmen');deadline=e('input',{type:'datetime-local',required:''});label.append(deadline);form.insertBefore(label,save);save.textContent='Enviar cambios a los inscritos';form.append(e('p',{style:'width:100%;color:#ffce9a'},'Los cambios no se activan hasta resolver las confirmaciones. Quien no confirme recibirá su devolución.'));}
   function sync(){count.textContent='Cantidad de niveles VIP: '+rows.length;remove.disabled=!t.editable||rows.length<=1;}
   function append(v={}){
    const level=rows.length+1;
    const fieldset=e('fieldset',{style:'min-width:0;border:1px solid #54728e;border-radius:12px;display:flex;flex-wrap:wrap;gap:8px'});
    fieldset.append(e('legend',{},'VIP '+level));
    fieldset.innerHTML+=field('target','Meta de puntos','text',v.target_points??'','inputmode="numeric" required')+
      field('reward','Recompensa','text',v.reward_amount??'','inputmode="decimal" required')+
      sel('currency','Moneda de recompensa',[['diamonds','Diamantes'],['fc','Flash Coin'],['none','Sin recompensa']]);
    const target=fieldset.querySelector('[name=target]'),reward=fieldset.querySelector('[name=reward]'),currency=fieldset.querySelector('[name=currency]');
    currency.value=v.reward_currency||'diamonds';
    currency.addEventListener('change',()=>{if(currency.value==='none')reward.value='0';});
    fieldset.disabled=!t.editable;list.append(fieldset);rows.push({fieldset,target,reward,currency});sync();
   }
   (t.levels?.length?t.levels:[{}]).forEach(append);
   pass.disabled=add.disabled=save.disabled=!t.editable;
   if(!t.editable)form.append(e('p',{style:'width:100%;color:#ffce9a'},'Las condiciones de un torneo publicado están protegidas. La edición requiere confirmar las nuevas condiciones con los inscritos.'));
   add.onclick=()=>{append();dirty=true;};
   remove.onclick=()=>{if(rows.length>1){rows.pop().fieldset.remove();dirty=true;sync();}};
   form.oninput=()=>{dirty=true;};form.onchange=()=>{dirty=true;};
   form.onsubmit=async event=>{
    event.preventDefault();if(saving||!t.editable)return;
    const p=pass.value.trim();
    if(!/^[0-9]{1,18}$/.test(p)){notice.textContent='Indica un importe entero de puntos por pase.';return;}
    const levels=rows.map(r=>({target_points:r.target.value.trim(),reward_amount:r.reward.value.trim(),reward_currency:r.currency.value}));
    if(levels.some(l=>!(/^[1-9][0-9]{0,17}$/.test(l.target_points)&&/^[0-9]{1,15}([.][0-9]{1,3})?$/.test(l.reward_amount))||(l.reward_currency==='none'&&Number(l.reward_amount)!==0))){
     notice.textContent='Revisa las metas y recompensas de todos los niveles.';return;
    }
    saving=true;save.disabled=picker.disabled=add.disabled=remove.disabled=true;
    try{
     if(deadline&&(!deadline.value||!Number.isFinite(Date.parse(deadline.value))||Date.parse(deadline.value)<=Date.now()||Date.parse(deadline.value)>Date.parse(t.close_at)))throw Error('Indica un plazo futuro anterior al cierre de inscripción');
     if(capacity&&(!Number.isInteger(Number(capacity.value))||Number(capacity.value)<Number(capacity.min)||Number(capacity.value)>1000000))throw Error('Define el cupo máximo de participantes.');
     const id=deadline?await rpc('dfc_web_stage_tournament_vip_candidate',{p_event:t.id,p_pass:p,p_levels:levels,p_confirm_until:new Date(deadline.value).toISOString(),p_capacity:Number(capacity.value)}):await rpc('dfc_web_admin_vip_save_candidate',{p_kind:t.kind,p_id:t.id,p_pass:p,p_levels:levels});
     if(id==null)throw Error('El servidor no confirmó la nueva versión');
     dirty=false;
     if(deadline){await load(key(t));notice.textContent='Revisión de Copa enviada. Las condiciones se aplicarán al resolver las confirmaciones.';}
     else {
      const data=await rpc('dfc_web_admin_vip_catalog_candidate');const current=Array.isArray(data)?data.find(x=>key(x)===key(t)):null;
      if(!current?.config_id||String(current.config_id)!==String(id))throw Error('Guardado recibido, pero la versión no coincide. Consulta nuevamente antes de repetir.');
      catalog=data;selected=t;Object.assign(t,current);readiness.textContent=t.kind==='tournament'?'✔ Metas guardadas y verificadas. Abre las inscripciones desde Torneos para activarlas.':'✔ Metas guardadas y verificadas. Las copas en curso conservan su meta anterior.';
      notice.textContent='Metas VIP guardadas correctamente.';
     }
    }catch(error){notice.textContent='No se pudo confirmar la configuración: '+error.message;}
    finally{saving=false;picker.disabled=false;save.disabled=add.disabled=!t.editable;sync();}
   };
  }
  picker.onchange=()=>{
   const next=picker.value;
   if(dirty&&!window.confirm('¿Descartar los cambios sin guardar?')){picker.value=selected?key(selected):'';return;}
   draw(catalog.find(t=>key(t)===next));notice.textContent='';
  };
  try{await load(preferred);}catch(error){notice.textContent='No se pudo consultar la configuración VIP: '+error.message;}
 }
 async function renderDiamondPassRules(host){
  host.innerHTML='<h3>Pases por diamantes</h3><p>Configura cada mesa o torneo por separado. El cambio aplica desde la próxima mano; no modifica los puntos de Copa ni los Flash Coin.</p><label for="z37-diamond-scope">Mesa o torneo</label><select id="z37-diamond-scope" disabled></select><label style="display:flex;gap:10px;align-items:center;margin:14px 0"><input type="checkbox" role="switch" id="z37-diamond-enabled" disabled> Pagar pases con diamantes</label><p id="z37-diamond-current"></p><button type="button" id="z37-diamond-save" disabled>Guardar configuración</button><p id="z37-diamond-notice" role="status"></p>';
  const picker=host.querySelector('#z37-diamond-scope'),enabled=host.querySelector('#z37-diamond-enabled'),save=host.querySelector('#z37-diamond-save'),notice=host.querySelector('#z37-diamond-notice'),current=host.querySelector('#z37-diamond-current');
  const names={normal:'Mesas por gane y Pintintín',points:'Mesas por puntos',tournament:'Torneos',engine:'Mesas específicas'};
  let catalog=[],selected=null,saving=false;
  const key=t=>t.kind+':'+t.id;
  const sync=()=>{enabled.disabled=saving||!selected;save.disabled=saving||!selected||enabled.checked===selected.enabled;};
  const show=t=>{selected=t||null;enabled.checked=!!t?.enabled;current.textContent=t?('Estado guardado: '+(t.enabled?'Activado':'Desactivado')+(t.explicit?' · configuración individual':' · configuración heredada')):'';sync();};
  try{
   const data=await rpc('dfc_web_admin_diamond_pass_catalog_candidate');
   if(!Array.isArray(data))throw Error('El servidor no devolvió el catálogo');
   catalog=data.filter(t=>Object.hasOwn(names,t.kind)&&typeof t.enabled==='boolean');
   const placeholder=document.createElement('option');placeholder.value='';placeholder.textContent='Selecciona una mesa o torneo';picker.append(placeholder);
   for(const [kind,label] of Object.entries(names)){
    const group=document.createElement('optgroup');group.label=label;
    for(const t of catalog.filter(t=>t.kind===kind)){const opt=document.createElement('option');opt.value=key(t);opt.textContent=t.name+' · '+t.id;group.append(opt);}
    if(group.children.length)picker.append(group);
   }
   picker.disabled=!catalog.length;
   if(!catalog.length)notice.textContent='No hay mesas configuradas.';
  }catch(error){notice.textContent='No se pudo consultar: '+error.message;return;}
  picker.onchange=()=>{if(selected&&enabled.checked!==selected.enabled&&!window.confirm('¿Descartar el cambio sin guardar?')){picker.value=key(selected);return;}show(catalog.find(t=>key(t)===picker.value));notice.textContent='';};
  enabled.onchange=sync;
  save.onclick=async()=>{
   if(!selected||saving||enabled.checked===selected.enabled)return;
   const t=selected,next=enabled.checked;saving=true;picker.disabled=true;sync();notice.textContent='Guardando...';
   try{
    const result=await rpc('dfc_web_admin_diamond_pass_set_candidate',{p_kind:t.kind,p_id:String(t.id),p_enabled:next});
    if(result!==next)throw Error('El servidor no confirmó el estado solicitado');
    const data=await rpc('dfc_web_admin_diamond_pass_catalog_candidate');
    if(!Array.isArray(data))throw Error('No se pudo verificar la configuración guardada');
    catalog=data;show(catalog.find(x=>key(x)===key(t)));notice.textContent='Guardado. El cambio aplica desde la próxima mano.';
   }catch(error){notice.textContent='No se pudo verificar el cambio: '+error.message;}
   finally{saving=false;picker.disabled=false;sync();}
  };
 }
 let botWalletBusy=false;
 async function renderBotWallets(host){
  const root=e('section',{style:'display:grid;gap:12px;max-width:740px;margin:auto'});host.append(root);
  root.append(e('h3',{},'Carteras administrativas de BOTS'));
  const grid=e('div',{style:'display:grid;grid-template-columns:repeat(auto-fit,minmax(140px,1fr));gap:10px'});
  const status=e('p',{role:'status','aria-live':'polite'},'Consultando saldos…');
  const detail=e('div',{style:'display:grid;gap:8px'}),refresh=e('button',{type:'button'},'Actualizar saldos');
  const cfg={fc:{label:'Flash Coin',icon:'🪙',color:'#ffe0a0',bg:'linear-gradient(145deg,#76521f,#352a16)'},diamonds:{label:'Diamantes BOTS',icon:'💎',color:'#92f4ff',bg:'linear-gradient(145deg,#156b8e,#10334f)'},points:{label:'Puntos de Copa',icon:'🏆',color:'#e8c1ff',bg:'linear-gradient(145deg,#694497,#34234e)'}};
  const fmt=n=>n==null?'Sin verificar':Number(n).toLocaleString('es-DO',{maximumFractionDigits:3});
  let funds={},selected=null,activeForm=null,account=null,loading=false;
  const tiles={};
  for(const [key,c] of Object.entries(cfg)){
   const card=e('article',{style:'border:1px solid '+c.color+';background:'+c.bg+';color:white;border-radius:15px;padding:8px;min-width:0;display:grid;gap:7px'});
   const openBtn=e('button',{type:'button','aria-label':'Abrir cartera '+c.label,style:'background:transparent;border:0;box-shadow:none;display:grid;gap:5px;text-align:left;width:100%;padding:6px;color:#fff;min-height:76px'});
   const line=e('span',{style:'display:flex;align-items:center;justify-content:space-between;gap:4px'});
   const icon=e('span',{'aria-hidden':'true',style:'font-size:25px;line-height:1'},c.icon);
   line.append(e('span',{style:'font-size:13px;font-weight:800'},c.label),icon);
   const balance=e('strong',{style:'font-size:21px;color:'+c.color+';overflow-wrap:anywhere'},'—');
   openBtn.append(line,balance);openBtn.disabled=true;openBtn.onclick=()=>showForm(key);
   const id=e('span',{style:'font-variant-numeric:tabular-nums;overflow-wrap:anywhere;font-size:13px'},'ID: —');
   const copy=e('button',{type:'button','aria-label':'Copiar solo ID de '+c.label,style:'font-size:12px;min-height:34px;padding:5px;color:'+c.color+';border-color:'+c.color},'⧉ Copiar ID');
   copy.disabled=true;copy.onclick=async()=>{
    const value=funds[key]?.id;if(!/^\d{6}$/.test(value||''))return;
    try{if(navigator.clipboard?.writeText)await navigator.clipboard.writeText(value);else{const el=e('textarea',{style:'position:fixed;left:-9999px'});el.value=value;document.body.append(el);el.select();const ok=document.execCommand('copy');el.remove();if(!ok)throw Error('No se pudo copiar');}copy.textContent='✓ Copiado';setTimeout(()=>{if(copy.isConnected)copy.textContent='⧉ Copiar ID';},1400);}
    catch{status.textContent='No se pudo copiar. ID de '+c.label+': '+value;}
   };
   card.append(openBtn,id,copy);grid.append(card);tiles[key]={balance,id,copy,openBtn};
  }
  root.append(grid,status,detail,refresh);
  async function loadBalances(){
   if(loading)return;loading=true;refresh.disabled=true;
   try{
    const d=await rpc('dfc_web_admin_bot_wallet_status_r21');if(!host.isConnected)return;
    funds=d||{};
    for(const [key,t] of Object.entries(tiles)){
     const f=funds[key];t.balance.textContent=fmt(f?.balance);t.id.textContent='ID: '+(f?.id||'—');
     t.copy.disabled=t.openBtn.disabled=!/^\d{6}$/.test(f?.id||'');
    }
    status.textContent=Number(funds.diamonds?.balance)<0?'Diamantes BOTS en negativo: puedes recargar; los envíos quedan bloqueados hasta tener saldo.':'Saldos verificados. Toca una cartera para mover su moneda.';
   }catch(error){status.textContent='No se pudieron verificar los saldos: '+error.message;for(const t of Object.values(tiles))t.openBtn.disabled=t.copy.disabled=true;}
   finally{loading=false;refresh.disabled=botWalletBusy;}
  }
  function showForm(key){
   if(botWalletBusy)return;
   selected=key;const c=cfg[key],f=e('form',{style:formStyle});detail.replaceChildren(f);activeForm=f;
   const title=e('h4',{style:'width:100%;margin:0;color:'+c.color},c.icon+' '+c.label);
   const action=e('select',{name:'action',style:'width:100%'});
   for(const [value,label] of (key==='fc'?[['enviar','Enviar al destinatario'],['cargar','Recargar desde cartera administrativa'],['retirar','Retirar a cartera administrativa']]:[['in','Recargar desde mi saldo principal'],['out','Enviar desde la cartera BOTS']])){
    action.append(e('option',{value},label));
   }
   const idLabel=e('label',{style:'width:100%'},'ID del destinatario');
   const recipient=e('input',{name:'recipient',type:'text',inputmode:'numeric',maxlength:'6',pattern:'[0-9]{6}',autocomplete:'off',required:'',style:'width:100%;font-variant-numeric:tabular-nums'});idLabel.append(recipient);
   const amountLabel=e('label',{style:'width:100%'},'Cantidad');
   const amount=e('input',{name:'amount',type:'number',inputmode:key==='points'?'numeric':'decimal',min:key==='points'?'1':'0.001',step:key==='points'?'1':'0.001',max:'1000000',required:'',style:'width:100%'});amountLabel.append(amount);
   const send=e('button',{type:'submit'},'Confirmar movimiento'),back=e('button',{type:'button'},'Cerrar'),note=e('p',{role:'status','aria-live':'polite',style:'width:100%;margin:0'});
   f.append(title,action,idLabel,amountLabel,send,back,note);
   const storageKey='dfc.bot-wallet-r21:'+account+':'+key;
   let pending=null;try{pending=JSON.parse(localStorage.getItem(storageKey)||'null');}catch{}
   function sync(){
    const a=action.value,inward=a==='in'||a==='cargar',hasId=key!=='fc'||a==='enviar';
    idLabel.hidden=!hasId;recipient.required=hasId;
    if(!hasId)recipient.value='';else if(inward)recipient.value=funds[key].id;else if(recipient.value===funds[key].id)recipient.value='';
    recipient.readOnly=false;amount.max=key==='diamonds'&&a==='out'?'2500':'1000000';
    note.textContent=inward?'Se debita del saldo de origen y se acredita únicamente esta cartera.':'';
   }
   action.onchange=sync;sync();
   if(pending){action.value=pending.action;sync();recipient.value=pending.recipient;amount.value=pending.amount;note.textContent='Hay un movimiento sin confirmar. Reintenta la misma solicitud sin cambiar los datos.';action.disabled=recipient.disabled=amount.disabled=true;send.textContent='Reintentar confirmación';}
   back.onclick=()=>{if(!botWalletBusy){detail.replaceChildren();activeForm=null;selected=null;}};
   f.onsubmit=async ev=>{
    ev.preventDefault();if(botWalletBusy||!account)return;
    const a=action.value,id=recipient.value.trim(),n=Number(amount.value),inward=a==='in'||a==='cargar',outward=a==='enviar'||a==='out'||a==='retirar';
    if(!Number.isFinite(n)||n<=0||n>Number(amount.max)||Math.abs(n*1000-Math.round(n*1000))>1e-7||(key==='points'&&!Number.isInteger(n))||(recipient.required&&!/^\d{6}$/.test(id))){note.textContent='Revisa el ID y la cantidad.';return;}
    if(!pending&&outward&&Number(funds[key]?.balance)<n){note.textContent='Saldo insuficiente en esta cartera.';return;}
    botWalletBusy=true;send.disabled=back.disabled=refresh.disabled=true;
    try{
     if(!pending){
      let destination=id;
      if(a==='out'||a==='enviar'){const person=await rpc('dfc_z9_lookup_user',{p_public_id:id});destination=person.name+' (ID '+id+')';}
      if(!confirm((inward?'Recargar ':a==='retirar'?'Retirar ':'Enviar ')+fmt(n)+' '+c.label+(destination?' · '+destination:'')+'?')){note.textContent='Movimiento cancelado.';return;}
      pending={action:a,recipient:id,amount:n,request:crypto.randomUUID()};localStorage.setItem(storageKey,JSON.stringify(pending));
     }
     action.disabled=recipient.disabled=amount.disabled=true;note.textContent='Confirmando con el servidor…';
     const p=pending;
     const response=key==='fc'?await db().rpc('rf_domino_bot_transfer_v18',{p_action:p.action,p_amount:p.amount,p_public_id:p.recipient||null,p_request_id:p.request}):await db().rpc('dfc_web_admin_bot_wallet_transfer_r21',{p_currency:key,p_direction:p.action,p_public_id:p.recipient,p_amount:p.amount,p_request:p.request});
     if(response.error){const error=response.error;if(/^(P0001|42501|22[0-9A-Z]{3}|23[0-9A-Z]{3})$/.test(error.code||'')){localStorage.removeItem(storageKey);pending=null;action.disabled=recipient.disabled=amount.disabled=false;send.textContent='Confirmar movimiento';}throw Error(error.message||'Error del servidor');}const result=response.data;
     if(!result?.ok)throw Error('Sin confirmación del servidor');
     localStorage.removeItem(storageKey);pending=null;amount.value='';action.disabled=recipient.disabled=amount.disabled=false;send.textContent='Confirmar movimiento';
     note.textContent='Movimiento confirmado. Saldo de la cartera: '+fmt(result.balance);await loadBalances();
    }catch(error){note.textContent='No se confirmó: '+error.message+(pending?'. Reintenta la misma solicitud para evitar duplicados.':'');if(pending)send.textContent='Reintentar confirmación';}
    finally{botWalletBusy=false;send.disabled=back.disabled=refresh.disabled=false;}
   };
  }
  refresh.onclick=()=>void loadBalances();
  try{account=(await db()?.auth.getSession())?.data?.session?.user?.id||null;}catch{}
  if(!account){status.textContent='No se pudo confirmar tu sesión. Vuelve a abrir el panel.';return;}
  await loadBalances();
 }
 async function renderTournamentBots(host){
  const selectedEvent=host.querySelector('select[name=event]')?.value||'';
  const selectedProfile=host.querySelector('select[name=profile]')?.value||'';
  const restore=preserveScroll(host);
  const data=await rpc('dfc_web_admin_tournament_bot_catalog_gallery').catch(error=>{const notice=host.querySelector('[data-bot-status]');if(notice)notice.textContent='No se pudo actualizar: '+error.message;else host.textContent='Bots de torneo: '+error.message;return null;});
  if(!data||!host.isConnected)return false;
  const profiles=data.profiles||[],events=data.tournaments||[];
  host.innerHTML='<h3>Bots de torneo</h3><p>Identidades dedicadas disponibles: <strong data-available></strong></p><p data-bot-status role="status"></p>';
  host.querySelector('[data-available]').textContent=String(data.available_identities??0);
  const status=host.querySelector('[data-bot-status]');
  const provisionForm=wrap('<h4 style="width:100%">Identidades exclusivas de torneo</h4>'+field('bot_provision_count','Identidades nuevas','number','1','min="1" max="10" step="1" required')+'<button type="button" data-provision>Preparar identidades</button><p style="width:100%">Lotes de hasta 10. Estas identidades están disponibles para asignar después; no crean perfiles, no inscriben bots ni mueven fondos.</p>');
  host.append(provisionForm);
  const qty=provisionForm.querySelector('[name="bot_provision_count"]'),prepare=provisionForm.querySelector('[data-provision]');
  prepare.onclick=async()=>{
   if(prepare.disabled)return;
   prepare.disabled=true;
   try{
    const client=db();if(!client?.functions?.invoke)throw Error('Servicio de identidades todavía no disponible.');
    const session=(await client.auth.getSession())?.data?.session;
    if(!session?.user?.id)throw Error('Sesión administrativa requerida.');
    const key='dfc.tournament-bot-provision:'+session.user.id;
    let pending=null;try{pending=JSON.parse(sessionStorage.getItem(key)||'null');}catch{}
    if(pending){qty.value=String(pending.count);}
    else{
     const count=Number(qty.value);if(!Number.isInteger(count)||count<1||count>10)throw Error('Elige de 1 a 10 identidades.');
     if(!confirm('¿Preparar '+count+' identidades exclusivas sin inscribirlas ni mover fondos?'))return;
     pending={count,request_id:crypto.randomUUID()};sessionStorage.setItem(key,JSON.stringify(pending));
    }
    qty.disabled=true;status.textContent='Preparando identidades…';
    const result=await client.functions.invoke('dfc-tournament-bot-provision',{body:pending});
    if(result.error||result.data?.completed!==pending.count||result.data?.requested!==pending.count)throw Error('Lote pendiente. Pulsa de nuevo para reintentar la misma solicitud.');
    sessionStorage.removeItem(key);
    await renderTournamentBots(host);
    if(host.isConnected)host.querySelector('[data-bot-status]').textContent='Identidades preparadas: '+pending.count+'.';
   }catch(error){status.textContent=error.message;}
   finally{prepare.disabled=false;qty.disabled=false;}
  };
  const profileForm=wrap('<h4 style="width:100%">Crear o editar perfil</h4>'+sel('profile','Perfil',[['','Nuevo bot'],...profiles.map(p=>[p.id,p.name])])+field('bot_name','Nombre','text','','maxlength="100" required')+'<div style="width:100%;display:flex;align-items:center;gap:12px;flex-wrap:wrap"><img data-bot-photo-preview alt="Foto del bot" width="72" height="72" style="width:72px;height:72px;object-fit:cover;border-radius:50%;border:2px solid #d5b56e;background:#122634" hidden><div style="flex:1;min-width:145px"><input name="bot_avatar" type="hidden"><input name="bot_avatar_file" type="file" accept="image/*" hidden><button type="button" data-bot-photo-pick>📷 Elegir foto de la galería</button><p data-bot-photo-status role="status" style="margin:5px 0;overflow-wrap:anywhere">Sin foto elegida.</p></div></div>'+field('bot_skill','Dificultad','number','75','min="0" max="100" required')+'<label><input name="bot_active" type="checkbox" checked> Perfil habilitado</label><button type="button" data-save-profile>Guardar perfil</button><button type="button" data-archive-profile disabled>Eliminar perfil de la lista</button>');
  host.append(profileForm);
  const input=(root,name)=>root.querySelector('[name="'+name+'"]');
  const profile=input(profileForm,'profile');
  const photoInput=input(profileForm,'bot_avatar_file'),photoUrl=input(profileForm,'bot_avatar'),photoPreview=profileForm.querySelector('[data-bot-photo-preview]'),photoPick=profileForm.querySelector('[data-bot-photo-pick]'),photoStatus=profileForm.querySelector('[data-bot-photo-status]'),saveProfile=profileForm.querySelector('[data-save-profile]');
  let photoBlob=null,photoEpoch=0,photoBusy=false,photoPreparing=false;
  const paintPhoto=url=>{photoPreview.hidden=!url;if(url)photoPreview.src=url;else photoPreview.removeAttribute('src');};
  function resetPhoto(url=''){
   photoEpoch++;photoBlob=null;photoPreparing=false;photoInput.value='';photoUrl.value=url;paintPhoto(url);
   photoStatus.textContent=url?'Foto actual · puedes cambiarla.':'Sin foto elegida.';
   saveProfile.disabled=false;profileForm.querySelector('[data-archive-profile]').disabled=!profile.value;
  }
  profile.onchange=()=>{
   const p=profiles.find(x=>x.id===profile.value);
   input(profileForm,'bot_name').value=p?.name||'';input(profileForm,'bot_skill').value=p?.difficulty??75;input(profileForm,'bot_active').checked=p?.enabled??true;resetPhoto(p?.avatar||'');
  };
  photoPick.onclick=()=>{if(!photoBusy)photoInput.click();};
  async function prepareBotPhoto(file){
   if(!file||(!String(file.type).startsWith('image/')&&!/\.(jpe?g|png|webp|heic|heif)$/i.test(file.name||'')))throw Error('Elige una foto de la galería.');
   if(file.size>20*1024*1024)throw Error('La foto supera 20 MB. Elige una más pequeña.');
   const objectUrl=URL.createObjectURL(file);
   try{
    const pic=new Image();
    await new Promise((resolve,reject)=>{pic.onload=resolve;pic.onerror=()=>reject(Error('No se pudo abrir la foto. Prueba con JPG, PNG o WebP.'));pic.src=objectUrl;});
    const size=Math.max(pic.naturalWidth,pic.naturalHeight);if(!size)throw Error('Imagen inválida.');
    const ratio=Math.min(1,640/size),canvas=document.createElement('canvas');
    canvas.width=Math.max(1,Math.round(pic.naturalWidth*ratio));canvas.height=Math.max(1,Math.round(pic.naturalHeight*ratio));
    const ctx=canvas.getContext('2d');if(!ctx)throw Error('No se pudo preparar la foto.');
    ctx.fillStyle='#fff';ctx.fillRect(0,0,canvas.width,canvas.height);ctx.drawImage(pic,0,0,canvas.width,canvas.height);
    const blob=await new Promise(resolve=>canvas.toBlob(resolve,'image/jpeg',.86));if(!blob||blob.size>5*1024*1024)throw Error('No se pudo comprimir la foto.');
    const preview=await new Promise((resolve,reject)=>{const read=new FileReader();read.onload=()=>resolve(read.result);read.onerror=reject;read.readAsDataURL(blob);});
    return {blob,preview};
   }finally{URL.revokeObjectURL(objectUrl);}
  }
  photoInput.onchange=async()=>{
   const file=photoInput.files?.[0];if(!file||photoBusy)return;
   const epoch=++photoEpoch;photoPreparing=true;saveProfile.disabled=true;photoStatus.textContent='Preparando foto…';
   try{
    const prepared=await prepareBotPhoto(file);if(epoch!==photoEpoch||!profileForm.isConnected)return;
    photoBlob=prepared.blob;paintPhoto(prepared.preview);photoStatus.textContent='Foto seleccionada. Se publicará al guardar el perfil.';
   }catch(error){if(epoch===photoEpoch)photoStatus.textContent=error.message||'No se pudo preparar la foto.';}
   finally{if(epoch===photoEpoch){photoPreparing=false;saveProfile.disabled=false;photoInput.value='';}}
  };
  async function uploadedPhoto(){
   if(!photoBlob)return photoUrl.value||null;
   const client=db(),session=(await client?.auth?.getSession())?.data?.session;
   if(!session?.user?.id||!client.storage?.from)throw Error('Inicia sesión como Administrador Líder para guardar fotos.');
   const key='tournament/'+crypto.randomUUID()+'.jpg',bucket=client.storage.from('mf-bot-avatars');
   const {error}=await bucket.upload(key,photoBlob,{contentType:'image/jpeg',cacheControl:'3600',upsert:false});if(error)throw error;
   const {data}=bucket.getPublicUrl(key),url=data?.publicUrl;
   if(!url||!url.startsWith('https://'))throw Error('No se obtuvo el enlace HTTPS de la foto.');
   const current=(await client.auth.getSession())?.data?.session;
   if(current?.user?.id!==session.user.id)throw Error('Cambió la sesión. Vuelve a abrir el panel.');
   photoUrl.value=url;photoBlob=null;paintPhoto(url);photoStatus.textContent='Foto preparada; guardando perfil…';return url;
  }
  async function action(button,call,after){
   if(button.disabled)return;button.disabled=true;status.textContent='Guardando…';
   try{const result=await call();const refreshed=await renderTournamentBots(host);if(host.isConnected&&refreshed){const n=host.querySelector('[data-bot-status]');if(n)n.textContent='Guardado y verificado.';if(after)after(result);}else if(host.isConnected){host.append(e('p',{role:'status'},'El servidor confirmó la acción. Vuelve a abrir Bots de torneo para consultar el estado.'));}}
   catch(error){status.textContent=error.message;button.disabled=false;}
  }
  saveProfile.onclick=ev=>{
   if(photoPreparing||photoBusy)return;
   const name=input(profileForm,'bot_name').value.trim(),difficulty=Number(input(profileForm,'bot_skill').value);
   if(!name||name.length>100||!Number.isInteger(difficulty)||difficulty<0||difficulty>100){status.textContent='Completa el nombre y la dificultad (0 a 100).';return;}
   const id=profile.value||null,enabled=input(profileForm,'bot_active').checked;
   photoBusy=true;profile.disabled=true;photoPick.disabled=true;photoInput.disabled=true;
   void action(ev.currentTarget,async()=>{try{
    const avatar=await uploadedPhoto();
    return await rpc('dfc_web_admin_tournament_bot_profile_candidate',{p_id:id,p_name:name,p_avatar:avatar,p_difficulty:difficulty,p_enabled:enabled});
   }finally{photoBusy=false;profile.disabled=false;photoPick.disabled=false;photoInput.disabled=false;}},saved=>{
    const current=host.querySelector('select[name=profile]');
    if(current&&saved!=null){current.value=String(saved);current.dispatchEvent(new Event('change'));}
    const notice=host.querySelector('[data-bot-status]');if(notice)notice.textContent='Perfil guardado: '+name+'.';
   });
  };
  profileForm.querySelector('[data-archive-profile]').onclick=ev=>{
   if(photoPreparing||photoBusy||!profile.value)return;
   const selected=profiles.find(p=>p.id===profile.value);
   if(!selected||!confirm('¿Eliminar '+selected.name+' de la lista de perfiles? Se conservarán sus identidades e historial.'))return;
   void action(ev.currentTarget,()=>rpc('dfc_web_admin_tournament_bot_archive',{p_id:selected.id}),()=>{
    const notice=host.querySelector('[data-bot-status]');if(notice)notice.textContent='Perfil eliminado de la lista; historial conservado.';
   });
  };
  const panel=wrap('<h4 style="width:100%">Asignación por torneo</h4>'+sel('event','Torneo',[['','Selecciona un torneo'],...events.map(t=>[t.id,t.name])])+'<div data-event-detail style="width:100%"></div>');
  host.append(panel);
  const picker=input(panel,'event'),detail=panel.querySelector('[data-event-detail]');
  picker.onchange=()=>{
   detail.replaceChildren();const t=events.find(x=>x.id===picker.value);if(!t)return;
   const stats=e('p',{},'Cupos: '+t.registered+' / '+(t.max_players??'Sin definir')+' · Bots inscritos: '+(t.bots||[]).length);detail.append(stats);
   const balances=data.bot_funds||{};const fmt=v=>v==null?'Sin verificar':Number(v).toLocaleString('es-DO',{maximumFractionDigits:3});
   const funds=e('p',{},'Cartera de bots: '+fmt(balances.fc)+' FC · '+fmt(balances.diamonds)+' diamantes');detail.append(funds);
   const currencyLabels={fc:'Flash Coin',diamonds:'Diamantes',both:'Flash Coin + diamantes',free:'Gratis'};
   const currencies=t.entry_mode==='either'?[['fc','Flash Coin'],['diamonds','Diamantes']]:[[t.entry_mode,currencyLabels[t.entry_mode]||'Sin definir']];
   const minCapacity=Math.max(2,Number(t.minimum_capacity||t.registered||2));
   const config=wrap('<h4 style="width:100%">Cupos del torneo y bots</h4>'+field('total_capacity','Cupo máximo de participantes','number',t.pending_capacity??t.max_players??'','min="'+minCapacity+'" max="1000000" step="1" inputmode="numeric" required')+field('max_bots','Cantidad máxima de bots','number',t.pending_bot_limits?.max_bots??t.max_bots??0,'min="'+(t.bots||[]).length+'" step="1" inputmode="numeric" required')+sel('bot_currency','Moneda de inscripción',currencies)+'<p data-capacity-preview style="width:100%" role="status"></p>');
   detail.append(config);input(config,'bot_currency').value=t.pending_bot_limits?.currency||t.currency||currencies[0][0];
   const cap=input(config,'total_capacity'),botMax=input(config,'max_bots'),coin=input(config,'bot_currency');
   cap.disabled=!t.editable||t.capacity_editable===false;botMax.disabled=coin.disabled=!t.editable;
   const vipToggle=e('input',{type:'checkbox',name:'include_vip'}),vipLabel=e('label',{style:'width:100%'},'Incluir metas VIP en esta configuración ');vipLabel.prepend(vipToggle);
   const vipBox=e('div',{style:'width:100%;display:grid;gap:7px'});vipBox.hidden=true;vipBox.style.display='none';
   let vipRows=[];let pass;
   if(!t.ready&&t.editable){
    config.append(vipLabel,vipBox);
    const passWrap=wrap(field('vip_pass','Puntos por pase','text','','inputmode="numeric" required'));pass=input(passWrap,'vip_pass');vipBox.append(passWrap);
    const levels=e('div');vipBox.append(levels);
    const appendLevel=()=>{
     const row=wrap('<strong>VIP '+(vipRows.length+1)+'</strong>'+field('target','Meta de puntos','text','','inputmode="numeric" required')+field('reward','Recompensa','text','0','inputmode="decimal" required')+sel('currency','Tipo de recompensa',[['none','Sin recompensa'],['fc','Flash Coin'],['diamonds','Diamantes']]));
     vipRows.push(row);levels.append(row);
     const selector=input(row,'currency');selector.onchange=()=>{if(selector.value==='none')input(row,'reward').value='0';};
    };appendLevel();
    const plus=e('button',{type:'button'},'+ Agregar VIP'),minus=e('button',{type:'button'},'Quitar último VIP');
    plus.onclick=appendLevel;minus.onclick=()=>{if(vipRows.length>1)vipRows.pop().remove();};vipBox.append(plus,minus);
   }
   const deadlineBox=wrap(field('confirm_until','Confirmar antes de','datetime-local','',''));
   const deadline=input(deadlineBox,'confirm_until');config.append(deadlineBox);
   const save=e('button',{type:'button','data-save-plan':''},'Guardar cupos y configuración');config.append(save);save.disabled=!t.editable;
   const note=config.querySelector('[data-capacity-preview]');
   const needsReview=()=>t.state==='open'&&(Number(cap.value)!==t.max_players||vipToggle.checked);
   function refreshConfig(){
    const total=Number(cap.value),max=Number(botMax.value);
    vipBox.hidden=!vipToggle.checked;vipBox.style.display=vipToggle.checked?'grid':'none';
    deadlineBox.hidden=!needsReview();deadlineBox.style.display=needsReview()?'flex':'none';
    botMax.max=cap.value||'1000000';
    note.textContent=t.pending_confirm_until?'Revisión pendiente hasta '+new Date(t.pending_confirm_until).toLocaleString('es-DO')+'. Se conservan los cupos actuales hasta resolverla.':cap.value&&botMax.value&&Number.isInteger(total)&&Number.isInteger(max)&&max>=0&&max<=total?'Máximo '+max+' bots dentro de '+total+' plazas. '+(needsReview()?'Los inscritos deberán confirmar las condiciones.':''):'Indica los dos límites.';
   }
   cap.addEventListener('input',refreshConfig);botMax.addEventListener('input',refreshConfig);vipToggle.addEventListener('change',refreshConfig);refreshConfig();
   save.onclick=ev=>action(ev.currentTarget,()=>{
    const total=Number(cap.value),n=Number(botMax.value);
    if(!cap.value||!botMax.value||!Number.isInteger(total)||total<minCapacity||total>1000000||!Number.isInteger(n)||n<(t.bots||[]).length||n>total)throw Error('El total debe cubrir los inscritos y las plazas premiadas. Los bots deben estar dentro de ese total.');
    let end=null,p=null,levels=null;
    if(needsReview()){
      const at=Date.parse(deadline.value);if(!Number.isFinite(at)||at<=Date.now()||at>Date.parse(t.close_at))throw Error('Indica un plazo futuro anterior al cierre de inscripción.');end=new Date(at).toISOString();
    }
    if(vipToggle.checked){
     p=pass.value.trim();levels=vipRows.map(row=>({target_points:input(row,'target').value.trim(),reward_amount:input(row,'reward').value.trim(),reward_currency:input(row,'currency').value}));
     if(!/^[0-9]{1,18}$/.test(p)||levels.some(l=>!(/^[1-9][0-9]{0,17}$/.test(l.target_points)&&/^[0-9]{1,15}([.][0-9]{1,3})?$/.test(l.reward_amount))||(l.reward_currency==='none'&&Number(l.reward_amount)!==0)))throw Error('Completa las metas VIP y sus recompensas.');
    }
    return rpc('dfc_web_admin_tournament_limits_candidate',{p_event:t.id,p_capacity:total,p_max:n,p_currency:coin.value,p_confirm_until:end,p_pass:p,p_levels:levels});
   },result=>{const n=host.querySelector('[data-bot-status]');if(n)n.textContent=result?.status==='pending'?'Revisión enviada. Ambos límites se activarán cuando se resuelvan las confirmaciones.':'Cupo total y máximo de bots guardados y verificados.';});
   const assign=wrap(sel('bot_to_add','Bot',[['','Seleccionar'],...profiles.filter(p=>p.enabled&&!(t.bots||[]).some(i=>i.profile===p.id)).map(p=>[p.id,p.name])])+'<label><input name="allow_rebuy" type="checkbox"> Permitir recompra a este bot</label>'+field('rebuy_limit','Máximo de recompras','number','0','min="0" step="1"')+'<button type="button" data-enroll>Inscribir bot</button>');
   detail.append(assign);
   const allow=input(assign,'allow_rebuy'),limit=input(assign,'rebuy_limit');limit.max=String(t.rebuy_max??0);limit.disabled=true;
   allow.onchange=()=>{limit.disabled=!allow.checked;limit.value=allow.checked?String(Math.min(1,t.rebuy_max??0)):'0';};
   const add=assign.querySelector('[data-enroll]');const botSelect=input(assign,'bot_to_add');
   add.disabled=!t.editable||t.state!=='open'||!t.ready||!t.currency||!data.available_identities||(t.bots||[]).length>=Number(t.max_bots||0)||t.registered>=Number(t.max_players||0);
   const reasons=[];
   if(t.state==='draft')reasons.push('El torneo está en borrador: abre inscripciones desde Torneos después de verificar metas, fechas y fondo.');
   if(!t.editable||t.state!=='open')reasons.push('La inscripción debe estar abierta y sin revisión pendiente.');
   if(!t.ready){reasons.push('Configura las metas VIP del torneo; si ya está abierto, usa el procedimiento de confirmación de condiciones.');if(t.editable){const vip=e('button',{type:'button'},'Configurar metas VIP aquí');vip.onclick=()=>{if(!vipToggle.checked){vipToggle.checked=true;refreshConfig();}vipBox.scrollIntoView({block:'nearest'});};detail.append(vip);}}
   if(!t.max_players)reasons.push('Define el cupo total en el formulario de arriba.');
   if(!t.currency||!(Number(t.max_bots)>0))reasons.push('Guarda la cantidad máxima de bots y su moneda de inscripción.');
   if(!data.available_identities)reasons.push('No quedan identidades dedicadas; prepara nuevas identidades.');
   if(['fc','both'].includes(t.currency)&&(balances.fc==null||Number(balances.fc)<Number(t.entry_fc)))reasons.push('Cartera Flash Coin de bots insuficiente o no verificada.');
   if(['diamonds','both'].includes(t.currency)&&(balances.diamonds==null||Number(balances.diamonds)<Number(t.entry_diamonds)))reasons.push('Cartera de diamantes de bots insuficiente o no verificada.');
   if(t.max_bots!=null&&(t.bots||[]).length>=Number(t.max_bots)&&Number(t.max_bots)>0)reasons.push('Se alcanzó el máximo de bots configurado.');
   if(t.max_players&&t.registered>=Number(t.max_players))reasons.push('El torneo está lleno.');
   if(!profiles.some(p=>p.enabled&&!(t.bots||[]).some(i=>i.profile===p.id)))reasons.push('Crea o habilita otro perfil de bot.');
   if(reasons.length){add.disabled=true;const why=e('ul',{'aria-label':'Requisitos de inscripción'});for(const reason of reasons)why.append(e('li',{},reason));detail.append(why);}
   const eligibility=e('p',{role:'status','aria-live':'polite',style:'width:100%'});assign.append(eligibility);
   const eligible=!add.disabled;const syncEnroll=()=>{add.disabled=!eligible||!botSelect.value;eligibility.textContent=!eligible?'Inscripción pendiente de los requisitos indicados.':!botSelect.value?'Selecciona el bot que deseas inscribir.':'Bot seleccionado. Puedes inscribirlo.';};botSelect.addEventListener('change',syncEnroll);syncEnroll();
   let request=null;
   add.onclick=ev=>action(ev.currentTarget,()=>{
    if(!input(assign,'bot_to_add').value)throw Error('Selecciona un bot.');
    if(!Number.isInteger(Number(limit.value))||Number(limit.value)<0||Number(limit.value)>Number(t.rebuy_max))throw Error('Límite de recompras inválido.');
    request??=crypto.randomUUID();
    return rpc('dfc_web_admin_tournament_bot_enroll_candidate',{p_event:t.id,p_profile:input(assign,'bot_to_add').value,p_rebuy:allow.checked,p_limit:allow.checked?Number(limit.value):0,p_currency:t.currency,p_fc:['fc','both'].includes(t.currency)?Number(t.entry_fc):0,p_diamonds:['diamonds','both'].includes(t.currency)?Number(t.entry_diamonds):0,p_request:request});
   });
   for(const bot of t.bots||[]){
    const row=wrap('<strong>'+esc(bot.name)+' (Bot)</strong><span>'+esc(bot.status)+' · Recompras: '+esc(bot.rebuys_used)+' / '+esc(bot.rebuy_limit)+(bot.rebuy_enabled?' · habilitadas':' · apagadas')+'</span><button type="button" data-withdraw>Retirar bot</button>');
    detail.append(row);const remove=row.querySelector('[data-withdraw]');remove.disabled=!t.editable||t.state!=='open';
    let receipt=null;remove.onclick=ev=>{if(!confirm('¿Retirar este bot y devolver su aporte a la cartera administrativa?'))return;receipt??=crypto.randomUUID();void action(ev.currentTarget,()=>rpc('dfc_web_admin_tournament_bot_withdraw_candidate',{p_event:t.id,p_profile:bot.profile,p_request:receipt}));};
   }
  };
  if(selectedEvent&&events.some(t=>t.id===selectedEvent)){picker.value=selectedEvent;picker.onchange();}
  if(selectedProfile&&profiles.some(p=>p.id===selectedProfile)){profile.value=selectedProfile;profile.onchange();}
  restore();return true;
 }
 async function render(tab){
  if(!view)return;const owner=view,ticket=++tabEpoch;activeTab=tab;
  const previous=owner.querySelector('#z37-admin-body');
  owner.querySelector('[data-dfc-admin-staging]')?.remove();
  let loading=owner.querySelector('[data-dfc-admin-loading]');
  if(!loading){loading=e('p',{'data-dfc-admin-loading':'',role:'status','aria-live':'polite'});previous.before(loading);}
  loading.textContent='Consultando…';
  previous.inert=true;
  const host=e('div',{'data-dfc-admin-staging':'',hidden:'', 'aria-busy':'true'});
  previous.after(host);const preferred=preferredVip;preferredVip='';
  // Keep the previous panel painted while the next tab loads in an attached, hidden host.
  // Each tab owns its request; a late response cannot replace a more recent selection.
  try{
  if(tab==='tournaments'){
   await renderTournaments(host);
  }else if(tab==='points'){
   await renderPoints(host);
  }else if(tab==='cards'){
   host.innerHTML='<h3>Tarjetas FlashCoin de Z36 y premios Z37</h3><p>Se conserva el sistema existente de distribución de tarjetas FlashCoin y su historial. Los premios automáticos de torneos se activarán únicamente cuando la liquidación esté verificada.</p><button type="button" id="z37-open-existing-gifts">Abrir distribución actual de tarjetas</button>';
   host.querySelector('#z37-open-existing-gifts').onclick=()=>{
     const btn=document.getElementById('dfcZ31AdminGiftsBtn');
     if(!btn){window.alert('El administrador de tarjetas existente todavía no se ha cargado');return}
     close();btn.click();
   };
  }else if(tab==='updates'){
   host.innerHTML='<h3>Actualización Web y Android</h3><p>Consulta la versión disponible para Android y revisa la nueva versión web antes de publicarla. El panel indica si ya está disponible o si falta verificar la conexión con GitHub.</p><p>El icono instalado de la APK requiere reconstruir el proyecto nativo y firmarlo con el certificado original; las OTA web no modifican iconos nativos.</p><button type="button" id="z37-back-to-admin">Abrir publicación Android</button>';
   host.querySelector('#z37-back-to-admin').onclick=()=>{close();document.getElementById('dfcOTAAdminLaunch')?.click();};
  }else if(tab==='bot-wallets'){
    await renderBotWallets(host);
   }else if(tab==='tournament-bots'){
   await renderTournamentBots(host);
  }else if(tab==='diamond-pass'){
   await renderDiamondPassRules(host);
  }else if(tab==='vip-rules'){
   await renderVipRules(host,preferred);
  }else if(tab==='cup'){
   if(window.dfcCupVIP?.renderAdmin)await window.dfcCupVIP.renderAdmin(host);
   else host.textContent='Copa VIP todavía no está disponible. Vuelve a abrir el panel.';
  }else if(tab==='funds'){
   host.innerHTML='<h3>Premios y fondos</h3><p>Configura el porcentaje que va al bote en el borrador de cada torneo. El resto de las recompras corresponde a Administración.</p>';
  }else{
   host.innerHTML='<h3>Supervisión</h3><p>Consultando los borradores guardados...</p>';
   try{const [t,p]=await Promise.all([rpc('dfc_z37_admin_tournaments'),rpc('dfc_z37_admin_points')]);
     host.innerHTML='<h3>Borradores de torneos: '+(t?.length||0)+'</h3><ul>'+t.map(x=>'<li>'+esc(x.name)+' — '+esc(x.state)+'</li>').join('')+'</ul><h3>Mesas por puntos: '+(p?.length||0)+'</h3><ul>'+p.map(x=>'<li>'+esc(x.name)+' — '+(x.enabled?'Activa':'Desactivada')+'</li>').join('')+'</ul>'}
   catch(err){host.textContent='No fue posible consultar: '+err.message}
  }
  }catch(error){if(host.isConnected)host.textContent='No se pudo consultar: '+error.message;}
  if(ticket===tabEpoch&&host.isConnected&&owner.isConnected){
   host.removeAttribute('aria-busy');host.removeAttribute('data-dfc-admin-staging');
   previous.replaceWith(host);host.id='z37-admin-body';host.hidden=false;
   loading.textContent='';owner.scrollTop=0;
  }else host.remove();
 }
 function boot(){setup();setInterval(setup,10000)}
 if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',boot,{once:true});else boot();
 window.dfcZ37Admin=Object.freeze({open});
})();
