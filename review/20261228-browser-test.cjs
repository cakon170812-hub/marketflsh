const {chromium}=require('playwright');const assert=require('node:assert/strict');const fs=require('node:fs');const path=require('node:path');
(async()=>{const browser=await chromium.launch({...(process.env.DFC_CHROME?{executablePath:process.env.DFC_CHROME}:{}),headless:true,args:['--no-sandbox']});
try{
for(const reducedMotion of ['no-preference','reduce']){
 const p=await browser.newPage({viewport:{width:844,height:390},reducedMotion});const errors=[];p.on('pageerror',e=>errors.push(e.message));
 await p.route('https://dfc.test/**',route=>route.fulfill({status:200,contentType:route.request().url().endsWith('.css')?'text/css':'text/html',body:route.request().url().endsWith('.css')?fs.readFileSync(path.join(__dirname,'../orbita-art.css'),'utf8'):'<!doctype html><html><body></body></html>'}));
 await p.goto('https://dfc.test/');
 await p.setContent('<style>body{margin:0;background:#05132c;color:white}#dominoStage{position:relative;width:100vw;height:100vh;container-type:inline-size}.domino-inside-pot{position:absolute;left:20px;top:130px}.domino-seat{position:absolute;width:95px;height:52px;background:#38557a;display:grid;place-items:center}.domino-seat:nth-child(1){top:20px;left:360px}.domino-seat:nth-child(2){top:165px;right:10px}.domino-seat:nth-child(3){bottom:20px;left:360px}.domino-seat:nth-child(4){top:165px;left:130px}</style><div id="dominoTablePanel" class="active"><div id="dominoStage"><div class="domino-live-top-controls"></div><div class="domino-inside-pot"></div><div id="dominoSeats">'+['a','b','c','d'].map(x=>'<div class="domino-seat" data-seat-user="'+x+'"><span class="dfc-profile-currency-row">'+x+'</span></div>').join('')+'</div></div></div>');
 await p.addScriptTag({path:path.join(__dirname,'../tournament-identity.js')});await p.addScriptTag({path:path.join(__dirname,'../table-pots.js')});
 await p.evaluate(()=>{window.base={me:'a',seats:['a','b','c','d'].map(user_id=>({user_id,name:user_id.toUpperCase()})),tournament_visual:{id:'event',prize_pool:{total_fc:.10,total_diamonds:99},confirmed_hand_pot:{hand_id:1,fee:15,amount:60,charged_count:4,charged_players:['a','b','c','d']}},hand:{id:1,status:'shuffling'}};window.sync=(s=window.base)=>dfcTablePots.syncState(s,11,'a');sync();});
 const value=p.locator('.dfc-pot-hand-value');
 assert.equal(await p.locator('.dfc-pot-diamonds b').textContent(),'99 diamantes');
 assert.equal(await p.locator('.dfc-pot-fc b').textContent(),'0.10 FC');
 if(reducedMotion==='no-preference'){
  assert.equal(await p.locator('[data-dfc-temporal-orb="contribution"]').count(),4);
  assert.equal(await value.textContent(),'💎 0');
  await p.evaluate(()=>sync());assert.equal(await p.locator('[data-dfc-temporal-orb="contribution"]').count(),4);
 }
 await p.waitForTimeout(1550);assert.equal(await value.textContent(),'💎 60');assert.equal(await p.locator('[data-dfc-temporal-orb="contribution"]').count(),0);
 await p.evaluate(()=>{base.tournament_visual.prize_pool={total_fc:.30,total_diamonds:99};sync();});assert.equal(await p.locator('.dfc-pot-fc b').textContent(),'0.30 FC');
 await p.evaluate(()=>{base.hand=null;base.tournament_visual.confirmed_hand_pot=null;base.tournament_visual.rebuy_wait={count:2,deadline:new Date(Date.now()+2000).toISOString()};sync()});
 assert.equal(await p.locator('[data-dfc-temporal-orb="wait"]').count(),1);
 await p.evaluate(()=>{base.tournament_visual.rebuy_wait={count:0};base.tournament_visual.round_transition={hand_id:1,until:new Date(Date.now()+4000).toISOString(),eliminated:[{name:'Jugador B',level:2}]};sync()});
 assert.equal(await p.locator('[data-dfc-temporal-orb="wait"]').count(),0);assert.equal(await p.locator('[data-dfc-temporal-ranking]').count(),1);
 await p.waitForTimeout(4050);assert.equal(await p.locator('[data-dfc-temporal-ranking]').count(),0);
 await p.evaluate(()=>{base.hand={id:2,status:'shuffling'};base.tournament_visual.round_transition=null;base.tournament_visual.confirmed_hand_pot={hand_id:2,fee:20,amount:80,charged_count:4,charged_players:['a','b','c','d']};sync()});
 await p.waitForTimeout(1500);assert.equal(await value.textContent(),'💎 80');
 await p.evaluate(()=>{const st=performance.now();for(let i=0;i<1000;i++)sync();window.duration=performance.now()-st});console.log(reducedMotion,'1000 snapshots DOM:',(await p.evaluate(()=>duration)).toFixed(1),'ms');
 assert.equal(await p.locator('[data-dfc-temporal-orb="contribution"]').count(),0);
 await p.evaluate(()=>{dfcTablePots.reset();document.getElementById('dominoTablePanel').classList.remove('active');});assert.equal(await p.locator('[data-dfc-temporal-orb]').count(),0);
 assert.deepEqual(errors,[]);await p.close();
}
console.log('PASS: aportes, duplicación, aumento, premio, recompra, ranking 4s, movimiento reducido y limpieza. Sin red a Supabase.');
}finally{await browser.close()}})().catch(e=>{console.error(e);process.exitCode=1});
