import assert from 'node:assert/strict';
import { provisionTournamentBots } from '../supabase/functions/dfc-tournament-bot-provision/provision.mjs';
const actor='admin', request='75220000-0000-0000-0000-000000000001';
let createCount=0,banCount=0,failOnce=true;
const rows=new Map();
const db={
 async rpc(name,args){
  assert.equal(args.p_actor,actor);assert.equal(args.p_request,request);
  const row=rows.get(args.p_ordinal);
  if(name.includes('_begin_'))return {data:0};
  if(name.includes('_lookup_'))return {data:{user_id:row?.id??null,complete:!!row?.complete}};
  if(name.includes('_finalize_')){
   assert.equal(row.id,args.p_user);assert.equal(row.banned,true);
   if(failOnce){failOnce=false;return {error:'simulated interruption'};}
   row.complete=true;return {data:true};
  }
  throw Error('Unexpected RPC');
 },
 auth:{admin:{
  async createUser(payload){
   createCount++;assert.equal(payload.app_metadata.dfc_tournament_bot,true);
   assert.equal(payload.app_metadata.provision_request,request);
   assert.equal(payload.app_metadata.mf_bot,undefined);
   assert.ok(payload.email.endsWith('@example.invalid'));
   const i=payload.app_metadata.provision_ordinal,id='synthetic-'+i;rows.set(i,{id});
   // Simulate server completed create, but response was unavailable.
   return {error:'lost response'};
  },
  async updateUserById(id,attrs){
   banCount++;assert.equal(attrs.ban_duration,'876000h');
   const row=[...rows.values()].find(r=>r.id===id);row.banned=true;return {data:{}};
  }
 }}
};
const run=()=>provisionTournamentBots(db,actor,request,2,()=> 'fixture-only-password');
await assert.rejects(run(),/Provisioning failed/);
assert.equal(createCount,1);
assert.deepEqual(await run(),{completed:2,requested:2});
assert.equal(createCount,2);assert.equal(banCount,3);
assert.deepEqual(await run(),{completed:2,requested:2});
assert.equal(createCount,2);assert.equal(banCount,3);
console.log('PASS service simulation: lost Auth response, partial retry, no duplicates, no credentials returned');
