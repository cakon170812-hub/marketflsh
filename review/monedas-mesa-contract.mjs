// Reference model for review only. NOT a production RPC, wallet or engine adapter.
const MODES=Object.freeze({free:[false,false],fc:[true,false],diamond:[false,true],both:[true,true]});
const MAX_MILLI=999999999999999999n;
function read(v){
 if(typeof v!=='string'||! /^(?:0|[1-9]\d{0,14})(?:\.\d{1,3})?$/.test(v))throw Error('invalid_amount');
 const [a,b='']=v.split('.');const n=BigInt(a)*1000n+BigInt(b.padEnd(3,'0'));if(n>MAX_MILLI)throw Error('invalid_amount');return n;
}
function format(m){return (m/1000n)+'.'+String(m%1000n).padStart(3,'0')}
const none=v=>v==null||v===false||v===0;
function checkMutable(s){
 if(!s||!['seats','activeHands','openMatches','unsettledReserves','unsettledPots','unreturnedWallets','pendingAdmissions'].every(k=>Object.hasOwn(s,k)&&none(s[k])))throw Error('table_busy');
}
function config(t){
 if(!t||!Object.hasOwn(MODES,t.mode))throw Error('invalid_mode');
 const permit=MODES[t.mode];
 const all=(['fc','diamond']).map((c,i)=>{
   const x=t[c];if(!x)throw Error('missing_terms');
   const carry=read(x.min_carry),stake=read(x.hand_stake),pass=read(x.pass_fee),reserve=read(x.match_contribution),cap=read(x.min_continue);
   if(!permit[i]&&(carry||stake||pass||reserve||cap))throw Error('inactive_currency');
   return {carry,stake,pass,reserve,cap};
 });
 return {mode:t.mode,fc:all[0],diamond:all[1]};
}
function prepareJoin(r){
 if(!r||typeof r.quote?.table!=='string'||!r.quote.table||r.table!==r.quote.table)throw Error('wrong_table');
 if(typeof r.quote.revision!=='string'||!r.quote.revision||r.revision!==r.quote.revision)throw Error('stale_terms');
 const q=config(r.quote);
 return Object.fromEntries(['fc','diamond'].map((c,i)=>{
   const carry=read(r.carry[c]), x=q[c];
   const required=x.carry>x.stake?x.carry:x.stake;
   if((!MODES[q.mode][i]&&carry>0n)||carry<required)throw Error('invalid_carry');
   const total=carry+x.reserve;
   if(total>MAX_MILLI)throw Error('invalid_total');
   if(read(r.main[c])<total)throw Error('insufficient_'+c);
   return [c,{carry:format(carry),reserved:format(x.reserve),total:format(total),balanceAfter:format(read(r.main[c])-total)}];
 }));
}
function splitPot(pot,commission,recipients){
 const p=read(pot),c=read(commission);
 if(c>p||!Number.isInteger(recipients)||recipients<1||recipients>4)throw Error('invalid_settlement');
 const net=p-c,n=BigInt(recipients),share=net/n,residual=net%n;
 return Array.from({length:recipients},(_,i)=>format(share+(i===0?residual:0n)));
}
export {checkMutable, config, prepareJoin, splitPot};
