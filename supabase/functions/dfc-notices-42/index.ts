import webpush from "npm:web-push@3.6.7";
import {createClient} from "npm:@supabase/supabase-js@2.49.8";
const db=createClient(Deno.env.get('SUPABASE_URL')!,Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,{auth:{persistSession:false,autoRefreshToken:false}});
Deno.serve(async req=>{
 const token=req.headers.get('x-dfc-job')||'';
 if(req.method!=='POST'||!/^[a-f0-9-]{36}$/.test(token))return new Response(null,{status:403});
 const {data:valid,error}=await db.rpc('dfc_authorize_push42',{nonce:token});
 if(error||!valid)return new Response(null,{status:403});
 try{
 const {data,error:err}=await db.rpc('dfc_push_batch42',{candidate:webpush.generateVAPIDKeys()});
 if(err)throw err;
 webpush.setVapidDetails('https://cakon170812-hub.github.io/marketflsh/',data.publicKey,data.privateKey);
 const jobs=data.jobs;
 for(let i=0;i<jobs.length;i+=6)await Promise.all(jobs.slice(i,i+6).map(async j=>{
 let code=0;
 try{
 const u=new URL(j.endpoint);
 if(u.protocol!=='https:'||u.port||! /^(fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|[a-z0-9-]+\.push\.apple\.com)$/.test(u.hostname))return;
 const countdown=j.countdown||null;
 const ttl=countdown?Math.min(3600,Math.max(0,Math.floor((Date.parse(countdown.expires_at)-Date.now())/1000))):3600;
 if(countdown&&(!Number.isFinite(ttl)||ttl<=0)){await db.rpc('dfc_push_result42',{ticket:j.ticket,code:204});return;}
 const r=await webpush.sendNotification({endpoint:j.endpoint,keys:{p256dh:j.p256dh,auth:j.auth_key}},JSON.stringify({owner:j.owner,key:j.reward,...(countdown?{countdown}:{})}),{TTL:ttl,timeout:5000});
 code=r.statusCode
 }catch(e){code=Number(e.statusCode)||0}
 await db.rpc('dfc_push_result42',{ticket:j.ticket,code});
 }));
 return Response.json({processed:jobs.length})
 }catch{return new Response(null,{status:500})}
});