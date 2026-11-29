// Execute the production controller and Edge Function with isolated DOM/network mocks.
const fs=require('node:fs');
const path=require('node:path');
const vm=require('node:vm');
const assert=require('node:assert/strict');
const {stripTypeScriptTypes}=require('node:module');
const root=path.resolve(__dirname,'..');
const html=fs.readFileSync(path.join(root,'index.html'),'utf8');
const controller=html.match(/<script id="dfcOTAAdminPublishV1">([\s\S]*?)<\/script>/)[1];
const build=html.match(/<meta content="([^"]+)" name="application-version"/)[1];
const sha='a'.repeat(40),oldSha='b'.repeat(40),sum='c'.repeat(64);
let passed=0;
function ok(name){passed++;console.log('PASS '+name);}
function ui({published='0.12Z.37',remote=build,role='leader',errorStatus=0,errorText=''}={}){
 const nodes={dfcOTAAdminVersion:{value:build},dfcOTAAdminPublish:{disabled:true},dfcOTAAdminPreview:{disabled:false},dfcOTAAdminStatus:{textContent:''}};
 const calls=[];
 const ctx={window:{},me:{role},console,URL,Date,Intl,confirm:()=>false,setTimeout,
  document:{readyState:'loading',documentElement:{dataset:{}},addEventListener(){},querySelector:()=>({content:build}),getElementById:id=>nodes[id]},
  fetch:async()=>({ok:true,json:async()=>({version:published,sha:oldSha,sha256:sum,url:'https://cakon170812-hub.github.io/marketflsh/android-approved/bundles/'+published+'.zip'})}),
  sb:{functions:{invoke:async(name,{body})=>{
   calls.push(body);
   if(errorStatus)return {error:{message:'Edge Function returned a non-2xx status code',context:new Response(JSON.stringify({ok:false,error:errorText}),{status:errorStatus})}};
   return {data:{ok:true,sha,short:sha.slice(0,8),html_version:remote,subject:'Reviewed release'}};
  }}}};
 const source=controller.replace(' function boot(){render();}',' window.audit={previewHead,publish,syncPublishButton,checkPublished};\n function boot(){render();}');
 assert.notEqual(source,controller);
 vm.runInNewContext(source,ctx);return {nodes,calls,api:ctx.window.audit,ctx};
}
const edgeSource=stripTypeScriptTypes(fs.readFileSync(path.join(root,'supabase/functions/dfc-promote-android-web/index.ts'),'utf8'));
async function edge({action='preview',role='leader',auth=true,authStatus=200,token=true,githubStatus=200,published='0.12Z.37',remote=build,inputVersion=build,inputSha=sha,duplicateMeta=false,bridge=true,dispatchStatus=204,changedHead=false}={}){
 let handler,heads=0;const calls=[];
 const ctx={Response,Request,AbortSignal,atob,console:{error(){}},Deno:{env:{get:name=>name==='DFC_GITHUB_ACTIONS_TOKEN'?(token?'test-github-secret':undefined):'test-only'},serve:fn=>handler=fn},fetch:async(url,options={})=>{
  const target=String(url);calls.push({target,method:options.method||'GET'});
  if(target.endsWith('/auth/v1/user'))return Response.json({id:'test-user'},{status:authStatus});
  if(target.includes('/rest/v1/rf_profiles'))return Response.json([{id:'test-user',role}]);
  if(githubStatus!==200)return Response.json({message:'Bad credentials'},{status:githubStatus});
  if(target.endsWith('/commits/main')){heads++;return Response.json({sha:changedHead&&heads>1?oldSha:sha,commit:{message:'Reviewed release\nbody'}});}
  if(target.includes('/contents/android-approved/manifest.json'))return Response.json({encoding:'base64',content:Buffer.from(JSON.stringify({version:published,sha:oldSha})).toString('base64').match(/.{1,60}/g).join('\n')});
  if(target.endsWith('/index.html'))return new Response('<meta name="application-version" content="'+remote+'">'+(duplicateMeta?'<meta content="'+remote+'" name="application-version">':'')+'<script src="./native-bridge.js"></script>');
  if(target.endsWith('/native-bridge.js'))return new Response(bridge?'CapacitorUpdater dfcOTAUserButton':'missing');
  if(target.endsWith('/dispatches'))return new Response(null,{status:dispatchStatus});
  throw Error('Unexpected mock URL '+target);
 }};
 vm.runInNewContext(edgeSource,ctx);
 const res=await handler(new Request('https://test.invalid',{method:'POST',headers:{'Content-Type':'application/json',...(auth?{authorization:'Bearer test-user-session'}:{})},body:JSON.stringify({action,version:inputVersion,sha:inputSha})}));
 return {status:res.status,data:await res.json(),calls};
}
(async()=>{
 let s=ui();s.api.syncPublishButton();assert(s.nodes.dfcOTAAdminPublish.disabled);ok('review required before enabling publish');
 await s.api.previewHead();assert(!s.nodes.dfcOTAAdminPublish.disabled);ok('reviewed current HTML version enables publish');
 s.nodes.dfcOTAAdminVersion.value='0.12Z.99';s.api.syncPublishButton();assert(s.nodes.dfcOTAAdminPublish.disabled);ok('unreviewed version cannot be submitted');
 s=ui({published:build});await s.api.checkPublished();assert(s.nodes.dfcOTAAdminPublish.disabled);assert.match(s.nodes.dfcOTAAdminStatus.textContent,/no necesita publicarse/);ok('already published release visible without GitHub token');
 await s.api.previewHead();assert(s.nodes.dfcOTAAdminPublish.disabled);ok('already published release cannot be dispatched');
 s=ui({remote:'0.12Z.99'});await s.api.previewHead();assert(s.nodes.dfcOTAAdminPublish.disabled);assert.match(s.nodes.dfcOTAAdminStatus.textContent,/recarga/);ok('cached HTML must be refreshed before publication');
 s=ui({errorStatus:502,errorText:'GitHub rechazó la credencial de publicación.'});await s.api.previewHead();assert(s.nodes.dfcOTAAdminPublish.disabled);assert.match(s.nodes.dfcOTAAdminStatus.textContent,/GitHub rechazó/);ok('specific backend error reaches admin screen');
 s=ui({role:'user'});await s.api.previewHead();assert.equal(s.calls.length,0);ok('client leader restriction preserved');
 let r=await edge();assert.equal(r.status,200);assert.equal(r.data.html_version,build);assert.equal(r.data.can_publish,true);assert.equal(r.calls.filter(c=>c.method==='POST').length,0);ok('preview parses HTML attributes and wrapped base64 without writes');
 r=await edge({published:build});assert.equal(r.status,200);assert.equal(r.data.can_publish,false);ok('server reports already published version');
 for(const [options,status,code] of [
  [{auth:false},401,'PUBLICATION_ERROR'],
  [{authStatus:401},401,'PUBLICATION_ERROR'],
  [{role:'user'},403,'PUBLICATION_ERROR'],
  [{token:false},502,'GITHUB_CREDENTIAL_MISSING'],
  [{githubStatus:401},502,'GITHUB_CREDENTIAL_REJECTED'],
  [{githubStatus:403},502,'GITHUB_PERMISSION_DENIED'],
  [{githubStatus:404},502,'GITHUB_RESOURCE_UNAVAILABLE'],
  [{duplicateMeta:true},409,'HTML_VERSION_INVALID'],
  [{action:'publish',inputVersion:'0.12Z.038'},400,'VERSION_INVALID'],
  [{action:'publish',inputSha:oldSha},409,'REVISION_CHANGED'],
  [{action:'publish',published:build},409,'ALREADY_PUBLISHED'],
  [{action:'publish',remote:'0.12Z.99'},409,'HTML_VERSION_MISMATCH'],
  [{action:'publish',bridge:false},409,'NATIVE_UPDATER_MISSING'],
  [{action:'publish',changedHead:true},409,'REVISION_CHANGED'],
  [{action:'publish',dispatchStatus:403},502,'GITHUB_PERMISSION_DENIED'],
 ]){
  r=await edge(options);assert.equal(r.status,status);assert.equal(r.data.code,code);assert(!JSON.stringify(r.data).includes('test-github-secret'));ok('server '+code+' '+JSON.stringify(options));
 }
 r=await edge({action:'publish'});assert.equal(r.status,200);assert.equal(r.data.status,'en_proceso');assert.equal(r.calls.filter(c=>c.target.endsWith('/dispatches')).length,1);ok('approved SHA dispatched exactly once and reported as pending');
 console.log('Passed '+passed+' publication and authorization checks.');
})().catch(error=>{console.error(error);process.exitCode=1;});
