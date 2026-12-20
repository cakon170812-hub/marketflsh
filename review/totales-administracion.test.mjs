
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {chromium,webkit} from 'playwright';
const c=readFileSync('fondo-infinito.js','utf8');
const start=c.indexOf('/* Private read-only totals');
assert.ok(start>0);
const section=c.slice(start);
for(const engine of [chromium,webkit]) test(engine.name()+' menu lifecycle, data and role gates',async()=>{
 const browser=await engine.launch();
 try{
  const p=await browser.newPage({viewport:{width:375,height:667},reducedMotion:'reduce'});
  await p.setContent('<main id="leaderPanel"><button id="dfcSendModulesOpen">Enviar módulos</button><section id="dfcSendModules" hidden><h4>Enviar</h4><button id="dfcInfiniteFcOpen">Fondo Infinito</button></section></main>');
  await p.addScriptTag({content:"let me={id:'leader',role:'leader'}, actual='leader', calls=[], change, mode='ok', release;const sb={auth:{getSession:async()=>({data:{session:{user:{id:actual}}}}),onAuthStateChange:cb=>change=cb},rpc:async name=>{calls.push(name);if(mode==='missing')return {error:{code:'PGRST202'}};if(mode==='denied')return {error:{code:'42501'}};if(mode==='hold')await new Promise(r=>release=r);return {data:{profile_count:27,as_of:'2026-12-20T16:00:00Z',flashcoin:{wallet:'10000.125',in_tables:'2',claimable:'8',total_with_tables:'10010.125'},diamonds:{wallet:'120',in_tables:'1.25',claimable:'9',total_with_tables:'130.25'}}}}};const show=()=>document.querySelector('#dfcSendModules').hidden=false;const hide=()=>document.querySelector('#dfcSendModules').hidden=true;const open=()=>document.querySelector('#leaderPanel').classList.add('active');const close=()=>document.querySelector('#leaderPanel').classList.remove('active');"});
  await p.addScriptTag({content:section});
  const totals=p.locator('#dfcAdminTotals'), fc=p.locator('#dfcAdminTotals button').nth(0), gems=p.locator('#dfcAdminTotals button').nth(1);
  assert.deepEqual(await p.evaluate(()=>calls),[]);
  await p.evaluate(()=>open());
  assert.deepEqual(await p.evaluate(()=>calls),[]);
  await p.evaluate(()=>show());
  await p.getByText('10,010.125 FC').waitFor();
  assert.match(await totals.textContent(),/Usuarios registrados \(incluye promotores\): 27/);
  assert.match(await totals.textContent(),/130.25 diamantes/);
  await fc.click();assert.equal(await fc.getAttribute('aria-expanded'),'true');assert.equal(await gems.getAttribute('aria-expanded'),'false');
  assert.equal(await totals.getByText('Cofres y premios pendientes').first().isVisible(),true);
  await gems.click();assert.equal(await gems.getAttribute('aria-expanded'),'true');
  await p.evaluate(()=>hide());await totals.waitFor({state:'detached'});
  await p.evaluate(()=>{mode='missing';show()});await totals.getByText(/Totales no disponibles/).waitFor();
  assert.doesNotMatch(await totals.textContent(),/10,010|130.25/);
  await p.evaluate(()=>{hide();mode='denied';show()});await totals.waitFor({state:'detached'});
  await p.evaluate(()=>{hide();mode='hold';show()});
  await p.waitForFunction(()=>typeof release==='function');
  await p.evaluate(()=>{actual='user';me={role:'user',id:'user'};change('SIGNED_IN',{user:{id:actual}});release()});
  await totals.waitFor({state:'detached'});
  const count=await p.evaluate(()=>calls.length);
  await p.evaluate(()=>{hide();close();open();show()});
  assert.equal(await p.evaluate(()=>calls.length),count);
  assert.deepEqual(await p.evaluate(()=>[...new Set(calls)]),['dfc_admin_distributed_totals']);
  assert.equal(await p.locator('#dfcInfiniteFcOpen').count(),1);
 }finally{await browser.close();}
});
