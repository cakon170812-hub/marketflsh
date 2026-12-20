import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {pathToFileURL} from 'node:url';
import {PGlite} from '@electric-sql/pglite';
import {createDeviceHandler,canonicalFcmData} from './functions/dfc-native-push-devices/handler.mjs';
import {runMockDispatch} from './dispatcher-dry-run.mjs';

const modulePath=process.argv[2];
if(!modulePath) throw new Error('Provide review bridge file path; this suite never imports production or live services.');
const {createAndroidNotices}=await import(pathToFileURL(modulePath));
const db=new PGlite();

await db.exec("create role anon;create role authenticated;create role service_role;create schema auth;create schema dfc_private");
await db.exec("create table auth.sessions(id uuid primary key,user_id uuid,not_after timestamptz);create table public.dfc_z31_gift_cards(id uuid primary key,recipient_id uuid,redeemed_at timestamptz,refund_at timestamptz,expired_acknowledged_at timestamptz,expires_at timestamptz);create table public.dfc_z37_points_diamond_cards(id uuid primary key,user_id uuid,claimed_at timestamptz);create table dfc_private.cup_exchanges(id uuid primary key,user_id uuid,claimed_at timestamptz);create table public.rf_incoming_promoter_notifications(id bigint primary key,recipient_id uuid,read_at timestamptz);create table public.dfc_diamond_cards_z9(user_id uuid,claim_day date,claimed_at timestamptz);create function public.dfc_z9_card_window(uuid) returns table(first_day date,last_day date) language sql as $$select '2026-12-01'::date,'2026-12-20'::date$$;create function dfc_private.z40_diamond_eligible(uuid,date) returns boolean language sql as $$select true$$;");

