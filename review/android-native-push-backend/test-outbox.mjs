import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {PGlite} from '@electric-sql/pglite';
import {classifyMockFcm,runMockDispatch} from './dispatcher-dry-run.mjs';

const db=new PGlite();
await db.exec("create role anon;create role authenticated;create role service_role;create schema auth;create schema dfc_private");
await db.exec("create table auth.sessions(id uuid primary key,user_id uuid,not_after timestamptz);create table public.dfc_z31_gift_cards(id uuid primary key,recipient_id uuid,redeemed_at timestamptz,refund_at timestamptz,expired_acknowledged_at timestamptz,expires_at timestamptz);create table public.dfc_z37_points_diamond_cards(id uuid primary key,user_id uuid,claimed_at timestamptz);create table dfc_private.cup_exchanges(id uuid primary key,user_id uuid,claimed_at timestamptz);create table public.rf_incoming_promoter_notifications(id bigint primary key,recipient_id uuid,read_at timestamptz);create table public.dfc_diamond_cards_z9(user_id uuid,claim_day date,claimed_at timestamptz);create function public.dfc_z9_card_window(uuid) returns table(first_day date,last_day date) language sql as $$select '2026-12-01'::date,'2026-12-20'::date$$;create function dfc_private.z40_diamond_eligible(uuid,date) returns boolean language sql as $$select true$$;");
for(const file of ['./20261220_native_push_review.sql','./20261220_native_push_outbox_review.sql']){
  await db.exec(readFileSync(new URL(file,import.meta.url),'utf8'));
}
const uid=n=>'00000000-0000-4000-8000-'+String(n).padStart(12,'0');
const [owner,other,session,otherSession,install,binding,newBinding,gift,gift2,gift3,gift4,gift5,gift6,gift7]=Array.from({length:14},(_,i)=>uid(i+1));
const proof='A'.repeat(43);
const token='Synthetic_FCM_placeholder_not_a_real_token_1';
const token2='Synthetic_FCM_placeholder_not_a_real_token_2';
const bind=(u,s,b,g,t)=>db.query('select public.dfc_native_push_bind($1,$2,$3,$4,$5,$6,$7,false) ok',[u,s,install,proof,b,g,t]).then(x=>x.rows[0].ok);
const queue=(u,k)=>db.query('select public.dfc_native_push_outbox_enqueue($1,$2) n',[u,'flash:'+k]).then(x=>x.rows[0].n);
const repository={
 lease:(limit)=>db.query('select * from public.dfc_native_push_outbox_lease($1)',[limit]).then(x=>x.rows),
 preflight:(id,ticket)=>db.query('select * from public.dfc_native_push_outbox_preflight($1,$2)',[id,ticket]).then(x=>x.rows[0]),
 finish:(...args)=>db.query('select public.dfc_native_push_outbox_finish($1,$2,$3,$4,$5) ok',args).then(x=>x.rows[0].ok),
};
const fixtureWrite=async (statement,args=[])=>{
 await db.exec('reset role');
 try{return await db.query(statement,args);}finally{await db.exec('set role service_role');}
};
const forceDue=()=>fixtureWrite("update dfc_native_push_private.outbox set run_after=now() where state='queued'");
const run=(...scriptedResponses)=>runMockDispatch({repository,scriptedResponses,random:()=>0});
await db.query('insert into auth.sessions(id,user_id) values($1,$2),($3,$4)',[session,owner,otherSession,other]);
for(const g of [gift,gift2,gift3,gift4,gift5,gift6,gift7]) await db.query('insert into public.dfc_z31_gift_cards(id,recipient_id) values($1,$2)',[g,owner]);

