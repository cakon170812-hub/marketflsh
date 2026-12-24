'use strict';
const assert=require('node:assert/strict');
const {chromium}=require('playwright');
(async()=>{
 const browser=await chromium.launch({headless:true,args:['--no-sandbox']});
 try{
  const run=async(mode,spectator)=>{
   const page=await browser.newPage({reducedMotion:'reduce'});
   const errors=[];page.on('pageerror',e=>errors.push(e.message));
   await page.setContent('<div id="dominoTablePanel" class="active"><div id="dominoStage" style="width:400px;height:400px"><div class="domino-live-top-controls"></div><div class="domino-inside-pot"></div><div id="dominoSeats"><div class="domino-seat" data-seat-user="a" style="width:80px;height:40px"><div class="dfc-profile-currency-row"><span class="dfc-z163-guest-gems">10</span></div></div><div class="domino-seat" data-seat-user="b" style="width:80px;height:40px"><div class="dfc-profile-currency-row"><span class="dfc-z163-guest-gems">8</span></div></div></div></div></div>');
   await page.evaluate(({mode,spectator})=>{
    window.orbs=[];window.sounds=0;window.legacy=[];
    window.DFC_Z163Audio=()=>window.sounds++;
    window.DFC_Z163={onSync:(data)=>window.legacy.push(data.passes)};
    window.dfcIsTournamentState=s=>s?.config?.id===30000;
    window.user=spectator?'watcher':'a';
    window.st={config:{id:mode==='tournament'?30000:1,mode},hand:{id:14,status:'playing'},diamond_imports:[],copa_imports:[]};
    if(mode==='tournament')window.st.tournament_display={id:'t',table:12,hand:14,balances:{a:10,b:8},passes:[]};
    new MutationObserver(ms=>{for(const m of ms)for(const n of m.addedNodes)if(n.nodeType===1&&n.classList.contains('dfc-tg45-orb'))window.orbs.push(n.textContent)}).observe(document.body,{childList:true,subtree:true});
   },{mode,spectator});
   await page.addScriptTag({path:__dirname+'/../table-pots.js'});
   await page.evaluate(()=>{
    const sync=()=>window.dfcTablePots.syncState(window.st,12,window.user);sync();
    window.st.diamond_imports=[{id:'diamond-pass:101',kind:'pass',payer:'b',recipient:'a',points:.99,debited:1}];
    window.st.copa_imports=[{id:'pass:101',kind:'pass',payer:'b',recipient:'a',points:5},{id:'capicua:14:a',kind:'capicua',payer:null,recipient:'a',points:30}];
    if(window.st.tournament_display)window.st.tournament_display.passes=[{key:'101',from:'b',to:'a',paid:.99}];
    sync();sync();window.DFC_Z163.onSync({passes:[{key:'z15-pass:101:table:sender'},{key:'unrelated'}]},12);
   });
   assert.equal(await page.evaluate(()=>window.dfcCopaImportQueue.pending(12,14)),true);
   await page.waitForFunction(()=>window.orbs.length===3);
   await page.waitForFunction(()=>!window.dfcCopaImportQueue.pending(12,14));
   await page.evaluate(()=>window.dfcTablePots.syncState(window.st,12,window.user));
   const result=await page.evaluate(()=>({orbs:window.orbs,sounds:window.sounds,legacy:window.legacy}));
   assert.equal(result.orbs.length,3);
   assert.match(result.orbs[0],/0[,.]99.*PASE DIAMANTES.*−1/);
   assert.match(result.orbs[1],/\+5.*PASE · COPA/);
   assert.match(result.orbs[2],/\+30.*CAPICÚA/);
   assert.equal(result.sounds,3);
   assert.equal(result.legacy[0][0].key,'');assert.equal(result.legacy[0][1].key,'unrelated');
   assert.deepEqual(errors,[]);
   await page.evaluate(()=>{window.dfcTablePots.reset();window.DFC_Z163.onSync({passes:[{key:'z15-pass:101:table:sender'}]},12)});
   assert.equal(await page.evaluate(()=>window.legacy.at(-1)[0].key),'z15-pass:101:table:sender');
   await page.close();return result.orbs;
  };
  const results=await Promise.all(['normal','paid_pass','points','tournament'].flatMap(mode=>[run(mode,false),run(mode,true)]));
  results.forEach(result=>assert.deepEqual(result,results[0]));
  console.log('PASS: same exact confirmed diamond and Copa visual amounts in all four modes, seated players and spectators, queue releases and legacy duplicate suppression (mock snapshots).');
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
