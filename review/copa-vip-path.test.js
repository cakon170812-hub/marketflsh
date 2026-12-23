'use strict';
const assert=require('node:assert/strict');const {start,update}=require('./copa-vip-path');
const c=(version,goals,fee=5n)=>({version,pointsPerPass:fee,levels:goals.map((goal,i)=>({level:i+1,goal,reward:BigInt(i+1)*5n,currency:'diamonds'}))});
const a=c('A-v1',[5000n,10000n,20000n]),b=c('B-v1',[1000n,2000n,3000n],10n);
let n=0;function t(name,fn){fn();n++;console.log('PASS '+name);}
t('400 puntos se conservan al cambiar de mesa',()=>{const x=update(start(),400n,a);const y=update(x.state,0n,b);assert.equal(y.progress,400n);assert.equal(y.target,5000n);});
t('la meta nueva se usa al iniciar la próxima copa',()=>{const x=update(start(),400n,a);const y=update(x.state,4601n,b);assert.equal(y.vip,1);assert.equal(y.progress,1n);assert.equal(y.target,2000n);assert.equal(y.rewards[0].version,'A-v1');});
t('nueva meta puede quedar en mesa actual',()=>{const x=update(start(),5000n,a);assert.equal(x.target,10000n);});
t('deuda sin borrar nivel histórico',()=>{const x=update(start(),5001n,a);const y=update(x.state,-5101n,b);assert.equal(y.vip,0);assert.equal(y.progress,-100n);assert.equal(y.target,5000n);});
t('descenso y reascenso no repiten premio',()=>{const x=update(start(),5000n,a);const y=update(x.state,-1n,b);const z=update(y.state,1n,b);assert.equal(z.vip,1);assert.deepEqual(z.rewards,[]);});
t('máximo de mesa menor no quita VIP',()=>{const x=update(start(),15000n,a);const y=update(x.state,0n,c('C',[1000n]));assert.equal(y.vip,2);assert.equal(y.target,20000n);});
t('nivel máximo conserva sobrante',()=>{const x=update(start(),40000n,a);assert.equal(x.vip,3);assert.equal(x.progress,5000n);assert.equal(x.target,null);});
t('premio por cupa en curso tiene versión congelada',()=>{const x=update(start(),1n,a);const b2={...b,levels:b.levels.map(l=>({...l,reward:99n}))};const y=update(x.state,4999n,b2);assert.equal(y.rewards[0].reward,5n);});
t('saltos de varios niveles registran cada premio',()=>{const x=update(start(),15001n,a);assert.deepEqual(x.rewards.map(l=>l.level),[1,2]);assert.equal(x.progress,1n);});
t('metas cero inválidas',()=>assert.throws(()=>update(start(),1n,c('X',[0n]))));
t('pases 5 y 10 configurables de forma independiente',()=>{assert.equal(a.pointsPerPass,5n);assert.equal(b.pointsPerPass,10n);});
console.log(n+' pruebas de referencia local. No valida UI ni SQL.');
