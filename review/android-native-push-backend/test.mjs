import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { PGlite } from "@electric-sql/pglite";
import { createDeviceHandler, canonicalFcmData } from "./functions/dfc-native-push-devices/handler.mjs";

const db = new PGlite();
await db.exec("create role anon;create role authenticated;create role service_role;create schema auth;create schema dfc_private");
await db.exec("create table auth.sessions(id uuid primary key,user_id uuid,not_after timestamptz);create table public.dfc_z31_gift_cards(id uuid primary key,recipient_id uuid,redeemed_at timestamptz,refund_at timestamptz,expired_acknowledged_at timestamptz,expires_at timestamptz); create table public.dfc_z37_points_diamond_cards(id uuid primary key,user_id uuid,claimed_at timestamptz);create table dfc_private.cup_exchanges(id uuid primary key,user_id uuid,claimed_at timestamptz);create table public.rf_incoming_promoter_notifications(id bigint primary key,recipient_id uuid,read_at timestamptz);create table public.dfc_diamond_cards_z9(user_id uuid,claim_day date,claimed_at timestamptz);create function public.dfc_z9_card_window(uuid) returns table(first_day date,last_day date) language sql as $$select '2026-12-01'::date,'2026-12-20'::date$$;create function dfc_private.z40_diamond_eligible(uuid,date) returns boolean language sql as $$select true$$;");
await db.exec(readFileSync(new URL("./20261220_native_push_review.sql",import.meta.url),"utf8"));
const uid = n => "00000000-0000-4000-8000-"+String(n).padStart(12,"0");
const [u1,u2,s1,s2,install,b1,b2,b3,another,gift,gift2,cup] = Array.from({length:12},(_,i)=>uid(i+1));
const proof = "AA".repeat(21)+"A", wrongProof="BB".repeat(21)+"B";
const tok = "Synthetic_FCM_placeholder_012345678901234:1";
const bind = async (u,s,i,p,b,g,t,r=false) => (await db.query("select public.dfc_native_push_bind($1,$2,$3,$4,$5,$6,$7,$8) ok",[u,s,i,p,b,g,t,r])).rows[0].ok;
const targets = async (u,k) => (await db.query("select * from public.dfc_native_push_targets($1,$2)",[u,k])).rows;
await db.query("insert into auth.sessions(id,user_id) values($1,$2),($3,$4)",[s1,u1,s2,u2]);
await db.query("insert into public.dfc_z31_gift_cards(id,recipient_id) values($1,$2),($3,$4)",[gift,u1,gift2,u2]);
await db.query("insert into public.dfc_z37_points_diamond_cards(id,user_id) values($1,$2)",[gift,u1]);
await db.query("insert into dfc_private.cup_exchanges(id,user_id) values($1,$2)",[cup,u1]);
await db.query("insert into public.rf_incoming_promoter_notifications(id,recipient_id) values(9223372036854775807,$1)",[u1]);
await db.exec("set role anon");
await assert.rejects(()=>bind(u1,s1,install,proof,b1,1,tok),/permission denied/);
await db.exec("set role authenticated");
await assert.rejects(()=>bind(u1,s1,install,proof,b1,1,tok),/permission denied/);
await assert.rejects(()=>targets(u1,"flash:"+gift),/permission denied/);
await assert.rejects(()=>db.query("select * from dfc_native_push_private.installation"),/permission denied/);
await db.exec("set role service_role");
await assert.rejects(()=>db.query("select * from dfc_native_push_private.installation"),/permission denied/);
assert.equal(await bind(u2,s1,install,proof,b1,1,tok),false);
assert.equal(await bind(u1,s1,install,proof,b1,1,tok),true);
assert.equal(await bind(u1,s1,another,proof,b1,1,tok),false);
assert.equal((await targets(u1,"flash:"+gift)).length,1);
assert.equal((await targets(u1,"prize:"+gift)).length,1);
assert.equal((await targets(u1,"prize:"+cup)).length,1);
assert.equal((await targets(u1,"daily:2026-12-20")).length,1);
assert.equal((await targets(u1,"transfer:9223372036854775807")).length,1);
assert.equal((await targets(u1,"transfer:9999999999999999999")).length,0);
assert.equal((await targets(u1,"daily:2026-99-99")).length,0);
assert.equal((await targets(u1,"flash:"+gift2)).length,0);
await db.exec("reset role");
await db.query("update public.dfc_z31_gift_cards set redeemed_at=now() where id=$1",[gift]);
await db.exec("set role service_role");
assert.equal((await targets(u1,"flash:"+gift)).length,0);
assert.equal(await bind(u2,s2,install,wrongProof,b2,2,tok),false);
assert.equal(await bind(u2,s2,install,proof,b2,2,null,true),true);
assert.equal(await bind(u2,s2,install,proof,b2,2,tok),false);
assert.equal(await bind(u2,s2,install,proof,b3,3,tok),true);
assert.equal(await bind(u1,s1,install,proof,b1,1,null,true),false);
assert.equal((await targets(u2,"flash:"+gift2)).length,1);
await db.exec("reset role");
await db.query("update auth.sessions set not_after=now()-interval '1 second' where id=$1",[s2]);
await db.exec("set role service_role");
assert.equal((await targets(u2,"flash:"+gift2)).length,0);
assert.equal(await bind(u2,s2,install,proof,b3,3,tok),false);
assert.equal(await bind(u1,s1,another,proof,b1,1,null,true),true);
assert.equal(await bind(u1,s1,another,proof,b1,1,tok),false);
await db.close();

const base={action:"register",installation_id:install,installation_secret:proof,binding_id:b1,generation:1,registration_token:tok};
const b64 = x=>Buffer.from(JSON.stringify(x)).toString("base64url");
const jwt=b64({alg:"synthetic"})+"."+b64({sub:u1,session_id:s1})+".synthetic";
let calls=0;
const handler=createDeviceHandler({enabled:true,allowedOrigins:new Set(["https://localhost"]),
  authenticate:async (passed)=>passed===jwt?{id:u1}:null,
  bind:async payload=>{++calls;assert.equal(payload.p_user,u1);assert.equal(payload.p_session,s1);return true;}});
const req=(body,origin="https://localhost",bearer=jwt)=>new Request("https://fixture.invalid",{
  method:"POST",headers:{origin,"content-type":"application/json",authorization:"Bearer "+bearer},
  body:JSON.stringify(body),
});
assert.equal((await handler(req(base))).status,200);
assert.equal((await handler(req({...base,user_id:u2}))).status,400);
assert.equal((await handler(req(base,"https://unknown.invalid"))).status,403);
assert.equal((await handler(req({...base,registration_token:"a".repeat(9000)}))).status,400);
assert.equal((await handler(req(base,"https://localhost",b64({alg:"synthetic"})+"."+b64({sub:u2,session_id:s1})+".other"))).status,401);
assert.equal((await handler(req({...base,generation:0}))).status,400);
assert.equal(calls,1);
assert.deepEqual(canonicalFcmData(u1,"flash:"+gift),{v:"1",kind:"reward",owner:u1,key:"flash:"+gift});
assert.equal(canonicalFcmData(u1,"https://fixture.invalid"),null);
console.log("Synthetic PostgreSQL policies, ownership, no-credit routing, token rotation/revocation and Edge contract passed");
