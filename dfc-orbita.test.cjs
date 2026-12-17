const assert=require('node:assert/strict')
const nodes={},timers=[],mock=s=>nodes[s]??={style:{setProperty(){}},classList:{toggle(k,b){this[k]=b}},add(){},after(){},click(){this.onclick()},attachShadow(){return this},querySelector:mock,append(){}}
let owner='a',orbitHandles,when=Date.now()+300000,charges=0
const accountId=()=>owner,$=mock,Option=class{},document={createElement:mock,body:mock('body'),querySelectorAll:()=>[],addEventListener(){}},addEventListener=()=>{},setInterval=f=>timers.push(f),innerWidth=390,innerHeight=844
const rpc=async fn=>({data:['a','b'].map(id=>({id,name:'Torneo '+id,tournament_id:id,design:'Órbita',server_now:new Date().toISOString(),starts_at:new Date(when).toISOString(),can_register:true,signup_mode:'both',entry_fc:5,entry_diamonds:100}))})
const registerTournament=async t=>{charges++;t.my_registered=true}
eval(require('fs').readFileSync('z37-ui.js','utf8').split('let orbitHandles=()=>false;')[1].split('function boot(){style();buttons();startOrbit();')[0]+';startOrbit()')
setImmediate(async()=>{
 assert.equal(nodes.section.hidden,false)
 assert.equal(nodes['#cost'].textContent,'Suscríbete con $5.00 + 💎 100')
 $('#next').click();assert.equal($('#name').textContent,'Torneo b')
 $('#all').click();assert(nodes.section.classList.mini)
 $('#orb').onkeydown({key:'ArrowLeft'});assert.equal($('#name').textContent,'Torneo a')
 $('#orb').onkeydown({key:'Enter'});assert(!nodes.section.classList.mini)
 $('#all').click();when=Date.now()-1;await timers[1]();timers[0]()
 assert.equal(nodes.time.textContent,'00:00');assert(!nodes.section.classList.mini)
 await Promise.all([$('#cta').onclick(),$('#cta').onclick()]);assert.equal(charges,1)
 owner='';timers[0]();assert(nodes.section.hidden)
 console.log('OK')
})
