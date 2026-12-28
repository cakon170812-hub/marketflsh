const {chromium}=require('playwright'),assert=require('node:assert/strict');
(async()=>{const browser=await chromium.launch({headless:true,args:['--no-sandbox'],...(process.env.DFC_CHROME?{executablePath:process.env.DFC_CHROME}:{})});try{
const page=await browser.newPage({viewport:{width:844,height:390},reducedMotion:'reduce'});const errors=[];page.on('pageerror',e=>errors.push(e.message));await page.route('**/*',r=>r.abort());
await page.setContent('<style>body{margin:0}#dominoStage{position:relative;width:100vw;height:100vh;container-type:inline-size}.domino-inside-pot{position:absolute;top:19%;left:4%}.domino-seat{position:absolute;width:86px;height:60px;background:#234;color:white}.s4{left:8px;top:35%}.s3{left:45%;top:7%}.s2{right:8px;top:35%}.s1{left:8px;top:80%}#dominoSeats{position:absolute;inset:0}</style><div id="dominoTablePanel" class="active"><div id="dominoStage" data-table-room="test"><div class="domino-inside-pot"></div><div id="dominoSeats"><div class="domino-seat s4" data-seat-user="left">IZQUIERDA</div><div class="domino-seat s3" data-seat-user="top">ARRIBA</div><div class="domino-seat s2" data-seat-user="right">DERECHA</div><div class="domino-seat s1" data-seat-user="me">YO</div></div></div></div>');
await page.addScriptTag({path:'tournament-identity.js'});await page.addScriptTag({path:'table-pots.js'});
await page.evaluate(()=>{window.sample={me:'me',seats:[{user_id:'left'},{user_id:'top'},{user_id:'right'},{user_id:'me'}],tournament_visual:{id:'T',prize_pool:{total_fc:12.345,total_diamonds:1234567},confirmed_hand_pot:{hand_id:1,fee:20,amount:80,charged_count:4,charged_players:['left','top','right','me']}},hand:{id:1,status:'playing'}};dfcTablePots.syncState(sample,51,'me');});
for(const [width,height] of [[844,390],[640,320],[568,300],[390,844]]){
 await page.setViewportSize({width,height});await page.waitForTimeout(170);
 const bounds=await page.evaluate(()=>{const p=document.querySelector('.domino-inside-pot').getBoundingClientRect(),s=document.querySelector('.s4').getBoundingClientRect(),t=document.querySelector('.s3').getBoundingClientRect();return {potTop:p.top,potBottom:p.bottom,potRight:p.right,seatTop:s.top,topSeatLeft:t.left,topSeatBottom:t.bottom};});
 assert(bounds.potBottom<=bounds.seatTop-5,JSON.stringify({width,height,...bounds}));assert(bounds.potTop<height*.19,JSON.stringify(bounds));assert(bounds.potRight<=bounds.topSeatLeft||bounds.potTop>=bounds.topSeatBottom,JSON.stringify(bounds));
 assert.equal(await page.locator('#dfcUnifiedPots .dfc-pot-prizes').isVisible(),true);assert.match(await page.locator('.dfc-pot-diamonds b').textContent(),/diamantes/);console.log(width+'x'+height,'bote:',bounds.potTop,bounds.potBottom,'perfil:',bounds.seatTop);
}
await page.evaluate(()=>dfcTablePots.syncState({me:'me',hand:{id:2,status:'playing',pot:1.2,pot_diamonds:10}},51,'me'));await page.waitForTimeout(170);
assert.equal(await page.locator('#dfcUnifiedPots .dfc-pot-hand').isVisible(),false);assert.equal(await page.locator('#dfcUnifiedPots .dfc-pot-prizes').isVisible(),false);
assert.match(await page.locator('.dfc-pot-fc b').textContent(),/1.20 FC/);assert.deepEqual(errors,[]);console.log('PASS: cuatro tamaños, perfil izquierdo y superior libres, bote normal y de torneo.');
}finally{await browser.close()}})().catch(e=>{console.error(e);process.exitCode=1});

