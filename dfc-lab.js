(()=>{
'use strict';
function clean(bot,now=Date.now()){
 if((bot.clean_at&&Date.parse(bot.clean_at)<=now)||(bot.samples&&bot.stats.pending>=bot.samples)){
  bot.temporary={};bot.stats.pending=0;bot.clean_at=bot.days?new Date(now+86400000*bot.days).toISOString():null;
 }
}
function train(bots,mode,random=Math.random){
 const n=bots.length,teams=mode==='Unidos';
 if(n<2||n>4||teams&&n!==4)throw Error('Selecciona cuatro para Unidos o de dos a cuatro para las demás modalidades.');
 const deck=[];
 for(let a=0;a<7;a++)for(let b=a;b<7;b++)deck.push([a,b]);
 for(let i=27;i;i--){let j=Math.floor(random()*(i+1));[deck[i],deck[j]]=[deck[j],deck[i]]}
 const hands=bots.map(()=>deck.splice(0,7)),miss=bots.map(()=>new Set()),history=bots.map(()=>[]),count=Array(7).fill(0);
 let ends=[],passes=0,seat=Math.floor(random()*n),winner=-1;
 for(let step=0;step<113;step++){
  const hand=hands[seat],bot=bots[seat],moves=[],next=(seat+1)%n,mate=(seat+2)%n;
  const strategy=[mode,hand.length,teams&&hands[mate].length<hand.length?'partner':'self',hands[next].length<=2?'risk':'base'].join('/');
  const score=(key)=>bot.permanent[strategy+'/'+key]||0;
  for(const [i,[a,b]] of hand.entries()){
   for(const side of ends.length?[0,1]:[0]){
    const end=ends[side];if(ends.length&&a!==end&&b!==end)continue;
    const after=ends.slice();if(!ends.length)after.push(a,b);else after[side]=end===a?b:a;
    const options=hand.filter(([x,y],j)=>i!==j&&(after.includes(x)||after.includes(y))).length;
    const block=after.every(v=>miss[next].has(v)||count[v]>=7);
    const aid=teams&&hands[mate].length<hand.length&&after.some(v=>!miss[mate].has(v)&&count[v]<7);
    const key=block?'block':aid?'aid':a===b?'double':options>1?'open':'shed';
    moves.push({i,after,key,value:(a+b)*.22+options*1.2+(a===b?2:0)+(block?5:0)+(aid?4:0)+score(key)});
   }
  }
  if(!moves.length){ends.forEach(v=>miss[seat].add(v));passes++}
  else{
   passes=0;moves.sort((a,b)=>b.value-a.value);const best=moves[0],alt=moves.find(m=>m.key!==best.key);
   if(alt)history[seat].push([strategy+'/'+best.key,strategy+'/'+alt.key]);
   ends=best.after;
   for(const v of new Set(hand.splice(best.i,1)[0]))count[v]++;
   if(!hand.length){winner=seat;break}
  }
  if(passes===n){
   const sums=hands.map(h=>h.reduce((s,[a,b])=>s+a+b,0)),min=Math.min(...sums);
   if(sums.filter(s=>s===min).length===1)winner=sums.indexOf(min);
   break
  }
  seat=next;
 }
 bots.forEach((b,i)=>{
  if(!b.enabled)return;
  clean(b);
  const win=winner>=0&&(teams?winner%2===i%2:winner===i);
  const s=b.stats;s.hands=(s.hands||0)+1;s.wins=(s.wins||0)+Number(win);
  if(winner<0||win)return;
  const tried=new Set;
  for(const [bad,alternative] of history[i]){
   if(tried.has(bad))continue;tried.add(bad);
   s.pending=(s.pending||0)+1;const k=bad+'>'+alternative;
   b.temporary[k]=(b.temporary[k]||0)+1;
  }
  clean(b);
 });
 return winner;
}
function evaluate(bots,mode){
 for(let i=0;i<bots.length;i++){
  const b=bots[i];if(!b.enabled)continue;
  const candidate=Object.keys(b.temporary).find(k=>b.temporary[k]>=5);if(!candidate)continue;
  const [bad,alt]=candidate.split('>'),test={...b.permanent,[bad]:Math.max(-3,(b.permanent[bad]||0)-1),[alt]:Math.min(3,(b.permanent[alt]||0)+1)};
  let gain=0;
  for(let j=0;j<40;j++){
   const seed=Math.floor(Math.random()*4294967296);
   const trial=p=>{let x=seed;const w=train(bots.map((v,k)=>({...v,enabled:false,permanent:k===i?p:v.permanent})),mode,()=>((x=Math.imul(x,1664525)+1013904223>>>0)/4294967296));return w>=0&&(mode==='Unidos'?w%2===i%2:w===i)};
   gain+=Number(trial(test))-Number(trial(b.permanent));
  }
  if(gain>=3)b.permanent=test;
  delete b.temporary[candidate];
 }
}
if(typeof module!=='undefined'&&module.exports){module.exports={train,evaluate,clean};return}
window.dfcStartLab=({db,rpc,accountId})=>{
 const btn=document.createElement('button');btn.type='button';btn.className='action';btn.textContent='Bots · Entrenamiento y contabilidad';
 document.querySelector('#dfcTournamentAdminBtn')?.after(btn);
 const box=document.createElement('dialog');document.body.append(box);
 box.style.cssText='color:white;font:600 15px system-ui;width:min(94vw,500px);max-height:86dvh;overflow:auto;background:linear-gradient(155deg,#17294a,#090c21);border:2px solid gold;border-radius:20px';
 box.innerHTML=`<style>dialog.dfcLab :is(input,select,button){font:inherit;padding:8px;margin:4px;max-width:95%;color:white;background:#0a2145;border:1px solid #e6bc5c;border-radius:10px}dialog.dfcLab button{background:linear-gradient(#008848,#003723)}dialog.dfcLab h3{color:#ffdb70}dialog.dfcLab output{white-space:pre-line;display:block}</style>
 <button id="exit">Salir</button><output id="status"></output>
 <fieldset><h3>Centro de entrenamiento</h3><div id="bots"></div><select id="mode"><option>Por gane</option><option>Pintintín</option><option>Individual</option><option>Unidos</option><option>Torneo</option></select>
 <label>Manos <input id="total" type="number" min="1" max="5000" value="100"></label>
 <p>Simulación local de manos sin cobros. No reproduce las liquidaciones del torneo.</p>
 <button id="run">Iniciar</button><h3>Memoria individual</h3><select id="agent"></select>
 <output id="info"></output><label><input type="checkbox" id="learn">Aprender</label><br>
 Próxima limpieza<input id="date" type="date"><br>Cada cuántos días<input id="days" type="number" min="1"><br>Cada cuántas observaciones<input id="samples" type="number" min="1">
 <button id="save">Guardar</button><button id="temp">Limpiar temporal</button><button id="perm">Borrar permanente</button><button id="reset">Restablecer ambas</button>
 <h3>Contabilidad por mesa o torneo</h3><input id="search" placeholder="Nombre o ID"><button id="find">Buscar</button><output id="report"></output>
 <select id="event"></select><div id="plan" hidden>
 <p>Presupuesto de inscripción. No ejecuta pagos.</p><label>Máximo de bots<input id="limit" type="number" min="0"></label>
 <label>Recompras generales<input id="rebuy" type="number" min="0"></label><select id="currency"><option value="fc">Flash Coin</option><option value="diamonds">Diamantes</option></select>
 <div id="each"></div><output id="cost"></output><button id="store">Guardar presupuesto</button></div></fieldset>
 <button id="pause">Pausar</button><button id="stop">Detener</button>`;
 box.className='dfcLab';
 setInterval(()=>{if(box.open&&session!==accountId()){stop=true;box.close()}},500);
 const $=s=>box.querySelector('#'+s),status=$('status'),fields=box.querySelector('fieldset');
 let agents=[],events=[],plans=[],session,stop=false,paused=false,running=false,balances;
 const selected=()=>agents.find(b=>b.bot===$('agent').value),event=()=>events.find(t=>t.id===$('event').value);
 const value=r=>{if(r.error)throw Error(r.error.message);return r.data};
 const handle=fn=>async()=>{try{await fn()}catch(e){status.textContent=e.message}};
 const verify=()=>{if(!session||session!==accountId())throw Error('Sesión cambiada')};
 function show(){
  const b=selected();if(!b)return;
  $('learn').checked=b.enabled;$('days').value=b.days||'';$('samples').value=b.samples||'';$('date').value=b.clean_at?.slice(0,10)||'';
  $('info').textContent=(b.stats.hands||0)+' manos · '+(b.stats.wins||0)+' victorias · '+Object.keys(b.temporary).length+' patrones en evaluación · '+Object.keys(b.permanent).length+' ajustes consolidados';
 }
 $('agent').onchange=show;
 async function persist(b){
  verify();const {name,...data}=b;data.revision++;
  const q=db().from('dfc_bot_training');
  value(await (b.revision?q.update(data).eq('bot',b.bot).eq('revision',b.revision):q.insert(data)).select('revision').single());
  b.revision=data.revision;show();
 }
 for(const k of ['save','temp','perm','reset'])$(k).onclick=handle(async()=>{
  const b=selected();if(!b)return;
  if(k!=='save'&&!confirm($(k).textContent+' · '+b.name+'?'))return;
  const copy=structuredClone(b);
  if(k==='save'){
   copy.enabled=$('learn').checked;copy.days=+$('days').value||null;copy.samples=+$('samples').value||null;
   copy.clean_at=$('date').value?new Date($('date').value+'T00:00:00-04:00').toISOString():copy.days?new Date(Date.now()+86400000*copy.days).toISOString():null;
  }
  if(k==='temp'||k==='reset'){copy.temporary={};copy.stats.pending=0}
  if(k==='perm'||k==='reset')copy.permanent={};
  if(k==='reset')copy.stats={};
  await persist(copy);Object.assign(b,copy);show();status.textContent='Guardado';
 });
 $('exit').onclick=()=>box.close();box.onclose=()=>{stop=true};
 $('pause').onclick=()=>{paused=!paused;$('pause').textContent=paused?'Continuar':'Pausar'};
 $('stop').onclick=()=>{stop=true};
 $('run').onclick=handle(async()=>{
  if(running||!$('total').checkValidity()||!+$('total').value)return;
  const group=agents.filter((b,i)=>$('b'+i).checked),mode=$('mode').value;
  running=true;fields.disabled=true;paused=stop=false;$('pause').textContent='Pausar';
  try{
   for(let i=0;i<+$('total').value&&!stop;){
    verify();
    if(!paused){
     train(group,mode);i++;if(i%50===0)evaluate(group,mode);
     if(i%10)continue;status.textContent=i+' manos simuladas';
    }
    await new Promise(resolve=>setTimeout(resolve,paused?100:10));
   }
   for(const b of group)if(b.enabled)await persist(b);
   status.textContent=stop?'Entrenamiento detenido':'Entrenamiento completado';show()
  }finally{fields.disabled=false;running=false}
 });
 function budget(){
  const t=event();if(!t)return;
  const currency=t.signup_mode==='either'?$('currency').value:t.signup_mode;
  const n=+$('limit').value,r=+$('rebuy').value,overrides={};
  const counts=agents.map((a,i)=>{const v=$('r'+i).value;if(v!=='')overrides[a.bot]=+v;return v===''?r:+v}).sort((a,b)=>b-a);
  const buys=counts.slice(0,n).reduce((a,b)=>a+b,0)+Math.max(0,n-counts.length)*r;
  const fc=n*(['fc','both'].includes(currency)?+t.entry_fc:0)+buys*Number(t.rebuy_fc||0),d=n*(['diamonds','both'].includes(currency)?+t.entry_diamonds:0)+buys*Number(t.rebuy_diamonds||0);
  $('cost').textContent='Máximo $'+fc.toFixed(2)+' · 💎 '+d+'\nRestante estimado $'+(balances.fc-fc).toFixed(2)+' · 💎 '+(balances.diamonds-d);
  return {tournament_id:t.id,max_bots:n,general:r,overrides,currency};
 }
 $('event').onchange=()=>{
  const t=event();$('plan').hidden=!t;if(!t)return;
  const p=plans.find(x=>x.tournament_id===t.id);
  $('limit').value=p?.max_bots||0;$('rebuy').max=t.rebuy_max||0;$('rebuy').value=p?.general||0;$('currency').hidden=t.signup_mode!=='either';$('currency').value=p?.currency||'fc';
  $('each').replaceChildren();agents.forEach((a,i)=>{
   const el=document.createElement('input');el.type='number';el.min=0;el.max=t.rebuy_max||0;el.id='r'+i;el.placeholder='General';el.value=p?.overrides[a.bot]??'';$('each').append(a.name,el,document.createElement('br'));
  });budget()
 };
 $('plan').oninput=budget;
 $('store').onclick=handle(async()=>{verify();if([...$('plan').querySelectorAll('input')].some(el=>!el.reportValidity()))return;
 const p=budget();value(await db().from('dfc_bot_plan').upsert(p));plans=[p,...plans.filter(x=>x.tournament_id!==p.tournament_id)];status.textContent='Presupuesto guardado'});
 $('find').onclick=handle(async()=>{
  verify();const q=$('search').value.trim().toLowerCase();if(!q)return;
  const data=value(await rpc('dfc_bot_admin_report',{search_text:q}));
  $('report').textContent=(data.tables||[]).map(t=>t.name+' · '+t.id+' · Salidas $'+Number(t.spent_fc).toFixed(2)+' · Entradas $'+Number(t.returned_fc).toFixed(2)).join('\n')||'Sin mesas';
  $('event').replaceChildren();events.filter(t=>t.id===q||t.name.toLowerCase().includes(q)).forEach(t=>$('event').add(new Option(t.name+' · '+t.id,t.id)));$('event').onchange()
 });
 btn.onclick=handle(async()=>{
  if(running)return;
  box.showModal();fields.hidden=true;fields.disabled=true;session=accountId();status.textContent='Cargando…';$('report').textContent='';$('plan').hidden=true;
  const data=value(await rpc('dfc_bot_admin_report'));balances=data;
  events=value(await rpc('dfc_z37_admin_tournaments'));plans=value(await db().from('dfc_bot_plan').select('*'));
  const memory=value(await db().from('dfc_bot_training').select('*'));verify();
  for(const k of ['bots','agent','event'])$(k).replaceChildren();
  agents=(data.agents||[]).map((a,i)=>{
   const input=document.createElement('input');input.type='checkbox';input.id='b'+i;input.checked=true;$('bots').append(input,a.name);
   $('agent').add(new Option(a.name,a.id));
   const b={name:a.name,bot:a.id,enabled:true,temporary:{},permanent:{},stats:{},revision:0,...memory.find(m=>m.bot===a.id)};clean(b);return b;
  });
  fields.hidden=false;fields.disabled=false;show();status.textContent='Cartera de bots · $'+Number(data.fc).toFixed(2)+' · 💎 '+data.diamonds;
 });
};
})();
