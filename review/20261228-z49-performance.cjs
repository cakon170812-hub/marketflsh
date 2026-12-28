const vm=require('node:vm'),fs=require('node:fs'),assert=require('node:assert/strict');
const html=fs.existsSync('index.html')?fs.readFileSync('index.html','utf8'):null;
const slice=(s,a,b)=>{let i=s.indexOf(a),j=s.indexOf(b,i);assert(i>=0&&j>i);return s.slice(i,j)};
const f=html?{seq:html.match(/<script id="dfc012h-sequence">([\s\S]+?)<\/script>/)[1],play:slice(html,'async function dominoPlayTile(','async function dominoPass()'),pass:slice(html,'let dfcZ49LastAutoPass=','function dominoHandleMoveEffects(')}:require('./fragments49.json');
let clock=100000,seq=0,raf=new Map(),timers=new Map(),intervals=new Map(),sounds=0,reads=0,flights=0;
const nodes=new Map();
class El{
 constructor(){this.style={};this.className='';this.children=[];this.classList={add(){},remove(){},toggle(){}};this.textContent='';}
 append(e){e.parent=this;this.children.push(e);if(e.id)nodes.set(e.id,e)}
 replaceChildren(){this.children=[]}
 querySelectorAll(q){return this.children.filter(e=>e.className===q.slice(1))}
 remove(){if(this.parent)this.parent.children=this.parent.children.filter(e=>e!==this)}
 getBoundingClientRect(){return {width:640,height:320}}
 animate(){flights++;return {finished:Promise.resolve()}}
}
nodes.set('dominoStage',new El());nodes.set('dominoTablePanel',new El());
const ctx={console,document:{hidden:false,getElementById:id=>nodes.get(id),createElement:()=>new El(),querySelectorAll:()=>[]},window:{dfc012jSound(){sounds++}},Date:{now:()=>clock,parse:Date.parse},performance:{now:()=>clock},requestAnimationFrame(fn){let n=++seq;raf.set(n,fn);return n},cancelAnimationFrame(n){raf.delete(n)},setTimeout(fn){let n=++seq;timers.set(n,fn);return n},clearTimeout(n){timers.delete(n)},setInterval(fn){let n=++seq;intervals.set(n,fn);return n},clearInterval(n){intervals.delete(n)},getComputedStyle:()=>({transform:'none'}),loadDominoState:async()=>{reads++}};
vm.createContext(ctx);vm.runInContext(f.seq,ctx);
const state=(id,n,status='shuffling',assigned=true)=>({hand:{id,status,play_starts_at:new Date(clock+10000).toISOString(),my_tiles:assigned?Array(7).fill([1,2]):[],board:[],me_in_hand:true},seats:Array.from({length:n},(_,i)=>({user_id:i+1,state:'active',tile_count:assigned?7:0}))});
function frame(delta){clock+=delta;const batch=[...raf.values()];raf.clear();batch.forEach(fn=>fn(clock));}
for(let i=1;i<=120;i++){
 let n=2+(i%3),before=flights;
 ctx.window.dfc07VisualUpdate(state(i,n));assert.equal(raf.size,1);
 for(let t=0;t<200;t++)frame(16);
 assert.equal(flights-before,n*7);assert.equal(raf.size,0);assert.equal(timers.size,0);
 ctx.window.dfc07VisualUpdate(state(i,n,'playing'));assert.equal(raf.size,0);
}
ctx.window.dfc07VisualUpdate(state(999,4,'shuffling',false));assert.equal(intervals.size,1);
clock+=8000;[...intervals.values()].forEach(fn=>fn());assert.equal(intervals.size,0);
assert.ok(nodes.get('dfc012c-scene').children.some(e=>e.textContent==='CONFIRMANDO REPARTO'));
ctx.window.dfc07VisualUpdate(state(999,4,'playing'));assert.equal(timers.size,0);assert.equal(raf.size,0);
let callbacks=[],passCalls=0;
const pc={document:{hidden:false},dominoCurrentTableId:261,dominoState:{me:'a',hand:{id:1,status:'playing',turn_user_id:'a',turn_deadline:'d1',my_tiles:[[1,2]]}},dominoAutoPassTimer:null,dominoTileLegal:()=>false,setTimeout(fn){callbacks.push(fn);return 1},sb:{rpc:async()=>{passCalls++;return {error:null}}},loadDominoState:async()=>{}};
vm.createContext(pc);vm.runInContext(f.pass,pc);
(async()=>{
 for(let i=0;i<100;i++)pc.dominoScheduleAutoPass();assert.equal(callbacks.length,1);await callbacks.shift()();
 for(let i=0;i<100;i++)pc.dominoScheduleAutoPass();assert.equal(callbacks.length,0);assert.equal(passCalls,1);
 pc.dominoState.hand.turn_deadline='d2';pc.dominoScheduleAutoPass();pc.dominoCurrentTableId=262;await callbacks.shift()();assert.equal(passCalls,1);
 let rpc=0,read=0,confirmed=0,errors=0;
 const c={console,window:{},performance:{now:()=>0},Date,dominoCurrentTableId:261,mfDominoPlayPending:false,dfcLive:true,dominoState:null,dominoTileSides:()=>({right:true}),dominoHideDropZones(){},playDominoInvalidSound(){},playDominoClackSound(){},dominoSetSyncState(){},dfcZ11FlyTile:()=>({confirm(){confirmed++},reject(){errors++},cancel(){errors++}}),setTimeout:()=>1,clearTimeout(){},sb:{rpc:async()=>{rpc++;return {data:{},error:null}}},loadDominoState:async()=>{read++;c.dominoState.hand.board.push({a:6,b:6});c.dominoState.hand.my_tiles.pop();return c.dominoState}};
 vm.createContext(c);vm.runInContext(f.play,c);
 for(let k=0;k<100;k++){c.dominoState={me:'a',hand:{id:k+1,status:'playing',turn_user_id:'a',my_tiles:[[6,6],[6,5]],board:[]}};await Promise.all([c.dominoPlayTile(0),c.dominoPlayTile(0)]);}
 assert.equal(rpc,100);assert.equal(read,100);assert.equal(confirmed,100);assert.equal(errors,0);assert.equal(c.mfDominoPlayPending,false);
 console.log('PASS Z49: 120 manos 2/3/4 jugadores, reparto sin acumulación, espera estática, 100 jugadas sin duplicación, pase único y mesa anterior descartada.');
})().catch(e=>{console.error(e);process.exitCode=1});
