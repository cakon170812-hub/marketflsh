'use strict';
const fs=require('node:fs'),assert=require('node:assert/strict');
const read=(name)=>fs.readFileSync(require('node:path').join(__dirname,'..',name),'utf8');
const expected='dfc-torneos-vip-20261224-candidate1';
const html=read('index.html'),bootstrap=read('script.js'),visuals=read('z39-visual.js');
for(const file of ['script','table-pots','z39-visual']){
 const all=[...html.matchAll(new RegExp(file+'\\.js\\?v=([^"\\s<>]+)','g'))].map(x=>x[1]);
 assert.ok(all.length, file+' absent in HTML');assert.ok(all.every(v=>v===expected),file+' stale version');
}
for(const file of ['z37-ui','z37-admin'])assert.ok(bootstrap.includes(file+'.js?v='+expected),file+' stale loader');
assert.ok(visuals.includes('cup-vip.js?v='+expected),'Copa stale loader');
console.log('PASS HTML preload, main script, table imports, admin, tournament UI and Copa use same candidate revision');
