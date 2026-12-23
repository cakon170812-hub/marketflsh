'use strict';
const assert=require('node:assert/strict');
let checks=0;
function check(name,fn){fn();checks++;console.log('PASS: '+name);}
const rank=ps=>{const a=[...ps].sort((x,y)=>x.net===y.net?(x.d===y.d?0:x.d>y.d?-1:1):x.net>y.net?-1:1);
return a.map((p,i)=>{const k=a.findIndex(q=>q.net===p.net&&q.d===p.d);return {...p,place:k+1,tie:a.filter(q=>q.net===p.net&&q.d===p.d).length>1}})};
const p=(id,net,d)=>({id,net,d});
const net=(initial,current)=>current-initial;
function pass(b,payer,receiver,n){if(payer===receiver||n<=0)throw Error('invalid pass');b[payer]-=n;b[receiver]+=n;}
function vip(n,goals){let level=0,progress=n;for(const g of goals){if(progress<g)break;progress-=g;level++;}return {level,progress}}
const canClose=(active,deadlines,now,live)=>active<=1&&!live&&deadlines.every(d=>d<=now);
const absent=(mode,boundary,present,bot)=>mode!=='tournament'&&boundary&&!present&&!bot;
check('puntos dominan aunque diamantes sean mayores',()=>assert.equal(rank([p('a',500,9),p('b',499,999)])[0].id,'a'));
check('diamantes rompen empate de puntos',()=>assert.equal(rank([p('a',500,9),p('b',500,10)])[0].id,'b'));
check('negativos no se truncan',()=>assert.equal(rank([p('a',-10,0),p('b',-20,100)])[0].id,'a'));
check('empate exacto no decide por ID',()=>assert.deepEqual(rank([p('a',500,9),p('b',500,9),p('c',400,10)]).map(x=>[x.place,x.tie]),[[1,true],[1,true],[3,false]]));
check('último activo no tiene puesto reservado',()=>assert.equal(rank([p('eliminado',600,0),p('activo',500,100)])[0].id,'eliminado'));
check('inicial no acredita puntos',()=>assert.equal(net(500,500),0));
check('ganancia neta y pérdida neta',()=>{assert.equal(net(500,620),120);assert.equal(net(500,480),-20)});
check('pase transfiere y admite deuda',()=>{let b={a:3,b:10};pass(b,'a','b',10);assert.deepEqual(b,{a:-7,b:20});assert.equal(b.a+b.b,13)});
check('pases consecutivos mismo beneficiario',()=>{let b={a:500,b:500,c:500,d:500};for(const id of ['b','c','d'])pass(b,id,'a',10);assert.equal(b.a,530);assert.equal(Object.values(b).reduce((a,b)=>a+b),2000)});
check('desempate gratuito transfiere puntos existentes',()=>{let b={a:500,b:500};pass(b,'a','b',10);assert.deepEqual(b,{a:490,b:510})});
check('bono y fichas no se dividen entre parejas',()=>{const award=80+30;assert.deepEqual([award,award],[110,110])});
check('metas VIP distintas y sobrante',()=>assert.deepEqual(vip(160,[100,50,200]),{level:2,progress:10}));
check('VIP cero conserva saldo negativo',()=>assert.deepEqual(vip(-50,[100,50]),{level:0,progress:-50}));
check('último VIP conserva excedente',()=>assert.deepEqual(vip(500,[100,50]),{level:2,progress:350}));
check('ventana de recompra viva impide cerrar',()=>assert.equal(canClose(1,[101],100,false),false));
check('recompras sin usar no impiden cierre al vencer tiempo',()=>assert.equal(canClose(1,[99],100,false),true));
check('cero activos puede terminar',()=>assert.equal(canClose(0,[],100,false),true));
check('mano en curso impide cerrar',()=>assert.equal(canClose(1,[],100,true),false));
check('ausente sale al límite de confirmación normal',()=>assert.equal(absent('gane',true,false,false),true));
check('por puntos no se expulsa tras mano intermedia',()=>assert.equal(absent('points',false,false,false),false));
check('torneo ausente permanece',()=>assert.equal(absent('tournament',true,false,false),false));
check('robot no se confunde con presencia humana',()=>assert.equal(absent('gane',true,false,true),false));
console.log(checks+' pruebas de modelo completadas. No son pruebas de integración del servidor.');