for(const file of ['./20261220_native_push_review.sql','./20261220_native_push_outbox_review.sql']){
 await db.exec(readFileSync(new URL(file,import.meta.url),'utf8'));
}
const uid=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
const [alice,bob,sa,sb,installId,install2,firstBinding,secondBinding,thirdBinding,aliceGift,alicePending,bobGift,bobSettled] = Array.from({length:13},(_,i)=>uid(i+1));
const b64=o=>Buffer.from(JSON.stringify(o)).toString('base64url');
const jwt=(id,session)=>b64({alg:'fixture'})+'.'+b64({sub:id,session_id:session})+'.synthetic';
const session=(id,sessionId)=>({user:{id},sessionId,access_token:jwt(id,sessionId)});
const accountA=session(alice,sa), accountB=session(bob,sb);
const accounts=new Map([accountA,accountB].map(s=>[s.access_token,s]));
const proof='A'.repeat(43), fixtureToken='Synthetic_FCM_noncredential_fixture_000';
const pause=()=>new Promise(r=>setTimeout(r,10));
async function until(predicate){
 for(let i=0;i<100;i++){if(predicate())return;await pause();}
 throw new Error('synthetic condition not observed');
}
function deferred(){let resolve;const promise=new Promise(r=>{resolve=r;});return {promise,resolve};}
await db.query('insert into auth.sessions(id,user_id) values($1,$2),($3,$4)',[sa,alice,sb,bob]);
for(const [g,u,done] of [[aliceGift,alice,false],[alicePending,alice,false],[bobGift,bob,false],[bobSettled,bob,true]]) {
 await db.query('insert into public.dfc_z31_gift_cards(id,recipient_id,redeemed_at) values($1,$2,case when $3::boolean then now() else null end)',[g,u,done]);
}
await db.exec('set role service_role');
const queue=(u,g)=>db.query('select public.dfc_native_push_outbox_enqueue($1,$2) n',[u,'flash:'+g]).then(v=>v.rows[0].n);
const repository={
 lease:(n)=>db.query('select * from public.dfc_native_push_outbox_lease($1)',[n]).then(r=>r.rows),
 preflight:(id,ticket)=>db.query('select * from public.dfc_native_push_outbox_preflight($1,$2)',[id,ticket]).then(r=>r.rows[0]),
 finish:(...args)=>db.query('select public.dfc_native_push_outbox_finish($1,$2,$3,$4,$5) ok',args).then(r=>r.rows[0].ok),
};
const targetCount=async (u,key)=>(await db.query('select count(*)::integer n from public.dfc_native_push_targets($1,$2)',[u,key])).rows[0].n;
const handler=createDeviceHandler({
 enabled:true,allowedOrigins:new Set(['https://localhost']),
 authenticate:async token=>accounts.get(token)?.user??null,
 bind:async p=>(await db.query('select public.dfc_native_push_bind($1,$2,$3,$4,$5,$6,$7,$8) ok',[
  p.p_user,p.p_session,p.p_installation,p.p_proof,p.p_binding,p.p_generation,p.p_token,p.p_revoke
 ])).rows[0].ok,
});
let requests=[], gate=null;
async function request(body,{accessToken}){
 requests.push(body.action);
 const barrier=gate;
 if (barrier && body.action===barrier.action){barrier.entered.resolve();await barrier.wait.promise;gate=null;}
 const r=await handler(new Request('https://local-edge.invalid/',{method:'POST',headers:{
  origin:'https://localhost','content-type':'application/json',authorization:'Bearer '+accessToken,
 },body:JSON.stringify(body)}));
 return r.json();
}
function nativeFixture(){
 const callbacks=new Map();
 const p={checks:0,prompts:0,registrations:0,channels:0,permission:'prompt',grant:'denied'};
 const emit=(name,payload)=>{for(const fn of callbacks.get(name)||[])fn(payload);};
 const push={
  addListener:async (name,fn)=>{
   if(!callbacks.has(name))callbacks.set(name,new Set());
   callbacks.get(name).add(fn);
   return {remove:async()=>callbacks.get(name).delete(fn)};
  },
  checkPermissions:async()=>{p.checks++;return {receive:p.permission};},
  requestPermissions:async()=>{p.prompts++;return {receive:p.grant};},
  createChannel:async()=>{p.channels++;},
  register:async()=>{p.registrations++;queueMicrotask(()=>emit('registration',{value:fixtureToken}));},
 };
 const tap=(owner,gift,extras={})=>emit('pushNotificationActionPerformed',{notification:{
  data:{...canonicalFcmData(owner,'flash:'+gift),...extras}
 }});
 return {p,tap,cap:{Plugins:{PushNotifications:push},isNativePlatform:()=>true,getPlatform:()=>'android'}};
}
const states=[], opened=[];
let current=null, resolving=0;
async function resolveNotice({key,accessToken}){
 const sv=accounts.get(accessToken);
 if(!sv)return null;
 resolving++;
 try{return await targetCount(sv.user.id,key)?{owner:sv.user.id,key,surface:'authorized reward'}:null;}
 finally{resolving--;}
}
const n=nativeFixture();
const bridge=createAndroidNotices({
 cap:n.cap, getSession:async()=>current,request,resolveNotice,openNotice:async row=>opened.push(row),
 onState:s=>states.push(s),device:{id:installId,secret:proof,bindingFor:async s=>
  s.user.id===alice?{binding_id:firstBinding,generation:1}:{binding_id:secondBinding,generation:2}},
});
assert.equal(await bridge.mount(),true);
assert.equal(n.p.checks,0);assert.equal(requests.length,0);
assert.equal(await bridge.enable(),'sign-in');
current=accountA;await bridge.sessionChanged();
assert.equal(await bridge.enable(),'permission-denied');
assert.equal(n.p.registrations,0);assert.equal(requests.length,0);
n.p.permission='granted';
assert.equal(await bridge.enable(),'registered');
assert.deepEqual(requests,['register']);
assert.equal(await queue(alice,aliceGift),1);assert.equal(await queue(alice,aliceGift),0);
assert.equal((await runMockDispatch({repository,scriptedResponses:[{status:200}]})).accepted,1);
n.tap(alice,aliceGift,{href:'https://untrusted.invalid',amount:'123456'});
await until(()=>opened.length===1);
assert.deepEqual(opened[0],{owner:alice,key:'flash:'+aliceGift,surface:'authorized reward'});
n.tap(alice,aliceGift);n.tap(alice,aliceGift);await pause();assert.equal(opened.length,1);

// Cold boot remembers a valid native callback until the real session is restored.
const coldPlatform=nativeFixture();
let coldSession=null;
const coldOpened=[];
const cold=createAndroidNotices({
 cap:coldPlatform.cap,getSession:async()=>coldSession,request,resolveNotice,
 openNotice:async row=>coldOpened.push(row),device:{},
});
await cold.mount();coldPlatform.tap(alice,aliceGift);await pause();
assert.equal(coldOpened.length,0);
coldSession=accountA;await cold.sessionChanged();await until(()=>coldOpened.length===1);
assert.equal(coldOpened[0].owner,alice);
assert.equal(coldPlatform.p.registrations,0);
await cold.close();

