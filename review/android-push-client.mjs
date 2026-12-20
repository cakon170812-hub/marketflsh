// Review asset. Not imported by the public site or by any released APK.
// Install only inside the Android WebView after the native PushNotifications plugin is bundled.
export function createAndroidNotices(deps) {
  const {cap, getSession, device, request, resolveNotice, openNotice, onState=()=>{}, timeout=12000}=deps;
  const push=cap?.Plugins?.PushNotifications;
  const native=cap?.isNativePlatform?.()===true && cap.getPlatform?.()==='android' && !!push;
  const subs=[], seen=new Set();
  let epoch=0, activeRequest=null, tapBusy=false, pending=null, binding=null, pendingBinding=null, enabled=false, released=false, mounted=false, signingOut=false, departingOwner='', signOutTask=null;
  const uuid=/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
  const noticeKey=(x)=>typeof x==='string'&&(x.length<=65)&&(/^(flash|prize):/.test(x)?uuid.test(x.split(':')[1]||'')&&!x.split(':')[2]:/^(daily:[0-9]{4}-[0-9]{2}-[0-9]{2}|transfer:[1-9][0-9]{0,18})$/.test(x));
  const keyOf=(s)=>s?.user?.id ? String(s.user.id)+':'+String(s.sessionId||''):'';
  function signal(s){if(!released)onState(s);return s;}
  async function listen(event, fn) {
    const h=await push.addListener(event,fn);
    if(released){await h?.remove?.();return}
    subs.push(h);
  }
  async function drain() {
    if(!native||released||signingOut||tapBusy||!pending)return;
    const item=pending, curEpoch=epoch, s=await getSession();
    const owner=keyOf(s);
    if(!owner||!s.access_token||curEpoch!==epoch||released||signingOut||pending!==item||tapBusy)return;
    tapBusy=true;
    try {
      if(item.owner!==s.user.id){pending=null;return signal('notice-unavailable');}
      const notice=await resolveNotice({key:item.key,accessToken:s.access_token});
      const after=await getSession();
      if(released||curEpoch!==epoch||owner!==keyOf(after)||pending!==item)return;
      if(!notice||notice.key!==item.key||notice.owner!==s.user.id){pending=null;return signal('notice-unavailable');}
      const dedupe=owner+':'+item.key;
      if(seen.has(dedupe)){pending=null;return;}
      // Route only metadata resolved by the authenticated server; never claim, credit, or trust a URL from the push.
      await openNotice(notice);
      seen.add(dedupe);if(seen.size>128)seen.delete(seen.values().next().value);
      if(pending===item)pending=null;
    } catch { if(curEpoch===epoch)signal('notice-retry'); }
    finally{tapBusy=false;if(pending&&pending!==item&&!released)void drain();}
  }
  async function mount() {
    if(!native||released)return false;
    if(mounted)return true;
    mounted=true;
    await listen('pushNotificationActionPerformed',action=>{
      if(signingOut||released)return;
      const data=action?.notification?.data;
      if(data?.v!=='1'||data.kind!=='reward'||!noticeKey(data.key)||!uuid.test(data.owner||''))return;
      pending={key:data.key,owner:data.owner};void drain();
    });
    return true;
  }
  async function enable() {
    if(!native||released)return 'unavailable';
    if(signingOut)return 'session-changing';
    if(activeRequest)return activeRequest;
    const run=async()=>{
      const curEpoch=epoch;
      const s=await getSession(), owner=keyOf(s);
      if(released||signingOut||epoch!==curEpoch)return signal('session-changing');
      if(!owner||!s.access_token)return signal('sign-in');
      const still=async()=>!released&&!signingOut&&epoch===curEpoch&&owner===keyOf(await getSession());
      try {
        let perm=await push.checkPermissions();
        if(!await still())return signal('session-changed');
        if(perm.receive==='prompt'||perm.receive==='prompt-with-rationale')perm=await push.requestPermissions();
        if(perm.receive!=='granted')return signal('permission-denied');
        if(!await still())return signal('session-changed');
        await push.createChannel({id:'dfc_events',name:'Avisos de Dominó Flash Coin',importance:4,visibility:0});
        let a,b,timer;
        try {
          let settle,fail;
          const result=new Promise((yes,no)=>{settle=yes;fail=no;});
          // Attach before requesting a token. No token sent to logs, user-visible text or local storage.
          a=await push.addListener('registration', e=>settle(e?.value));
          b=await push.addListener('registrationError',()=>fail(Error('registration')));
          timer=setTimeout(()=>fail(Error('timeout')),timeout);
          const [token]=await Promise.all([result,push.register()]);
          if(typeof token!=='string'||token.length<20||token.length>4096)return signal('registration-failed');
          if(!await still())return signal('session-changed');
          const d=await device.bindingFor(s);
          if(!d||!uuid.test(d.binding_id||'')||!Number.isSafeInteger(d.generation)||d.generation<1)throw Error('device binding');
          if(!await still())return signal('session-changed');
          pendingBinding={...d,owner};
          const result2=await request({action:'register',installation_id:device.id,installation_secret:device.secret,registration_token:token,binding_id:d.binding_id,generation:d.generation},{accessToken:s.access_token});
          if(!await still())return signal('session-changed');
          if(result2?.ok!==true)return signal('registration-failed');
          binding={...d,owner};enabled=true;return signal('registered');
        } finally {clearTimeout(timer);await Promise.allSettled([a?.remove?.(),b?.remove?.()]);}
      } catch {return signal('registration-failed');}
    };
    activeRequest=run().finally(()=>{activeRequest=null;});
    return activeRequest;
  }
  function beforeSignOut() {
    if(signOutTask)return signOutTask;
    signingOut=true;
    ++epoch;enabled=false;pending=null;seen.clear();
    const previous=binding||pendingBinding;binding=null;pendingBinding=null;
    departingOwner=previous?.owner||'';
    signOutTask=(async()=>{
      try {
        const s=await getSession();
        if(signingOut&&!departingOwner)departingOwner=keyOf(s);
        if(!previous||!s?.access_token||keyOf(s)!==previous.owner)return;
        const r=await request({action:'unregister',installation_id:device.id,installation_secret:device.secret,binding_id:previous.binding_id,generation:previous.generation},{accessToken:s.access_token});
        if(r?.ok!==true)signal('unregister-retry');
      } catch {signal('unregister-retry');}
    })();
    return signOutTask;
  }
  async function sessionChanged({signedOut=false}={}) {
    if(signingOut&&!signedOut){
      const s=await getSession();
      const nextOwner=keyOf(s);
      if(!nextOwner||!departingOwner||nextOwner===departingOwner)return;
    }
    signingOut=false;departingOwner='';signOutTask=null;
    ++epoch;enabled=false;seen.clear();binding=null;pendingBinding=null;
    if(signedOut)pending=null;
    else await drain();
  }
  async function close() {released=true;++epoch;enabled=false;pending=null;await Promise.allSettled(subs.splice(0).map(x=>x?.remove?.()));}
  return {native,mount,enable,beforeSignOut,sessionChanged,drain,close,isEnabled:()=>enabled};
}
