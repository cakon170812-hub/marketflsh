const assert=require('node:assert/strict');
const {train,evaluate,clean}=require('./dfc-lab.js');
let x=34;const rng=()=>((x=Math.imul(x,1664525)+1013904223>>>0)/4294967296);
Math.random=rng;
for(const mode of ['Por gane','Pintintín','Individual','Unidos','Torneo']){
 const bots=Array.from({length:mode==='Unidos'?4:3},()=>({enabled:true,stats:{},temporary:{},permanent:{}}));
 for(let i=0;i<1000;i++){
  const w=train(bots,mode,rng);
  assert(w>=-1&&w<bots.length);
  if(i%50===0)evaluate(bots,mode)
 }
 for(const b of bots)assert.equal(b.stats.hands,1000);
 if(mode==='Unidos')assert.equal(bots[0].stats.wins,bots[2].stats.wins);
 bots[0].enabled=false;const before=JSON.stringify(bots[0]);train(bots,mode,rng);assert.equal(JSON.stringify(bots[0]),before);
 console.log(mode,'OK')
}
const b={temporary:{one:1},permanent:{two:2},stats:{pending:2},samples:2};
clean(b);assert.deepEqual(b.temporary,{});assert.deepEqual(b.permanent,{two:2});
