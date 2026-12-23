'use strict';
// Pure reference model. Not wired into settlement or the deployed app.
const cmp=(a,b)=>a.points===b.points?(a.diamonds===b.diamonds?0:a.diamonds>b.diamonds?-1:1):a.points>b.points?-1:1;
function finalRanking(players,{handOpen,pendingRebuy}){
 if(typeof handOpen!=='boolean'||typeof pendingRebuy!=='boolean'||!Array.isArray(players)||!players.length)throw Error('Incomplete tournament snapshot');
 const ids=new Set();
 for(const p of players){if(!p.id||ids.has(p.id)||!Number.isSafeInteger(p.points)||!Number.isSafeInteger(p.diamonds)||p.diamonds<0||typeof p.active!=='boolean'||typeof p.lastGroup!=='boolean'||(p.active&&p.diamonds===0))throw Error('Invalid player');ids.add(p.id);}
 const ordered=players.slice().sort(cmp),active=ordered.filter(p=>p.active);
 if(handOpen||pendingRebuy||active.length>1)return {state:'continue'};
 const pool=active.length?active:ordered.filter(p=>p.lastGroup);
 if(!pool.length)throw Error('Missing last elimination group');
 const best=pool[0],championTies=pool.filter(p=>cmp(p,best)===0);
 if(championTies.length>1)return {state:'champion-tiebreak',ids:championTies.map(p=>p.id).sort()};
 const remaining=ordered.filter(p=>p.id!==best.id);
 const places=[{id:best.id,place:1,tie:false}];
 for(let i=0;i<remaining.length;){let j=i+1;while(j<remaining.length&&cmp(remaining[i],remaining[j])===0)j++;
  for(let k=i;k<j;k++)places.push({id:remaining[k].id,place:i+2,tie:j-i>1});i=j;}
 return {state:places.some(p=>p.tie&&p.place<=10)?'placement-tiebreak':'ready',places};
}
function rebuyAllowed({diamonds,nextMinimum,remaining,enabled,deadline,now,finalLocked,handOpen}){
 return enabled&&remaining>0&&diamonds<nextMinimum&&now<deadline&&!finalLocked&&!handOpen;
}
module.exports={finalRanking,rebuyAllowed};
