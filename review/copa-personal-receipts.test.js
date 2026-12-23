'use strict';
const assert=require('node:assert/strict');
let checks=0;
function test(name,fn){fn();checks++;console.log('PASS '+name);}
function account(legacy=0n){return {legacy,receipts:new Map(),claimedVip:new Set()};}
function settle(a,event,net,{eligible=true,oldCredit=false,final=true,bot=false}={}){
 if(!eligible||oldCredit||!final)throw Error('No liquidar');
 if(bot)return;
 const existing=a.receipts.get(event);
 if(existing){if(existing.net!==net)throw Error('Importe diferente');return existing;}
 const r={net,applied:net<=0n,seen:net===0n};a.receipts.set(event,r);return r;
}
function claim(a,event){const r=a.receipts.get(event);if(!r)throw Error('Sin recibo');r.applied=true;return r;}
function total(a){return [...a.receipts.values()].reduce((n,r)=>n+(r.applied?r.net:0n),a.legacy);}
function view(a,event){const r=a.receipts.get(event);if(!r)throw Error('Sin recibo');r.seen=true;}
function level(points,goals){let vip=0,progress=points;for(let g of goals){if(progress<g)break;progress-=g;vip++;}return {vip,progress};}
function rewards(a,goals){const {vip}=level(total(a),goals),newly=[];for(let i=1;i<=vip;i++)if(!a.claimedVip.has(i)){a.claimedVip.add(i);newly.push(i);}return newly;}
test('saldo de créditos históricos no se toca',()=>{const a=account(621n);assert.equal(total(a),621n);});
test('ganancia pendiente hasta reclamo',()=>{const a=account(10n);settle(a,'T',30n);assert.equal(total(a),10n);claim(a,'T');assert.equal(total(a),40n);});
test('descuento automático y negativo sin límite funcional',()=>{const a=account(10n);settle(a,'T',-100n);assert.equal(total(a),-90n);});
test('repetición no duplica crédito',()=>{const a=account();settle(a,'T',50n);claim(a,'T');claim(a,'T');settle(a,'T',50n);assert.equal(total(a),50n);});
test('repetición no duplica descuento',()=>{const a=account(20n);settle(a,'T',-50n);settle(a,'T',-50n);assert.equal(total(a),-30n);});
test('no cambiar recibo ya creado',()=>{const a=account();settle(a,'T',20n);assert.throws(()=>settle(a,'T',30n));});
test('no liquidar antes del resultado final',()=>assert.throws(()=>settle(account(),'T',-10n,{final:false})));
test('no duplicar un crédito antiguo',()=>assert.throws(()=>settle(account(30n),'T',30n,{oldCredit:true})));
test('excluir bot de copa personal',()=>{const a=account();settle(a,'T',90n,{bot:true});assert.equal(total(a),0n);});
test('notificación visual no cambia saldo',()=>{const a=account();settle(a,'T',-10n);view(a,'T');view(a,'T');assert.equal(total(a),-10n);});
test('dos torneos independientes',()=>{const a=account();settle(a,'T1',-20n);settle(a,'T2',50n);claim(a,'T2');assert.equal(total(a),30n);});
test('copa conserva deuda en VIP cero',()=>assert.deepEqual(level(-100n,[5000n,10000n]),{vip:0,progress:-100n}));
test('copa conserva sobrante',()=>assert.deepEqual(level(5001n,[5000n,10000n]),{vip:1,progress:1n}));
test('alcanzar niveles sucesivos',()=>assert.deepEqual(level(15001n,[5000n,10000n]),{vip:2,progress:1n}));
test('descenso y reascenso sin repetir premios',()=>{const a=account(5100n),g=[5000n,10000n];assert.deepEqual(rewards(a,g),[1]);settle(a,'T1',-200n);assert.equal(level(total(a),g).vip,0);settle(a,'T2',200n);claim(a,'T2');assert.deepEqual(rewards(a,g),[]);});
console.log(checks+' pruebas del modelo, no equivalen a ejecutar SQL ni al flujo de UI.');
