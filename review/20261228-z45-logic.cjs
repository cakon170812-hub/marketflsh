const assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm');
const html=fs.readFileSync('index.html','utf8'),script=fs.readFileSync('script.js','utf8'),ui=fs.readFileSync('z37-ui.js','utf8');
let checked=0;
for(const m of html.matchAll(/<script\b[^>]*>([\s\S]*?)<\/script>/gi))if(/function dfcClearDragGhost|const starts=tiles\.map/.test(m[1])){new Function(m[1]);checked++}
assert.equal(checked,2);
const extract=(source,start,end)=>{const a=source.indexOf(start),b=source.indexOf(end,a);assert(a>=0&&b>a);return source.slice(a,b)};
const funds=extract(ui,' const rechargeQuotes=new Map();',' const signupFormat =');
const fakeButton={disabled:false,textContent:''},status={textContent:''};
const ctx={Date,Promise,Map,console,document:{hidden:false},accountId:()=> 'fixture',signupPending:new Set(),db:()=>({from:()=>({select:()=>({eq:()=>({maybeSingle:async()=>({data:{balance:20}})})})})}),rpc:async()=>({data:{main_balance:2}})};
vm.createContext(ctx);vm.runInContext(funds+';globalThis.helpers={rechargeQuote,rechargeQuotes,signupButton,recheckSignup,isSignupFundsError};',ctx);
(async()=>{const h=ctx.helpers,t={id:'t',can_register:true,my_registered:false};assert(h.isSignupFundsError({message:'Saldo Flash Coin insuficiente'}));assert(h.isSignupFundsError({message:'Diamantes azules insuficientes'}));assert(!h.isSignupFundsError({message:'Torneo lleno'}));
h.rechargeQuotes.set('fixture:t',{fc:10,diamonds:3});h.signupButton(t,fakeButton,status);assert.equal(fakeButton.textContent,'Recargar con un promotor');await h.recheckSignup(t);assert(h.rechargeQuote(t));h.rechargeQuote(t).checked=0;ctx.rpc=async()=>({data:{main_balance:5}});await h.recheckSignup(t);assert(!h.rechargeQuote(t));h.signupButton(t,fakeButton,status);assert.equal(fakeButton.textContent,'Registrarse');
assert(script.includes('name+\' · \'+(entry.kind===\'capicua\'?\'CAPICÚA\':\'DOMINÓ\')'));assert(script.includes('confirmedClosingTile'));assert(script.includes('rack.insertAdjacentHTML'));assert(ui.includes('dfc-tournament-peek'));
console.log('PASS: saldo insuficiente, recuperación de ambas monedas, sin inscripción automática; cierre, reparto y carrusel presentes.');
})().catch(e=>{console.error(e);process.exitCode=1});

