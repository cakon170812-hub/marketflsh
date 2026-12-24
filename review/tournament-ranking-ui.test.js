'use strict';
const assert=require('node:assert/strict');
const {chromium}=require('playwright');
(async()=>{
 const browser=await chromium.launch({headless:true,args:['--no-sandbox']});
 try{
  const page=await browser.newPage({viewport:{width:375,height:760}});
  await page.route('http://fixture.test/**',r=>r.fulfill({status:200,contentType:'text/html',body:'<div id="stage"><div class="domino-live-top-controls"></div></div>'}));
  await page.goto('http://fixture.test/');
  await page.evaluate(()=>{
   window.rankFixture={ranking_mode:'copa_points',state:'running',eliminated:1,ranking:[
    {position:1,player_name:'Ana',points:80,diamonds:20,is_me:true,tie_pending:true,position_final:false,player_status:'playing'},
    {position:1,player_name:'Carlos',points:80,diamonds:20,is_me:false,tie_pending:true,position_final:false,player_status:'playing'},
    {position:3,player_name:'Beto',points:70,diamonds:100,is_me:false,tie_pending:false,position_final:false,player_status:'playing'},
    {position:4,player_name:'Eva',points:1000,diamonds:0,is_me:false,tie_pending:false,position_final:false,player_status:'rebuy_window'}
   ],history:[]};
   window.sb={rpc:async(name)=>name==='dfc_z39_tournament_ranking_panel'?{data:window.rankFixture}:{data:[]}};
  });
  await page.addScriptTag({path:__dirname+'/../z37-ui.js'});
  await page.evaluate(()=>window.dfcZ37UI.syncTournamentRanking({id:'event'},document.querySelector('#stage')));
  await page.getByRole('button',{name:'Ver clasificación del torneo'}).click();
  await page.getByRole('columnheader',{name:'Puntos'}).waitFor();
  const rows=page.locator('#dfcRankingActive tbody tr');
  await rows.nth(3).waitFor();
  assert.match(await rows.nth(0).innerText(),/1\. · empate[\s\S]*Ana[\s\S]*80[\s\S]*20/);
  assert.match(await rows.nth(2).innerText(),/Beto[\s\S]*70[\s\S]*100/);
  assert.match(await rows.nth(3).innerText(),/Espera recompra/);
  await page.getByText('Tu puesto provisional: 1 / 4',{exact:true}).waitFor();
  await page.evaluate(()=>{window.rankFixture.ranking.forEach(r=>r.is_me=false);window.rankFixture.state='settlement_pending';});
  await page.getByText('Desempate pendiente · mano gratis.',{exact:true}).waitFor({timeout:7000});
  assert.equal(await page.locator('[data-position]').isVisible(),false);
  console.log('PASS live ranking UI: points, diamonds, shared positions, rebuy, spectator and tiebreak (mock RPC)');
 }finally{await browser.close();}
})().catch(e=>{console.error(e);process.exitCode=1});
