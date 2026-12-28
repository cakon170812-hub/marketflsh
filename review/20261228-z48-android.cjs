const vm=require('node:vm'),assert=require('node:assert/strict'),fs=require('node:fs');
const html=fs.existsSync('index.html')?fs.readFileSync('index.html','utf8'):null;
const slice=(s,a,b)=>s.slice(s.indexOf(a),s.indexOf(b,s.indexOf(a)));
const drag=html?slice(html,'function dfcCancelDragFrame','async function dominoPlaySelectedSide'):fs.readFileSync('drag48.js','utf8');
const read=html?slice(html,'async function dfcReadDominoState','async function loadDominoState'):fs.readFileSync('read48.js','utf8');
const fit=html?slice(fs.readFileSync('domino-table-styles.js','utf8'),'function fitGallery','const artworkByStyle'):fs.readFileSync('fit48.js','utf8');
let frames=new Map(),seq=0,ghost,plays=0,writes=0;
const style=()=>({getPropertyValue(){return ''},getPropertyPriority(){return ''},setProperty(k,v){this[k]=v; if(k==='transform')writes++},removeProperty(k){delete this[k]}});
const cl=()=>({add(){},remove(){},contains(){return true}});
const rect={left:20,top:200,width:30,height:60,right:50,bottom:260};
const board={getBoundingClientRect:()=>({left:50,top:50,right:500,bottom:180,width:450,height:130}),querySelector:()=>null};
const piece={dataset:{dominoTile:'0'},style:style(),classList:cl(),events:{},addEventListener(n,fn){this.events[n]=fn},getBoundingClientRect:()=>rect,setPointerCapture(){},releasePointerCapture(){},cloneNode(){return ghost={style:style(),classList:cl(),removeAttribute(){},setAttribute(){},isConnected:true,remove(){this.isConnected=false}}}};
const hand={querySelectorAll:()=>[piece],getBoundingClientRect:()=>rect};
const ctx={console,window:{},document:{body:{append(){}}},$:(id)=>id==='dominoHand'?hand:board,dominoState:{hand:{id:1,status:'playing',turn_user_id:'u',my_tiles:[[6,6]]},me:'u'},dominoDragState:null,mfDominoPlayPending:false,dominoSelectedTile:null,dominoHideDropZones(){},dominoSetDropZones(){},playDominoPickSound(){},resumeAudioOnGesture(){},dominoSideAtPoint:()=> 'right',dominoTileSides:()=>({right:true}),dominoPlayTile:async()=>{plays++},requestAnimationFrame(fn){const id=++seq;frames.set(id,fn);return id},cancelAnimationFrame(id){frames.delete(id)},setTimeout,clearTimeout};
vm.createContext(ctx);vm.runInContext(drag,ctx);ctx.dominoBindHandInteractions();
const event=(x,y)=>({clientX:x,clientY:y,pointerId:1,button:0,preventDefault(){}});
(async()=>{
 for(let run=0;run<100;run++){
  piece.events.pointerdown(event(30,220));
  for(let i=0;i<100;i++)piece.events.pointermove(event(100+i,100));
  assert.equal(frames.size,1);
  const before=writes;const batch=[...frames.values()];frames.clear();batch.forEach(fn=>fn());
  assert.equal(writes,before+1);assert.equal(ghost.style.transform,'translate3d(189px,80px,0)');
  piece.events.pointermove(event(210,110));assert.equal(frames.size,1);
  if(run%2===0){await piece.events.pointerup(event(230,110));assert.equal(plays,run/2+1)}
  else piece.events.pointercancel(event(230,110));
  assert.equal(frames.size,0);assert.equal(ghost.isConnected,false);assert.equal(ctx.dominoDragState,null);
 }
 const values={};const st={clientWidth:680,clientHeight:320,style:{getPropertyValue:k=>values[k],setProperty(k,v){values[k]=v}},setAttribute(){},removeAttribute(){}};
 const scene={style:{getPropertyValue:k=>values[k],setProperty(k,v){values[k]=v}}};
 let native=true;const f={stage:st,scene,document:{documentElement:{classList:{contains:()=>native}}}};
 vm.createContext(f);vm.runInContext(fit,f);f.fitGallery({naturalWidth:1600,naturalHeight:900});assert.equal(values['--dfc-scene-width'],'680px');assert.equal(values['--dfc-scene-height'],'320px');native=false;f.fitGallery({naturalWidth:1600,naturalHeight:900});assert.ok(parseFloat(values['--dfc-scene-width'])<680);native=true;st.clientWidth=1000;f.fitGallery({naturalWidth:1600,naturalHeight:900});assert.ok(parseFloat(values['--dfc-scene-width'])<1000);
 let aborted=0,timers=new Map(),tid=0;const r={AbortController,sb:{rpc(){return {abortSignal(signal){signal.addEventListener('abort',()=>aborted++);return new Promise(()=>{})}}}},setTimeout(fn){const n=++tid;timers.set(n,fn);return n},clearTimeout(n){timers.delete(n)}};
 vm.createContext(r);vm.runInContext(read,r);const promise=r.dfcReadDominoState(261);[...timers.values()].forEach(fn=>fn());const result=await promise;assert.match(result.error.message,/agotada/);assert.equal(aborted,1);assert.equal(timers.size,0);
 console.log('PASS: 10.000 movimientos / 100 arrastres; último puntero, cancelación, una sola jugada, zonas de pantalla y timeout de lectura.');
})().catch(e=>{console.error(e);process.exitCode=1});
