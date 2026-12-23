'use strict';
const assert=require('node:assert/strict');
let n=0;function t(name,fn){fn();n++;console.log('PASS '+name)}
function fixture(){return {pool:['u1','u2','u3'],fund:{fc:10,diamonds:20},events:new Map(),requests:new Map(),instances:[]}}
function event(s,id,max=3,botMax=3){s.events.set(id,{max,botMax,humans:0,open:true});}
function enroll(s,id,profile,{fc=2,diamonds=3,rebuy=0,request=id+profile}={}){
 const e=s.events.get(id),previous=s.requests.get(request);
 if(previous){if(previous.id!==id||previous.profile!==profile||previous.fc!==fc||previous.diamonds!==diamonds||previous.rebuy!==rebuy)throw Error('request conflict');return previous;}
 const live=s.instances.filter(x=>x.id===id&&!x.withdrawn);
 if(!e.open||live.length+e.humans>=e.max||live.length>=e.botMax||live.some(x=>x.profile===profile)||!s.pool.length||s.fund.fc<fc||s.fund.diamonds<diamonds)throw Error('blocked');
 const x={id,profile,uid:s.pool.shift(),fc,diamonds,rebuy,used:0,points:0,tableDiamonds:100,withdrawn:false};
 s.fund.fc-=fc;s.fund.diamonds-=diamonds;s.instances.push(x);s.requests.set(request,x);return x;
}
function withdraw(s,x){if(x.withdrawn)return;if(!s.events.get(x.id).open)throw Error('closed');x.withdrawn=true;s.fund.fc+=x.fc;s.fund.diamonds+=x.diamonds;}
function rebuy(s,x,{fee,now,deadline,minimum,handOpen,finalLocked}){if(x.withdrawn||x.used>=x.rebuy||now>=deadline||handOpen||finalLocked||x.tableDiamonds>=minimum||s.fund.fc<fee)throw Error('blocked');s.fund.fc-=fee;x.used++;x.tableDiamonds+=100;}
t('mismo perfil visible, identidades diferentes',()=>{const s=fixture();event(s,'T1');event(s,'T2');const a=enroll(s,'T1','Carlos'),b=enroll(s,'T2','Carlos');assert.notEqual(a.uid,b.uid);a.points=55;a.tableDiamonds=0;assert.equal(b.points,0);assert.equal(b.tableDiamonds,100);});
t('inscripción repetida no recobra',()=>{const s=fixture();event(s,'T1');const a=enroll(s,'T1','Carlos');assert.equal(enroll(s,'T1','Carlos'),a);assert.equal(s.fund.fc,8);});
t('si faltan diamantes no se cobra FC',()=>{const s=fixture();event(s,'T1');assert.throws(()=>enroll(s,'T1','Carlos',{diamonds:21}));assert.equal(s.fund.fc,10);assert.equal(s.pool.length,3);});
t('máximo incluye humanos y bots',()=>{const s=fixture();event(s,'T1',2);s.events.get('T1').humans=1;enroll(s,'T1','Carlos');assert.throws(()=>enroll(s,'T1','Ana'));});
t('máximo bot independiente del cupo',()=>{const s=fixture();event(s,'T1',3,1);enroll(s,'T1','Carlos');assert.throws(()=>enroll(s,'T1','Ana'));});
t('retirar libera plaza y devuelve una sola vez',()=>{const s=fixture();event(s,'T1',1);const a=enroll(s,'T1','Carlos');withdraw(s,a);withdraw(s,a);assert.equal(s.fund.fc,10);assert.equal(s.fund.diamonds,20);assert.notEqual(enroll(s,'T1','Carlos',{request:'new'}).uid,a.uid);});
t('bot sin recompra no puede comprar',()=>{const s=fixture();event(s,'T1');const a=enroll(s,'T1','Carlos');a.tableDiamonds=0;assert.throws(()=>rebuy(s,a,{fee:1,now:1,deadline:2,minimum:10}));});
t('recompra solo cuando insuficiente y habilitada',()=>{const s=fixture();event(s,'T1');const a=enroll(s,'T1','Carlos',{rebuy:1});const opt={fee:1,now:1,deadline:2,minimum:10};assert.throws(()=>rebuy(s,a,opt));a.tableDiamonds=0;rebuy(s,a,opt);assert.equal(a.used,1);assert.equal(a.points,0);});
t('no compra al vencer plazo ni en mesa final',()=>{const s=fixture();event(s,'T1');const a=enroll(s,'T1','Carlos',{rebuy:1});a.tableDiamonds=0;assert.throws(()=>rebuy(s,a,{fee:1,now:2,deadline:2,minimum:10}));assert.throws(()=>rebuy(s,a,{fee:1,now:1,deadline:2,minimum:10,finalLocked:true}));});
t('el retiro tras cierre se bloquea',()=>{const s=fixture();event(s,'T1');const a=enroll(s,'T1','Carlos');s.events.get('T1').open=false;assert.throws(()=>withdraw(s,a));});
console.log(n+' pruebas de referencia, no prueban SQL ni cuentas reales.');
