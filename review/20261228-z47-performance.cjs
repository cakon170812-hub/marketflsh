const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict');
const html=fs.readFileSync('index.html','utf8'), script=fs.readFileSync('script.js','utf8');
const slice=(s,a,b)=>{const i=s.indexOf(a),j=s.indexOf(b,i);assert(i>=0&&j>i,[a,b]);return s.slice(i,j)};
const helpers=slice(html,'function dfcR17Text','function dominoTurnRingUpdate');
const mini=slice(html,'function renderDominoMiniChat','async function loadDominoChat');
const chat=slice(html,'let dfcZ47ChatPending','function dominoUpdateLiveControls');
const scoreCode=slice(script,' function drawScore(data){',' function text(tag');
let writes=0;
class E{
 constructor(){this.dataset={};this.attrs=new Map();this._text='';this._html='';this.hidden=false;}
 get textContent(){return this._text}set textContent(v){this._text=String(v);writes++}
 get innerHTML(){return this._html}set innerHTML(v){this._html=v;writes++}
 getAttribute(k){return this.attrs.get(k)??null}setAttribute(k,v){this.attrs.set(k,String(v));writes++}
 hasAttribute(k){return this.attrs.has(k)}toggleAttribute(k,v){if(v)this.attrs.set(k,'');else this.attrs.delete(k);}
 replaceChildren(){writes++}get scrollHeight(){return 10}set scrollTop(v){}
}
const make=()=>new E(), nodes={dominoMiniChatList:make(),dominoMiniChatCount:make(),dominoTablePanel:{classList:{contains:x=>x==='active'}}};
const rows=[{user_id:'a',kind:'text',message:'hola',full_name:'A'}];
let clock=10000, calls=0, blocked=0, renders=0, release=[];
const ctx={console,document:{hidden:false,createElement:make},Date:{now:()=>clock,parse:Date.parse},$:(id)=>nodes[id],esc:String,dominoState:{me:'b'},dominoCurrentTableId:4,dfcChannelEpoch:1,
 dfcZ28SeenReactionTable:0,dfcZ28ReactionPrimed:false,dfcZ28SeenReactionKeys:new Set(),dominoTableMessageLastId:'',dominoTableMessageCheckAt:0,dominoUserMessageCache:new Map(),
 dfcZ28ActiveMessages:x=>x,dfcVisibleMessages:x=>x,dfcReloadBlocked:async()=>{blocked++},dominoUpdateUserMessageButtons:()=>renders++,
 dominoShowSeatMessage(){},sb:{rpc:()=>{calls++;return new Promise(r=>release.push(r))}}};
vm.createContext(ctx);vm.runInContext(helpers+mini+chat,ctx);
ctx.renderDominoMiniChat(rows);const stable=writes;
for(let k=0;k<10000;k++)ctx.renderDominoMiniChat(rows);
assert.equal(writes,stable,'chat DOM no se reconstruye si no cambia');
ctx.renderDominoMiniChat([{...rows[0],message:'nuevo'}]);assert.equal(writes,stable+1);
(async()=>{
 const users=Array.from({length:1000},()=>ctx.syncDominoTableMessages(true));
 assert.equal(calls,1,'1000 solicitudes simultáneas comparten una consulta');
 release.shift()({data:rows,error:null});await Promise.all(users);assert.equal(blocked,1);assert.equal(renders,1);
 const abandoned=ctx.syncDominoTableMessages(true);ctx.dfcChannelEpoch++;
 const current=ctx.syncDominoTableMessages(true);assert.equal(calls,3);
 release.shift()({data:[{...rows[0],message:'mesa anterior'}],error:null});await abandoned;assert.equal(renders,1);
 release.shift()({data:rows,error:null});await current;assert.equal(renders,2);
 ctx.document.hidden=true;await ctx.syncDominoTableMessages(true);assert.equal(calls,3);
 const seats=Array.from({length:4},(_,k)=>{const label=make(),balance=make();return {dataset:{realSeat:String(k+1)},querySelector:q=>q==='.dfc-seat-points'?label:balance,label}});
 const format=new Intl.NumberFormat('es-DO');
 const pointContext={...ctx,format,money:format,score:make(),flashCoinPot:make(),diamondPot:make(),basePot:make(),pots:make(),panel:make(),
 window:{dfcTablePots:{syncPoints(){}}},current:()=>4,me:{id:'a'},stage:{querySelectorAll:()=>seats},pointFlow:null};
 vm.createContext(pointContext);vm.runInContext(helpers+scoreCode,pointContext);
 for(const scoring_mode of ['individual','unidos']){
   const state={match_id:1,target:200,state:'playing',capacity:4,live_pot_fc:12,live_pot_diamonds:150,scoring_mode,players:seats.map((x,i)=>({seat:i+1,points:10*i}))};
   pointContext.drawScore(state);const start=writes;
   for(let i=0;i<10000;i++)pointContext.drawScore(state);
   assert.equal(writes,start,'marcador '+scoring_mode+' sin mutaciones repetidas');
   state.players[0].points=100;pointContext.drawScore(state);assert.equal(seats[0].label.textContent,'100');
   state.players[0].points=75;pointContext.drawScore(state);assert.equal(seats[0].label.textContent,'75');
 }
 assert.match(script,/Math\.min\(total,fast\?8:12\)/);
 assert.match(script,/const count=10;let landed=0/);
 assert.match(html,/data-web-revision="0.12Z.47"/);
 console.log('PASS: 10.000 redibujos de chat sin mutar DOM, 1.000 consultas simultáneas agrupadas, respuesta vieja descartada, 20.000 redibujos de marcador individual/unidos sin mutaciones repetidas; DOM y red simulados.');
})().catch(e=>{console.error(e);process.exitCode=1});
