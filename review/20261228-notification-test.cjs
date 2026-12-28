const fs=require('node:fs'),vm=require('node:vm'),assert=require('node:assert/strict');
const events={},shown=[],scope='https://dfc.test/marketflsh/';
const self={registration:{scope,showNotification:(title,options)=>{shown.push({title,...options});return Promise.resolve()}},location:{origin:'https://dfc.test'},addEventListener:(name,fn)=>events[name]=fn,clients:{matchAll:async()=>[],openWindow:async()=>{}},skipWaiting(){}};
vm.runInNewContext(fs.readFileSync(require('node:path').join(__dirname,'../sw.js'),'utf8'),{self,URL,console,Date});
const owner='12345678-1234-1234-1234-123456789abc',id='abcdef12-1234-1234-1234-123456789abc';
function push(key,extra={}){events.push({data:{json:()=>({key,owner,...extra})},waitUntil(){}});return shown.at(-1)}
const cases=[['flash:'+id,'images2/z39/paquete-flash-coin-c.webp'],['prize:'+id,'images2/z39/paquete-diamantes-d.webp'],['daily:2026-12-28','images2/z39/paquete-diamantes-d.webp'],['copa:'+id,'icons/notice-copa.png'],['countdown:'+id,'icons/notice-orbita.png']];
for(const [key,path] of cases){const x=push(key,{countdown:{name:'Torneo de prueba',starts_at:new Date(Date.now()+60000).toISOString(),expires_at:new Date(Date.now()+180000).toISOString()}});assert.equal(x.icon,scope+'icons/icon-192.png');assert.equal(x.image,scope+path);assert.equal(x.data.key,key);}
const n=shown.length;push('countdown:'+id,{countdown:{starts_at:new Date().toISOString(),expires_at:new Date(Date.now()-1000).toISOString()}});assert.equal(shown.length,n);
push('flash:------------------------------------');assert.equal(shown.length,n);
assert.equal(push('transfer:123').icon,scope+'icons/icon-192.png');
console.log('PASS: icono, 5 imágenes de tipo, vencimiento, identificadores y transferencia; sin envío real');
