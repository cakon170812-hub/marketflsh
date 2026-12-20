import test from 'node:test';
import assert from 'node:assert/strict';
import {createAndroidNotices} from './android-push-client.mjs';
const A='550e8400-e29b-41d4-a716-446655440000',B='550e8400-e29b-41d4-a716-446655440001';
const binding='550e8400-e29b-41d4-a716-446655440002';
const key='transfer:9007199254740999';
const wait=()=>new Promise(r=>setImmediate(r));
function fixture({os='android',permission='granted',confirmation=true,onRequest=async()=>{}}={}) {
  let current={user:{id:A},sessionId:'sessionA',access_token:'synthetic-A'}, prompts=0;
  const events=new Map(), calls=[], opens=[], queried=[];
  const fire=(name,arg)=>{for(const fn of events.get(name)||[])fn(arg)};
  const push={addListener:async(name,fn)=>{if(!events.has(name))events.set(name,new Set());events.get(name).add(fn);return {remove:()=>events.get(name).delete(fn)}},
    checkPermissions:async()=>({receive:permission}),
    requestPermissions:async()=>{prompts++;return {receive:'granted'}},
    createChannel:async c=>assert.equal(c.id,'dfc_events'),
    register:async()=>fire('registration',{value:'synthetic-token-never-used-outside-fixture'})};
  const client=createAndroidNotices({cap:{getPlatform:()=>os,isNativePlatform:()=>os!=='web',Plugins:{PushNotifications:push}},
    getSession:async()=>current,device:{id:'fake-installation',secret:'synthetic-only',bindingFor:async()=>({binding_id:binding,generation:1})},
    request:async(body,auth)=>{calls.push([body,auth]);await onRequest(body,auth);return confirmation?{ok:true,binding_id:binding}:{ok:false}},
    resolveNotice:async arg=>{queried.push(arg);return {key:arg.key,owner:A}},
    openNotice:async data=>{opens.push(data)}});
  const tap=(owner=A,k=key)=>fire('pushNotificationActionPerformed',{notification:{data:{v:'1',kind:'reward',key:k,owner}}});
  return {client,tap,calls,opens,queried,prompts:()=>prompts,setUser:(id)=>{current=id?{user:{id},sessionId:'another',access_token:'synthetic-new'}:null;}};
}
test('web and iOS remain untouched',async()=>{
  for(const os of ['web','ios']){
    const f=fixture({os});assert.equal(await f.client.mount(),false);assert.equal(await f.client.enable(),'unavailable');assert.deepEqual(f.calls,[]);
  }
});
test('request only on user action; permission alone is not a receipt',async()=>{
  const f=fixture({permission:'prompt',confirmation:false});await f.client.mount();assert.equal(f.prompts(),0);
  assert.equal(await f.client.enable(),'registration-failed');assert.equal(f.prompts(),1);
  assert.equal(f.client.isEnabled(),false);assert.equal(f.calls[0][0].action,'register');
  const d=fixture({permission:'denied'});assert.equal(await d.client.enable(),'permission-denied');assert.deepEqual(d.calls,[]);
});
test('exact binding unregister, authorized routing, and duplicate tap',async()=>{
  const f=fixture();await f.client.mount();assert.equal(await f.client.enable(),'registered');assert.equal(f.client.isEnabled(),true);
  f.tap(B);await wait();assert.equal(f.queried.length,0);
  f.tap(A,'https://example.test');await wait();assert.equal(f.queried.length,0);
  f.tap();await wait();f.tap();await wait();
  assert.deepEqual(f.opens,[{key,owner:A}]);
  await f.client.beforeSignOut();f.setUser(null);await f.client.sessionChanged({signedOut:true});
  assert.equal(f.calls[1][0].binding_id,binding);assert.equal(f.client.isEnabled(),false);
  f.tap();await wait();f.setUser(B);await f.client.sessionChanged();
  assert.equal(f.opens.length,1);
  await f.client.close();
});
test('cold tap waits for authentication and authenticates the same owner',async()=>{
  const f=fixture();f.setUser(null);await f.client.mount();f.tap();await wait();assert.deepEqual(f.opens,[]);
  f.setUser(A);await f.client.sessionChanged();assert.deepEqual(f.opens,[{key,owner:A}]);
});

test('notification arrival during an in-flight sign-out cannot open the old account',async()=>{
  let release;
  const block=new Promise(r=>{release=r;});
  const f=fixture({onRequest:async(body)=>{if(body.action==='unregister')await block;}});
  await f.client.mount();assert.equal(await f.client.enable(),'registered');
  const leaving=f.client.beforeSignOut();await wait();
  assert.equal(f.calls[1][0].action,'unregister');
  f.tap();await f.client.sessionChanged();await wait();
  assert.equal(await f.client.enable(),'session-changing');
  assert.deepEqual(f.opens,[]);
  release();await leaving;
  f.tap();await wait();assert.deepEqual(f.opens,[]);
  f.setUser(null);await f.client.sessionChanged();
  assert.equal(await f.client.enable(),'session-changing');
  await f.client.sessionChanged({signedOut:true});
  f.tap();await wait();assert.deepEqual(f.opens,[]);
  f.setUser(A);await f.client.sessionChanged();assert.deepEqual(f.opens,[{key,owner:A}]);
});
