const assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm'),path=require('node:path');
const {confirmedHand,select}=require('../table-pots.js');
let checks=0;const eq=(a,b)=>{assert.equal(a,b);checks++};
const s={tournament_visual:{id:'T',prize_pool:{total_fc:.1,total_diamonds:99},confirmed_hand_pot:{hand_id:3,fee:15,amount:60,charged_count:4,charged_players:['a','b','c','d']}},hand:{id:3,status:'shuffling'},seats:['a','b','c','d'].map(user_id=>({user_id,name:user_id.toUpperCase()}))};
eq(confirmedHand(s).total,60);eq(select(s,null,s.tournament_visual.prize_pool).diamonds,99);eq(select(s,null,s.tournament_visual.prize_pool).fc,.1);
const bad=structuredClone(s);bad.tournament_visual.confirmed_hand_pot.amount=59;eq(confirmedHand(bad),null);bad.tournament_visual.confirmed_hand_pot.amount=60;bad.tournament_visual.confirmed_hand_pot.charged_players=['a','a','c','d'];eq(confirmedHand(bad).players.length,0);bad.hand.status='settled';eq(confirmedHand(bad),null);
let clock=1700000000000,scheduled=[],appended=[],animations=[],intervals=[];
class E{constructor(){this.dataset={};this.textContent='';this.style={setProperty(){}};this.children=[];this.removed=false;}setAttribute(){}append(...els){this.children.push(...els);}remove(){this.removed=true;}attachShadow(){const b=new E(),detail=new E();this.shadowRoot={querySelector:q=>q==='b'?b:detail};return this.shadowRoot;}getBoundingClientRect(){return {width:90,height:50,left:10,top:10};}animate(){let resolve;const finished=new Promise(r=>resolve=r);animations.push(resolve);return{finished};}}
const value=new E(),stage=new E(),seats=s.seats.map(x=>{let e=new E();e.dataset.seatUser=x.user_id;return e;});
const doc={hidden:false,body:{append:e=>appended.push(e)},createElement:()=>new E(),getElementById:id=>id==='dominoStage'?stage:null,querySelector:q=>q.includes('hand-value')?value:null,querySelectorAll:()=>seats,addEventListener(){}};
const sandbox={window:{},document:doc,Intl,Date,matchMedia:()=>({matches:false}),mfDominoNow:()=>clock,setTimeout:(fn,ms)=>scheduled.push({fn,at:clock+ms}),clearTimeout:id=>{scheduled[id-1].fn=()=>{}},setInterval:fn=>intervals.push(fn),clearInterval:id=>{intervals[id-1]=()=>{}}};
let code=fs.readFileSync(path.join(__dirname,'../table-pots.js'),'utf8');code=code.slice(code.indexOf('/* Torneo: reutiliza el arte'));vm.runInNewContext(code,sandbox);
const sync=()=>sandbox.window.dfcTournamentTemporal.sync(s,11,'a'),count=type=>appended.filter(n=>!n.removed&&n.dataset.dfcTemporalOrb===type).length;
(async()=>{
sync();eq(count('contribution'),4);eq(value.textContent,'💎 0');sync();eq(count('contribution'),4);
for(let i=0;i<4;i++){animations[i]();await Promise.resolve();eq(value.textContent,'💎 '+((i+1)*15));}
eq(count('contribution'),0);sync();eq(count('contribution'),0);
s.hand=null;s.tournament_visual.confirmed_hand_pot=null;s.tournament_visual.rebuy_wait={count:2,deadline:new Date(clock+30000).toISOString()};sync();eq(count('wait'),1);eq(appended.at(-1).shadowRoot.querySelector('b').textContent,'0:30');
clock+=1000;intervals.forEach(f=>f());eq(appended.at(-1).shadowRoot.querySelector('b').textContent,'0:29');
s.tournament_visual.rebuy_wait={count:0};s.tournament_visual.round_transition={hand_id:3,until:new Date(clock+4000).toISOString(),eliminated:[{name:'B',level:2}]};sync();eq(count('wait'),0);eq(appended.at(-1).dataset.dfcTemporalRanking,'');eq(appended.at(-1).removed,false);
clock+=3999;scheduled.filter(t=>t.at<=clock).forEach(t=>t.fn());eq(appended.at(-1).removed,false);clock+=1;scheduled.filter(t=>t.at<=clock).forEach(t=>t.fn());eq(appended.at(-1).removed,true);
s.tournament_visual.round_transition=null;s.hand={id:4,status:'shuffling'};s.tournament_visual.confirmed_hand_pot={hand_id:4,fee:20,amount:80,charged_count:4,charged_players:['a','b','c','d']};sync();eq(count('contribution'),4);sandbox.window.dfcTournamentTemporal.clear();eq(count('contribution'),0);eq(value.textContent,'💎 80');

const temporal=sandbox.window.dfcTournamentTemporal;
const start=performance.now();
for(let i=5;i<10005;i++){
 s.hand={id:i,status:'shuffling'};s.tournament_visual.confirmed_hand_pot={hand_id:i,fee:20,amount:80,charged_count:4,charged_players:['a','b','c','d']};
 sync();assert.equal(count('contribution'),4);sync();assert.equal(count('contribution'),4);
 const done=animations.splice(0);for(const finish of done)finish();await Promise.resolve();
 assert.equal(count('contribution'),0);assert.equal(value.textContent,'💎 80');
 appended=appended.filter(x=>!x.removed);
}
console.log('10000 manos consecutivas con doble sincronización: sin nodos activos al terminar,', (performance.now()-start).toFixed(0),'ms; DOM simulado');
const begin=performance.now();for(let i=0;i<100000;i++)select(s,null,{total_fc:.1,total_diamonds:99});console.log('100000 cálculos locales de visual:',(performance.now()-begin).toFixed(1),'ms (no es una prueba de red)');
console.log(checks,'comprobaciones correctas; reloj/DOM simulados, ninguna petición real');
})().catch(e=>{console.error(e);process.exitCode=1});