// A resolution started by A must not finish opening after switching to B.
const suspendedPlatform=nativeFixture();
const resolutionEntered=deferred(), resolutionResume=deferred();
let suspendedSession=accountA, staleOpens=0;
const suspended=createAndroidNotices({
 cap:suspendedPlatform.cap,getSession:async()=>suspendedSession,request,device:{},
 resolveNotice:async input=>{const result=await resolveNotice(input);resolutionEntered.resolve();await resolutionResume.promise;return result;},
 openNotice:async()=>{staleOpens++;},
});
await suspended.mount();suspendedPlatform.tap(alice,aliceGift);
await resolutionEntered.promise;suspendedSession=accountB;await suspended.sessionChanged();
resolutionResume.resolve();await pause();assert.equal(staleOpens,0);
await suspended.close();

// New callback while previous authenticated signing-out request is in flight.
const entered=deferred(), wait=deferred();
gate={action:'unregister',entered,wait};
const revoking=bridge.beforeSignOut();
await entered.promise;
assert.equal(bridge.isEnabled(),false);
await bridge.sessionChanged(); // refresh of the old authenticated session
current=null;await bridge.sessionChanged(); // an unconfirmed auth transition must not lift the fence
current=accountA;
if(!process.argv.includes('--record-known-gap'))assert.match(await bridge.enable(),/^session-chang(?:ed|ing)$/);
n.tap(alice,alicePending);
await until(()=>opened.length>1||resolving===0);
await pause();await pause();
const signingOutOpening=opened.some(row=>row.key==='flash:'+alicePending);
wait.resolve();await revoking;
assert.equal(await targetCount(alice,'flash:'+alicePending),0);
current=accountB;await bridge.sessionChanged();
assert.equal(await bridge.enable(),'registered');
assert.deepEqual(requests,['register','unregister','register']);
assert.equal(await queue(bob,bobGift),1);
assert.equal(await queue(bob,bobSettled),0);
n.tap(alice,aliceGift);n.tap(bob,bobSettled);await pause();
const openedBeforeB=opened.length;
n.tap(bob,bobGift);await until(()=>opened.length===openedBeforeB+1);
n.tap(bob,bobGift);await pause();
assert.equal(opened.at(-1).owner,bob);
assert.equal(opened.filter(item=>item.key==='flash:'+bobGift).length,1);
await bridge.close();

// A register call that already reached the local edge adapter but has not been
// admitted by it cannot revive the binding after the exact revoke completes.
const m=nativeFixture();m.p.permission='granted';current=accountA;
const bridge2=createAndroidNotices({
 cap:m.cap,getSession:async()=>current,request,resolveNotice,
 openNotice:async()=>assert.fail('late registration test has no user tap'),
 device:{id:install2,secret:proof,bindingFor:async()=>({binding_id:thirdBinding,generation:1})},
});
await bridge2.mount();
const start=deferred(), unblock=deferred();gate={action:'register',entered:start,wait:unblock};
const registering=bridge2.enable();await start.promise;
await bridge2.beforeSignOut();
unblock.resolve();
assert.equal(await registering,'session-changed');
assert.equal(await targetCount(alice,'flash:'+alicePending),0);
assert.equal(bridge2.isEnabled(),false);
await bridge2.close();

const prompting=nativeFixture();
const readStarted=deferred(), readResume=deferred();
let firstRead=true;
const promptBridge=createAndroidNotices({
 cap:prompting.cap,
 getSession:async()=>{if(firstRead){firstRead=false;readStarted.resolve();await readResume.promise;}return accountA;},
 request,resolveNotice,openNotice:async()=>assert.fail('no callback'),device:{},
});
const pendingEnable=promptBridge.enable();
await readStarted.promise;
await promptBridge.beforeSignOut();
readResume.resolve();
await pendingEnable;
if(!process.argv.includes('--record-known-gap')){
 assert.equal(prompting.p.prompts,0);
 assert.equal(prompting.p.registrations,0);
}
await promptBridge.close();
await db.exec('reset role');
const gifts=(await db.query('select count(*)::integer n from public.dfc_z31_gift_cards where redeemed_at is not null')).rows[0].n;
assert.equal(gifts,1); // only the initially settled fixture; no route has credited or claimed
await db.close();

if(signingOutOpening&&!process.argv.includes('--record-known-gap')){
 assert.fail('A new Android tap can still open an old account reward while beforeSignOut is awaiting revocation.');
}
console.log('Prueba integrada Android: permiso, registro local, ruta canónica, dedupe local y cambio de cuenta verificados.');
if(signingOutOpening) console.log('BRECHA REPRODUCIDA: toque nuevo durante el cierre de sesión abre el aviso anterior antes de la revocación.');
