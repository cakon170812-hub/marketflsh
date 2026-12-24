// Integration only. Refuses any address except the disposable local Supabase endpoint.
import assert from 'node:assert/strict';
import {randomUUID,randomBytes} from 'node:crypto';
import {readFileSync} from 'node:fs';
const cfg=JSON.parse(readFileSync(process.argv[2],'utf8'));
const base=new URL(cfg.API_URL);
assert.equal(base.protocol,'http:');assert.ok(['localhost','127.0.0.1'].includes(base.hostname));
const service=cfg.SERVICE_ROLE_KEY,anon=cfg.ANON_KEY;
assert.ok(service&&anon,'Local JWT keys missing');
async function call(path,{key=service,token=key,method='GET',body,status=200}={}){
 const response=await fetch(new URL(path,base),{method,headers:{apikey:key,Authorization:'Bearer '+token,'Content-Type':'application/json'},body:body===undefined?undefined:JSON.stringify(body)});
 const raw=await response.text();
 let diagnostic='';if(response.status!==status){try{const data=JSON.parse(raw);for(const field of ['stage','code','error_code'])if(typeof data[field]==='string'&&/^[a-zA-Z0-9_]{1,40}$/.test(data[field]))diagnostic+=' '+field+'='+data[field];}catch{}}
 assert.equal(response.status,status,path.split('?')[0]+' returned status '+response.status+diagnostic);
 return raw?JSON.parse(raw):null;
}
const pwd=()=>randomBytes(32).toString('hex')+'Aa1!';
async function user(email,password,app_metadata={},user_metadata={}){
 const data=await call('/auth/v1/admin/users',{method:'POST',status:200,body:{email,password,email_confirm:true,app_metadata,user_metadata}});
 assert.ok(data.id);return data.id;
}
async function login(email,password,status=200){
 return call('/auth/v1/token?grant_type=password',{key:anon,method:'POST',status,body:{email,password}});
}
const adminEmail='admin-'+randomUUID()+'@example.com',humanEmail='human-'+randomUUID()+'@example.com',adminPassword=pwd(),humanPassword=pwd();
const admin=await user(adminEmail,adminPassword),human=await user(humanEmail,humanPassword,{}, {dfc_tournament_bot:true});
await call('/rest/v1/rf_profiles?id=eq.'+admin,{method:'PATCH',status:204,body:{role:'leader',balance:111}});
await call('/rest/v1/rf_profiles?id=eq.'+human,{method:'PATCH',status:204,body:{balance:222}});
const adminToken=(await login(adminEmail,adminPassword)).access_token,humanToken=(await login(humanEmail,humanPassword)).access_token;
const request=randomUUID(),fn='/functions/v1/dfc-tournament-bot-provision';
async function invoke(token,body,status=200){return call(fn,{key:anon,token,method:'POST',status,body});}
await invoke(humanToken,{request_id:request,count:2},403);
await invoke(adminToken,{request_id:request,count:11},400);
const rpc=(name,body)=>call('/rest/v1/rpc/dfc_service_tournament_bot_provision_'+name+'_candidate',{method:'POST',body});
// Deliberately create one Auth identity without finalizing (lost response simulation).
await rpc('begin',{p_actor:admin,p_request:request,p_count:2});
const recoveredEmail='tournament-bot-'+request+'-1@example.invalid',recoveredPassword=pwd();
const recovered=await user(recoveredEmail,recoveredPassword,{dfc_tournament_bot:true,provision_request:request,provision_ordinal:1});
const recoveredState=await rpc('lookup',{p_actor:admin,p_request:request,p_ordinal:1});
assert.equal(recoveredState.user_id,recovered,'Recovery lookup must see actual Auth marker');
assert.equal((await call('/rest/v1/dfc_z31_gift_cards?recipient_id=eq.'+recovered)).length,0,'Real Auth trigger must skip welcome cards');
const result=await invoke(adminToken,{request_id:request,count:2});
assert.deepEqual(result,{completed:2,requested:2});
assert.deepEqual(await invoke(adminToken,{request_id:request,count:2}),result);
const first=await rpc('lookup',{p_actor:admin,p_request:request,p_ordinal:1}),second=await rpc('lookup',{p_actor:admin,p_request:request,p_ordinal:2});
assert.equal(first.user_id,recovered);assert.ok(first.complete&&second.complete);assert.notEqual(first.user_id,second.user_id);
for(const id of [first.user_id,second.user_id]){
 const a=await call('/auth/v1/admin/users/'+id);
 assert.equal(a.app_metadata.dfc_tournament_bot,true);assert.ok(Date.parse(a.banned_until)>Date.now()+31536000000);
 const [profile]=await call('/rest/v1/rf_profiles?id=eq.'+id);
 assert.equal(Number(profile.balance),0);assert.equal(profile.role,'user');
 assert.equal((await call('/rest/v1/dfc_z31_gift_cards?recipient_id=eq.'+id)).length,0);
}
await login(recoveredEmail,recoveredPassword,400);
assert.equal((await call('/rest/v1/dfc_z31_gift_cards?recipient_id=eq.'+human)).length,3);
assert.equal(Number((await call('/rest/v1/rf_profiles?id=eq.'+admin))[0].balance),111);
assert.equal(Number((await call('/rest/v1/rf_profiles?id=eq.'+human))[0].balance),222);
assert.equal((await call('/rest/v1/rf_domino_bot_claims_v17')).length,2);
assert.equal((await call('/rest/v1/rf_domino_bot_agents_v17')).length,0);
assert.equal((await call('/rest/v1/rf_domino_bot_instances_v18')).length,0);
console.log('PASS real local Auth, PostgREST and Edge: recovery, unique accounts, banned sign-in, no bonuses or wallet movement; human metadata spoof ignored.');