await db.exec('set role authenticated');
await assert.rejects(()=>queue(owner,gift),/permission denied/);
await assert.rejects(()=>repository.lease(7),/permission denied/);
await assert.rejects(()=>repository.preflight(1,binding),/permission denied/);
await assert.rejects(()=>repository.finish(1,binding,'accepted',0,null),/permission denied/);
await db.exec('set role service_role');
await assert.rejects(()=>db.query('select * from dfc_native_push_private.outbox'),/permission denied/);
assert.equal(await bind(owner,session,binding,1,token),true);
assert.equal(await queue(other,gift),0);
assert.equal(await queue(owner,gift),1);
assert.equal(await queue(owner,gift),0);
const [first]=await repository.lease(4);
assert.equal((await repository.lease(4)).length,0);
assert.equal(await repository.preflight(first.outbox_id,otherSession),undefined);
assert.equal(await repository.finish(first.outbox_id,otherSession,'accepted',0,null),false);
await fixtureWrite("update dfc_native_push_private.outbox set lease_until=now()-interval '1 second' where id=$1",[first.outbox_id]);
const [second]=await repository.lease(4);
assert.notEqual(second.ticket,first.ticket);
assert.equal(await repository.finish(first.outbox_id,first.ticket,'accepted',0,null),false);
assert.equal(await repository.finish(second.outbox_id,second.ticket,'accepted',0,null),true);
assert.equal(await queue(owner,gift),0);

assert.equal(await queue(owner,gift2),1);
await fixtureWrite('update public.dfc_z31_gift_cards set redeemed_at=now() where id=$1',[gift2]);
const beforeClaim=await run({status:200});
assert.equal(beforeClaim.skipped,1);
assert.equal(beforeClaim.syntheticCalls,0);
assert.equal(await queue(owner,gift3),1);
const [rotating]=await repository.lease(4);
const old=await repository.preflight(rotating.outbox_id,rotating.ticket);
assert.equal(old.registration_token,token);
assert.equal(await bind(owner,session,binding,1,token2),true);
assert.equal(await repository.finish(rotating.outbox_id,rotating.ticket,'unregistered',10,old.fingerprint),true);
await forceDue();
const [rotated]=await repository.lease(4);
const held=await repository.preflight(rotated.outbox_id,rotated.ticket);
assert.equal(held.registration_token,token2);
assert.equal(rotated.attempt,2);
assert.equal(await repository.finish(rotated.outbox_id,rotated.ticket,'unregistered',10,held.fingerprint),true);
assert.equal(await queue(owner,gift4),0);
assert.equal(await bind(owner,session,binding,1,token),true); // rotate without requiring a new sign-in
assert.equal(await bind(owner,session,newBinding,2,token),true);
assert.equal(await queue(owner,gift4),1);
assert.equal((await run({status:429,retryAfter:"80"})).retry,1);
assert.equal((await repository.lease(4)).length,0);
await forceDue();
assert.equal((await run({status:403,fcmCode:'SENDER_ID_MISMATCH'})).retry,1);
await forceDue();
assert.equal((await run({status:200})).accepted,1);
assert.equal(await queue(owner,gift5),1);
assert.equal(await bind(other,otherSession,other,3,token2),true);
assert.equal((await run({status:200})).skipped,1);
assert.equal(await bind(owner,session,binding,4,token),true);
assert.equal(await queue(owner,gift6),1);
await fixtureWrite("update dfc_native_push_private.outbox set expires_at=now()-interval '1 second' where reward_key=$1",['flash:'+gift6]);
assert.equal((await run({status:200})).leased,0);
const expired=await fixtureWrite("select state from dfc_native_push_private.outbox where reward_key=$1",['flash:'+gift6]);
assert.equal(expired.rows[0].state,'expired');
assert.equal(await queue(owner,gift7),1);
await fixtureWrite("update dfc_native_push_private.outbox set attempt_count=5 where reward_key=$1",['flash:'+gift7]);
assert.equal((await run({status:503})).retry,1);
const exhausted=await fixtureWrite("select state from dfc_native_push_private.outbox where reward_key=$1",['flash:'+gift7]);
assert.equal(exhausted.rows[0].state,'failed');
assert.equal(classifyMockFcm({status:404,fcmCode:'NOT_FOUND'}).result,'failed');
assert.equal(classifyMockFcm({status:404,fcmCode:'UNREGISTERED'}).result,'unregistered');
assert.equal(classifyMockFcm({status:429,retryAfter:'120'},{random:()=>0}).retrySeconds,120);
assert.equal(classifyMockFcm({status:401}).result,'retry');
await db.close();
console.log('Android native dry-run: SQL role fence, dedupe, exclusive/renewed leases, no-credit revalidation, token rotation, retries and expiry passed');
