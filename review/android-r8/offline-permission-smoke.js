import {createAndroidNotices} from './reviewed-android-push-client.js';

// Synthetic offline instrumentation only. This file is never embedded in a release.
if (location.origin !== 'https://localhost' || !document.getElementById('dfc-smoke')) {
  throw new Error('Not the Android review fixture');
}
let started=false;
window.dfcStartPermissionSmoke = async () => {
  if(started)return;
  started=true;
  const native=window.Capacitor, actual=native?.Plugins?.PushNotifications;
  if(!actual) {
    window.dfcPermissionSmoke={state:'native-plugin-unavailable'};
    return;
  }
  const count={check:0,prompt:0,channel:0,registerBlocked:0,edgeBlocked:0,routeBlocked:0,bindingBlocked:0};
  let initial='', answer='';
  const push={
    async checkPermissions(){
      count.check++;
      const val=await actual.checkPermissions();
      initial=val.receive;
      return val;
    },
    async requestPermissions(){
      count.prompt++;
      const val=await actual.requestPermissions();
      answer=val.receive;
      return val;
    },
    async createChannel(v){
      if(v.id!=='dfc_events')throw Error('review channel mismatch');
      await actual.createChannel(v);
      count.channel++;
    },
    addListener(name,fn){return actual.addListener(name,fn);},
    async register(){
      count.registerBlocked++;
      // Never call real token registration in this task. Reject deliberately;
      // do not fabricate a token, successful registration, push or notification tap.
      throw Error('no-firebase-offline-fixture');
    },
  };
  const fixture={
    cap:{isNativePlatform:()=>native.isNativePlatform(),getPlatform:()=>native.getPlatform(),Plugins:{PushNotifications:push}},
    getSession:async()=>({user:{id:'01000000-0100-0100-0100-000000000001'},sessionId:'sandbox-only',access_token:'sandbox-only'}),
    device:{id:'sandbox-only',secret:'sandbox-only',bindingFor:async()=>{count.bindingBlocked++;throw Error('fixture');}},
    request:async()=>{count.edgeBlocked++;throw Error('fixture');},
    resolveNotice:async()=>{count.routeBlocked++;throw Error('fixture');},
    openNotice:async()=>{count.routeBlocked++;throw Error('fixture');},
    timeout:2500,
  };
  const bridge=createAndroidNotices(fixture);
  try{
    await bridge.mount();
    const state=await bridge.enable();
    const registered=bridge.isEnabled();
    await bridge.close();
    window.dfcPermissionSmoke={state,registered,initial,answer,...count};
  }catch{
    window.dfcPermissionSmoke={state:'fixture-failed',initial,answer,...count};
  }
};
