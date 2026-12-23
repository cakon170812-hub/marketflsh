'use strict';
// Draft: points and goals are integer BigInt; reward is a snapshot, never recalculated.
// The cup in progress keeps its threshold when changing tables; the next unstarted
// cup uses the configuration of the table where the previous one is completed.
function validate(config){
 if(!config||!Array.isArray(config.levels)||config.levels.length<1||!config.version||
 typeof config.pointsPerPass!=='bigint'||config.pointsPerPass<0n)throw Error('Invalid configuration');
 config.levels.forEach((l,i)=>{if(l.level!==i+1||typeof l.goal!=='bigint'||l.goal<=0n||
 typeof l.reward!=='bigint'||l.reward<0n||!['diamonds','fc','none'].includes(l.currency)||
 (l.currency==='none'&&l.reward!==0n))throw Error('Invalid level');});
}
function start(){return {net:0n,path:[],rewarded:new Set()};}
function update(state,delta,config){
 validate(config);if(typeof delta!=='bigint')throw Error('Invalid points');
 const next={net:state.net+delta,path:state.path.slice(),rewarded:new Set(state.rewarded)};
 // Existing paths include completed levels and the in-progress cup. A previously
 // completed level retains its original target if a loss sends the player back.
 let end=0n;
 for(const stage of next.path)end+=stage.goal;
 while(next.path.length<config.levels.length&&(next.path.length===0||next.net>=end)){
  const l=config.levels[next.path.length];next.path.push({...l,version:config.version});
  end+=l.goal;
 }
 let vip=0,progress=next.net;const rewards=[];
 for(const stage of next.path){
  if(progress<stage.goal)break;
  progress-=stage.goal;vip=stage.level;
  if(!next.rewarded.has(vip)){next.rewarded.add(vip);rewards.push({...stage});}
 }
 return {state:next,vip,progress,target:next.path[vip]?.goal??null,rewards};
}
module.exports={start,update};
