'use strict';
const assert=require('node:assert/strict');let n=0;
function t(name,fn){fn();n++;console.log('PASS '+name)}
function setup(){return {mode:'both',terms:{fc:10,d:5},state:'open',fund:{fc:20,d:10},users:{a:{fc:20,d:20,paid:{fc:10,d:5},active:true},b:{fc:20,d:20,paid:{fc:10,d:5},active:true}},receipts:new Map(),version:0,revision:null}}
function stage(s,next,deadline){if(s.state!=='open'||s.revision?.state==='pending')throw Error('blocked');s.revision={id:++s.version,next,deadline,state:'pending',decisions:Object.fromEntries(Object.entries(s.users).filter(([,u])=>u.active).map(([id])=>[id,'pending']))};return s.revision}
function issue(s,id,reason,currency,amount){if(amount<=0)return;const key=s.revision.id+':'+id+':'+reason+':'+currency;if(s.receipts.has(key)){if(s.receipts.get(key).amount!==amount)throw Error('conflict');return;}s.receipts.set(key,{id,currency,amount,claimed:false});}
function accept(s,id,now,version){let r=s.revision,u=s.users[id];if(r.id!==version)throw Error('stale');if(r.decisions[id]==='accepted')return;if(now>=r.deadline||r.state!=='pending'||r.decisions[id]!=='pending')throw Error('closed');const changes={fc:r.next.fc-u.paid.fc,d:r.next.d-u.paid.d};for(const k of ['fc','d'])if(changes[k]>u[k])throw Error('insufficient');for(const k of ['fc','d']){let delta=changes[k];if(delta>0)u[k]-=delta;else if(delta<0)issue(s,id,'difference',k,-delta);s.fund[k]+=delta;u.paid[k]=r.next[k];}r.decisions[id]='accepted';}
function cancel(s,id,reason){const r=s.revision,u=s.users[id];if(!u.active)return;for(const k of ['fc','d']){issue(s,id,'cancel',k,u.paid[k]);s.fund[k]-=u.paid[k];}u.active=false;r.decisions[id]=reason;}
function finalize(s,now){const r=s.revision;if(now>=r.deadline)for(const [id,d] of Object.entries(r.decisions))if(d==='pending')cancel(s,id,'expired');if(Object.values(r.decisions).includes('pending'))return false;s.terms={...r.next};r.state='applied';return true;}
function claim(s,id,key){const r=s.receipts.get(key);if(!r||r.id!==id)throw Error('not owner');if(!r.claimed){s.users[id][r.currency]+=r.amount;r.claimed=true;}}
t('editar no cambia términos antes de confirmación',()=>{const s=setup();stage(s,{fc:12,d:5},10);assert.equal(s.terms.fc,10);assert.equal(finalize(s,9),false);});
t('aceptar cobra solamente diferencia',()=>{const s=setup();stage(s,{fc:12,d:5},10);accept(s,'a',5,1);assert.equal(s.users.a.fc,18);assert.equal(s.users.a.d,20);assert.equal(s.fund.fc,22);});
t('confirmar dos veces no duplica cobro',()=>{const s=setup();stage(s,{fc:12,d:5},10);accept(s,'a',5,1);accept(s,'a',6,1);assert.equal(s.users.a.fc,18);});
t('si falta una moneda no cobra ninguna',()=>{const s=setup();stage(s,{fc:12,d:50},10);assert.throws(()=>accept(s,'a',5,1));assert.equal(s.users.a.fc,20);assert.equal(s.fund.fc,20);});
t('reducción produce reclamo en moneda original',()=>{const s=setup();stage(s,{fc:8,d:3},10);accept(s,'a',5,1);assert.equal(s.receipts.size,2);assert.equal(s.users.a.fc,20);assert.equal(s.fund.fc,18);});
t('reclamo es único y solo para titular',()=>{const s=setup();stage(s,{fc:8,d:3},10);accept(s,'a',5,1);let key=[...s.receipts.keys()][0];assert.throws(()=>claim(s,'b',key));claim(s,'a',key);claim(s,'a',key);assert.equal(s.users.a.fc,22);});
t('sin respuesta al plazo cancela y devuelve ambas monedas',()=>{const s=setup();stage(s,{fc:12,d:5},10);accept(s,'a',5,1);assert.ok(finalize(s,10));assert.equal(s.users.b.active,false);assert.equal(s.revision.decisions.b,'expired');assert.equal(s.fund.fc,12);assert.equal(s.fund.d,5);assert.equal(s.receipts.size,2);});
t('repetir cierre no duplica devolución',()=>{const s=setup();stage(s,{fc:12,d:5},10);finalize(s,10);finalize(s,20);assert.equal(s.receipts.size,4);assert.equal(s.fund.fc,0);assert.equal(s.fund.d,0);});
t('rechazo no cobra diferencia',()=>{const s=setup();stage(s,{fc:12,d:8},10);cancel(s,'a','cancelled');assert.equal(s.fund.fc,10);assert.equal(s.receipts.size,2);});
t('versión anterior no puede aceptar',()=>{const s=setup();stage(s,{fc:12,d:5},10);assert.throws(()=>accept(s,'a',5,0));});
t('no solapar revisiones',()=>{const s=setup();stage(s,{fc:12,d:5},10);assert.throws(()=>stage(s,{fc:13,d:5},11));});
t('si se aceptan todos aplica antes del plazo',()=>{const s=setup();stage(s,{fc:12,d:5},10);accept(s,'a',5,1);accept(s,'b',5,1);assert.equal(finalize(s,6),true);assert.equal(s.terms.fc,12);});
console.log(n+' pruebas de referencia. No validan el SQL ni las carteras reales.');
