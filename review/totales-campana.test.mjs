
import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const s=readFileSync(new URL('../z39-visual.js',import.meta.url),'utf8');
const section=s.slice(s.indexOf('  // Totales de cartera:'),s.indexOf('  function openCoinNotices'));
assert.match(s,/coinNoticeDialog\.showModal\(\);\n    mountCoinAdminTotals\(coinNoticeDialog\);/);
assert.match(s,/dialog\.addEventListener\('close',\(\)=>\{clearCoinAdminTotals\(\);/);
class Node {
 constructor(tag){this.tagName=tag;this.children=[];this.attributes={};this.handlers={};this.textContent='';this.isConnected=true;this.open=false}
 setAttribute(name,value){this.attributes[name]=value}
 append(...nodes){for(const n of nodes){n.parent=this;this.children.push(n)}}
 before(n){const i=this.parent.children.indexOf(this);this.parent.children.splice(i,0,n);n.parent=this.parent}
 remove(){if(this.parent)this.parent.children=this.parent.children.filter(x=>x!==this);this.isConnected=false}
 replaceChildren(...nodes){this.children.length=0;this.append(...nodes)}
 querySelector(sel){return this.children.find(x=>'.'+x.className===sel)}
 addEventListener(name,fn){this.handlers[name]=fn}
 emit(name){return this.handlers[name]?.({stopPropagation(){}})}
 plain(){return [this.textContent,...this.children.map(x=>x.plain())].join(' ')}
}
const values={as_of:'2026-12-20T16:00:00.000Z',flashcoin:{wallet:'10000.125',in_tables:'22',claimable:'8',total_with_tables:'10030.125'},diamonds:{wallet:'11',in_tables:'7.25',claimable:'18',total_with_tables:'36.25'}};
function fixture({role='leader',reply={data:values},uid='leader-id'}={}){
 const doc={createElement:tag=>new Node(tag)};
 const modal=new Node('dialog');modal.open=true;
 const list=new Node('ul');list.className='dfc39-notice-list';modal.append(list);
 const me={role,id:'leader-id'};
 const access={calls:0,reply,uid,callback:null};
 const db={auth:{
  getSession:async()=>({data:{session:access.uid?{user:{id:access.uid}}:null}}),
  onAuthStateChange(cb){access.callback=cb;}
 },rpc:async name=>{assert.equal(name,'dfc_admin_distributed_totals');access.calls++;return typeof access.reply==='function'?access.reply():access.reply;}};
 const funcs=new Function('me','document','noticeDb',section+'\nreturn {mountCoinAdminTotals,clearCoinAdminTotals};')(me,doc,()=>db);
 funcs.mountCoinAdminTotals(modal);
 return {me,modal,access,funcs,get details(){return modal.querySelector('.dfc39-admin-coin-totals')}};
}
const settle=()=>new Promise(r=>setImmediate(r));
test('leader sees exact, separated snapshots only after disclosure opens',async()=>{
 const f=fixture(), d=f.details;
 assert.ok(d);assert.equal(f.access.calls,0);assert.doesNotMatch(d.plain(),/10,000/);
 d.open=true;d.emit('toggle');await settle();
 assert.equal(f.access.calls,1);
 assert.match(d.plain(),/10,000\.125 FC/);assert.match(d.plain(),/36\.25 diamantes/);assert.match(d.plain(),/Cofres y premios pendientes/);
 assert.match(d.plain(),/hora RD/);assert.match(d.plain(),/No incluye botes/);
 d.open=false;d.emit('toggle');assert.doesNotMatch(d.plain(),/10,000/);
 f.funcs.clearCoinAdminTotals();assert.equal(f.details,undefined);
});
test('player cannot see disclosure or request aggregate',()=>{
 const f=fixture({role:'user'}); assert.equal(f.details,undefined);assert.equal(f.access.calls,0);
});
test('backend authorization error detaches disclosure without zeros or data',async()=>{
 const f=fixture({reply:{error:{code:'42501'}}}), d=f.details;
 d.open=true;d.emit('toggle');await settle();assert.equal(f.details,undefined);assert.doesNotMatch(d.plain(),/0 (FC|diamantes)/);
});
test('no metrics on missing RPC or invalid payload, and result cannot leak across accounts',async()=>{
 const f=fixture({reply:{error:{code:'PGRST202'}}}), d=f.details;
 d.open=true;d.emit('toggle');await settle();
 assert.match(d.plain(),/Totales no disponibles/);assert.doesNotMatch(d.plain(),/0 (FC|diamantes)/);
 d.open=false;d.emit('toggle');
 let deliver;
 f.access.reply=()=>new Promise(r=>{deliver=r;});
 d.open=true;d.emit('toggle');await settle();
 f.me.role='user';f.access.callback('SIGNED_IN',{user:{id:'new-user'}});
 deliver({data:values});await settle();
 assert.equal(f.details,undefined);assert.doesNotMatch(d.plain(),/10,000/);
});
