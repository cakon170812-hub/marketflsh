import { createClient } from "npm:@supabase/supabase-js@2.121.0";
import { provisionTournamentBots, ProvisionError } from "./provision.mjs";
const cors={"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, x-client-info, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS"};
const reply=(status:number,data:unknown)=>new Response(JSON.stringify(data),{status,headers:{...cors,"Content-Type":"application/json","Cache-Control":"no-store"}});
Deno.serve(async req=>{
  if(req.method==="OPTIONS")return new Response(null,{headers:cors});
  if(req.method!=="POST")return reply(405,{error:"Método no permitido"});
  const url=Deno.env.get("SUPABASE_URL"),secret=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const token=req.headers.get("Authorization")?.match(/^Bearer (.+)$/i)?.[1];
  if(!url||!secret)return reply(503,{error:"Servicio no configurado"});
  if(!token)return reply(401,{error:"Sesión requerida"});
  const db=createClient(url,secret,{auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false}});
  try{
    const {data,error}=await db.auth.getUser(token);
    if(error||!data.user)return reply(401,{error:"Sesión inválida"});
    // Explicit actor authorization is additionally checked by every service RPC.
    const check=await db.from("rf_profiles").select("role").eq("id",data.user.id).maybeSingle();
    if(check.error||!["leader","admin"].includes(check.data?.role))return reply(403,{error:"Solo Administración"});
    const body=await req.json();
    const request=body?.request_id,count=body?.count;
    if(typeof request!=="string"||!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(request)||!Number.isInteger(count)||count<1||count>10)return reply(400,{error:"Solicitud o cantidad inválida"});
    const result=await provisionTournamentBots(db,data.user.id,request,count,()=>Array.from(crypto.getRandomValues(new Uint8Array(32)),x=>x.toString(16).padStart(2,"0")).join("")+"aA1!");
    return reply(200,result);
  }catch(error){
    // No Auth response, email, IDs, token, or password returned or logged.
    return reply(409,{error:"No se completó el lote; reintenta con la misma solicitud",stage:error instanceof ProvisionError?error.stage:"unknown",code:error instanceof ProvisionError?error.code:"unknown"});
  }
});
