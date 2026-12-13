const assert=require('node:assert/strict');const {select,amount}=require('../table-pots.js');
const cases=[
 ['normal',{config:{mode:'normal'},hand:{status:'playing',pot:12.5}},null,null,false,{kind:'normal',fc:12.5,diamonds:null}],
 ['paid_pass',{config:{mode:'paid_pass'},hand:{status:'playing',pot:'0.75',pot_diamonds:8}},null,null,false,{kind:'paid_pass',fc:.75,diamonds:8}],
 ['counter not pot',{config:{mode:'paid_pass'},hand:{status:'playing',pot:2},table_diamonds:900},null,null,false,{fc:2,diamonds:null}],
 ['after hand',{hand:null,last_result:{pot:10,pot_diamonds:3}},null,null,false,{title:'Último bote',fc:10,diamonds:3}],
 ['new hand ignores previous',{hand:{status:'shuffling',pot:0},last_result:{pot:10,pot_diamonds:3}},null,null,false,{fc:0,diamonds:null}],
 ['waiting',{hand:null},null,null,false,{fc:null,diamonds:null}],
 ['points live',{hand:{status:'playing',pot:999}},{state:'playing',live_pot_fc:5,live_pot_diamonds:12},null,true,{kind:'points',fc:5,diamonds:12}],
 ['points settled',{}, {state:'settled',pot_fc:25,pot_diamonds:100,live_pot_fc:0},null,true,{kind:'points',title:'Bote final · Por puntos',fc:25,diamonds:100}],
 ['points missing',{hand:{status:'playing',pot:5}},null,null,true,{kind:'points',fc:null,diamonds:null}],
 ['tournament',{config:{id:30000},tournament:{id:'a',diamonds:-5},hand:{status:'playing',pot:3}},{state:'playing',live_pot_fc:7},{total_fc:25,total_diamonds:30},false,{kind:'tournament',fc:25,diamonds:30,personalKnown:true,personalValue:-5}],
 ['tournament missing',{tournament:{id:'a',diamonds:99}},null,null,false,{kind:'tournament',fc:null,diamonds:null,personalValue:99}],
 ['tournament old ID',{config:{id:7}},null,null,false,{kind:'tournament',diamonds:null}],
 ['zero is confirmed',{hand:{status:'playing',pot:0,pot_diamonds:'0'}},null,null,false,{fc:0,diamonds:0}]
];
for(const [name,s,p,b,h,expected] of cases){const actual=select(s,p,b,h);for(const [key,value] of Object.entries(expected))assert.equal(actual[key],value,name+' '+key)}
for(const x of [null,undefined,'',NaN,Infinity,-1,true,[],{}])assert.equal(amount(x),null);
console.log('PASS Z40.33 — '+cases.length+' pot scenarios and amount validation');
