// DOMINÓ FLASH COIN Z38 — publicación Android autorizada por Administrador Líder.
const OWNER='cakon170812-hub';
const REPO='marketflsh';
const WORKFLOW='dfc-android-approved.yml';
const GH_API=`https://api.github.com/repos/${OWNER}/${REPO}`;
const VALID_VERSION=/^0\.12Z\.(0|[1-9][0-9]{0,3})$/;
const VALID_SHA=/^[a-f0-9]{40}$/;
const cors={
 'Access-Control-Allow-Origin':'*',
 'Access-Control-Allow-Headers':'authorization, x-client-info, apikey, content-type',
 'Access-Control-Allow-Methods':'POST, OPTIONS',
};
const json=(status:number,data:Record<string,unknown>)=>new Response(JSON.stringify(data),{
 status,headers:{...cors,'Content-Type':'application/json; charset=utf-8','Cache-Control':'no-store'},
});
function failure(message:string,status:number,code:string):Error{
 return Object.assign(new Error(message),{status,code});
}
function requireEnv(name:string):string{
 const value=Deno.env.get(name);
 if(!value)throw new Error('Falta variable de entorno '+name);
 return value;
}
function githubFailure(status:number):Error{
 if(status===401)return failure('GitHub rechazó la credencial de publicación. Actualiza DFC_GITHUB_ACTIONS_TOKEN en los secretos de Supabase.',502,'GITHUB_CREDENTIAL_REJECTED');
 if(status===403)return failure('GitHub no permite esta operación. Revisa los permisos de la credencial y los límites de solicitudes.',502,'GITHUB_PERMISSION_DENIED');
 if(status===404)return failure('GitHub no encontró el repositorio, archivo o flujo solicitado, o la credencial no tiene acceso.',502,'GITHUB_RESOURCE_UNAVAILABLE');
 return failure('GitHub no pudo completar la operación (HTTP '+status+').',502,'GITHUB_UPSTREAM_ERROR');
}
async function github(path:string,token:string,init:RequestInit={}):Promise<Response>{
 return await fetch(GH_API+path,{
  ...init,headers:{Accept:'application/vnd.github+json',Authorization:'Bearer '+token,'X-GitHub-Api-Version':'2022-11-28',...(init.headers||{})},
  signal:AbortSignal.timeout(15000),
 });
}
async function readJson(response:Response):Promise<any>{
 if(!response.ok)throw githubFailure(response.status);
 return await response.json();
}
function getHtmlVersion(html:string):string{
 const versions:string[]=[];
 for(const tag of html.match(/<meta\b[^>]*>/gi)||[]){
  const attrs:Record<string,string>={};
  for(const attr of tag.matchAll(/([\w-]+)\s*=\s*(["'])(.*?)\2/g))attrs[attr[1].toLowerCase()]=attr[3];
  if(attrs.name?.toLowerCase()==='application-version')versions.push(attrs.content||'');
 }
 if(versions.length!==1||!VALID_VERSION.test(versions[0]))throw failure('El HTML de GitHub debe declarar una sola versión válida.',409,'HTML_VERSION_INVALID');
 return versions[0];
}
 async function authorizeLeader(
   req: Request
 ): Promise<{ userId: string }> {
   const header = req.headers.get('authorization') || '';
   const match = /^Bearer (.+)$/i.exec(header);

   if (!match) {
     throw Object.assign(
       new Error('Debes iniciar sesión'),
       { status: 401 }
     );
   }

   const url = requireEnv('SUPABASE_URL');
   const anon = requireEnv('SUPABASE_ANON_KEY');
   const service = requireEnv('SUPABASE_SERVICE_ROLE_KEY');

   // Validar identidad contra Supabase Auth.
   // No confiar en el rol enviado por el HTML.
   const who = await fetch(`${url}/auth/v1/user`, {
     headers: {
       apikey: anon,
       authorization: `Bearer ${match[1]}`,
     },
     signal: AbortSignal.timeout(10000),
   });

   if (!who.ok) {
     throw Object.assign(
       new Error('Sesión no válida'),
       { status: 401 }
     );
   }

   const user = await who.json();

   if (typeof user?.id !== 'string') {
     throw Object.assign(
       new Error('Usuario no válido'),
       { status: 401 }
     );
   }

   // Verificación de administrador líder.
   const p = await fetch(
     `${url}/rest/v1/rf_profiles?select=id,role&id=eq.${
       encodeURIComponent(user.id)
     }&limit=1`,
     {
       headers: {
         apikey: service,
         authorization: `Bearer ${service}`,
       },
       signal: AbortSignal.timeout(10000),
     }
   );

   if (!p.ok) {
     throw Object.assign(
       new Error(
         'No se pudo verificar el rol administrativo en rf_profiles'
       ),
       { status: 403 }
     );
   }

   const profiles = await p.json();

   if (
     !Array.isArray(profiles) ||
     profiles.length !== 1 ||
     profiles[0].role !== 'leader'
   ) {
     throw Object.assign(
       new Error('Solo Administrador Líder'),
       { status: 403 }
     );
   }

   return { userId: user.id };
 }


async function getHead(token:string){
 const commit=await readJson(await github('/commits/main',token));
 const sha=String(commit.sha||'');
 if(!VALID_SHA.test(sha))throw failure('GitHub no devolvió una revisión válida.',502,'GITHUB_REVISION_INVALID');
 return {sha,short:sha.slice(0,8),subject:String(commit.commit?.message||'').split('\n')[0].slice(0,180)};
}
async function getPublished(token:string):Promise<{version:string;sha:string}>{
 const info=await readJson(await github('/contents/android-approved/manifest.json?ref=main',token));
 if(info.encoding!=='base64'||typeof info.content!=='string')throw failure('GitHub no devolvió el manifiesto Android.',502,'MANIFEST_UNAVAILABLE');
 const data=JSON.parse(atob(info.content.replace(/\s/g,'')));
 if(!VALID_VERSION.test(data.version||'')||!VALID_SHA.test(data.sha||''))throw failure('El manifiesto publicado no tiene una versión y revisión válidas.',409,'MANIFEST_INVALID');
 return {version:String(data.version),sha:String(data.sha)};
}
async function rawAtSha(token:string,sha:string,path:string):Promise<string>{
 const response=await fetch(`https://raw.githubusercontent.com/${OWNER}/${REPO}/${sha}/${path}`,{
  headers:{Authorization:'Bearer '+token},signal:AbortSignal.timeout(20000),
 });
 if(!response.ok)throw githubFailure(response.status);
 return await response.text();
}
async function verifyGitHubPayload(token:string,sha:string,version:string){
 const html=await rawAtSha(token,sha,'index.html');
 const expected=['0.12Z.34','0.12Z.35','0.12Z.36'].includes(version)?'0.12Z.32':version;
 if(getHtmlVersion(html)!==expected)throw failure('La versión del HTML de GitHub no corresponde a '+version+'.',409,'HTML_VERSION_MISMATCH');
 if(!html.includes('native-bridge.js'))throw failure('El HTML no enlaza el puente Android.',409,'NATIVE_BRIDGE_MISSING');
 const bridge=await rawAtSha(token,sha,'native-bridge.js');
 if(!bridge.includes('CapacitorUpdater')||!bridge.includes('dfcOTAUserButton'))throw failure('El puente Android no contiene el actualizador.',409,'NATIVE_UPDATER_MISSING');
}
Deno.serve(async(req:Request)=>{
 if(req.method==='OPTIONS')return new Response(null,{status:204,headers:cors});
 if(req.method!=='POST')return json(405,{ok:false,code:'METHOD_NOT_ALLOWED',error:'Método no permitido'});
 try{
  await authorizeLeader(req);
  const body=await req.json().catch(()=>({}));
  const action=String(body?.action||'');
  if(action!=='preview'&&action!=='publish')return json(400,{ok:false,code:'ACTION_INVALID',error:'Acción inválida'});
  const token=Deno.env.get('DFC_GITHUB_ACTIONS_TOKEN')?.trim();
  if(!token)throw failure('Falta configurar DFC_GITHUB_ACTIONS_TOKEN en los secretos de Supabase.',502,'GITHUB_CREDENTIAL_MISSING');
  const head=await getHead(token);
  const published=await getPublished(token);
  if(action==='preview'){
   const version=getHtmlVersion(await rawAtSha(token,head.sha,'index.html'));
   const canPublish=Number(VALID_VERSION.exec(version)![1])>Number(VALID_VERSION.exec(published.version)![1]);
   return json(200,{ok:true,...head,html_version:version,published_version:published.version,published_sha:published.sha,can_publish:canPublish});
  }
  const version=String(body?.version||'').trim();
  const sha=String(body?.sha||'').trim();
  const match=VALID_VERSION.exec(version);
  if(!match)return json(400,{ok:false,code:'VERSION_INVALID',error:'Versión inválida'});
  if(!VALID_SHA.test(sha)||sha!==head.sha)return json(409,{ok:false,code:'REVISION_CHANGED',error:'La revisión de GitHub cambió. Pulsa «Revisar versión web» nuevamente.'});
  const old=VALID_VERSION.exec(published.version)!;
  if(Number(match[1])<=Number(old[1]))return json(409,{ok:false,code:'ALREADY_PUBLISHED',error:'La versión debe ser posterior a '+published.version+'.'});
  await verifyGitHubPayload(token,sha,version);
  // Una revisión distinta no se despacha con una aprobación anterior.
  if((await getHead(token)).sha!==sha)return json(409,{ok:false,code:'REVISION_CHANGED',error:'GitHub cambió durante la revisión. Revisa nuevamente antes de publicar.'});
  const response=await github('/actions/workflows/'+WORKFLOW+'/dispatches',token,{
   method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({ref:'main',inputs:{version,sha}}),
  });
  if(response.status!==204)throw githubFailure(response.status);
  return json(200,{ok:true,status:'en_proceso',version,sha,message:'GitHub aceptó el envío. Falta confirmar la compilación y el manifiesto público.',actions_url:`https://github.com/${OWNER}/${REPO}/actions/workflows/${WORKFLOW}`});
 }catch(error){
  const err=error as Error&{status?:number;code?:string};
  const status=err.status&&[400,401,403,405,409,502].includes(err.status)?err.status:500;
  console.error('[dfc-promote-android-web]',status,err.code||'PUBLICATION_ERROR',err.message);
  return json(status,{ok:false,code:err.code||'PUBLICATION_ERROR',error:status===500?'No se pudo completar la publicación. Revisa los registros del servidor.':err.message});
 }
});
