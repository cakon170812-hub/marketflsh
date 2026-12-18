const vm=require('node:vm'),fs=require('node:fs'),assert=require('node:assert/strict');
const nodes=[],map=new Map();
class Element{
 constructor(){nodes.push(this);this.style={setProperty(k,v){this[k]=v}};this.dataset={};this.children=[];this.isConnected=true;this.classList={contains:()=>true}}
 setAttribute(){} addEventListener(){} append(...els){this.children.push(...els)}
 attachShadow(){this.shadowRoot=new Element;this.shadowRoot.append(Object.assign(new Element,{tag:'b'}));return this.shadowRoot}
 remove(){this.isConnected=false}
 querySelector(sel){return this.children.find(e=>e.isConnected&&('.'+e.className===sel||e.tag===sel))}
 getBoundingClientRect(){return {left:1,top:1,width:42,height:20}}
}
function el(id,cls){let e=new Element;e.id=id;e.className=cls;return e}
const stage=el('dominoStage'),controls=el('','domino-live-top-controls');stage.append(controls,el('','domino-inside-pot'));
const seats=['a','b'].map(id=>{let s=el('','domino-seat'),row=el('','dfc-profile-currency-row');s.dataset.seatUser=id;s.append(row);s.querySelector=sel=>sel==='.dfc-tg45'?row.querySelector(sel):row;return s});
el('dominoSeats');el('dominoTablePanel');
const document={head:new Element,body:new Element,createElement:()=>new Element,addEventListener(){},getElementById:id=>nodes.find(e=>e.id===id&&e.isConnected),querySelectorAll:s=>s.startsWith('#dominoSeats .domino-seat')?seats:nodes.filter(e=>e.isConnected&&e.className&&e.className.split(' ').some(k=>s.endsWith('.'+k)))};
const window={dfcIsTournamentState:s=>!!s?.tournament,document,setInterval(){},addEventListener(){},requestAnimationFrame:f=>setTimeout(f,0),matchMedia:()=>({matches:false})};
vm.runInNewContext(fs.readFileSync('table-pots.js','utf8'),{window,MutationObserver:class{observe(){}disconnect(){}},AbortController,setTimeout,clearTimeout});
assert.match(document.head.children[0].textContent,/\.dfc-profile-currency-row:has\(>\.dfc-tg45\) > #dfcZ16DiamondChip/);
const run=n=>window.dfcTablePots.syncState({tournament:{id:'A'},tournament_display:{hand:3,id:'A',table:1,field:{remaining:n,total:100},balances:{a:66,b:12},passes:n===75?[{from:'a',to:'b',paid:1,key:'one'}]:[]}},1,'a');
(async()=>{
 run(100);await new Promise(r=>setTimeout(r,10));assert.equal(seats[0].querySelector('.dfc-tg45').textContent,'💎 66');
 run(75);run(75);await new Promise(r=>setTimeout(r,210));
 const badge=document.getElementById('dfcTournamentField');
 assert.equal(badge.shadowRoot.querySelector('b').textContent,'75');assert.equal(badge.style['--arc'],'270deg');
 assert.equal(document.querySelectorAll('.dfc-tg45-orb').length,1);
 run(1);assert.equal(badge.shadowRoot.querySelector('b').textContent,'1');
 window.dfcTablePots.reset();assert(!document.getElementById('dfcTournamentField'));assert(!seats[0].querySelector('.dfc-tg45'));console.log('OK saldos, conteo, aro, pase único y salida')
})();