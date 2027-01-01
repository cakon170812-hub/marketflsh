/* Z65: admin widgets react only to their own container appearing or changing. */
function dfcZ65RelevantMutation(records,selector){
 return records.some(r=>r.target?.closest?.(selector)||Array.from(r.addedNodes||[]).some(n=>n.nodeType===1&&(n.matches?.(selector)||n.querySelector?.(selector))));
}
/* DFC web review: confirmed tournament hand pot */
(()=>{
// Review-only presentation; values come from a confirmed hand charge, never from visible seats.
const F=new Intl.NumberFormat('es-DO');
const id=x=>typeof x==='string'&&x.length>0&&x.length<=128;
const integer=x=>Number.isSafeInteger(x)&&x>=0;
function handPot({tournamentId,tableId,handId,confirmed,amount,chargedCount}={}) {
  if(!id(tournamentId)||!id(tableId)||!id(handId)||confirmed!==true||!integer(amount)||
     !Number.isInteger(chargedCount)||chargedCount<2||chargedCount>4||!integer(amount*chargedCount)) return null;
  return {text:'Bote de esta mano: '+F.format(amount*chargedCount)+' diamantes',total:amount*chargedCount};
}
function riseNotice(s) {
  const pot=handPot(s);
  if(!pot||s.tiebreak||!id(s.accountId)||s.isChargedPlayer!==true||s.activeTableId!==s.tableId||
     !integer(s.previousAmount)||s.amount<=s.previousAmount||!integer(s.handsPerLevel)||s.handsPerLevel<1||
     !integer(s.settledHandsBefore)||s.settledHandsBefore<1||s.settledHandsBefore%s.handsPerLevel!==0) return null;
  return {key:'dfc-rise-v1:'+JSON.stringify([s.accountId,s.tournamentId,s.tableId,s.handId]),
    title:'Subió la cuota',
    reason:'Esta mesa completó '+F.format(s.settledHandsBefore)+' manos. Según las reglas del torneo, la cuota cambia cada '+F.format(s.handsPerLevel)+'.',
    fee:F.format(s.previousAmount)+' → '+F.format(s.amount)+' diamantes por jugador',
    pot:pot.text};
}
function createHandPotNotice({host,storage,sound,visible=()=>!document.hidden,dismissAfter=6500}) {
  const doc=host.ownerDocument;
  const badge=doc.createElement('output');badge.className='dfc-hand-pot';badge.hidden=true;
  const sphere=doc.createElement('aside');sphere.className='dfc-hand-rise';sphere.hidden=true;
  sphere.innerHTML='<div role="status" aria-live="polite"><strong></strong><p data-reason></p><p data-fee></p><b></b></div><button type="button">Entendido</button>';
  host.append(badge,sphere);
  const memory=new Set();let current=null,timer;
  const close=()=>{clearTimeout(timer);sphere.hidden=true;};
  sphere.querySelector('button').onclick=()=>{sound?.('button');close();};
  function update(s) {
    const pot=handPot(s??{});
    badge.hidden=!pot;if(pot)badge.textContent=pot.text;
    const n=riseNotice(s??{});
    if(n?.key!==current){close();current=n?.key??null;}
    if(!n||!visible()||memory.has(n.key))return;
    try{if(storage?.getItem(n.key))return;}catch{}
    sphere.querySelector('strong').textContent=n.title;sphere.querySelector('[data-reason]').textContent=n.reason;
    sphere.querySelector('[data-fee]').textContent=n.fee;sphere.querySelector('b').textContent=n.pot;
    sphere.hidden=false;memory.add(n.key);try{storage?.setItem(n.key,'1');}catch{}
    sound?.('appearance');
    timer=setTimeout(()=>{if(!sphere.contains(doc.activeElement))close();},dismissAfter);
  }
  return {update,dispose(){clearTimeout(timer);sphere.remove();badge.remove();}};
}

const safeId=x=>x===null||x===undefined||x===''?'':String(x);
const n=x=>typeof x==='number'||typeof x==='string'&&/^\d+$/.test(x)?Number(x):NaN;
function handPotClientState(state,activeTableId,accountId,confirmedSeat) {
 const event=state?.tournament, hand=state?.hand, p=event?.confirmed_hand_pot;
 const handId=safeId(hand?.id);
 const tableId=safeId(hand?.table_id);
 if(!event||!p||!handId||!tableId||tableId!==safeId(activeTableId)||handId!==safeId(p.hand_id)||
    !['shuffling','playing'].includes(hand.status)||event.is_tiebreak===true)return null;
 const amount=n(p.fee), chargedCount=n(p.charged_count);
 if(!Number.isSafeInteger(amount)||amount<1||!Number.isInteger(chargedCount)||chargedCount<2||chargedCount>4||n(p.amount)!==amount*chargedCount)return null;
 return {tournamentId:safeId(event.id),tableId,handId,accountId:safeId(accountId),activeTableId:safeId(activeTableId),confirmed:true,
  amount,chargedCount,previousAmount:n(event.previous_hand_fee),handsPerLevel:n(p.hands_per_level),settledHandsBefore:n(p.settled_hands_before),
  isChargedPlayer:confirmedSeat===true&&p.viewer_charged===true,tiebreak:false};
}
function mountTournamentHandPot(host, options={}) {
 const surface=createHandPotNotice({host,...options});
 return {sync(state,activeTableId,accountId,confirmedSeat){surface.update(handPotClientState(state,activeTableId,accountId,confirmedSeat));},dispose:surface.dispose};
}

let potView=null, potHost=null;
function clearPot(){potView?.dispose();potView=null;potHost=null;}
function sync(state,id,stage){
 const active=document.getElementById('dominoTablePanel')?.classList.contains('active');
 const target=stage?.querySelector('.domino-live-top-controls');
 if(!active||!target||!id||!state?.tournament?.confirmed_hand_pot){clearPot();return;}
 if(!potView||potHost!==target){
   clearPot();potHost=target;
   if(!document.getElementById('dfcConfirmedHandPotStyle')){
    const style=document.createElement('style');style.id='dfcConfirmedHandPotStyle';
    style.textContent=".dfc-hand-pot:not([hidden]){display:inline-block;position:relative;border:1px solid #d7ba72;border-radius:12px;padding:.35rem .6rem;color:#fff0c8;background:#241538;z-index:2}\n.dfc-hand-rise[hidden],.dfc-hand-pot[hidden]{display:none!important}\n.dfc-hand-rise:not([hidden]){position:fixed;inset:50% auto auto 50%;transform:translate(-50%,-50%);z-index:9000;box-sizing:border-box;display:grid;place-content:center;text-align:center;gap:.5rem;width:min(85vw,67vh,24rem);min-height:min(75vw,63vh,22rem);max-height:94vh;overflow:auto;padding:clamp(1rem,4vw,2.1rem);border-radius:50%;border:2px solid #f9dd8d;color:#fff3ce;background:radial-gradient(circle at 50% 30%,#7d499d,#2a1643 60%,#170b28);box-shadow:0 0 28px #b76aff87;font:500 clamp(13px,3vw,16px) system-ui;pointer-events:none}\n.dfc-hand-rise p{margin:.35rem 0}.dfc-hand-rise strong{font-size:1.2em;color:#ffdf83}.dfc-hand-rise button{pointer-events:auto;min-height:44px;justify-self:center;border:1px solid #ffdf83;border-radius:20px;background:#f5d474;color:#201332;padding:.4rem 1rem;font:700 1em system-ui}\n";document.head.append(style);
   }
   let storage;try{storage=sessionStorage;}catch{}
   potView=mountTournamentHandPot(target,{storage});
 }
 const uid=state.me, seated=!!uid&&state.seats?.some(x=>String(x.user_id)===String(uid));
 potView.sync(state,id,uid,seated);
}
window.dfcConfirmedHandPot=Object.freeze({sync,clear:clearPot});
})();

/* Candidato local: se activa solo si el estado del servidor anuncia el contrato. */
(()=>{
/**
 * Draft client contract. Request receipt is keyed to user + table + current hand.
 * The server, not this adapter, determines eligibility, winner, amounts or release.
 */
function makeAbandonUi({request,legacy,refresh,uuid,storage}) {
 const pending=new Map(), active=new Map();
 const keyFor=key=>'dfc-points-exit-v1:'+key;
 function find(key){try{return pending.get(key)||storage?.getItem(keyFor(key));}catch{return pending.get(key);}}
 function keep(key,value){pending.set(key,value);try{storage?.setItem(keyFor(key),value);}catch{}}
 function forget(key){pending.delete(key);try{storage?.removeItem(keyFor(key));}catch{}}

 async function go(s) {
  if(!s||typeof s.user!=='string'||!s.user||!Number.isSafeInteger(s.table)||s.table<=0)
   return {state:'unavailable'};
  // Spectator and temporary-close actions never enter the confirmed abandonment path.
  if(s.spectator||s.intent!=='explicit-abandon')return {state:'unavailable'};
  const hand=Number.isSafeInteger(s.hand)&&s.hand>0?s.hand:null;
  const key=JSON.stringify([s.user,s.table,hand]);
  if(active.has(key))return active.get(key);
  const run=async()=>{
   let id=find(key);if(!id){id=uuid();keep(key,id);}
   // No retry by legacy on arbitrary errors or transport loss. It might have committed.
   let answer;
   try {answer=await request({p_table:s.table,p_hand:hand,p_request:id});}
   catch (_) {return {state:'retry',message:'No pudimos confirmar la salida. Puedes reintentar sin repetir el cobro.'};}
   // Only the authenticated server may choose the unchanged legacy method.
   if(answer?.state==='not_applicable'&&answer.allow_legacy===true){
    forget(key);await legacy(s.table);return {state:'legacy'};
   }
   if(answer?.state==='waiting_for_hand'){
    if(answer.request!==id||answer.table!==s.table||answer.hand!==hand)
     return {state:'retry',message:'La mesa cambió. Revisa tu asiento antes de volver a salir.'};
    forget(key);
    return {state:'waiting_for_hand',receipt:id,message:'La salida quedó anotada. Se completará al terminar esta mano.'};
   }
   if(answer?.state==='released'){
    if(answer.request!==id||answer.table!==s.table)return {state:'retry'};
    forget(key);
    return {state:'released',receipt:id,message:'Tu asiento ya está libre.'};
   }
   if(answer?.state==='stale_hand'){
    forget(key);await refresh();return {state:'stale_hand',message:'Ya cambió la mano. Revisa la mesa y confirma de nuevo.'};
   }
   return {state:'retry',message:'Tu salida todavía no está confirmada.'};
  };
  const work=run().finally(()=>active.delete(key));active.set(key,work);return work;
 }
 return {go};
}

let handler=null;
window.dfcExplicitPointsAbandon=async (state,table)=>{
 if(state?.points_exit_v1!==true)return {state:'legacy-unavailable'};
 const client=window.sb||window.dfcSupabase;
 if(!client?.rpc)return {state:'retry',message:'La salida todavía no está confirmada.'};
 const owner=String(state?.me??'');
 if(!owner||typeof me==='undefined'||String(me?.id??'')!==owner)return {state:'retry',message:'Tu cuenta cambió. Vuelve a abrir la mesa.'};
 let storage;try{storage=sessionStorage;}catch{}
 if(!handler)handler=makeAbandonUi({
  storage,
  request:async params=>{const {data,error}=await client.rpc('dfc_domino_points_abandon_v1',params);if(error)throw error;return data;},
  // The actual legacy request stays by the existing button path after explicit server permission.
  legacy:async()=>{},
  refresh:async()=>{if(typeof loadDominoState==='function')await loadDominoState(true);},
  uuid:()=>crypto.randomUUID()
 });
 const result=await handler.go({user:owner,table:Number(table),hand:Number(state?.hand?.id)||null,spectator:!state?.seats?.some(s=>String(s.user_id)===owner),intent:'explicit-abandon'});
 if(typeof me==='undefined'||String(me?.id??'')!==owner||typeof dominoCurrentTableId==='undefined'||Number(dominoCurrentTableId)!==Number(table))return {state:'stale_hand',message:'La mesa cambió; verifica tu asiento.'};
 return result;
};
})();

/* DFC web Z40.42 — cierre de manos y resultados sincronizados. */
window.dfcLeaveConfirmedTable=async function(expectedTable){
   const client=window.sb||window.dfcSupabase;
   if(!expectedTable||(Number(dominoCurrentTableId)||0)!==expectedTable)throw Error('La mesa cambió. Comprueba tu asiento actual.');
   const {data:seat,error}=await client.rpc('rf_domino_012r_my_seat');
   if((Number(dominoCurrentTableId)||0)!==expectedTable)throw Error('La mesa cambió. Comprueba tu asiento actual.');
   if(error||seat?.ok!==true||seat.state!=='free'||Number(seat.table_id||0)||Number(seat.waiting_table_id||0))throw Error(error?.message||'El servidor aún no confirma el asiento libre. Reintenta Abandonar.');
   // The server has confirmed that both the seat and waiting reservation are free.
   const releasedTable=Number(dominoCurrentTableId)||0;
   dominoCurrentTableId=null;dominoViewAway=false;dominoState=null;dominoJoinConfig=null;
   dominoStopPolling();
   hide('dominoMenuPanel');hide('dominoExitConfirmPanel');hide('dominoChatPanel');hide('dominoTablePanel');hide('dominoLobbyPanel');hide('gamesPanel');
   if(typeof dominoLobbyData!=='undefined'&&dominoLobbyData){
     dominoLobbyData={...dominoLobbyData,my_table:null,my_state:null};
   }
   const resume=document.getElementById('dominoResumeTableBtn');
   if(resume){resume.disabled=true;resume.onclick=null;(resume.closest('.dfc28-resume')||resume).remove();}
   try{if(typeof renderDominoLobby==='function'&&dominoLobbyData)renderDominoLobby();}catch(error){console.warn('Actualizar listado tras abandonar:',error.message);}
   window.dispatchEvent(new CustomEvent('dfc:points-seat-released',{detail:{table_id:releasedTable}}));
   await dominoStopRealtime().catch(()=>{});await dominoReleaseWakeLock().catch(()=>{});
   window.DFC_Z15?.onExit();
   dominoResetTableEffects();dominoReleaseLandscape();
   try{await loadMe();renderMe();}catch(error){console.warn('Saldo después de abandonar:',error.message);}
   document.getElementById('appView')?.scrollTo({top:0});
};

(() => {
  // Compatibility with native shells that do not declare the visual script.
  if(document.getElementById('dfc-z40-visual-script'))return;
  const base = document.currentScript?.src || location.href;
  const visual = document.createElement('script');
  visual.id='dfc-z40-visual-script';
  visual.src = new URL('./z39-visual.js?v=dfc-visual-adaptable-20261224-r6', base).href;
  document.head.append(visual);
})();

(() => {
  const icons={saved:'✓',removed:'🗑',error:'✕'};
  let box,icon,label,timer;
  function showResult(kind,message){
    if(!box){
      box=document.createElement('div');
      box.id='dfc-table-admin-feedback';
      box.setAttribute('role','status');
      box.setAttribute('aria-live','polite');
      box.setAttribute('aria-atomic','true');
      icon=document.createElement('span');
      icon.setAttribute('aria-hidden','true');
      label=document.createElement('strong');
      box.append(icon,label);
      document.body.append(box);
    }
    clearTimeout(timer);
    box.dataset.result=kind;
    icon.textContent=icons[kind];
    label.textContent=message;
    box.hidden=false;
    timer=setTimeout(()=>{box.hidden=true;},kind==='error'?5200:3200);
  }
  window.dfcTableAdminFeedback=showResult;
  document.addEventListener('invalid',event=>{
    if(event.target.closest?.('#dfcZ36UnifiedEditor,#dfc-z37-admin-panel,#dfc-z20-admin-modal,#dominoAdminConfigs')){
      showResult('error','No se guardó. Revisa los datos de la mesa.');
    }
  },true);

  const client=typeof sb==='undefined'?window.sb:sb;
  if(!client?.rpc)return;
  const saveRules={
    dfc_z407_admin_create_domino_config:data=>Number(data)>0,
    dfc_web_create_domino_seat_cup_candidate:data=>Number(data)>0,
    dfc_z37_admin_create_domino_config:data=>Number(data)>0,
    rf_domino_012v_save_table:data=>data?.ok===true,
    rf_domino_admin_save_config_v11:data=>Number(data?.id)>0,
    rf_domino_admin_save_config_v012:data=>Number(data?.id)>0,
    rf_domino_012n_set_mode:data=>data?.ok===true,
    dfc_z20_admin_table_number:data=>data?.ok===true,
    dfc_z20_admin_table_visibility:data=>data?.ok===true
  };
  const rpc=client.rpc;
  client.rpc=function(name,...args){
    const request=rpc.call(this,name,...args);
    if(!Object.hasOwn(saveRules,name))return request;
    return Promise.resolve(request).then(result=>{
      if(result&&!result.error&&saveRules[name](result.data))showResult('saved','Mesa guardada.');
      else showResult('error','No se guardó la mesa. '+(result?.error?.message||result?.data?.message||'El servidor no confirmó el cambio.'));
      return result;
    },error=>{
      showResult('error','No se guardó la mesa. '+(error?.message||'Comprueba la conexión.'));
      throw error;
    });
  };
})();

/*
 * DOMINÓ FLASH COIN
 * Archivo: script.js
 * Versión: 0.12Z.32
 *
 * Integración y diagnóstico del sistema de actualización.
 * Compatible con index.html y native-bridge.js Z30.
 *
 * No modifica las reglas del dominó, las partidas,
 * los diamantes, los saldos ni las recompensas.
 */

(function () {
  'use strict';

  const BUILD = '0.12Z.32';
  const MANIFEST = './android-approved/manifest.json';
  const EXPECTED_ORIGIN = 'https://cakon170812-hub.github.io';
  const EXPECTED_PATH = '/marketflsh/android-approved/bundles/';
  const VERSION_RE = /^0\.12Z\.(\d{1,4})$/;
  const SHA256_RE = /^[a-f0-9]{64}$/i;

  if (window.dfcWebIntegration?.build === BUILD) {
    return;
  }

  function isSupabaseClient(value) {
    return (
      !!value &&
      typeof value.auth?.getSession === 'function' &&
      typeof value.rpc === 'function'
    );
  }

  function getClient() {
    const candidates = [
      window.sb,
      window.dfcSupabase,
      window.supabaseClient,
      window.supabaseDb,
      window.rfSupabase
    ];

    for (const client of candidates) {
      if (isSupabaseClient(client)) {
        return client;
      }
    }

    try {
      if (
        typeof sb !== 'undefined' &&
        isSupabaseClient(sb)
      ) {
        window.sb = sb;
        window.dfcSupabase = sb;
        return sb;
      }
    } catch (_) {
      // El HTML todavía puede estar inicializándose.
    }

    return null;
  }

  function synchronizeSupabase() {
    const client = getClient();

    if (!client) {
      return false;
    }

    window.sb = client;
    window.dfcSupabase = client;

    return true;
  }

  function getVersion() {
    return (
      document.querySelector(
        'meta[name="application-version"]'
      )?.getAttribute('content') ||
      document.documentElement.getAttribute('data-app-build') ||
      null
    );
  }

  function isNativeAndroid() {
    return document.documentElement.classList.contains(
      'dfc-android-native'
    );
  }

  function isTableOpen() {
    return !!document.getElementById('dominoTablePanel')
      ?.classList.contains('active');
  }

  function isLobbyOpen() {
    const lobby = document.getElementById(
      'dominoLobbyPanel'
    );

    return !!(
      lobby?.classList.contains('active') ||
      lobby?.classList.contains('show')
    );
  }

  function isHomeVisible() {
    const home = document.getElementById('appView');

    return !!(
      home &&
      !home.classList.contains('hidden') &&
      !isTableOpen() &&
      !isLobbyOpen()
    );
  }

  function createResult(ok, code, extra = {}) {
    return {
      ok,
      code,
      build: BUILD,
      ...extra
    };
  }

  async function inspect(options = {}) {
    synchronizeSupabase();

    const client = getClient();

    const report = createResult(true, 'READY', {
      localVersion: getVersion(),
      supabaseClientAvailable: !!client,
      windowSupabaseAvailable: isSupabaseClient(
        window.sb
      ),
      nativeAndroid: isNativeAndroid(),
      tableScreenOpen: isTableOpen(),
      lobbyScreenOpen: isLobbyOpen(),
      homeVisible: isHomeVisible(),
      updaterAvailable:
        typeof window.dfcInstallApprovedUpdate ===
        'function'
    });

    if (!options.checkGitHub) {
      return report;
    }

    try {
      const response = await fetch(
        MANIFEST + '?t=' + Date.now(),
        {
          method: 'GET',
          cache: 'no-store',
          credentials: 'omit'
        }
      );

      if (!response.ok) {
        throw new Error(
          'MANIFEST_HTTP_' + response.status
        );
      }

      const manifest = await response.json();

      const version = String(
        manifest?.version || ''
      );

      const url = new URL(
        String(manifest?.url || ''),
        location.href
      );

      const checksum = String(
        manifest?.sha256 || ''
      );

      if (
        !VERSION_RE.test(version) ||
        !SHA256_RE.test(checksum) ||
        url.protocol !== 'https:' ||
        url.origin !== EXPECTED_ORIGIN ||
        url.pathname !==
          EXPECTED_PATH + version + '.zip'
      ) {
        throw new Error('MANIFEST_INVALID');
      }

      report.publishedVersion = version;
      report.sameVersion =
        report.localVersion === version;

      if (
        typeof window.dfcGetInstalledAndroidVersion ===
        'function'
      ) {
        try {
          report.installedAndroidVersion =
            await window.dfcGetInstalledAndroidVersion();

          report.androidUpdateAvailable =
            versionNumber(version) >
            versionNumber(
              report.installedAndroidVersion
            );
        } catch (_) {
          report.installedAndroidVersion = null;
          report.androidUpdateAvailable = null;
        }
      }
    } catch (error) {
      report.ok = false;
      report.code = 'GITHUB_MANIFEST_CHECK_FAILED';
      report.reason = String(
        error?.message || 'UNKNOWN'
      );
    }

    return report;
  }

  function versionNumber(value) {
    const match = VERSION_RE.exec(
      String(value || '')
    );

    return match ? Number(match[1]) : -1;
  }

  /*
   * La sincronización comparte el cliente original.
   * No crea un segundo cliente de Supabase.
   * No modifica autenticación ni credenciales.
   */
  function initialize() {
    synchronizeSupabase();
  }

  window.dfcWebIntegration = Object.freeze({
    build: BUILD,
    getVersion,
    getClientAvailable() {
      return !!getClient();
    },
    synchronizeSupabase,
    isNativeAndroid,
    isTableOpen,
    isLobbyOpen,
    isHomeVisible,
    inspect
  });

  initialize();

  if (document.readyState === 'loading') {
    document.addEventListener(
      'DOMContentLoaded',
      initialize,
      { once: true }
    );
  }

  window.addEventListener(
    'pageshow',
    initialize
  );

  document.addEventListener(
    'visibilitychange',
    function () {
      if (!document.hidden) {
        initialize();
      }
    }
  );

  console.info(
    '[DOMINÓ FLASH COIN] Integración web',
    BUILD,
    'inicializada'
  );
})();


/* DOMINÓ FLASH COIN Z32 — Audio unificado y melodía original.
   Usa WebAudio, sin archivos externos; respeta las restricciones de autoplay.
   No toca Supabase, saldos ni la lógica del dominó. */
(function dfcZ32Audio() {
  'use strict';
  if (window.dfcZ32Audio) return;
  let ctx = null, enabled = true, musicTimer = null, melodyIndex = 0;
  let lastEffect = Object.create(null);
  const scheduledTones=new Set();
  function stopScheduledTones(){
    for(const node of scheduledTones){try{node.stop();}catch(_){}}
    scheduledTones.clear();
  }
  document.addEventListener('dfc:voice-capture',event=>{if(event.detail?.active)stopScheduledTones();});
  document.addEventListener('visibilitychange',()=>{if(document.hidden)stopScheduledTones();});
  window.addEventListener('pagehide',stopScheduledTones);
  const AudioContextClass = window.AudioContext || window.webkitAudioContext;
  const melody = [392, 493.88, 587.33, 493.88, 440, 392, 329.63, 392,
                  523.25, 587.33, 659.25, 587.33, 493.88, 440, 392, 329.63];
  function startAudio() {
    if (!AudioContextClass || !enabled || (typeof dominoSoundPreferenceEnabled === 'function' && !dominoSoundPreferenceEnabled())) return false;
    try {
      if (!ctx) ctx = new AudioContextClass();
      if (ctx.state === 'suspended') void ctx.resume().catch(() => {});
      return true;
    } catch (_) { return false; }
  }
  function tone(freq, duration, volume, shape='sine', delay=0) {
    if (document.hidden || window.dfcVoiceRecording || !enabled || !startAudio() || !ctx) return;
    try {
      const at = ctx.currentTime + delay;
      const oscillator=ctx.createOscillator(), gain=ctx.createGain();
      oscillator.type=shape; oscillator.frequency.setValueAtTime(freq, at);
      gain.gain.setValueAtTime(0.00001,at);
      gain.gain.exponentialRampToValueAtTime(Math.max(volume,0.00002),at+0.012);
      gain.gain.exponentialRampToValueAtTime(0.00001,at+duration);
      oscillator.connect(gain); gain.connect(ctx.destination);
      scheduledTones.add(oscillator);
      oscillator.onended=()=>{scheduledTones.delete(oscillator);try{oscillator.disconnect();gain.disconnect();}catch(_){}};
      oscillator.start(at); oscillator.stop(at+duration+0.02);
    } catch (_) {}
  }
  function effect(kind='tap') {
    if (window.dfcVoiceRecording || !enabled || (typeof dominoSoundPreferenceEnabled === 'function' && !dominoSoundPreferenceEnabled())) return;
    const now=Date.now();
    if (now-(lastEffect[kind]||0)<110) return;
    lastEffect[kind]=now;
    if (kind==='card' || kind==='flashcoin') {
      [523.25,659.25,783.99,1046.5].forEach((f,i)=>tone(f,0.23,0.065,'triangle',i*0.075));
    } else if (kind==='capicua') {
      [392,523.25,659.25,784,1046.5].forEach((f,i)=>tone(f,0.21,0.07,'triangle',i*0.085));
    } else if (kind==='domino' || kind==='play') {
      tone(170,0.085,0.085,'triangle'); tone(115,0.09,0.045,'sine',0.06);
    } else if (kind==='pass') {
      tone(310,0.13,0.07,'sawtooth'); tone(225,0.14,0.06,'triangle',0.1);
    } else if (kind==='explode' || kind==='burst') {
      tone(145,0.12,0.075,'triangle');
      [780,1046.5,1318.5,1568,2093].forEach((f,i)=>tone(f,0.17,0.047,'sine',i*0.065));
    } else if (kind==='open' || kind==='panel') {
      tone(450,0.085,0.03,'sine'); tone(680,0.11,0.032,'triangle',0.055);
    } else if (kind==='close' || kind==='back') {
      tone(680,0.065,0.028,'sine'); tone(380,0.085,0.027,'triangle',0.06);
    } else if (kind==='error') {
      tone(290,0.14,0.045,'triangle'); tone(230,0.16,0.04,'triangle',0.12);
    } else if (kind==='win') {
      [440,554.37,659.25,880].forEach((f,i)=>tone(f,0.23,0.06,'triangle',i*0.12));
    } else {
      tone(610,0.055,0.027,'sine'); tone(810,0.055,0.02,'triangle',0.047);
    }
  }
  function screenIsHome() {
    if (document.hidden || document.getElementById('dominoTablePanel')?.classList.contains('active')) return false;
    if (document.getElementById('dominoLobbyPanel')?.classList.contains('active')) return false;
    const el=document.getElementById('appView');
    return !!el && !el.classList.contains('hidden');
  }
  function musicTick() {
    if (!screenIsHome() || !enabled || !ctx || ctx.state!=='running') return;
    const f=melody[melodyIndex++%melody.length];
    tone(f,0.34,0.012,'sine');
    if (melodyIndex%4===1) tone(f/2,0.42,0.006,'triangle');
  }
  function syncHomeMusic(){
    const should=screenIsHome()&&enabled&&!!ctx;
    if(!should&&musicTimer){clearInterval(musicTimer);musicTimer=null;}
    if(should&&!musicTimer)musicTimer=window.setInterval(musicTick,420);
  }
  function bootMusic() {
    if (!startAudio()) return;
    syncHomeMusic();
  }
  const homeWatch=new MutationObserver(syncHomeMusic);
  for(const id of ['dominoTablePanel','dominoLobbyPanel','appView']){const el=document.getElementById(id);if(el)homeWatch.observe(el,{attributes:true,attributeFilter:['class','hidden']});}
  document.addEventListener('visibilitychange',syncHomeMusic);
  window.addEventListener('pagehide',()=>{if(musicTimer)clearInterval(musicTimer);musicTimer=null;});
  function classify(el) {
    const text=((el?.innerText||el?.textContent||'')+' '+(el?.id||'')+' '+(el?.className?.baseVal||el?.className||'')).toLowerCase();
    if (/explosi[oó]n|explode|burst|estallar|monedas/.test(text)) return 'explode';
    if (/capic[uú]a/.test(text)) return 'capicua';
    if (/cerrar|volver|salir|atr[aá]s|close|back|continuar/.test(text) || el.matches('.dfc-panel-close')) return 'close';
    if (/abrir|panel|men[uú]|opciones|configurar|open/.test(text)) return 'open';
    if (/flash.?coin|tarjeta|card|recompensa|premio/.test(text)) return 'card';
    // La ficha y el pase tienen su propio sonido al ser confirmados por el juego.
    if (/pasar|pase|no voy/.test(text)) return 'tap';
    if (/gan[aó]|victoria|ganador/.test(text)) return 'win';
    return 'tap';
  }
  const controls='button,[role="button"],[role="tab"],[role="menuitem"],[role="switch"],a[href],summary,input[type="button"],input[type="submit"],input[type="checkbox"],input[type="radio"],select,[onclick],[data-action],[data-sound],[data-nav],[data-screen],.dfc-card,.flashcoin-card,.dfc-lab-gift-card,.clickable,.btn';
  document.addEventListener('pointerdown', bootMusic, {passive:true,capture:true});
  function controlSound(event) {
    if (!event.isTrusted || event.target?.closest?.('#dominoHand,#dominoBoard,#dominoSoundBtn,#dominoVoiceBtn,#dominoVoiceCard,.dfc-voice-ui')) return;
    const target=event.target?.closest?.(controls);
    if (!target || target.disabled || target.getAttribute('aria-disabled')==='true') return;
    const configured=target.dataset?.sound;
    effect(configured && !/^(music|effects|celebration)$/.test(configured) ? configured : classify(target));
  }
  window.addEventListener('click',controlSound,{capture:true});
  // Detecta las animaciones Flash Coin ya existentes sin modificar su lógica.
  document.addEventListener('animationstart', (event) => {
    const target=event.target;
    if (!(target instanceof Element)) return;
    const id=(String(event.animationName||'')+' '+String(target.id||'')+' '+String(target.className||'')).toLowerCase();
    if (/flash.?coin|moneda|coin|gift|tarjeta/.test(id) && /explod|burst|estall|scatter|confetti|particul|explosi|flycoin/.test(id)) {
      effect('explode');
    }
  }, {capture:true});
  document.addEventListener('dfc:flashcoin:explode',()=>{bootMusic();effect('explode');});
  document.addEventListener('dfc:flashcoin:open',()=>{bootMusic();effect('open');});
  window.addEventListener('pageshow',()=>{if(ctx?.state==='running')bootMusic();});
  document.addEventListener('visibilitychange',()=>{if(!document.hidden && ctx?.state==='running')bootMusic();});
  document.addEventListener('keydown',(event)=>{
    if (event.key!=='Enter' && event.key!==' ') return;
    bootMusic();
    if (!event.repeat && event.target?.matches?.('[role="button"]:not(button,a,input)') && event.target.onkeydown) controlSound(event);
  },{capture:true});
  // Eventos explícitos para jugadas, premios o animación de explosión.
  document.addEventListener('dfc:sound',(event)=>{bootMusic();effect(event.detail?.kind||'tap');});
  window.dfcZ32Audio=Object.freeze({
    play:effect,
    enable(value){enabled=!!value;if(enabled)bootMusic();else {stopScheduledTones();syncHomeMusic();}},
    get enabled(){return enabled;},
    get requiresInteraction(){return !ctx || ctx.state!=='running';}
  });
})();

/* Secuencia visual para el cierre de mano. */
(function dominoClosingPreview(){
  const stage=document.getElementById('dominoStage');
  const panel=document.getElementById('dominoTablePanel');
  const board=document.getElementById('dominoBoard');
  if(!stage||!panel||!board)return;
  const style=document.createElement('style');
  style.textContent=`
    #dominoStage #dfcClosingBoard{z-index:24500!important;pointer-events:none!important;visibility:visible!important}
    #dominoStage[data-dfc-tournament-engine] :is(#dfcPointsAddBalance,#dfcZ16DiamondChip,.domino-inside-pot>span){display:none!important}
    .dfc-domino-diamond-burst{position:fixed;inset:0;z-index:2147483000;pointer-events:none;overflow:hidden}
    .dfc-domino-diamond-burst span{position:absolute;width:clamp(9px,3vmin,20px);aspect-ratio:1;display:block;clip-path:polygon(22% 0,78% 0,100% 33%,50% 100%,0 33%);background:conic-gradient(from 45deg,#c9ffff,#20b4fa,#e6ffff,#0875db,#c9ffff);filter:drop-shadow(0 0 5px #9beeff);animation:dfc-domino-diamond-scatter 850ms cubic-bezier(.14,.68,.31,1) both}
    @keyframes dfc-domino-diamond-scatter{0%{opacity:0;transform:translate(-50%,-50%) scale(.25)}8%{opacity:1}28%{opacity:1}100%{opacity:0;transform:translate(calc(-50% + var(--dx)),calc(-50% + var(--dy))) rotate(var(--rot)) scale(.75)}}
    #dominoStage :is(#dfcPointsResult,#dfcStandardResult) .dfc-domino-winning-tile{display:inline-flex;align-items:center;justify-content:center;flex:0 0 auto;filter:drop-shadow(0 0 5px #8eefff)}
    #dominoStage :is(#dfcPointsResult,#dfcStandardResult) .dfc-domino-winning-tile .dfc-points-tiles{margin:0}
    #dominoStage :is(#dfcPointsResult,#dfcStandardResult) .dfc-winner-identity:has(.dfc-domino-winning-tile){flex-wrap:wrap}
    #dominoStage .dfc-closing-tiles{display:flex;gap:3px;align-items:center;flex-wrap:wrap;justify-content:center}
    #dominoStage .dfc-closing-tiles .hand-piece{position:relative!important;transform:none!important;pointer-events:none!important;flex:none}
    #dominoStage .dfc-closing-tiles .hand-piece,
    #dominoStage :is(#dfcPointsResult,#dfcStandardResult) .dfc-hand-result-tile.hand-piece{
      --dfc-closing-tile-width:clamp(22px,6.4vmin,49px);
      width:var(--dfc-closing-tile-width)!important;
      height:calc(var(--dfc-closing-tile-width) * 1.8)!important
    }
    #dominoStage .dfc-closing-tiles .domino-piece .domino-pip,
    #dominoStage :is(#dfcPointsResult,#dfcStandardResult) .dfc-hand-result-tile.hand-piece .domino-pip{
      width:clamp(4px,1.2vmin,6px)!important;height:clamp(4px,1.2vmin,6px)!important
    }
    #dominoStage .dfc-closing-seat-tiles{position:absolute;z-index:24502;pointer-events:none;transform:translate(-50%,-50%);width:max-content;max-width:44%;animation:dfc-closing-flip 280ms ease-out both}
    #dominoStage .dfc-closing-seat-tiles[data-closing-winner]{animation:none;z-index:24503}
    #dominoStage .dfc-closing-winner-label{display:block;padding:.28em .65em;border:1px solid #ffdf75;border-radius:999px;background:#0c1834;color:#ffe59b;font:800 clamp(11px,2.6vmin,19px)/1.2 system-ui;white-space:nowrap;box-shadow:0 2px 8px #0009}
    :is(#dominoBuyinPanel,#dominoMenuPanel,#dominoExitConfirmPanel,#dominoProfilePanel,#dominoChatPanel,#dominoUserMessagesPanel) .panel h2{font-size:clamp(19px,5.5vmin,34px)}
    :is(#dominoBuyinPanel,#dominoMenuPanel,#dominoExitConfirmPanel,#dominoProfilePanel,#dominoChatPanel,#dominoUserMessagesPanel) .panel :is(p,.tiny,button,input,select,textarea){font-size:clamp(13px,3.2vmin,18px)}
    @keyframes dfc-closing-flip{from{opacity:0;transform:translate(-50%,-50%) rotateY(90deg)}to{opacity:1;transform:translate(-50%,-50%) rotateY(0)}}
    @media(prefers-reduced-motion:reduce){#dominoStage .dfc-closing-seat-tiles{animation:none}}
    @media(prefers-reduced-motion:reduce){.dfc-domino-diamond-burst{display:none!important}}
    #dfcClosingBoard .dfc-closing-glow{filter:brightness(1.35) drop-shadow(0 0 9px #ffcf52)!important;outline:2px solid #ffdf75;outline-offset:2px;z-index:2!important}
    #dominoStage[data-dfc-closing-preview]:has(#dfcClosingBoard) #dominoBoard{visibility:hidden!important}
    #dominoStage[data-dfc-closing-preview] #dominoHand{visibility:hidden!important}
    #dominoStage[data-dfc-closing-preview] :is(#dfc012c-scene,#dfcPointsResult,#dfcStandardResult,#dominoVictory,#mf110WinnerOverlay){display:none!important}
    #dominoStage[data-dfc-result-managed] :is(#dominoVictory,#mf110WinnerOverlay,#dfc012c-scene .win-title,#dfc012c-scene .dfc012j-winner-name){display:none!important}
    #dominoStage[data-dfc-result-managed] :is(#mf196TranqueOverlay,#dfc011v-layer,#dfc012m-tranque-near){display:none!important}
  `;
  document.head.append(style);
  const closingDuration=10000;
  const seen=new Map();
  const requestedScenes=new Map();
  const requestedTiles=new Map();
  const celebrated=new Set();
  // Un anuncio por mano, independiente de que el tablero o la ficha estén visibles.
  const announcedClosures=new Set();
  function announceClosure(handId,kind){
    const tableId=table();
    if(!tableId||!handId||!['domino','capicua','trancazo'].includes(kind)||document.hidden||window.dfcVoiceRecording||window.dfc012lAudioPrefs?.().celebration===false||typeof window.dfc012uPlay!=='function')return;
    const key=tableId+(kind==='trancazo'?':trancazo:':':win:')+handId;
    if(announcedClosures.has(key))return;
    announcedClosures.add(key);
    if(announcedClosures.size>256)announcedClosures.delete(announcedClosures.values().next().value);
    try{Promise.resolve(window.dfc012uPlay(kind,key)).catch(error=>console.debug('Audio de cierre',error));}catch(error){console.debug('Audio de cierre',error);}
  }
  let burstLayer=null,burstTimer=0;
  function clearBurst(){
    clearTimeout(burstTimer);
    burstLayer?.remove();
    burstLayer=null;
  }
  function burst(handId,target,repeat=false){
    const tableId=table(),key=tableId+':'+handId;
    if(!tableId||!handId||document.hidden||celebrated.has(key)||!target?.isConnected)return false;
    const r=target.getBoundingClientRect();
    if(!r.width||!r.height)return false;
    celebrated.add(key);
    if(celebrated.size>120)celebrated.delete(celebrated.values().next().value);
    if(window.matchMedia?.('(prefers-reduced-motion: reduce)').matches)return true;
    clearBurst();
    const layer=document.createElement('div');
    layer.className='dfc-domino-diamond-burst';
    layer.setAttribute('aria-hidden','true');
    const radius=Math.min(125,Math.max(42,Math.min(innerWidth,innerHeight)*.24));
    const particles=window.dfcZ58Visuals?.budget(18,8)??18;
    for(let i=0;i<particles;i++){
      const p=document.createElement('span'),angle=i*Math.PI*2/particles,d=radius*(.6+(i%3)*.2);
      p.style.left=(r.left+r.width/2)+'px';
      p.style.top=(r.top+r.height/2)+'px';
      p.style.setProperty('--dx',Math.round(Math.cos(angle)*d)+'px');
      p.style.setProperty('--dy',Math.round(Math.sin(angle)*d)+'px');
      p.style.setProperty('--rot',(i*41)+'deg');
      p.style.animationDelay=(i%3)*35+'ms';
      layer.append(p);
    }
    document.body.append(layer);
    burstLayer=layer;
    burstTimer=setTimeout(clearBurst,1200);
    return true;
  }
  let active=null, frame=null, trackedTable='', closedHand='', pendingClosure=null;
  function table(){return panel.classList.contains('active')?String(dominoCurrentTableId||''):'';}
  function boardFrame(state){
    const hand=state?.hand;
    if(!hand?.board?.length)return null;
    const move=state.last_move;
    const winner=state.last_result;
    const closingMove=String(winner?.id)===String(hand.id)&&winner?.winner_user_id!=null&&
      String(move?.user_id)===String(winner.winner_user_id)&&['PLAY','AUTO_PLAY'].includes(move?.action);
    return {id:hand.id,tiles:hand.board,side:move?.side,tile:closingMove?move.tile:null};
  }
  function stateFrame(state, handId){
    const live=boardFrame(state);
    if(String(live?.id)===String(handId))return live;
    if(String(frame?.id)===String(handId))return frame;
    return null;
  }
  async function loadFrame(state,handId,kind,{preferFinal=false,tile}={}){
    const source=stateFrame(state,handId);
    if(kind==='trancazo'||(source&&!preferFinal&&sideOf(source.tiles,tile??source.tile,source.side)))return source;
    const tableId=table();
    const key=tableId+':'+handId;
    if(!requestedScenes.has(key)){
      const client=window.sb||window.dfcSupabase;
      if(!client?.rpc)return source;
      const request=client.rpc('rf_domino_last_win_scene_v012f',{p_table_id:Number(tableId)})
        .then(({data,error})=>{
          if(error||String(data?.hand_id)!==String(handId)||!data.board?.length)return null;
          return {tiles:data.board,side:data.move?.side,tile:data.move?.tile};
        }).catch(()=>null);
      requestedScenes.set(key,request);
      if(requestedScenes.size>30)requestedScenes.delete(requestedScenes.keys().next().value);
    }
    return await requestedScenes.get(key)||source;
  }
  function clear(){
    if(!active)return;
    clearTimeout(active.timer);
    active.reveals?.remove();
    active.resize?.disconnect();
    active.snapshot.remove();
    clearBurst();
    stage.removeAttribute('data-dfc-closing-preview');
    active=null;
  }
  function delay(handId){
    const entry=seen.get(table()+':'+handId);
    return entry?Math.max(0,entry.ends-performance.now()):0;
  }
  function completedWithin(handId,windowMs){
    const entry=seen.get(table()+':'+handId);
    return Boolean(entry?.completed&&performance.now()-entry.ends<windowMs);
  }
  function reset(){
    if(trackedTable===table())return;
    window.dfcConfirmedHandPot?.clear();
    clear();clearBurst();frame=null;closedHand='';pendingClosure=null;trackedTable=table();
    stage.removeAttribute('data-dfc-result-managed');
  }
  const pips=tile=>[tile?.a??tile?.[0],tile?.b??tile?.[1]];
  const tileCode=tile=>{
    const [a,b]=pips(tile);
    return [a,b].every(n=>Number.isInteger(n)&&n>=0&&n<=6)?Math.min(a,b)+':'+Math.max(a,b):null;
  };
  function sideOf(tiles,tile,side){
    const code=tileCode(tile);
    if(!code)return null;
    const left=tileCode(tiles?.[0])===code,right=tileCode(tiles?.at(-1))===code;
    if(left&&right)return side==='right'?'right':'left';
    return left?'left':right?'right':null;
  }
  function syncBoardLayout(snapshot){
    if(!snapshot.id)return;
    if(window.dfcFitBoardPath && snapshot.isConnected){window.dfcFitBoardPath(snapshot);return;}
    const layout=getComputedStyle(board);
    for(const property of [
      'left','right','top','bottom','width','height','transform',
      'display','flex-direction','align-items','justify-items','justify-content','gap'
    ]){
      snapshot.style.setProperty(property,layout.getPropertyValue(property),'important');
    }
    const livePath=board.querySelector('.domino-board-path');
    const path=snapshot.querySelector('.domino-board-path');
    if(livePath&&path){
      const pathLayout=getComputedStyle(livePath);
      for(const property of ['position','left','top','scale','rotate','translate','transform']){
        path.style.setProperty(property,pathLayout.getPropertyValue(property),'important');
      }
    }
  }
  function snapshotOf(source,tile,kind){
    const snapshot=document.createElement('div');
    snapshot.id='dfcClosingBoard';
    snapshot.className='domino-board';
    snapshot.setAttribute('aria-label','Tira de fichas al cierre');
    snapshot.innerHTML=dominoRows(source.tiles,null,false);
    if(kind!=='trancazo'){
      const side=sideOf(source.tiles,tile,source.side);
      if(side)snapshot.querySelector('.domino-end-'+side)?.classList.add('dfc-closing-glow');
    }
    return snapshot;
  }
  function displayTiles(values,host){
    const row=document.createElement('span');row.className='dfc-closing-tiles';
    for(const value of values||[]){
      const tile=pips(value);
      if(!tile.every(n=>Number.isInteger(n)&&n>=0&&n<=6))continue;
      const template=document.createElement('template');
      template.innerHTML=dominoPiece(tile,0,false,true,'dfc-closing-tile');
      const piece=template.content.firstElementChild;
      if(!piece)continue;
      piece.classList.replace('board-piece','hand-piece');piece.classList.remove('domino-double');
      piece.setAttribute('aria-label','Ficha '+tile.join('–'));row.append(piece);
    }
    if(row.childElementCount)host.append(row);
  }
  function closedTiles(tableId,handId){
    const key=tableId+':'+handId;
    if(!requestedTiles.has(key)){
      const client=window.sb||window.dfcSupabase;
      if(!client?.rpc)return Promise.resolve(null);
      requestedTiles.set(key,client.rpc('dfc_domino_closed_hand_tiles',{
        p_table_id:Number(tableId),p_hand_id:Number(handId)
      }).then(({data,error})=>!error&&Array.isArray(data)?data:null).catch(()=>null));
      if(requestedTiles.size>30)requestedTiles.delete(requestedTiles.keys().next().value);
    }
    return requestedTiles.get(key);
  }
  function revealSeats(entry){
    if(active!==entry)return;
    const seats=[...stage.querySelectorAll('#dominoSeats .domino-seat')];
    const bounds=stage.getBoundingClientRect();
    if(!bounds.width||!bounds.height)return;
    const visible=new Set();
    for(const seat of seats){
      const matches=player=>{
        if(!player)return false;
        const uid=player.user_id==null?'':String(player.user_id);
        if(uid&&seats.some(node=>node.dataset.seatUser===uid))return seat.dataset.seatUser===uid;
        const realSeat=Number(player.seat??player.seat_no);
        if(seat.dataset.seatUser)return !uid&&Number(seat.dataset.realSeat)===realSeat;
        return typeof dominoVisualSeatForReal==='function'&&dominoVisualSeatForReal(realSeat)===Number(seat.dataset.visualSeat);
      };
      const row=entry.rows?.find(matches);
      const won=matches(entry.winner);
      if(!won&&!row?.tiles?.length)continue;
      const profile=seat.getBoundingClientRect();
      if(!profile.width||!profile.height)continue;
      const player=won?entry.winner:row;
      const name=player?.full_name||player?.name||seat.querySelector('.domino-seat-name')?.textContent||'Jugador';
      const values=won?[]:row.tiles;
      const key=seat.dataset.visualSeat||seat.dataset.seatUser;
      const tilesKey=JSON.stringify([won,name,values,won?entry.decidingTile:null]);
      let reveal=entry.groups.get(key);
      if(reveal?.dataset.tiles!==tilesKey){
        reveal?.remove();
        reveal=document.createElement('div');
        reveal.className='dfc-closing-seat-tiles';
        reveal.dataset.tiles=tilesKey;
        reveal.setAttribute('role','group');
        reveal.setAttribute('aria-label',won?name+', ganador':'Fichas de '+name);
        if(won){
          reveal.setAttribute('data-closing-winner','');
          const label=document.createElement('strong');
          label.className='dfc-closing-winner-label';
          label.textContent=name+' · '+(entry.kind==='capicua'?'CAPICÚA':'DOMINÓ');
          reveal.append(label);if(entry.decidingTile)displayTiles([entry.decidingTile],reveal);
        }else{
          displayTiles(values,reveal);
        }
        entry.reveals.append(reveal);
        entry.groups.set(key,reveal);
      }
      visible.add(key);
      // Use the full layout width while the flip is still turning into view.
      const halfWidth=reveal.offsetWidth/2;
      const halfHeight=reveal.offsetHeight/2;
      let x=profile.left-bounds.left+profile.width/2;
      let y=profile.top-bounds.top+profile.height/2;
      if(Math.abs(x/bounds.width-.5)>Math.abs(y/bounds.height-.5)){
        x=x<bounds.width/2?profile.right-bounds.left+halfWidth+5:profile.left-bounds.left-halfWidth-5;
      }else{
        y=profile.top+profile.height/2<bounds.top+bounds.height/2
          ?profile.bottom-bounds.top+halfHeight+5
          :profile.top-bounds.top-halfHeight-5;
      }
      reveal.style.left=Math.max(halfWidth,Math.min(bounds.width-halfWidth,x))+'px';
      reveal.style.top=Math.max(halfHeight,Math.min(bounds.height-halfHeight,y))+'px';
    }
    for(const [key,group] of entry.groups){
      if(!visible.has(key)){group.remove();entry.groups.delete(key);}
    }
  }
  function show(handId,tile,kind,source,winner,rows,duration=closingDuration){
    reset();
    const tableId=table(), key=tableId+':'+handId;
    if(!tableId||!handId||document.hidden)return 0;
    const state=typeof dominoState==='undefined'?null:dominoState;
    if(source===undefined){
      source=stateFrame(state,handId);
      tile=source?.tile;
      if(!sideOf(source?.tiles,tile,source?.side))return 0;
    }
    const decidingTile=tile??source?.tile;
    const win=kind==='domino'||kind==='capicua';
    const seenEntry=seen.get(key);
    if(seenEntry){
      if(active&&seenEntry===active){
        if(win){
          active.winner=winner??active.winner;active.decidingTile=decidingTile??active.decidingTile;
          if(source?.tiles?.length&&sideOf(source.tiles,decidingTile,source.side)&&
            (source.tiles.length!==active.boardSize||!active.snapshot.querySelector('.dfc-closing-glow'))){
            const snapshot=snapshotOf(source,decidingTile,kind);
            active.snapshot.replaceWith(snapshot);
            active.snapshot=snapshot;
            active.boardSize=source.tiles.length;
          }
        }
        if(rows)active.rows=rows;
        active.render();
      }
      return delay(handId);
    }
    if(!['domino','capicua','trancazo'].includes(kind))return 0;
    clear();
    const snapshot=source?.tiles?.length?snapshotOf(source,decidingTile,kind):document.createElement('div');
    const reveals=document.createElement('div');
    stage.append(snapshot,reveals);
    stage.setAttribute('data-dfc-closing-preview','');
    const result=state?.last_result;
    const identity=winner??(String(result?.id)===String(handId)?{user_id:result.winner_user_id}:null);
    const entry={handId,snapshot,boardSize:source?.tiles?.length,reveals,groups:new Map(),rows,kind,decidingTile:win?decidingTile:null,winner:win?identity:null,
      ends:performance.now()+duration};
    active=entry;
    entry.render=()=>{
      syncBoardLayout(entry.snapshot);
      revealSeats(entry);
      if(win){const target=entry.snapshot.querySelector('.dfc-closing-glow');burst(handId,target,true);try{window.dfcZ55Actor?.closing(handId,entry.winner?.user_id,target,typeof dominoState==='undefined'?null:dominoState);}catch(_){}}
    };
    entry.render();
    if(typeof ResizeObserver==='function'){
      entry.resize=new ResizeObserver(entry.render);
      entry.resize.observe(stage);
    }
    if(!rows)void closedTiles(tableId,handId).then(data=>{
      if(active!==entry||table()!==tableId||entry.rows)return;
      entry.rows=data;
      entry.render();
    });
    seen.set(key,entry);
    if(seen.size>100)seen.delete(seen.keys().next().value);
    entry.timer=setTimeout(()=>{
      if(active!==entry)return;
      entry.completed=true;
      clear();
      if(table()===tableId)document.dispatchEvent(new Event('dfc:closing-preview-end'));
    },duration);
    announceClosure(handId,kind);
    return duration;
  }
  async function showStandardClosure(state,closure,kind,tableId,token){
    const client=window.sb||window.dfcSupabase;
    const currentClosure=()=>pendingClosure===token&&table()===tableId&&!document.hidden&&String(dominoState?.last_result?.id??closure.id)===String(closure.id);
    const valid=()=>currentClosure()&&dominoState?.hand?.status!=='playing';
    const request=Promise.resolve().then(()=>client?.rpc('dfc_domino_closed_hand_scene',{
      p_table_id:Number(tableId),p_hand_id:closure.id
    })).then(({data,error}={})=>!error&&String(data?.hand_id)===String(closure.id)&&Array.isArray(data.board)?data:null).catch(()=>null);
    const scene=await Promise.race([request,new Promise(resolve=>setTimeout(()=>resolve(null),1200))]);
    if(!currentClosure())return false;
    const source=scene?{tiles:scene.board,side:scene.move?.side,tile:scene.move?.tile}:stateFrame(state,closure.id);
    const move=state.last_move;
    const recordedTile=!state.hand&&String(move?.user_id)===String(closure.winner_user_id)&&
      ['PLAY','AUTO_PLAY'].includes(move?.action)?move.tile:null;
    const tile=kind!=='trancazo'?(source?.tile??recordedTile):null;
    const rows=Array.isArray(scene?.rows)?scene.rows:null;
    const winner=(rows||state.seats)?.find(seat=>String(seat.user_id)===String(closure.winner_user_id));
    const identity={...winner,user_id:closure.winner_user_id||winner?.user_id,name:winner?.full_name||winner?.name||closure.winner_name};
    const showLate=async()=>{if(kind==='trancazo')return false;const verified=scene||await request;if(!currentClosure()||!verified||!tileCode(verified.move?.tile))return false;
      const who=verified.rows?.find(r=>String(r.user_id)===String(closure.winner_user_id));
      const badge=document.createElement('aside');badge.setAttribute('role','status');badge.style.cssText='position:absolute;top:17%;left:50%;transform:translateX(-50%);z-index:160;pointer-events:none;display:flex;align-items:center;gap:7px;background:#101f3bee;color:#ffe4a4;padding:5px 10px;border:1px solid #e7c163;border-radius:12px;max-width:62%;';
      const text=document.createElement('strong');text.textContent=(who?.full_name||who?.name||identity.name||'Ganador')+' · '+(kind==='capicua'?'CAPICÚA':'DOMINÓ');badge.append(text);displayTiles([verified.move.tile],badge);stage.append(badge);try{window.dfcZ55Actor?.closing(closure.id,closure.winner_user_id,badge,state);}catch(_){}setTimeout(()=>badge.remove(),3000);return true;};
    if(!valid())return await showLate();
    const age=(typeof mfDominoNow==='function'?mfDominoNow():Date.now())-Date.parse(closure.settled_at);
    const fast=state?.tournament?.result_timing_v2===true;
    const windowMs=fast?20000:kind==='trancazo'?30000:25000;
    const duration=Math.max(0,Math.min(fast?1500:closingDuration,windowMs-age-(fast?3000:9000)));
    const wait=duration>=1000?show(closure.id,tile,kind,source??null,identity,rows,duration):0;
    if(!valid())return await showLate();
    if(!tile&&kind!=='trancazo')void request.then(late=>{if(!late||!currentClosure()||!tileCode(late.move?.tile))return;if(active?.handId===closure.id||String(active?.handId)===String(closure.id))show(closure.id,late.move.tile,kind,{tiles:late.board,side:late.move.side,tile:late.move.tile},identity,late.rows);});
    if(typeof window.dfcShowStandardHandResult!=='function')return false;
    return await window.dfcShowStandardHandResult(state,kind,wait,tile,rows??closedTiles(tableId,closure.id),request.then(v=>v?.my_diamond_activity??null),request.then(v=>v?.move?.tile??null));
  }
  const previous=window.renderDominoState;
  if(typeof previous==='function')window.renderDominoState=function(state){
    reset();
    const showTournamentEnd=state?.tournament_result
      ?window.dfcZ37UI?.showTournamentResult
      :state?.tournament_eliminated?window.dfcZ37UI?.showTournamentElimination:null;
    if(showTournamentEnd&&table()){
      if(active||pendingClosure||document.getElementById('dfcStandardResult')?.hidden===false||document.getElementById('dfcStandardResult')?.dataset.pendingKey)return;
      clear();
      const expectedTable=Number(table());
      showTournamentEnd(async()=>{
        if(state.tournament_result?.state==='settlement_pending')
          throw Error('Los premios se están liquidando. Espera un momento antes de abandonar.');
        await window.dfcLeaveConfirmedTable(expectedTable);
      },state.tournament_result??state.tournament_elimination_detail);
      return;
    }
    const hand=state?.hand, closure=state?.last_result;
    if(hand?.board?.length)frame=boardFrame(state);
    const age=(typeof mfDominoNow==='function'?mfDominoNow():Date.now())-Date.parse(closure?.settled_at);
    const reason=String(closure?.winner_reason||'');
    if(table()&&closure?.id&&!document.hidden&&age>=-3000&&age<(/TRANQUE/i.test(reason)?34000:29000)&&String(closure.id)!==closedHand&&!pendingClosure){
      if(!dfcIsTournamentState(state))window.dfcZ32UniversalGiftAnnouncement?.beginHand(table(),closure);
      const kind=/CAPIC[UÚ]A/i.test(reason)?'capicua':/TRANQUE/i.test(reason)?'trancazo':reason==='ULTIMA_FICHA'?'domino':'';
      const points=panel.hasAttribute('data-dfc-points-mode')||window.dfc012rIsPointTable?.(Number(table()))===true;
      if(kind&&!points){
        const tableId=table(),token={};pendingClosure=token;
        if(hand?.status!=='playing')stage.setAttribute('data-dfc-result-managed','');
        announceClosure(closure.id,kind);
        void showStandardClosure(state,closure,kind,tableId,token).then(rendered=>{
          if(rendered&&pendingClosure===token)closedHand=String(closure.id);
        }).catch(error=>console.warn('Visual de cierre de Dominó:',error)).finally(()=>{
          if(pendingClosure===token){pendingClosure=null;if(closedHand!==String(closure.id))stage.removeAttribute('data-dfc-result-managed');}
        });
      }
    }
    const result=previous.apply(this,arguments);
    const tournament=state?.tournament;
    const tournamentEngine=window.dfcTournamentIdentity?.isState(state)??dfcIsTournamentState(state);
    stage.toggleAttribute('data-dfc-tournament-engine',tournamentEngine);
    stage.toggleAttribute('data-tournament',tournamentEngine);
    panel.toggleAttribute('data-tournament',tournamentEngine);
    window.dfcZ37UI?.syncTournamentRebuy?.(tournament,state?.me,stage);
    window.dfcZ37UI?.syncTournamentRanking?.(tournament,stage);
    window.dfcZ37UI?.syncTournamentHandFee?.(tournament,stage);
    window.dfcConfirmedHandPot?.sync(state,table(),stage);
    if(tournament){
      stage.setAttribute('data-tournament','');
      const title=document.getElementById('dominoTableTitle');
      const subtitle=document.getElementById('dominoTableSub');
      const pot=document.getElementById('dominoPotBadge');
      if(title)title.textContent=tournament.name;
      if(subtitle)subtitle.textContent=tournament.is_tiebreak?'Mesa de desempate':'Mesa '+tournament.table_no;
      if(pot){
        pot.textContent=tournament.diamonds+' diamantes de torneo';
        pot.title='Tu saldo de diamantes de torneo';
      }
    }
    if(hand?.status==='playing'&&active&&String(hand.id)!==String(active.handId))finish(active.handId);
    active?.render();
    if(hand?.status==='shuffling'){
      if(!active&&document.getElementById('dfcStandardResult')?.hidden)stage.removeAttribute('data-dfc-result-managed');
      if(!tournamentEngine)window.dfcZ32UniversalGiftAnnouncement?.onShuffle(table(),hand.id);
    }else if(hand?.status==='playing'){
      const standard=document.getElementById('dfcStandardResult');
      if(String(hand.id)!==closedHand&&standard){standard.hidden=true;delete standard.dataset.handKey;delete standard.dataset.pendingKey;}
      if(!tournamentEngine)window.dfcZ32UniversalGiftAnnouncement?.onPlaying(table(),hand.id);
    }
    return result;
  };
  new MutationObserver(reset).observe(panel,{attributes:true,attributeFilter:['class']});
  function finish(handId){
    if(!handId)return;
    const key=table()+':'+handId;
    const entry=seen.get(key);
    if(entry&&entry===active)clear();
    seen.set(key,{ends:0});
    if(seen.size>100)seen.delete(seen.keys().next().value);
  }
  function settledBurst(handId,tile,fallback,kind='domino'){
    const state=typeof dominoState==='undefined'?null:dominoState;
    const same=String(state?.hand?.id)===String(handId);
    const side=same?sideOf(state.hand.board,tile,state.last_move?.side):null;
    const origin=side?board.querySelector('.domino-end-'+side):null;
    burst(handId,origin)||burst(handId,fallback);
    announceClosure(handId,kind);
  }
  document.addEventListener('visibilitychange',()=>{if(document.hidden)clearBurst();});
  window.dfcClosingPreview=Object.freeze({show,delay,completedWithin,loadFrame,finish,settledBurst,announceClosure});
})();

/* DOMINÓ FLASH COIN Z32 — Tarjetas de capicúa reclamables.
   La autorización, importe y acreditación se verifican en Supabase.
   La interfaz nunca altera saldo por su cuenta. */
(function dfcZ32CapicuaCards() {
 'use strict';
 if(window.dfcZ32CapicuaCards) return;
 let cards=[], busy=false, lastPoll=0, inflight=false;
 const fc=n=>Number(n||0).toLocaleString('es-DO',{minimumFractionDigits:3,maximumFractionDigits:3});
 function client(){
   if(window.dfcWebIntegration?.getClientAvailable?.()) {
     for(const c of [window.sb,window.dfcSupabase,window.supabaseClient,window.rfSupabase])
       if(c&&typeof c.rpc==='function')return c;
   }
   for(const c of [window.sb,window.dfcSupabase,window.supabaseClient,window.rfSupabase])
     if(c&&typeof c.rpc==='function'&&typeof c.auth?.getSession==='function')return c;
   return null;
 }
 function host(){
   let h=document.getElementById('dfcZ32CapicuaHost');
   if(h)return h;
   h=document.createElement('div');h.id='dfcZ32CapicuaHost';
   h.style.cssText='position:fixed;right:12px;bottom:calc(15px + env(safe-area-inset-bottom));z-index:1500;display:flex;flex-direction:column;gap:7px;max-width:min(260px,45vw);pointer-events:none;';
   document.body.append(h);return h;
 }
 function onScreen(){
   if(document.hidden)return false;
   const table=document.getElementById('dominoTablePanel');
   const main=document.getElementById('appView');
   return !!(table?.classList.contains('active') || (main && !main.classList.contains('hidden')));
 }
 function render(){
   const h=host();
   h.replaceChildren();
   h.style.display=onScreen()&&cards.length?'flex':'none';
   cards.slice(0,3).forEach(b=>{
     const btn=document.createElement('button');btn.type='button';btn.dataset.sound='card';
     btn.style.cssText='pointer-events:auto;border:2px solid #ffe69a;border-radius:12px;background:linear-gradient(135deg,#39230a,#d39321 54%,#68400b);color:#fff6d5;padding:8px 11px;font:800 12px system-ui;box-shadow:0 3px 15px #000a;text-align:center;min-height:50px;max-width:100%;';
     btn.textContent='🪙 CAPICÚA · +'+fc(b.amount)+' FC · TOCAR PARA RECLAMAR';
     btn.disabled=busy;btn.onclick=()=>void claim(b,btn);
     h.append(btn);
   });
   if(cards.length>3){
     const extra=document.createElement('small');extra.textContent='+'+(cards.length-3)+' tarjetas pendientes';
     extra.style.cssText='text-align:right;color:#ffe6a3;font:700 11px system-ui;text-shadow:0 1px 3px #000';
     h.append(extra);
   }
 }
 async function refresh(force=false){
   if(inflight || !onScreen() || (!force&&Date.now()-lastPoll<12000))return;
   const db=client();if(!db)return;
   inflight=true;lastPoll=Date.now();
   try{
     const {data,error}=await db.rpc('rf_domino_pending_capicua_z32');
     if(error)throw error;
     cards=Array.isArray(data)?data.filter(v=>v&&Number(v.amount)>0):[];
     render();
   }catch(e){console.warn('[DFC Z32 tarjetas]',String(e?.message||e));}
   finally{inflight=false;}
 }
 async function claim(b,btn){
   if(busy || !b?.hand_id)return;
   const db=client();if(!db)return;
   busy=true;btn.disabled=true;
   try{
     const {data,error}=await db.rpc('rf_domino_claim_capicua_z32',{p_hand_id:b.hand_id});
     if(error)throw error;
     if(!data?.ok)throw new Error(data?.message||'No se pudo reclamar la tarjeta');
     const dest=document.getElementById('dfcLabGiftCard018')||document.getElementById('balanceBtn')||document.getElementById('balanceTop');
     window.dfcZ32Audio?.play('flashcoin');
     if(dest){
       const rect=dest.getBoundingClientRect(),src=btn.getBoundingClientRect();
       if(typeof btn.animate==='function'){
         const a=btn.animate([{opacity:1,transform:'scale(1)'},{opacity:.05,transform:'translate('+
           (rect.left-src.left)+'px,'+(rect.top-src.top)+'px) scale(.2)'}],
           {duration:650,easing:'ease-in',fill:'forwards'});
         await a.finished.catch(()=>{});
       }
     }
     cards=cards.filter(v=>String(v.hand_id)!==String(b.hand_id));
     if(typeof window.loadMe==='function')await window.loadMe().catch(()=>{});
     if(typeof window.renderMe==='function')window.renderMe();
     document.dispatchEvent(new CustomEvent('dfc:z32:capicua-claimed',{detail:{amount:data.amount,hand_id:b.hand_id}}));
   }catch(e){alert('No se pudo reclamar la tarjeta: '+String(e?.message||e));}
   finally{busy=false;render();}
 }
 window.dfcZ32CapicuaCards=Object.freeze({refresh:()=>refresh(true)});
 document.addEventListener('visibilitychange',()=>{if(!document.hidden)void refresh(true);else render();});
 document.addEventListener('click',()=>{if(onScreen())void refresh(false);},{passive:true});
 document.addEventListener('dfc:z32:capicua-settled',()=>void refresh(true));
 setInterval(()=>void refresh(false),14000);
 if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',()=>void refresh(true),{once:true});
 else void refresh(true);
})();


/* Etiqueta reutilizada en los avisos y en los premios pendientes. */
const dfcRewardPackage=(()=>{
  const sources=new Map();
  const textNode=(tag,value,className)=>{
    const node=document.createElement(tag);
    if(className)node.className=className;
    node.textContent=value;
    return node;
  };
  function receipt(button,kind,amount,origin,reason,dates=[]){
    button.classList.add('dfc-reward-package','dfc-reward-'+kind);
    const label=textNode('span','','dfc-reward-label');
    const from=textNode('span','Origen: '+origin);
    const why=textNode('span','Motivo: '+reason);
    label.append(textNode('strong',amount,'dfc-reward-amount'),from,why);
    for(const date of dates)if(date)label.append(textNode('small',date));
    // El contenido visible también proporciona el nombre accesible del botón.
    button.removeAttribute('aria-label');
    button.replaceChildren(label);
    const syncTitle=()=>{
      button.title=Array.from(label.children,child=>child.textContent).join(' · ');
    };
    syncTitle();
    return (newOrigin,newReason)=>{
      from.textContent='Origen: '+newOrigin;
      why.textContent='Motivo: '+newReason;
      syncTitle();
    };
  }
  function flashInfo(source){
    const name=String(source?.origin_name||'').trim();
    const detail=String(source?.origin_detail||'').trim();
    if(/^premio de mesa por puntos$/i.test(name))return [detail||'Mesa por puntos',name];
    if(/^Mano\s/i.test(detail))return [name||'Mesa de dominó','Premio de partida · '+detail];
    if(/campaña/i.test(name))return [name,detail||'Regalo de campaña'];
    return [name&&name!=='Tarjeta FlashCoin'?name:'Sin registrar',detail||'Sin registrar'];
  }
  function originFor(gift){
    if(gift.origin_name || gift.origin_detail)return Promise.resolve(gift);
    const client=window.dfcSupabase||window.sb;
    const id=gift.gift_id;
    if(!client||!id)return Promise.resolve(null);
    if(!sources.has(id)){
      if(sources.size>=200)sources.delete(sources.keys().next().value);
      sources.set(id,Promise.resolve().then(()=>client.rpc('dfc_gift_card_details_v1',{p_gift_id:id}))
        .then(({data,error})=>{if(error)throw error;return data?.[0]||null;})
        .catch(()=>{sources.delete(id);return null;}));
    }
    return sources.get(id);
  }
  function flash(button,gift,amount,dates,known){
    if(gift?.gift_id)button.dataset.dfcGiftId=String(gift.gift_id);
    const source=known||(gift.origin_name||gift.origin_detail?gift:null);
    const update=receipt(button,'flash',amount,...(source?flashInfo(source):['Consultando…','Consultando…']),dates);
    if(!source)void originFor(gift).then(data=>update(...flashInfo(data)));
  }
  return {receipt,flash,originFor};
})();

/* DFC Z32 — anuncio universal de paquetes Flash Coin recibidos */
(function dfcZ32UniversalGiftAnnouncement(){
  'use strict';
  if(window.dfcZ32UniversalGiftAnnouncement)return;
  let busy=false, presenting=false, lastUser='', current=null, queue=[], pollTimer=null;
  const known=new Set(), origins=new Map();
  let hand=null, closeTimedCard=null;
  const tablePanel=()=>document.getElementById('dominoTablePanel');
  function tableOpen(){return tablePanel()?.classList.contains('active');}
  function isHandGift(card){
    if(!hand)return false;
    if(hand.prizeId===String(card.gift_id))return true;
    const origin=origins.get(String(card.gift_id));
    return /domin[oó]|capic[uú]a|tranque/i.test(origin?.origin_name||'')&&origin?.origin_detail==='Mano '+hand.id;
  }
  function showNext(){
    if(presenting||document.hidden)return;
    if(!tableOpen()){
      hand=null;
      if(queue.length)draw(queue.shift());
      return;
    }
    if(!hand?.ready||hand.shown||hand.playing||performance.now()>hand.expires)return;
    const prizeIndex=hand.prizeId?queue.findIndex(card=>String(card.gift_id)===hand.prizeId):-1;
    const index=prizeIndex>=0?prizeIndex:queue.findIndex(isHandGift);
    if(index<0)return;
    hand.shown=true;
    draw(queue.splice(index,1)[0],true);
  }
  function beginHand(tableId,result){
    if(!tableId||!result?.id)return;
    if(hand?.tableId===String(tableId)&&String(result.id)===hand.id)return;
    closeTimedCard?.();
    hand={tableId:String(tableId),id:String(result.id),settledAt:Date.parse(result.settled_at),ready:false,playing:false,shown:false,expires:0};
    void refresh();
  }
  async function finishHand(tableId,handId,prizeId){
    if(hand?.tableId!==String(tableId)||hand.id!==String(handId)||hand.playing||hand.ready)return;
    const closing=hand;
    hand.prizeId=String(prizeId||'');
    hand.ready=true;
    hand.expires=performance.now()+5000;
    showNext();
    if(!hand.shown){
      void refresh();
      await new Promise(resolve=>setTimeout(resolve,1200));
    }
    if(closing!==hand||!closing.shown||!closeTimedCard)return;
    await new Promise(resolve=>{
      const finish=closeTimedCard;
      if(!finish)return resolve();
      const stored=()=>resolve();
      document.addEventListener('dfc:z32:gift-stored',stored,{once:true});
      setTimeout(()=>{document.removeEventListener('dfc:z32:gift-stored',stored);resolve();},3000);
    });
  }
  function onShuffle(tableId,nextId){
    if(hand?.tableId!==String(tableId)||hand.id===String(nextId))return;
    showNext();
  }
  function onPlaying(tableId,nextId){
    if(hand?.tableId!==String(tableId)||hand.id===String(nextId))return;
    hand.playing=true;
    closeTimedCard?.();
  }
  function client(){
    for(const k of ['sb','dfcSupabase','supabaseClient','rfSupabase']){
      const s=window[k];
      if(s && typeof s.rpc==='function' && typeof s.auth?.getSession==='function')return s;
    }
    return null;
  }
  function seenKey(uid){return 'dfc-z32-announced-gifts:'+uid;}
  function readSeen(uid){
    known.clear();
    try{
      const arr=JSON.parse(localStorage.getItem(seenKey(uid))||'[]');
      if(Array.isArray(arr))arr.slice(-300).forEach(v=>known.add(String(v)));
    }catch(e){}
  }
  function markSeen(uid,id){
    known.add(String(id));
    try{localStorage.setItem(seenKey(uid),JSON.stringify([...known].slice(-300)));}catch(e){}
  }
  function money(n){return Number(n).toLocaleString('es-DO',{minimumFractionDigits:2,maximumFractionDigits:3})+' FC';}
  function draw(card,timed=false){
    if(document.hidden || presenting || !card)return;
    const owner=lastUser;
    presenting=true;current=card;
    const overlay=document.createElement('div');
    overlay.id='dfcZ32GiftFullScreen';
    overlay.setAttribute('role','dialog');
    overlay.setAttribute('aria-modal','true');
    overlay.setAttribute('aria-label','Nuevo cofre Flash Coin de '+money(card.amount));
    overlay.style.cssText='position:fixed;inset:0;z-index:2147483646;display:grid;padding:12px;background:radial-gradient(circle at center,#102548ed,#010712f5);overflow:auto;';
    const content=document.createElement('div');content.className='dfc-z32-card-announcement';
    const btn=document.createElement('button');
    btn.type='button';btn.dataset.sound='card';
    const help=document.createElement('p');
    help.className='dfc-z32-card-announcement-help';
    help.textContent='Toca el cofre para guardarlo';
    const dateText=value=>value&&Number.isFinite(Date.parse(value))
      ? new Date(value).toLocaleString('es-DO',{timeZone:'America/Santo_Domingo',day:'2-digit',month:'2-digit',year:'numeric',hour:'2-digit',minute:'2-digit'})
      : 'No informada';
    dfcRewardPackage.flash(btn,card,money(card.amount),[
      'Emisión: '+dateText(card.created_at),
      card.expires_at===null?'Sin vencimiento':'Caducidad: '+dateText(card.expires_at)
    ],origins.get(String(card.gift_id)));
    content.append(btn,help);overlay.append(content);document.body.append(overlay);
    const previouslyFocused=document.activeElement;
    btn.focus({preventScroll:true});
    let timer;
    function finish(){
      if(current!==card)return;
      clearTimeout(timer);
      if(closeTimedCard===finish)closeTimedCard=null;
      markSeen(owner,card.gift_id);
      overlay.remove();
      presenting=false;current=null;
      document.dispatchEvent(new CustomEvent('dfc:z32:gift-stored',{detail:{gift_id:card.gift_id,amount:card.amount}}));
      if(previouslyFocused?.isConnected)previouslyFocused.focus?.({preventScroll:true});
      showNext();
    }
    if(timed){
      closeTimedCard=finish;
      timer=setTimeout(finish,3000);
    }
    btn.addEventListener('click',async()=>{
      if(btn.disabled)return;
      btn.disabled=true;
      window.dfcZ32Audio?.play('flashcoin');
      document.dispatchEvent(new CustomEvent('dfc:flashcoin:explode',{detail:{source:'z32-gift-announcement'}}));
      const animation=btn.animate?.([{transform:'scale(1)',opacity:1},{transform:'scale(1.12)',opacity:1,offset:.3},{transform:'scale(.15) translateY(-100px)',opacity:0}],{duration:550,easing:'ease-in',fill:'forwards'});
      if(animation)await Promise.race([animation.finished.catch(()=>{}),new Promise(resolve=>setTimeout(resolve,900))]);
      finish();
    },{once:true});
  }
  async function refresh(){
    if(busy || document.hidden)return;
    const db=client();if(!db)return;
    busy=true;
    try{
      const auth=await db.auth.getSession();
      const uid=auth?.data?.session?.user?.id;
      if(!uid){lastUser='';known.clear();queue=[];return;}
      if(uid!==lastUser){lastUser=uid;readSeen(uid);queue=[];origins.clear();}
      const {data,error}=await (window.dfcZ71Read?.(db,'dfc_z32_gift_pending_dates',{})??db.rpc('dfc_z32_gift_pending_dates'));
      if(error)throw error;
      if(!Array.isArray(data))return;
      const pending=data.filter(x=>x?.gift_id && Number(x.amount)>0&&!known.has(String(x.gift_id))&&(!x.expires_at||!Number.isFinite(Date.parse(x.expires_at))||Date.parse(x.expires_at)>Date.now()));
      const nowIds=new Set(pending.map(x=>String(x.gift_id)));
      // Origins are visual-only; do not evict the seen IDs of unclaimed gifts.
      for(const id of origins.keys())if(!nowIds.has(id))origins.delete(id);
      queue=queue.filter(x=>nowIds.has(String(x.gift_id)));
      if(current && !nowIds.has(String(current.gift_id))) {
        document.getElementById('dfcZ32GiftFullScreen')?.remove();
        current=null;presenting=false;
      }
      const queuedIds=new Set(queue.map(x=>String(x.gift_id)));
      if(current)queuedIds.add(String(current.gift_id));
      pending.forEach(x=>{if(!queuedIds.has(String(x.gift_id))){queue.push(x);queuedIds.add(String(x.gift_id));}});
      showNext();
      if(tableOpen()&&hand){
        const closure=hand;
        await Promise.allSettled(queue.filter(card=>{
          const created=Date.parse(card.created_at);
          return !card.origin_name&&!origins.has(String(card.gift_id))&&created>=closure.settledAt-3000&&created<=closure.settledAt+30000;
        }).slice(0,8).map(async card=>{
          const {data:details,error:originError}=await (window.dfcZ71Read?.(db,'dfc_gift_card_details_v1',{p_gift_id:card.gift_id})??db.rpc('dfc_gift_card_details_v1',{p_gift_id:card.gift_id}));
          if(!originError&&lastUser===uid)origins.set(String(card.gift_id),details?.[0]||null);
        }));
        if(closure===hand)showNext();
      }
    }catch(e){console.warn('[DFC Z32 anuncio tarjetas]',String(e?.message||e));}
    finally{busy=false;}
  }
  window.dfcZ32UniversalGiftAnnouncement=Object.freeze({refresh:()=>void refresh(),beginHand,finishHand,onShuffle,onPlaying});
  const panel=tablePanel();
  if(panel)new MutationObserver(()=>{
    if(tableOpen())return;
    closeTimedCard?.();
    showNext();
  }).observe(panel,{attributes:true,attributeFilter:['class']});
  document.addEventListener('visibilitychange',()=>{if(!document.hidden)void refresh();});
  window.addEventListener('pageshow',()=>void refresh());
  document.addEventListener('dfc:z32:gift-sent',()=>void refresh());
  document.addEventListener('dfc:flashcoin:received',()=>void refresh());
  pollTimer=setInterval(()=>void refresh(),6000);
  if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',()=>void refresh(),{once:true});
  else void refresh();
})();


/* DFC Z32 — sincronizar fichas visibles y ocultar piezas anticipadas */
(function dfcZ32DealRackVisibility(){
  'use strict';
  if(window.dfcZ32DealRackVisibility)return;
  let expected=null, activeHand='', generation=0, syncFrame=0;
  const selectors='#dominoHand .hand-piece';
  function sync(gen){
    if(gen!==generation)return;
    const pieces=Array.from(document.querySelectorAll(selectors));
    pieces.forEach((piece,index)=>{
      if(expected!==null && index>=expected){
        if(piece.dataset.dfcZ32RackSuppressed!=='1'){
          piece.dataset.dfcZ32RackSuppressed='1';
          piece.dataset.dfcZ32RackOriginalVisibility=piece.style.visibility||'';
        }
        if(piece.style.getPropertyValue?.('visibility')!=='hidden'||piece.style.getPropertyPriority?.('visibility')!=='important')piece.style.setProperty('visibility','hidden','important');
        if(piece.style.getPropertyValue?.('pointer-events')!=='none'||piece.style.getPropertyPriority?.('pointer-events')!=='important')piece.style.setProperty('pointer-events','none','important');
      }else if(piece.dataset.dfcZ32RackSuppressed==='1'){
        piece.style.visibility=piece.dataset.dfcZ32RackOriginalVisibility||'';
        piece.style.removeProperty('pointer-events');
        delete piece.dataset.dfcZ32RackSuppressed;
        delete piece.dataset.dfcZ32RackOriginalVisibility;
      }
    });
  }
  function apply(st,shown){
    const h=st?.hand, id=String(h?.id||''), status=String(h?.status||'');
    const wasExpected=expected;
    if(id!==activeHand){activeHand=id;expected=null;}
    const isEmptyOrDealing=!!id&&(status==='shuffling'||
      (status==='playing'&&document.getElementById('dominoTablePanel')?.classList.contains('dfc-z32-progressive-deal')));
    expected=isEmptyOrDealing?shown.length:null;
    if(expected===null&&wasExpected===null){window.dfcZ62Perf?.note('dealGuardIdle');return;}
    const gen=++generation;
    sync(gen);
    if(syncFrame&&typeof cancelAnimationFrame==='function')cancelAnimationFrame(syncFrame);
    syncFrame=requestAnimationFrame(()=>{syncFrame=0;sync(gen);});
  }
  function install(){
    const current=window.dfc11VisibleTiles;
    if(typeof current!=='function'||current.__dfcZ32RackGuard)return;
    const guarded=function(st,tiles){
      const original=current.apply(this,arguments);
      const result=window.dfcZ32Z31Arrival?.tiles(st,tiles,original) ?? original;
      try{apply(st,Array.isArray(result)?result:[]);}catch(err){console.warn('[DFC Z32 reparto]',err);}
      return result;
    };
    guarded.__dfcZ32RackGuard=true;
    window.dfc11VisibleTiles=guarded;
  }
  window.dfcZ32DealRackVisibility=Object.freeze({syncNow(n){expected=n;sync(++generation);},sync:()=>sync(generation)});
  install();
  setInterval(()=>{if(!document.hidden)install();},5000);
})();


/* Z32 — Ventana independiente para revisar y configurar caducidad. */
(function dfcZ32ExpiryAdminControls(){
 'use strict';
 if(window.dfcZ32ExpiryAdminControls)return;
 const $=id=>document.getElementById(id);
 const getDb=()=>[window.sb,window.dfcSupabase,window.supabaseClient,window.rfSupabase]
   .find(x=>x&&typeof x.rpc==='function'&&typeof x.auth?.getSession==='function');
 async function rpc(name,args){
   const db=getDb();if(!db)throw Error('No hay conexión con Supabase');
   const {data,error}=await db.rpc(name,args||{});
   if(error)throw Error(error.message||String(error));
   return data;
 }
 function create(){
   if($('dfcZ32ExpiryModal'))return;
   const modal=document.createElement('div');
   modal.id='dfcZ32ExpiryModal';
   modal.hidden=true;
   modal.setAttribute('role','dialog');
   modal.setAttribute('aria-modal','true');
   modal.setAttribute('aria-label','Caducidad de cofres Flash Coin');
   modal.style.cssText='position:fixed;inset:0;z-index:2147483500;display:flex;align-items:center;justify-content:center;background:#020b19e9;padding:clamp(5px,2vw,12px);box-sizing:border-box;';
   const box=document.createElement('section');
   box.style.cssText='width:min(96vw,550px);max-height:calc(100dvh - 14px);overflow:auto;overscroll-behavior:contain;-webkit-overflow-scrolling:touch;touch-action:pan-y;background:linear-gradient(145deg,#092b50,#050e26);border:1px solid #5bbdff;border-radius:13px;color:#f3f9ff;padding:clamp(9px,2vw,15px);box-sizing:border-box;font:13px system-ui;display:grid;gap:9px;';
   const header=document.createElement('div');
   header.style.cssText='display:flex;align-items:center;justify-content:space-between;gap:8px;';
   const title=document.createElement('strong');title.textContent='⏳ Caducidad de cofres Flash Coin';
   const close=document.createElement('button');close.type='button';close.textContent='✕ Cerrar';
   const desc=document.createElement('p');
   desc.textContent='Plazo para los cofres pendientes, existentes y nuevos.';
   desc.style.cssText='margin:0;color:#cae7fb;font-size:12px;';
   const line=document.createElement('div');
   line.style.cssText='display:flex;gap:7px;flex-wrap:wrap;align-items:center;';
   const select=document.createElement('select');select.id='dfcZ32ExpiryDays';
   select.setAttribute('aria-label','Plazo de caducidad de los cofres');
   select.style.cssText='flex:1;min-width:110px;padding:7px;color:#fff;background:#103657;border:1px solid #6caad4;border-radius:8px;font-size:13px;';
   for(const [v,t] of [['','Sin caducidad'],['1','1 día'],['3','3 días'],['7','7 días'],['15','15 días'],['30','30 días']]){
     const option=document.createElement('option');option.value=v;option.textContent=t;select.append(option);
   }
   const save=document.createElement('button');save.type='button';save.textContent='Guardar caducidad';
   const review=document.createElement('button');review.type='button';review.textContent='Revisar vencidas';
   for(const b of [close,save,review]){
     b.style.cssText='padding:8px 10px;border:1px solid #65bfff;background:#0c3c66;color:white;border-radius:8px;cursor:pointer;font:700 12px system-ui;';
   }
   const status=document.createElement('p');status.id='dfcZ32ExpiryStatus';status.setAttribute('role','status');
   status.style.cssText='margin:0;font-size:12px;color:#e0effb;overflow-wrap:anywhere;';
   const caution=document.createElement('p');
   caution.textContent='La devolución monetaria automática continúa pendiente de revisión del origen de los fondos.';
   caution.style.cssText='margin:0;color:#ffd59a;font-size:11px;';
   header.append(title,close);line.append(select,save,review);
   box.append(header,desc,line,status,caution);modal.append(box);document.body.append(modal);
   const style=document.createElement('style');style.textContent='#dfcZ32ExpiryModal[hidden]{display:none!important;}';
   document.head.append(style);
   function dismiss(){modal.hidden=true;}
   close.addEventListener('click',dismiss);
   modal.addEventListener('click',e=>{if(e.target===modal)dismiss();});
   document.addEventListener('keydown',e=>{if(e.key==='Escape'&&!modal.hidden)dismiss();});
   async function load(){
     try{
       const v=await rpc('dfc_z32_admin_expiry_status');
       select.value=v.expiry_days==null?'':String(v.expiry_days);
       status.textContent='Tarjetas: '+v.total_cards+' · Vencidas sin reclamar: '+v.expired_unclaimed+' · Devoluciones registradas: '+v.refunds_recorded+'.';
     }catch(e){status.textContent='No se pudo consultar: '+e.message;}
   }
   save.addEventListener('click',async()=>{
     save.disabled=true;
     try{
       const result=await rpc('dfc_z32_admin_expiry_config',{p_days:select.value===''?null:Number(select.value)});
       status.textContent='Guardado para '+(result.updated_pending_cards??0)+' tarjetas pendientes. Las nuevas usarán el mismo plazo.';
     }catch(e){status.textContent='No se pudo guardar: '+e.message;}
     finally{save.disabled=false;}
   });
   review.addEventListener('click',()=>void load());
   window.dfcZ32ExpiryOpen=()=>{
     const leader=$('leaderPanel');
     if(!leader||leader.hidden||leader.classList.contains('hidden')||!leader.getClientRects().length)return;
     modal.hidden=false;void load();
   };
 }
 window.dfcZ32ExpiryAdminControls=Object.freeze({refresh:create});
 if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',create,{once:true});else create();
 let checks=0;const timer=setInterval(()=>{create();if($('dfcZ32ExpiryModal')||++checks>120)clearInterval(timer);},1000);
})();


/* Acceso administrativo a la revisión de caducidad. */
(function(){
 'use strict';
 function addReviewButton(){
   const panel=document.getElementById('leaderPanel');
   const host=panel?.querySelector('.mf-admin-grid')||panel?.querySelector('.panel');
   if(!host||document.getElementById('dfcZ32ReviewExpiredBtn'))return;
   const btn=document.createElement('button');
   btn.id='dfcZ32ReviewExpiredBtn';btn.className='mf-admin-card';btn.type='button';
   btn.textContent='⏳ Revisar caducidad de tarjetas';
   btn.addEventListener('click',()=>{window.dfcZ32ExpiryAdminControls?.refresh();window.dfcZ32ExpiryOpen?.();});
   host.append(btn);
 }
 if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',addReviewButton,{once:true});
 else addReviewButton();
})();

/* Z32: scroll táctil para selección y fichas visibles durante entrega. */
(function(){
 'use strict';
 if(window.dfcZ32CompactSelectionAndDeal)return;
 const css=document.createElement('style');
 css.id='dfcZ32CompactSelectionAndDealStyle';
 css.textContent="\n#dfcZ31GiftsModal{overscroll-behavior:contain!important;touch-action:pan-y!important}\n#dfcZ31GiftsModal .dfc-z31-box{min-height:0!important;max-height:calc(100dvh - 8px)!important;overflow:hidden!important}\n#dfcZ31GiftsModal .dfc-z31-body{min-height:0!important;overflow-y:auto!important;overscroll-behavior:contain!important;-webkit-overflow-scrolling:touch!important;touch-action:pan-y!important}\n#dfcZ31GiftsModal #dfcZ31Results{max-height:none!important;overflow:visible!important;touch-action:pan-y!important}\n#dfcZ31GiftsModal #dfcZ31Results .dfc-z31-user{min-height:34px!important;padding:5px 4px!important;cursor:pointer!important;touch-action:manipulation!important}\n#dfcZ31GiftsModal #dfcZ31Results .dfc-z31-user input{width:19px!important;height:19px!important;flex:none!important}\n#dfcZ31GiftsModal #dfcZ32ExpiryControls{margin:0!important;padding:4px 2px!important;gap:4px!important;border:0!important}\n#dfcZ31GiftsModal #dfcZ32ExpiryControls p{font-size:11px!important;line-height:1.25!important;margin:0!important}\n#dfcZ31GiftsModal #dfcZ32ExpiryDays{min-height:30px!important;font-size:12px!important;padding:4px!important}\n#dfcZ31GiftsModal .dfc-z31-head{padding:4px 8px!important}\n#dfcZ31GiftsModal #dfcZ31SearchArea,#dfcZ31GiftsModal .dfc-z31-send{padding:4px 7px!important}\n#dfcZ31GiftsModal #dfcZ31SearchArea input,#dfcZ31GiftsModal .dfc-z31-send input{min-height:34px!important;max-height:38px!important}\n#dfcZ31GiftsModal #dfcZ31Send{min-height:34px!important;white-space:nowrap}\n@media (orientation:landscape) and (max-height:520px){\n #dfcZ31GiftsModal .dfc-z31-box{font-size:12px!important}\n #dfcZ31GiftsModal .dfc-z31-body{padding:2px 7px!important}\n #dfcZ31GiftsModal .dfc-z31-history{font-size:10px!important}\n #dfcZ31GiftsModal .dfc-z31-head{padding:2px 7px!important}\n}\n#dominoTablePanel.dfc-z32-progressive-deal #dominoHand,\n#dominoTablePanel.dfc-z32-progressive-deal #dominoStage #dominoHand,\n#dominoTablePanel.dfc012a-dealing #dominoHand,\n#dominoTablePanel.dfc012c-locked.dfc-z32-progressive-deal #dominoHand{display:flex!important;visibility:visible!important;opacity:1!important;z-index:22005!important}\n#dominoTablePanel.dfc-z32-progressive-deal #dominoHand .hand-piece,\n#dominoTablePanel.dfc-z32-progressive-deal #dominoHand .domino-piece{visibility:visible!important;opacity:1!important;animation:none!important}\n";
 function install(){
  if(!css.isConnected)document.head.append(css);
  const results=document.getElementById('dfcZ31Results'), modal=document.getElementById('dfcZ31GiftsModal');
  if(!results||!modal||results.dataset.dfcZ32TouchScroll)return;
  results.dataset.dfcZ32TouchScroll='1';
  new MutationObserver(()=>{
   if(modal.hidden||!results.querySelector('.dfc-z31-user'))return;
   requestAnimationFrame(()=>{
    const body=results.closest('.dfc-z31-body');
    if(body&&!modal.hidden)body.scrollTop=0;
   });
  }).observe(results,{childList:true});
 }
 if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',install,{once:true});else install();
 let checks=0;const interval=setInterval(()=>{install();if(++checks>=180)clearInterval(interval);},1000);
 window.dfcZ32CompactSelectionAndDeal=Object.freeze({install});
})();


/* Z32 — Reparto Z31: revelar cada ficha verdadera al llegar al jugador.
   No duplicar fichas ni cambiar la asignación de Supabase. */
(function dfcZ32Z31Arrival(){
 'use strict';
 if(window.dfcZ32Z31Arrival)return;
 let activeHand='',flyCount=0,visible=0,previousTiles=[];
 const arrived=new Set();
 const panel=()=>document.getElementById('dominoTablePanel');
 function state(){
   try{return typeof dominoState!=='undefined'&&dominoState ? dominoState : window.dominoState;}
   catch(_){return window.dominoState;}
 }
 function participants(st){
   return Math.max(2,Math.min(4,(st?.seats||[]).filter(s=>s?.user_id&&s.state!=='empty').length||2));
 }
 function reset(id){
   if(id===activeHand)return;
   activeHand=id;flyCount=0;visible=0;previousTiles=[];arrived.clear();
   panel()?.classList.remove('dfc-z32-progressive-deal');
 }
 function tiles(st,actual,original){
   const h=st?.hand,id=String(h?.id||''),phase=String(h?.status||'');
   if(!id){reset('');return Array.isArray(original)?original:[];}
   if(id!==activeHand)reset(id);
   const real=Array.isArray(actual)?actual:[];
   if(phase==='shuffling'){
     if(real.length)previousTiles=real.slice();
     const approved=real.length?real:previousTiles;
     const n=Math.min(visible,approved.length);
     panel()?.classList.toggle('dfc-z32-progressive-deal',n>0);
     return approved.slice(0,n);
   }
   if(phase==='playing'){
     flyCount=0;visible=0;previousTiles=[];
     const el=panel();if(el?.classList.contains('dfc-z32-progressive-deal'))el.classList.remove('dfc-z32-progressive-deal');
     return real;
   }
   return Array.isArray(original)?original:real;
 }
 function arrive(expectedHand,i,playerCount){
   const st=state(),h=st?.hand;
   if(!h?.id||String(h.status)!=='shuffling'||String(h.id)!==String(expectedHand)||!Number.isInteger(i)||i<0)return;
   const id=String(h.id);
   if(id!==activeHand)reset(id);
   if(playerCount!==participants(st)||i%playerCount!==0||visible>=7||arrived.has(i))return;
   arrived.add(i);
   visible++;
   panel()?.classList.add('dfc-z32-progressive-deal');
   // Only the rack changes during a deal; do not re-render the board, profiles, chat and effects seven times.
   const rack=document.getElementById('dominoHand'),real=Array.isArray(h.my_tiles)&&h.my_tiles.length?h.my_tiles:previousTiles;
   if(rack&&real?.length&&typeof dominoPiece==='function'){
     const expected=Math.min(visible,real.length),count=rack.querySelectorAll('.hand-piece[data-domino-tile]').length;
     for(let j=count;j<expected;j++)rack.insertAdjacentHTML('beforeend',dominoPiece(real[j],j,false,false,''));
     if(count<expected){rack.dataset.mfHandHtml='';window.dfcZ32DealRackVisibility?.syncNow?.(expected);}
   }
   if(visible===7){
     document.dispatchEvent(new CustomEvent('dfc:domino:deal-complete',{detail:{handId:id}}));
   }
 }
 const css=document.createElement('style');css.id='dfcZ32Z31ArrivalStyle';
 css.textContent="\n#dominoTablePanel.dfc-z32-progressive-deal #dominoHand,\n#dominoTablePanel.dfc-z32-progressive-deal.dfc011w-clear #dominoHand,\n#dominoTablePanel.dfc-z32-progressive-deal.dfc012a-dealing #dominoHand,\n#dominoTablePanel.dfc-z32-progressive-deal.dfc012c-locked #dominoHand {\n display:flex!important;visibility:visible!important;opacity:1!important;pointer-events:none!important;\n}\n#dominoTablePanel.dfc-z32-progressive-deal #dominoHand .hand-piece {\n visibility:visible!important;opacity:1!important;animation:none!important;transition:none!important;\n}";
 function init(){if(!css.isConnected)document.head.append(css);}
 window.dfcZ32Z31Arrival=Object.freeze({tiles,arrive,get visible(){return visible;}});
 if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',init,{once:true});else init();
 
})();


/* Z32 — Botón PEGAR ID sin abrir teclado (admin FlashCoin). */
(function dfcZ32PasteRecipientId(){
 'use strict';
 if(window.dfcZ32PasteRecipientId)return;
 const modalId='dfcZ31GiftsModal';
 function attach(){
  const modal=document.getElementById(modalId);
  if(!modal)return;
  const area=modal.querySelector('#dfcZ31SearchArea');
  if(!area)return;
  const field=area.querySelector('input:not([type="checkbox"]):not([type="radio"])');
  if(!field||area.querySelector('#dfcZ32PasteId'))return;
  const button=document.createElement('button');
  button.id='dfcZ32PasteId';
  button.type='button';
  button.textContent='📋 PEGAR ID';
  button.setAttribute('aria-label','Pegar ID del usuario desde el portapapeles');
  button.style.cssText='flex:none;min-height:34px;padding:5px 9px;border:1px solid #8ac7ff;border-radius:8px;background:#13518b;color:white;font:700 12px system-ui;touch-action:manipulation;white-space:nowrap';
  button.addEventListener('click',async()=>{
   // El botón evita enfocar el input, para no abrir el teclado móvil.
   try{
    if(!navigator.clipboard?.readText)throw new Error('Portapapeles no disponible');
    const value=(await navigator.clipboard.readText()).trim();
    if(!value){alert('El portapapeles está vacío. Copia primero el ID.');return;}
    const setter=Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value')?.set;
    if(setter)setter.call(field,value);else field.value=value;
    field.dispatchEvent(new Event('input',{bubbles:true}));
    field.dispatchEvent(new Event('change',{bubbles:true}));
   }catch(e){
    alert('No se pudo leer el portapapeles. Autoriza el acceso al pegar o usa el campo de ID. '+String(e?.message||''));
   }
  });
  const wrapper=document.createElement('div');
  wrapper.style.cssText='display:flex;align-items:center;gap:5px;max-width:100%;min-width:0';
  field.parentNode.insertBefore(wrapper,field);
  wrapper.append(field,button);
  field.style.minWidth='0';
  field.style.flex='1 1 auto';
 }
 const observer=new MutationObserver(records=>{if(dfcZ65RelevantMutation(records,'#'+modalId))attach();});
 function start(){attach();observer.observe(document.body,{childList:true,subtree:true});}
 if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',start,{once:true});else start();
 window.dfcZ32PasteRecipientId=Object.freeze({attach});
})();


/* Z32 — Tarifa de tarjeta por Dominó en administración. */
(function dfcZ32DominoCardTariffAdmin(){
 'use strict';
 if(window.dfcZ32DominoCardTariffAdmin)return;
 const id='dfcZ32DominoTariffSection';
 const client=()=>[window.sb,window.dfcSupabase,window.supabaseClient,window.rfSupabase].find(x=>x&&typeof x.rpc==='function'&&x.auth?.getSession);
 async function call(amount){
  const db=client();if(!db)throw Error('Supabase no disponible');
  const {data,error}=await db.rpc('dfc_z32_admin_domino_card_tariff',{p_domino_fc:amount});
  if(error)throw Error(error.message||String(error));
  if(!data?.ok)throw Error('Configuración no confirmada');
  return data;
 }
 function attach(){
  const modal=document.getElementById('dfcZ31GiftsModal');
  if(!modal||document.getElementById(id))return;
  const target=modal.querySelector('.dfc-z31-body');
  if(!target)return;
  const section=document.createElement('section');
  section.id=id;
  section.style.cssText='border-top:1px solid #407aa2;margin:8px 0;padding:7px 2px;';
  const heading=document.createElement('button');
  heading.type='button';heading.textContent='⚙ Tarifa por Dominó (cofre Flash Coin)';
  heading.setAttribute('aria-expanded','false');
  heading.style.cssText='background:#103f6a;color:#fff;border:1px solid #68bbef;border-radius:7px;padding:6px 9px;font:700 12px system-ui;max-width:100%;';
  const body=document.createElement('div');body.hidden=true;
  body.style.cssText='display:none;flex-wrap:wrap;gap:6px;align-items:center;margin-top:6px;';
  const caption=document.createElement('label');caption.textContent='FC por Dominó';caption.htmlFor='dfcZ32DominoTariffValue';
  const input=document.createElement('input');
  input.id='dfcZ32DominoTariffValue';input.type='number';input.min='0';input.max='1000000';input.step='0.001';input.inputMode='decimal';input.placeholder='0.000';
  input.style.cssText='width:100px;max-width:33vw;min-height:34px;background:white;color:#162b43;padding:5px;border-radius:6px;';
  const save=document.createElement('button');save.type='button';save.textContent='Guardar tarifa';
  save.style.cssText='background:#1475a2;color:white;border-radius:6px;padding:7px 10px;min-height:34px;';
  const status=document.createElement('span');status.setAttribute('role','status');
  status.style.cssText='font:11px system-ui;color:#d0eeff;flex-basis:100%;';
  const refresh=async()=>{
   status.textContent='Consultando tarifa…';
   try{const value=await call(null);input.value=Number(value.domino_fc||0).toFixed(3);status.textContent='Tarifa actual: '+input.value+' FC · Capicúa: 10% del bote.';}
   catch(e){status.textContent='No se pudo consultar: '+String(e?.message||e);}
  };
  heading.addEventListener('click',()=>{
   body.hidden=!body.hidden;body.style.display=body.hidden?'none':'flex';heading.setAttribute('aria-expanded',String(!body.hidden));
   if(!body.hidden)void refresh();
  });
  save.addEventListener('click',async()=>{
   const raw=input.value.trim(),value=Number(raw);
   if(!raw||!Number.isFinite(value)||value<0||value>1000000||Math.abs(value*1000-Math.round(value*1000))>1e-6){
    status.textContent='Introduce un importe válido con hasta tres decimales.';return;
   }
   save.disabled=true;status.textContent='Guardando en Supabase…';
   try{const result=await call(value);input.value=Number(result.domino_fc).toFixed(3);status.textContent='Tarifa guardada: '+input.value+' FC.';}
   catch(e){status.textContent='Error: '+String(e?.message||e);}
   finally{save.disabled=false;}
  });
  body.append(caption,input,save,status);section.append(heading,body);target.prepend(section);
 }
 const observer=new MutationObserver(records=>{if(dfcZ65RelevantMutation(records,'#dfcZ31GiftsModal'))attach();});
 function start(){attach();observer.observe(document.body,{childList:true,subtree:true});}
 if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',start,{once:true});else start();
 window.dfcZ32DominoCardTariffAdmin=Object.freeze({attach});
})();


/* Z32: Administrador - premios independientes Domino, Tranque y Capicua */
(function dfcZ32RewardAdmin(){
 'use strict';
 if(window.dfcZ32RewardAdmin)return;
 const byId=id=>document.getElementById(id);
 const db=()=>[window.sb,window.dfcSupabase,window.supabaseClient,window.rfSupabase].find(x=>x&&typeof x.rpc==='function');
 async function rpc(args){
  const s=db();if(!s)throw Error('Sin conexión a Supabase');
  const {data,error}=await s.rpc('dfc_z32_admin_reward_settings',args);
  if(error)throw Error(error.message);
  if(!data?.ok)throw Error('Configuración no confirmada');
  return data;
 }
 function create(){
  if(byId('dfcZ32RewardModal'))return;
  const overlay=document.createElement('div');overlay.id='dfcZ32RewardModal';overlay.hidden=true;
  overlay.style.cssText='position:fixed;inset:0;z-index:2147483501;background:#030c20ed;display:none;align-items:center;justify-content:center;padding:10px;box-sizing:border-box;';
  const panel=document.createElement('section');
  panel.style.cssText='max-width:520px;width:100%;max-height:95dvh;overflow:auto;border:1px solid #49b9ff;border-radius:14px;background:#092749;color:white;padding:14px;font:13px system-ui;box-sizing:border-box;';
  const heading=document.createElement('h3');heading.textContent='🎁 Premios FlashCoin por jugadas';heading.style.cssText='font:700 17px system-ui;margin:0 0 10px;';
  panel.append(heading);
  const controls={};
  for(const [key,label,desc] of [
   ['domino','Dominó','Tarjeta de importe fijo por terminar las fichas'],
   ['tranque','Tranque','Tarjeta de importe fijo por ganar el tranque'],
   ['capicua','Capicúa','Tarjeta del 10 % del bote']]){
    const row=document.createElement('label');
    row.style.cssText='display:flex;align-items:center;gap:10px;padding:10px 4px;border-bottom:1px solid #356389;';
    const input=document.createElement('input');input.type='checkbox';input.id='dfcReward_'+key;input.style.cssText='width:22px;height:22px;accent-color:#17baff;';
    const labelBox=document.createElement('span');labelBox.style.cssText='flex:1;';
    const strong=document.createElement('strong');strong.textContent=label;
    const small=document.createElement('small');small.textContent=desc;small.style.cssText='display:block;color:#bfe5ff;margin-top:3px;';
    labelBox.append(strong,small);row.append(input,labelBox);panel.append(row);controls[key]=input;
    if(key!=='capicua'){
     const amt=document.createElement('input');amt.type='number';amt.min='0';amt.max='1000000';amt.step='0.001';amt.placeholder='Cantidad FC';amt.inputMode='decimal';
     amt.id='dfcRewardAmount_'+key;amt.style.cssText='width:100%;box-sizing:border-box;margin:5px 0 9px;padding:9px;border-radius:6px;color:#12263a;background:white;';
     panel.append(amt);controls[key+'Amount']=amt;
    }
  }
  const status=document.createElement('p');status.style.cssText='font-size:12px;color:#c7ecff;min-height:17px;';
  status.setAttribute('role','status');panel.append(status);
  const actions=document.createElement('div');actions.style.cssText='display:flex;gap:8px;';
  const close=document.createElement('button');close.textContent='Cerrar';close.type='button';close.style.cssText='flex:1;padding:10px;border-radius:8px;background:#263e5c;color:white;';
  const save=document.createElement('button');save.textContent='Guardar configuración';save.type='button';save.style.cssText='flex:2;padding:10px;border-radius:8px;background:#087ed1;color:white;font-weight:bold;';
  actions.append(close,save);panel.append(actions);overlay.append(panel);document.body.append(overlay);
  function hide(){overlay.hidden=true;overlay.style.display='none';}
  close.addEventListener('click',hide);
  async function open(){
   overlay.hidden=false;overlay.style.display='flex';status.textContent='Cargando configuración actual…';
   try{
    const v=await rpc({});
    controls.domino.checked=!!v.domino_enabled;controls.tranque.checked=!!v.tranque_enabled;controls.capicua.checked=!!v.capicua_enabled;
    controls.dominoAmount.value=Number(v.domino_fc||0).toFixed(3);controls.tranqueAmount.value=Number(v.tranque_fc||0).toFixed(3);
    status.textContent='Selecciona una, dos o las tres recompensas.';
   }catch(e){status.textContent='Error al consultar: '+String(e.message||e);}
  }
  save.addEventListener('click',async()=>{
   const d=Number(controls.dominoAmount.value),t=Number(controls.tranqueAmount.value);
   if(![d,t].every(x=>Number.isFinite(x)&&x>=0&&x<=1000000&&Math.abs(x*1000-Math.round(x*1000))<0.00001)){
    status.textContent='Importes inválidos (máximo tres decimales).';return;
   }
   save.disabled=true;status.textContent='Guardando en Supabase…';
   try{
    await rpc({p_domino_enabled:controls.domino.checked,p_tranque_enabled:controls.tranque.checked,
      p_capicua_enabled:controls.capicua.checked,p_domino_fc:d,p_tranque_fc:t});
    status.textContent='Configuración guardada correctamente.';
   }catch(e){status.textContent='No se guardó: '+String(e.message||e);}
   finally{save.disabled=false;}
  });
  return open;
 }
 let opener;
 function attach(){
  const host=byId('leaderPanel')?.querySelector('.mf-admin-grid')||byId('leaderPanel')?.querySelector('.panel');
  if(!host||byId('dfcZ32RewardAdminBtn'))return;
  const btn=document.createElement('button');btn.id='dfcZ32RewardAdminBtn';btn.className='mf-admin-card';btn.type='button';
  btn.textContent='🎁 CONFIGURAR TARJETAS: Dominó · Tranque · Capicúa';
  btn.style.cssText='display:block;visibility:visible;min-height:42px;white-space:normal;font-weight:800;border:2px solid #35bbff;';
  btn.addEventListener('click',()=>{if(!opener)opener=create();if(opener)void opener();});
  host.prepend(btn);
 }
 function init(){attach();new MutationObserver(records=>{if(dfcZ65RelevantMutation(records,'#leaderPanel'))attach();}).observe(document.body,{childList:true,subtree:true});}
 if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',init,{once:true});else init();
 window.dfcZ32RewardAdmin={open:()=>{if(!opener)opener=create();if(opener)return opener();}};
})();



/* Z36 — Editor integrado de mesas, sin modificar el motor de partidas */
(function dfcZ36UnifiedEditor(){
 'use strict';
 if(window.dfcZ36UnifiedEditor)return;
 let adminBusy=false,adminCatalogPromise=null;
 const adminRpc=async(name,args={})=>{if(typeof me==='undefined'||me?.role!=='leader')throw Error('Solo Administrador Líder');const r=await sb.rpc(name,args);if(r.error)throw Error(r.error.message||'Error de Supabase');return r.data;};
 const adminStatus=text=>{const el=document.getElementById('dfcZ405Notice');if(el)el.textContent=text;};
 async function catalog405(){if(!adminCatalogPromise)adminCatalogPromise=adminRpc('dfc_z405_admin_domino_catalog').finally(()=>{adminCatalogPromise=null;});return adminCatalogPromise;}
 function addControls405(area,id){
  const wrap=document.createElement('div');wrap.className='dfc-z405-actions';wrap.style.cssText='width:100%;display:flex;flex-wrap:wrap;align-items:center;gap:7px';wrap.textContent='Consultando estado real de la mesa…';area.append(wrap);
  void (async()=>{try{
   const cfg=(await catalog405()).find(c=>String(c.id)===String(id));if(!wrap.isConnected)return;
   if(!cfg){wrap.textContent='Configuración reservada o retirada.';return;}
   wrap.replaceChildren();
   const select=document.createElement('select');select.className='field';select.setAttribute('aria-label','Seleccionar mesa física');
   const rows=Array.isArray(cfg.tables)?cfg.tables:[];
   const options=rows.length?rows:[{id:null,number:1,visible:false,occupied:0,playing:false,pinned:false}];
   for(const t of options){const o=document.createElement('option');o.value=t.id??'';o.textContent=t.id==null?'Nueva mesa física (se creará al habilitar)':'Mesa '+t.number+' · ID '+t.id+' · '+(cfg.active&&t.visible?'Habilitada':'Deshabilitada')+(t.legacy_points?' · puntos antiguo':'')+(t.occupied?' · '+t.occupied+' sentados':'');select.append(o);}
   select.value=String((rows.find(t=>cfg.active&&t.visible)||options[0]).id??'');
   const badge=document.createElement('b');badge.style.cssText='font-size:13px;min-width:110px';
   const toggle=document.createElement('button');toggle.type='button';
   const del=document.createElement('button');del.type='button';del.textContent='Eliminar configuración guardada';del.style.background='#942536';
   const chosen=()=>options.find(t=>String(t.id??'')===select.value)||options[0];
   function paint(){const t=chosen(),enabled=!!(cfg.active&&t.visible);badge.textContent=enabled?(t.pinned?'🟢 Habilitada · Protegida':'🟢 Habilitada'):'⚪ Deshabilitada';toggle.setAttribute('role','switch');toggle.setAttribute('aria-label','Mesa visible para usuarios');toggle.setAttribute('aria-checked',String(!!enabled));toggle.classList.add('dfc-public-switch');toggle.textContent=enabled?'Visible para usuarios':'Oculta para usuarios';toggle.style.background=enabled?'#087653':'#465368';toggle.disabled=adminBusy||(!enabled&&t.legacy_points)||!!(enabled&&(t.occupied||t.playing));del.disabled=adminBusy||rows.some(t=>t.occupied||t.playing);select.disabled=adminBusy;toggle.title=t.legacy_points&&!enabled?'Crea una mesa nueva en Por puntos para usar las reglas actuales.':toggle.disabled?'Espera a que se desocupe la mesa.':'';del.title=del.disabled?'Hay jugadores en esta configuración.':'';}
   select.onchange=paint;paint();wrap.append(select,badge,toggle,del);
   const note=document.createElement('small');note.textContent='Guardar edita las reglas. Habilitar afecta solo el ID seleccionado. Eliminar retira esta configuración y todas sus mesas físicas vacías; conserva el historial.';wrap.append(note);
   const cupLabel=document.createElement('label');cupLabel.style.cssText='display:flex;gap:5px;align-items:center';
   const cup=document.createElement('input');cup.type='checkbox';cup.disabled=true;cupLabel.append(cup,document.createTextNode('Copa de puntos en los perfiles'));
   const cupSave=document.createElement('button');cupSave.type='button';cupSave.textContent='Guardar Copa de puntos';cupSave.disabled=true;
   const cupNote=document.createElement('small');cupNote.setAttribute('role','status');cupNote.textContent='Consultando Copa…';
   wrap.append(cupLabel,cupSave,cupNote);
   function showCup(state){if(!state)throw Error('Mesa no compatible');cup.checked=state.enabled===true;cup.disabled=cupSave.disabled=false;cupNote.textContent=state.ready?'Puntos y meta configurados en Metas VIP por mesa.':'Configura primero los puntos y la meta en Metas VIP por mesa; la copa espera.';}
   void adminRpc('dfc_web_admin_seat_cup_status_candidate',{p_kind:'normal',p_key:String(id)}).then(showCup).catch(e=>cupNote.textContent='No se pudo consultar la Copa: '+e.message);
   cupSave.onclick=async()=>{if(cupSave.disabled)return;cup.disabled=cupSave.disabled=true;try{showCup(await adminRpc('dfc_web_admin_seat_cup_set_candidate',{p_kind:'normal',p_key:String(id),p_enabled:cup.checked}));cupNote.textContent='Copa guardada. '+cupNote.textContent;}catch(err){cupNote.textContent='No se confirmó el cambio: '+err.message;cup.disabled=cupSave.disabled=false;}};
   async function act(action,tid){
    if(adminBusy)return;
    if(action==='archive'&&!confirm('¿Eliminar esta configuración guardada y sus '+rows.length+' mesas físicas? Se conserva todo el historial.'))return;
    if(action!=='archive'&&!confirm((action==='enable'?'¿Habilitar':'¿Deshabilitar')+' la mesa seleccionada? Los cambios sin guardar del formulario no se aplicarán.'))return;
    adminBusy=true;paint();adminStatus('Confirmando en Supabase…');
    try{const r=await adminRpc('dfc_z405_admin_domino_control',{p_config_id:Number(id),p_table_id:tid,p_action:action});if(r?.ok!==true)throw Error('No se confirmó el cambio');
      await loadDominoAdminConfigs();render(true);window.dispatchEvent(new Event('dfc:domino-catalog-changed'));adminStatus(action==='archive'?'Configuración retirada del listado.':action==='enable'?'Mesa habilitada y visible.':'Mesa deshabilitada. Reglas guardadas.');
    }catch(err){adminStatus('No se aplicó: '+err.message);}
    finally{adminBusy=false;if(wrap.isConnected)paint();else {const root=document.getElementById('dfcZ36UnifiedEditor');if(root)render(true);}}
   }
   toggle.onclick=()=>{const t=chosen();void act(cfg.active&&t.visible?'disable':'enable',t.id);};
   del.onclick=()=>void act('archive',null);
  }catch(err){if(wrap.isConnected)wrap.textContent='No se confirmó el estado de la mesa: '+err.message;}})();
 }
 const style=document.createElement('style');style.id='dfc-z36-unified-style';
 style.textContent=`
 #dfcZ36UnifiedEditor{padding:15px;border:1.5px solid #d7b267;border-radius:20px;background:linear-gradient(145deg,#0d1e45,#251648);color:#fff;margin:12px 0}
 #dfcZ36UnifiedEditor .dfc-z36-logo{width:100%;height:100px;object-fit:cover;border-radius:12px;border:1px solid #c7a65c;background:var(--dfc-z26-official-wallpaper) center/cover no-repeat}
 #dfcZ36UnifiedEditor h3{text-align:center;color:#ffe5a3;margin:10px 0 6px}
 #dfcZ36UnifiedEditor .dfc-z36-grid{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:9px;margin-top:12px}
 #dfcZ36UnifiedEditor button{font:inherit;color:white;border:1px solid #a9b8e2;border-radius:12px;padding:12px 6px;min-height:72px;background:linear-gradient(120deg,#155d8c,#17274f);cursor:pointer}
 #dfcZ36UnifiedEditor button[data-mode="paid_pass"]{background:linear-gradient(120deg,#925c1c,#44311f)}
 #dfcZ36UnifiedEditor button[disabled]{background:linear-gradient(120deg,#50546c,#282d42);opacity:.78;cursor:not-allowed}
 #dfcZ36UnifiedEditor button[aria-pressed="true"]{border:3px solid #ffdd72;box-shadow:0 0 12px #f3c45166}
 #dfcZ36UnifiedEditor small{display:block;color:#e9e9f2;font-size:11px;margin-top:3px}
 #dfcZ36UnifiedEditor .dfc-z36-note{font-size:12px;margin:12px 0 0}
 #dfcZ36UnifiedEditor .dfc-z36-rooms{display:flex;flex-wrap:wrap;gap:7px;margin-top:10px}
 #dfcZ36UnifiedEditor .dfc-z36-rooms button{min-height:38px;padding:7px 10px}
 #mfAdmin16_domino #dominoAdminConfigs .dfc012n-mode-section{display:none!important}
 #dfc-z20-admin-modal #dfc-z20-target,#dfc-z20-admin-modal #dfc-z20-capicua,#dfc-z20-admin-modal #dfc-z20-round,#dfc-z20-admin-modal #dfc-z20-seats{pointer-events:none}
 #dfcZ36ModesButton{display:none!important}
 #dfc-z20-toggle,#dfc-z20-admin-modal label:has(#dfc-z20-visible),#dfc-z20-admin-modal label:has(#dfc-z20-mode),#dominoAdminConfigs .dfc012v-check,#dominoAdminConfigs label:has(.p-mode),#dominoAdminConfigs [data-z407-config-id][hidden]{display:none!important}
 @media(max-width:380px){#dfcZ36UnifiedEditor .dfc-z36-grid{gap:6px}#dfcZ36UnifiedEditor button{font-size:12px;padding:8px 4px}}
 `;
 function mount(force=false){
  if(!document.getElementById(style.id))document.head.append(style);
  const target=document.getElementById('dominoAdminConfigs');
  if(!target||!target.parentElement)return;
  let root=document.getElementById('dfcZ36UnifiedEditor');
  if(!root){
   root=document.createElement('div');root.id='dfcZ36UnifiedEditor';
   root.innerHTML='<div class="dfc-z36-logo" aria-label="Imagen de DOMINÓ FLASH COIN"></div><h3>🁫 DOMINÓ FLASH COIN · EDITAR MESAS</h3><div class="dfc-z36-grid"><button type="button" data-mode="normal">🁫 POR GANE<small>Editar reglas y tarifas</small></button><button type="button" data-z37-admin-tab="points">🎯 POR PUNTOS<small>Editar borradores</small></button><button type="button" data-mode="paid_pass">🎲 PINTINTÍN<small>Editar las mesas existentes</small></button><button type="button" data-z37-admin-tab="tournaments">🏆 TORNEO<small>Editar borradores</small></button></div><div class="dfc-z36-rooms"></div><p id="dfcZ405Notice" role="status"></p><p class="dfc-z36-note">Selecciona una modalidad para ver y configurar sus mesas.</p>';
   target.before(root);
   root.append(target);
   root.querySelectorAll('button[data-mode]:not([disabled])').forEach(btn=>btn.addEventListener('click',()=>{root.dataset.selected=btn.dataset.mode;root.dataset.creating='';render()}));
   root.querySelectorAll('[data-z37-admin-tab]').forEach(btn=>btn.addEventListener('click',()=>{
    if(window.dfcZ37Admin)void window.dfcZ37Admin.open(btn.dataset.z37AdminTab);
    else window.alert('El editor Z37 todavía está cargando. Vuelve a tocar el botón.');
   }));
   const form=document.createElement('form');
   form.className='dfc-z36-create';
   form.hidden=true;
   form.innerHTML='<h4>Crear mesa</h4><label>Nombre <input class="field" name="name" maxlength="80" required></label><label>Entrada mínima (FC) <input class="field" name="minEntry" type="number" min="0.001" max="999999999.999" step="0.001" required></label><label><input type="checkbox" name="seatCup"> Copa de puntos en los perfiles</label><small>Configura sus puntos y meta en Metas VIP por mesa. Si todavía no están definidos, la copa espera.</small><button type="submit">Guardar mesa desactivada</button><p role="status"></p>';
   root.querySelector('.dfc-z36-rooms').after(form);
   form.addEventListener('submit',async event=>{
    event.preventDefault();
    const mode=root.dataset.selected;
    const submit=form.querySelector('button[type="submit"]');
    const status=form.querySelector('[role="status"]');
    if(submit.disabled||!['normal','paid_pass'].includes(mode))return;
    const name=form.elements.namedItem('name').value.trim();
    const minEntry=Number(form.elements.namedItem('minEntry').value);
    if(!name||!Number.isFinite(minEntry)||minEntry<0.001){status.textContent='Escribe el nombre y la entrada mínima.';return;}
    submit.disabled=true;status.textContent='Guardando…';
    let id;
    try{
     const cupEnabled=form.elements.namedItem('seatCup').checked;
     const requestKey=JSON.stringify([name,mode,minEntry,cupEnabled]);
     if(form.dataset.requestKey!==requestKey||!form.dataset.requestId){form.dataset.requestKey=requestKey;form.dataset.requestId=crypto.randomUUID();}
     const {data,error}=await sb.rpc('dfc_web_create_domino_seat_cup_candidate',{p_name:name,p_mode:mode,p_min_entry:minEntry,p_request_id:form.dataset.requestId,p_enabled:cupEnabled});
     if(error)throw error;
     id=data;
     form.reset();delete form.dataset.requestId;delete form.dataset.requestKey;
     if(root.dataset.selected===mode){root.dataset.card=String(id);root.dataset.creating='';}
     await loadDominoAdminConfigs();
     render(true);
     status.textContent='Mesa guardada. Revisa la configuración y actívala desde su ficha.';
    }catch(error){
     status.textContent=(id==null?'No se pudo crear la mesa: ':'Mesa guardada. No se pudo actualizar el listado: ')+error.message;
    }finally{submit.disabled=false;}
   });
   root.dataset.selected='';
  }
  const legacy=document.getElementById('dfc-z20-mode');
  legacy?.querySelectorAll('option[value="points"]').forEach(o=>o.remove());
  const oldTournament=document.getElementById('dfcTournamentAdminBtn');
  if(oldTournament&&window.dfcZ37Admin){oldTournament.disabled=false;if(!oldTournament.dataset.dfcAdminPlaced)oldTournament.textContent='🏆 Mesas de torneo';oldTournament.title='';}
  const select=document.getElementById('dfc-z20-mode');
  if(select?.value==='points')select.value='normal';
  render(force);
 }
 function render(force=false){
  const root=document.getElementById('dfcZ36UnifiedEditor'),target=document.getElementById('dominoAdminConfigs');
  if(!root||!target)return;
  const mode=root.dataset.selected;
  const creating=root.dataset.creating===mode && !!mode;
  root.querySelector('.dfc-z36-create').hidden=!creating;
  target.hidden=!mode||creating;
  target.style.display=target.hidden?'none':'';
  root.querySelectorAll('[data-mode]:not([disabled])').forEach(b=>b.setAttribute('aria-pressed',String(b.dataset.mode===mode)));
  const cards=[...target.querySelectorAll('[data-domino-admin]')];
  const ids=mode?cards.filter(card=>!dfcIsTournamentConfig(card.dataset.dominoAdmin)&&card.querySelector('.d-mode')?.value===mode):[];
  const area=root.querySelector('.dfc-z36-rooms');
  if(!ids.some(c=>c.dataset.dominoAdmin===root.dataset.card))root.dataset.card=ids[0]?.dataset.dominoAdmin||'';
  const signature=JSON.stringify([mode,creating,root.dataset.card,ids.map(c=>[c.dataset.dominoAdmin,c.querySelector('.d-name')?.value])]);
  const rebuild=force||area.dataset.dfcRenderSignature!==signature;
  if(rebuild){area.dataset.dfcRenderSignature=signature;area.replaceChildren();}
  if(mode&&rebuild){
   if(ids.length){
    const label=document.createElement('label');label.textContent='Mesa ';
    const picker=document.createElement('select');picker.className='field';
    picker.setAttribute('aria-label','Seleccionar mesa');
    ids.forEach((card,index)=>{
     const option=document.createElement('option');option.value=card.dataset.dominoAdmin;
     option.textContent=(card.querySelector('.d-name')?.value||'Mesa '+(index+1))+' · Config. '+card.dataset.dominoAdmin;
     picker.append(option);
    });
    picker.value=creating?'':root.dataset.card;
    picker.onchange=()=>{root.dataset.card=picker.value;root.dataset.creating='';render()};
    label.append(picker);area.append(label);
   }
   const add=document.createElement('button');add.type='button';add.textContent=creating?'Cancelar creación':'+ Agregar mesa';
   add.onclick=()=>{root.dataset.creating=creating?'':mode;render()};area.append(add);
   if(!creating&&root.dataset.card)addControls405(area,root.dataset.card);
  }
  cards.forEach(c=>{
   const selected=ids.includes(c)&&c.dataset.dominoAdmin===root.dataset.card;
   c.style.display=selected?'':'none';
   const modeField=c.querySelector('.d-mode');if(modeField)modeField.disabled=true;
   const activeField=c.querySelector('.d-active');if(activeField){activeField.disabled=true;const field=activeField.closest('label');if(field){field.hidden=true;field.style.display='none';}}
   c.querySelectorAll('.dfc012n-mode-section').forEach(n=>n.style.display='none');
  });
  target.querySelectorAll('[data-z407-config-id]').forEach(d=>d.hidden=creating||!mode||d.dataset.z407ConfigId!==root.dataset.card);
 }
 function neutralize(){
  const mode=document.getElementById('dfc-z20-mode');
  mode?.querySelectorAll('option[value="points"]').forEach(o=>o.remove());
  document.querySelectorAll('#dominoAdminConfigs .dfc012n-mode-section').forEach(n=>{n.hidden=true;n.style.display='none'});
  const fields=['dfc-z20-target','dfc-z20-capicua','dfc-z20-round','dfc-z20-seats'];
  fields.forEach(id=>{const el=document.getElementById(id);const l=el?.closest('label');if(l)l.hidden=true});
  document.querySelectorAll('#dominoLobbyModes [data-mode="points"],#dominoLobbyModes [data-game-mode="points"]').forEach(el=>{el.setAttribute('aria-disabled','true');el.querySelectorAll('button').forEach(b=>b.disabled=true)});
 }
 function boot(){
  mount();neutralize();
  let scheduledRefresh=false;
  const adminScope='#mfAdmin16_domino,#dominoAdminConfigs,#dominoLobbyModes,#dfc-z20-admin-modal,#dfc-z20-mode,#dfcTournamentAdminBtn,#dfcZ36UnifiedEditor,[data-domino-admin]';
  const observer=new MutationObserver(records=>{
   const relevant=records.some(r=>r.target.closest?.(adminScope)||[...r.addedNodes,...r.removedNodes].some(n=>n.nodeType===1&&(n.matches?.(adminScope)||n.querySelector?.(adminScope))));
   if(!relevant)return;
   if(!document.getElementById('dfcZ36UnifiedEditor'))mount();
   neutralize();
   if(records.some(r=>[...r.addedNodes].some(n=>n.nodeType===1&&(n.matches?.('[data-domino-admin]')||n.querySelector?.('[data-domino-admin]'))))&&!scheduledRefresh){scheduledRefresh=true;requestAnimationFrame(()=>{scheduledRefresh=false;if(!adminBusy)mount(true);});}
  });
  observer.observe(document.body,{childList:true,subtree:true});
  document.addEventListener('click',e=>{
   const el=e.target.closest?.('button');
   if(el?.matches('.d012n-save')||el?.closest('.dfc012n-mode-section')){e.preventDefault();e.stopImmediatePropagation();}
  },true);
 }
 if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',boot,{once:true});else boot();
 window.dfcZ36UnifiedEditor=Object.freeze({refresh:mount});
})();


/* Z36 — Avisos de modalidades reservadas en el listado público. */
(function dfcZ36FutureModes(){
 'use strict';
 if(window.dfcZ36FutureModes)return;
 const styles=document.createElement('style');styles.id='dfc-z36-future-css';
 styles.textContent=`
 #dominoLobbyModes .dfc-z36-coming-card{position:relative;box-sizing:border-box;min-width:0;min-height:145px;padding:16px 14px;border:1.5px solid #be9d54;border-radius:15px;background:linear-gradient(145deg,#203358,#17152f);color:#fff;text-align:center;display:flex;flex-direction:column;justify-content:center;gap:8px;box-shadow:0 4px 16px #0005}
 #dominoLobbyModes .dfc-z36-coming-card .dfc-z36-emblem{font-size:30px}
 #dominoLobbyModes .dfc-z36-coming-card strong{font-size:18px;letter-spacing:.03em}
 #dominoLobbyModes .dfc-z36-coming-card small{font-size:12px;color:#e5dcbf}
 `;
 function update(){
  const host=document.getElementById('dominoLobbyModes');if(!host)return;
  // Las modalidades ya tienen catálogos reales; no generar tarjetas históricas.
  if(document.getElementById('dfc39-app')||document.documentElement.classList.contains('dfc39-electric')){
   host.querySelectorAll('[data-dfc-z36-future],.dfc-z36-coming-card').forEach(el=>el.remove());
   return;
  }
  if(!document.getElementById(styles.id))document.head.append(styles);
  for(const config of [
   {id:'points',label:'POR PUNTOS',symbol:'🎯',detail:'En preparación · Sin aportes ni partidas'},
   {id:'tournament',label:'TORNEO',symbol:'🏆',detail:'Próximamente · Inscripción y categorías'}
  ]){
   if(host.querySelector('[data-dfc-z36-future="'+config.id+'"]'))continue;
   const el=document.createElement('article');el.className='dfc-z36-coming-card';
   el.dataset.dfcZ36Future=config.id;el.setAttribute('aria-disabled','true');
   const icon=document.createElement('span');icon.className='dfc-z36-emblem';icon.textContent=config.symbol;
   const head=document.createElement('strong');head.textContent=config.label;
   const subtitle=document.createElement('small');subtitle.textContent=config.detail;
   el.append(icon,head,subtitle);host.append(el);
  }
  host.querySelectorAll('[data-table-id="54"],[data-table-id="74"],[data-table-id="75"],[data-table-id="128"]').forEach(card=>{
   if(card.matches('[data-dfc-z36-future]'))return;
   card.style.display='none';
   card.querySelectorAll('button').forEach(btn=>btn.disabled=true);
  });
  host.querySelectorAll('[data-config="7"],[data-config-card="7"]').forEach(el=>{el.style.display='none';el.querySelectorAll('button').forEach(b=>b.disabled=true)});
 }
 function boot(){
  update();
  const observer=new MutationObserver(records=>{
   const host=document.getElementById('dominoLobbyModes');
   if(records.some(r=>(r.target===host||host?.contains(r.target))&&[...r.addedNodes].some(n=>n.nodeType===1&&!n.matches?.('[data-dfc-z36-future]'))||[...r.addedNodes].some(n=>n.nodeType===1&&(n.matches?.('#dominoLobbyModes,#dfc39-app')||n.querySelector?.('#dominoLobbyModes,#dfc39-app')))))update();
  });
  observer.observe(document.body,{childList:true,subtree:true});
 }
 if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',boot,{once:true});else boot();
 window.dfcZ36FutureModes=Object.freeze({refresh:update});
})();


/* Z37: interfaz web pública. */
(function dfcZ37Bootstrap(){
 'use strict';
 if(window.dfcZ37Bootstrap)return;
 window.dfcZ37Bootstrap=true;
 function boot(){
   if(document.querySelector('script[data-dfc-z37-ui]'))return;
   const s=document.createElement('script');
   s.src='./z37-ui.js?v=dfc-z45-carrusel';s.defer=true;s.dataset.dfcZ37Ui='true';
   s.onerror=()=>console.warn('[DFC Z37] modulo visual no disponible');
   document.head.append(s);
   if(!document.querySelector('script[data-dfc-z37-admin]')){
     const admin=document.createElement('script');
     document.addEventListener('click',event=>{
       if(!event.target.closest?.('#dfcTournamentAdminBtn'))return;
       event.preventDefault();event.stopImmediatePropagation();
       if(!window.dfcZ37Admin){alert('El administrador de torneos aún no está disponible. Vuelve a intentarlo en unos segundos.');return;}
       const previous=document.getElementById('dfcTournamentAdmin');
       if(previous?.open)previous.close();
       void window.dfcZ37Admin.open('tournaments');
     },true);
     admin.src='./z37-admin.js?v=dfc-tournament-templates-r23';admin.onload=()=>window.dfcZ36UnifiedEditor?.refresh();admin.defer=true;admin.dataset.dfcZ37Admin='true';document.head.append(admin);
   }
 }
 if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',boot,{once:true});else boot();
})();

/* Abre el panel tras el acceso original y reporta las consultas que fallen. */
(function () {
  if(typeof openLeaderPanel!=='function')return;
  window.openLeaderPanel=async function () {
    if(typeof me==='undefined'||me?.role!=='leader')return;
    show('leaderPanel');
    const remote=await Promise.allSettled([loadSettings,loadStats,loadLeaderWallets,loadDominoAdminConfigs].map(load=>Promise.resolve().then(load)));
    if(remote[0].status==='fulfilled')renderSettings();
    const failed=remote.filter(result=>result.status==='rejected');
    if(failed.length)console.warn('[DFC] Consultas del administrador incompletas',failed.map(result=>result.reason));
    if(remote[3].status==='rejected')msg('dominoAdminMsg','No se pudo cargar el catálogo de mesas. Vuelve a abrir Administrador para reintentar.');
  };
})();

/* Una sola ilustración oficial detrás de los controles de cada pantalla. */
(function dfcIllustratedScreens(){
  'use strict';
  const style=document.createElement('style');
  style.id='dfc-illustrated-screens';
  style.textContent=`
    :root {
      --dfc-screen-art: linear-gradient(90deg,#061024df,#06102488 58%,#06102455),
        var(--dfc-z26-official-wallpaper,linear-gradient(#102440,#08162d));
      --dfc-screen-glass: #08172ab3;
    }
    html body :is(
      .overlay[id], dialog[open], .dfc-admin-viewport,
      #dfc-z37-admin-panel,
      #dfc012r-choice, #dfc012u-modal, #dfc-z9-modal, #dfcZ16WalletModal,
      #dfc-z20-admin-modal, #dfcLabGiftOverlay008, #dfcLabProfileOverlay016,
      #dfcZ32GiftFullScreen, #dfcZ32ExpiryModal, #dfcZ32RewardModal
    ) {
      background-image: var(--dfc-screen-art) !important;
      background-position: var(--dfc-screen-position,center) !important;
      background-repeat: no-repeat !important;
      background-size: var(--dfc-screen-size,cover) !important;
      background-color: #08162d !important;
    }
    html body :is(
      .overlay[id]:not(#dominoTablePanel):not(#dominoPhotoFullscreen) > .panel,
      .dfc-admin-viewport > [role="dialog"],
      #dfc012r-choice > article, #dfc012u-modal > .dfcu-card,
      #dfc-z9-modal > .dfc-z9-sheet, #dfcZ16WalletModal > .dfc-z16-wallet-card,
      #dfc-z20-admin-modal > .dfc-z20-dialog,
      #dfcLabGiftOverlay008 > .dfc-lab-gift-sheet,
      #dfcLabProfileOverlay016 > .dfc16-profile-panel,
      #dfcZ32ExpiryModal > section, #dfcZ32RewardModal > section
    ) {
      background: var(--dfc-screen-glass) !important;
      backdrop-filter: none !important;
      -webkit-backdrop-filter: none !important;
    }
    html body :is(#gamesPanel,#dominoLobbyPanel) > .domino-lobby-shell,
    html body #leaderPanel > .panel {
      background: transparent !important;
    }
    html body :is(
      #authView, .overlay[id]:not(#dominoTablePanel), dialog[open], .dfc-admin-viewport,
      #dfc-z37-admin-panel, #dfc012r-choice, #dfc012u-modal, #dfc-z9-modal,
      #dfcZ16WalletModal, #dfc-z20-admin-modal, #dfcLabGiftOverlay008,
      #dfcLabProfileOverlay016, #dfcZ32GiftFullScreen, #dfcZ32ExpiryModal, #dfcZ32RewardModal
    ) :is(button, a.action, input[type="submit"]):not([role="switch"],.dfc-reward-package),
    html body #appView :is(.dfc09-tool, .dfc13-actions button, .action) {
      background-image: var(--dfc-screen-action-fill,linear-gradient(150deg,#403023,#151526 75%)) !important;
      border-color: var(--dfc-screen-action-edge,#d9ae686b) !important;
      color: var(--dfc-screen-action-ink,#fff4dd) !important;
      box-shadow: var(--dfc-screen-action-shadow,inset 0 1px #ffe2a32b, 0 3px 10px #05030966) !important;
    }
    html body :is(.overlay[id], dialog[open], .dfc-admin-viewport) .action.red {
      background-image: var(--dfc-screen-action-fill,linear-gradient(145deg,#722f39,#3b1824)) !important;
      border-color: var(--dfc-screen-action-edge,#ef9d936e) !important;
    }
    html body :is(.overlay[id], dialog[open], .dfc-admin-viewport) .action.green {
      background-image: var(--dfc-screen-action-fill,linear-gradient(145deg,#29564a,#152f2c)) !important;
      border-color: var(--dfc-screen-action-edge,#aaebc26e) !important;
    }
    html body :is(
      #authView, .overlay[id]:not(#dominoTablePanel), dialog[open], .dfc-admin-viewport,
      #dfc-z37-admin-panel, #dfc012r-choice, #dfc012u-modal, #dfc-z9-modal,
      #dfcZ16WalletModal, #dfc-z20-admin-modal, #dfcLabGiftOverlay008,
      #dfcLabProfileOverlay016, #dfcZ32GiftFullScreen, #dfcZ32ExpiryModal, #dfcZ32RewardModal
    ) :is(button, a.action, input[type="submit"]):focus-visible,
    html body #appView :is(.dfc09-tool, .dfc13-actions button, .action):focus-visible {
      outline: 2px solid #ffda91 !important;
      outline-offset: 2px;
    }
    #dfcZ36UnifiedEditor .dfc-z36-logo,
    #dfcTournamentAdmin > img,
    #dfcZ32TournamentDialog > img {
      display: none !important;
    }
    #dfcZ36UnifiedEditor {
      background: var(--dfc-screen-glass);
    }
  `;
  document.head.append(style);
})();

/* Mostrar la hora en las tarjetas pendientes con la zona horaria del juego. */
(function dfcShowGiftCardTimes() {
  'use strict';
  const giftByDate = new WeakMap();
  const chestAmount = {format:v=>window.dfcZ57Amount?window.dfcZ57Amount(v,2,'en-US'):new Intl.NumberFormat('en-US',{minimumFractionDigits:2,maximumFractionDigits:6}).format(v)};
  const chestDate = new Intl.DateTimeFormat('es-DO',{
    timeZone:'America/Santo_Domingo',day:'2-digit',month:'2-digit',year:'numeric',
    hour:'2-digit',minute:'2-digit',hourCycle:'h23'
  });
  function dateOnChest(value){
    const time = new Date(value || '');
    return Number.isFinite(time.getTime()) ? chestDate.format(time).replace(/,\s*/g,' ') : '—';
  }
  let trackedDates;
  function trackGiftDates(){
    const dates=window.dfcZ32GiftDates;
    if(!dates?.render||dates===trackedDates)return;
    trackedDates=Object.freeze({...dates,render(gift){
      const fields=dates.render(gift);
      giftByDate.set(fields.issued,gift);
      return fields;
    }});
    window.dfcZ32GiftDates=trackedDates;
  }
  function labelChest(card){
    if(card.classList.contains('dfc-reward-package'))return;
    const amount=card.querySelector('.dfc-z32-card-amount');
    if(!amount)return;
    const [issued,expires]=card.querySelectorAll('.dfc-z32-card-date');
    const recorded=giftByDate.get(issued);
    const existing=amount.textContent.trim().replace(/^\$|\s*FC$/gi,'');
    const numeric=Number(recorded?.amount??existing.replace(/,/g,''));
    const gift=recorded||{created_at:issued?.dateTime,expires_at:expires?.dateTime};
    const formatted=Number.isFinite(numeric)&&numeric>0?'$'+chestAmount.format(numeric):amount.textContent;
    dfcRewardPackage.flash(card,gift,formatted,[
      'Em. '+dateOnChest(gift.created_at),gift.expires_at?'Vto. '+dateOnChest(gift.expires_at):'Sin vencimiento'
    ]);
  }
  function connect(){
    trackGiftDates();
    const cards=document.getElementById('dfcLabGiftUser008');
    if(!cards)return false;
    const labelCards=()=>{
      trackGiftDates();
      cards.querySelectorAll(':scope > button.dfc-z31-gift-choice').forEach(labelChest);
    };
    new MutationObserver(labelCards).observe(cards,{childList:true});
    labelCards();
    return true;
  }
  if(!connect()){
    const observer=new MutationObserver(()=>{if(connect())observer.disconnect();});
    observer.observe(document.body,{childList:true});
  }
})();


/* Chat visible sobre el tablero de dominó. */
(function () {
  'use strict';
  const panel = document.getElementById('dominoTablePanel');
  const stage = document.getElementById('dominoStage');
  const board = document.getElementById('dominoBoard');
  const showSeatMessage = window.dominoShowSeatMessage;
  if (!panel || !stage || !board || typeof showSeatMessage !== 'function') return;

  const style = document.createElement('style');
  style.textContent = `
    #dfcDominoChatCloud {
      position:absolute; left:50%; top:var(--cloud-top, 29%); z-index:44;
      transform:translate(-50%, -100%); box-sizing:border-box; isolation:isolate;
      width:max-content; max-width:min(56%, 340px); padding:.55em 1.25em .65em;
      border-radius:48% 43% 38% 40% / 46% 51% 46% 47%;
      background:linear-gradient(175deg, rgba(255,255,255,.94), rgba(211,230,244,.82));
      box-shadow:inset 0 2px 5px #fff9, 0 4px 15px #03192f40;
      color:#0c253a; font:600 clamp(12px, 2.15vmin, 16px)/1.25 system-ui;
      text-align:center; overflow-wrap:anywhere; white-space:pre-wrap; pointer-events:none;
    }
    #dfcDominoChatCloud:empty {display:none}
    #dfcDominoChatCloud::before {
      content:''; position:absolute; z-index:-1; inset:-15% 0 0;
      background:
        radial-gradient(ellipse 26% 39% at 23% 42%, #f4faffc9 65%, transparent 100%),
        radial-gradient(ellipse 30% 53% at 50% 49%, #ffffffe0 66%, transparent 100%),
        radial-gradient(ellipse 22% 45% at 76% 52%, #edf8ffd9 66%, transparent 100%);
    }
    #dfcDominoChatCloud strong {display:block; color:#244969; font-size:.83em}
  `;
  document.head.append(style);
  const cloud = document.createElement('div');
  cloud.id = 'dfcDominoChatCloud';
  cloud.setAttribute('role', 'status');
  cloud.setAttribute('aria-atomic', 'true');
  stage.append(cloud);

  let tableId = 0;
  let timer = null;
  let queue = [];
  const seen = new Set();
  const currentTable = () => Number(dominoCurrentTableId || 0);
  const isOpen = () => panel.classList.contains('active');
  const isBlocked = row => typeof dfcBlockedUsers !== 'undefined' && dfcBlockedUsers.has(String(row.user_id));

  function reset() {
    clearTimeout(timer);
    timer = null;
    tableId = 0;
    queue = [];
    seen.clear();
    cloud.replaceChildren();
  }

  function positionCloud() {
    if (!cloud.firstChild) return;
    const stageRect = stage.getBoundingClientRect();
    const pieces = [...board.querySelectorAll('.board-piece')];
    const firstTileTop = Math.min(...pieces.map(piece => piece.getBoundingClientRect().top));
    const bottom = Math.min(stageRect.height * .36, firstTileTop - stageRect.top - 10);
    cloud.style.setProperty('--cloud-top', Math.max(0, bottom) + 'px');
  }

  function showNext() {
    if (!isOpen() || currentTable() !== tableId) {
      reset();
      return;
    }
    let row = queue.shift();
    while (row && (isBlocked(row)||Date.now()-row.queuedAt>30000)) row = queue.shift();
    if (!row) return;
    const author = document.createElement('strong');
    author.textContent = String(row.full_name || row.public_id || 'Jugador').slice(0, 40);
    const message = document.createElement('span');
    message.textContent = row.message;
    cloud.replaceChildren(author, message);
    positionCloud();
    timer = setTimeout(() => {
      timer = null;
      cloud.replaceChildren();
      showNext();
    }, Math.min(10000, Math.max(3500, 1800 + row.message.length * 45)));
  }

  window.dominoShowSeatMessage = function (row) {
    if (String(row?.kind || 'text') !== 'text') return showSeatMessage.apply(this, arguments);
    const message = String(row?.message || '').trim();
    const id = currentTable();
    if (!message || !id || !isOpen() || isBlocked(row)) return;
    if (tableId !== id) {
      reset();
      tableId = id;
    }
    const key = row.message_id ?? row.id ?? JSON.stringify([row.created_at, row.user_id, message]);
    if (seen.has(key)) return;
    seen.add(key);
    if (seen.size > 400) seen.delete(seen.values().next().value);
    // Bound only floating chat bubbles: the permanent chat history is unaffected.
    queue.push({...row, message, queuedAt:Date.now()});
    if(queue.length>16)queue.splice(0,queue.length-16);
    if (timer === null) showNext();
  };

  new MutationObserver(() => { if (!isOpen()) reset(); })
    .observe(panel, {attributes:true, attributeFilter:['class']});
  let cloudFrame=0;
  const scheduleCloud=()=>{if(!cloud.firstChild||cloudFrame)return;cloudFrame=requestAnimationFrame(()=>{cloudFrame=0;positionCloud();});};
  new MutationObserver(scheduleCloud).observe(board, {childList:true, subtree:true});
  window.addEventListener('resize', scheduleCloud);
})();


/* Tarjetas FlashCoin vencidas: animación posterior a la confirmación del servidor. */
(function dfcExpiredCardBin() {
  'use strict';
  const originalContext = window.getAudioContext;
  if (typeof originalContext === 'function') {
    window.getAudioContext = function () {
      const context = originalContext.apply(this, arguments);
      if (typeof audioMasterGain !== 'undefined' && audioMasterGain) audioMasterGain.gain.value = window.dfcVoiceRecording?0:1;
      return context;
    };
    if (typeof audioMasterGain !== 'undefined' && audioMasterGain) audioMasterGain.gain.value = 1;
  }

  const css = document.createElement('style');
  css.textContent = `
    #dfcExpiredBin {position:fixed; left:max(12px,env(safe-area-inset-left)); bottom:max(12px,env(safe-area-inset-bottom)); z-index:2147483646; width:72px; height:80px; pointer-events:auto; color:#fff; padding:0; border:0; background:none; cursor:pointer}
    #dfcLabGiftOverlay008[hidden] #dfcExpiredBin {display:none}
    #dfcExpiredBin .bin-lid {position:absolute; top:10px; left:0; width:72px; height:10px; border-radius:5px; background:linear-gradient(#8397a9,#24364a); transform-origin:100% 50%; transition:transform .18s ease}
    #dfcExpiredBin .bin-lid::before {content:''; position:absolute; width:24px; height:7px; top:-6px; left:24px; border-radius:5px 5px 0 0; background:#60778c}
    #dfcExpiredBin.open .bin-lid {transform:rotate(31deg)}
    #dfcExpiredBin .bin-body {position:absolute; top:22px; left:6px; width:60px; height:56px; border-radius:4px 4px 12px 12px; background:repeating-linear-gradient(90deg,#3c5368 0 9px,#506b82 10px 13px); box-shadow:inset 0 0 0 1px #b6cad3,0 3px 10px #0008; display:grid; place-items:center}
    #dfcExpiredBin .discarded-card,.dfcExpiredCardFlight {background:linear-gradient(135deg,#094482,#182e59); border:1px solid #98cfee; border-radius:4px; color:#fff; padding:4px; font:700 9px/1.25 system-ui; text-align:center}
    #dfcExpiredTrashDialog {width:min(88vw,420px);max-height:calc(100dvh - 24px);box-sizing:border-box;overflow:hidden;border:1px solid #7ebdeb;border-radius:14px;background:#102746;color:white;padding:12px}
    #dfcExpiredTrashDialog[open] {display:flex;flex-direction:column;gap:8px}
    #dfcExpiredTrashDialog header {display:flex;justify-content:space-between;align-items:center;gap:10px}
    #dfcExpiredTrashDialog p {margin:0}
    #dfcExpiredTrashDialog [data-cards] {min-height:0;overflow-y:auto;overscroll-behavior-y:contain;touch-action:pan-y;-webkit-overflow-scrolling:touch;margin:0;padding:0}
    #dfcExpiredTrashDialog [data-cards] li {display:flex;gap:8px;align-items:center}
    #dfcExpiredTrashDialog [data-clear] {flex:none}
    .dfcExpiredCardFlight {position:fixed; z-index:2147483647; pointer-events:none}
  `;
  document.head.append(css);
  let animationId = 0;

  function sound(impact) {
    if(window.dfcVoiceRecording)return;
    if (typeof dominoSoundIsEnabled === 'function' && !dominoSoundIsEnabled()) return;
    const ctx = window.getAudioContext?.();
    if (!ctx || ctx.state !== 'running') return;
    const duration = impact ? .24 : .16;
    const buffer = ctx.createBuffer(1, Math.ceil(ctx.sampleRate * duration), ctx.sampleRate);
    const samples = buffer.getChannelData(0);
    for (let index = 0; index < samples.length; index++) samples[index] = Math.random() * 2 - 1;
    const noise = ctx.createBufferSource();
    noise.buffer = buffer;
    const filter = ctx.createBiquadFilter();
    const now = ctx.currentTime;
    filter.type = 'bandpass';
    filter.frequency.setValueAtTime(impact ? 460 : 1100, now);
    filter.frequency.exponentialRampToValueAtTime(impact ? 160 : 2200, now + duration);
    const gain = ctx.createGain();
    gain.gain.setValueAtTime(impact ? .48 : .28, now);
    gain.gain.exponentialRampToValueAtTime(.001, now + duration);
    noise.connect(filter).connect(gain).connect(window.audioOutput?.() || ctx.destination);
    noise.start(now);
  }

  const getClient = () => window.dfcSupabase || window.sb;
  async function call(name, args) {
    const client = getClient();
    if (!client) throw Error('Sesión no disponible');
    const {data,error} = await client.rpc(name,args);
    if (error) throw error;
    return data;
  }

  const bin = document.createElement('button');
  bin.type = 'button';
  bin.id = 'dfcExpiredBin';
  bin.setAttribute('aria-label', 'Abrir zafacón de cofres vencidos');
  bin.innerHTML = '<span class="bin-lid" aria-hidden="true"></span><span class="bin-body" aria-hidden="true"></span>';
  function mountBin() {
    const overlay = document.getElementById('dfcLabGiftOverlay008');
    if (!overlay) return false;
    // Keep the document's page-drag lock outside this panel.
    overlay.addEventListener('touchmove',event=>event.stopPropagation(),{passive:true});
    overlay.append(bin);
    return true;
  }
  if (!mountBin()) {
    const observer = new MutationObserver(() => {
      if (mountBin()) observer.disconnect();
    });
    observer.observe(document.body, {childList:true});
  }

  const panel = document.createElement('dialog');
  panel.id = 'dfcExpiredTrashDialog';
  panel.setAttribute('aria-labelledby','dfcExpiredTrashTitle');
  panel.innerHTML = '<header><strong id="dfcExpiredTrashTitle">Cofres vencidos</strong><button type="button" data-close>Cerrar</button></header><p role="status"></p><ol data-cards aria-label="Cofres vencidos" tabindex="0"></ol><button type="button" data-clear hidden>Borrar todos los cofres</button>';
  document.body.append(panel);
  panel.addEventListener('touchmove',event=>event.stopPropagation(),{passive:true});
  const status = panel.querySelector('[role="status"]');
  const cards = panel.querySelector('[data-cards]');
  const clear = panel.querySelector('[data-clear]');
  const amounts = {format:v=>window.dfcZ57Amount?window.dfcZ57Amount(v,0):new Intl.NumberFormat('es-DO',{maximumFractionDigits:6}).format(v)};
  let loadId = 0;
  async function loadTrash() {
    const request = ++loadId;
    status.textContent = 'Consultando cofres…';
    clear.hidden = true;
    cards.replaceChildren();
    try {
      const list = await call('dfc_gift_trash_all') || [];
      if (request !== loadId) return;
      status.textContent = list.length === 1 ? '1 cofre en el zafacón' : list.length + ' cofres en el zafacón';
      clear.hidden = !list.length;
      const rows = document.createDocumentFragment();
      for (const [index,gift] of list.entries()) {
        const item = document.createElement('li');
        const number = document.createElement('span');
        number.textContent = String(index + 1) + '.';
        number.setAttribute('aria-hidden','true');
        const row = document.createElement('article');
        row.className = 'dfc-expired-gift-card';
        const origin = document.createElement('strong');
        origin.textContent = gift.origin_name && gift.origin_name !== 'Tarjeta FlashCoin' ? gift.origin_name : 'Cofre Flash Coin';
        const amount = document.createElement('span');
        amount.textContent = amounts.format(Number(gift.amount)) + ' FC';
        const expired = document.createElement('small');
        expired.textContent = 'Vencida';
        row.append(origin,amount,expired);
        item.append(number,row);
        rows.append(item);
      }
      cards.replaceChildren(rows);
    } catch {
      if (request === loadId) status.textContent = 'No se pudieron consultar los cofres.';
    }
  }
  panel.querySelector('[data-close]').onclick = () => panel.close();
  bin.onclick = () => {
    if (!panel.open) panel.showModal();
    void loadTrash();
  };
  clear.onclick = async () => {
    if (clear.disabled || !window.confirm('¿Borrar todos los cofres vencidos del zafacón?')) return;
    clear.disabled = true;
    try {
      await call('dfc_gift_trash_clear_v1', {p_ids:null});
      bin.querySelector('.bin-body').replaceChildren();
      await loadTrash();
    } catch {
      status.textContent = 'No se pudo vaciar el zafacón. Intenta de nuevo.';
    } finally {
      clear.disabled = false;
    }
  };

  async function discard(rect, amount) {
    const serial = ++animationId;
    if (!bin.getClientRects().length) return;
    bin.classList.add('open');
    sound(false);
    const card = document.createElement('span');
    card.className = 'dfcExpiredCardFlight';
    card.textContent = amount;
    const x = rect.left + rect.width / 2;
    const y = rect.top + rect.height / 2;
    card.style.left = x + 'px';
    card.style.top = y + 'px';
    const destination = bin.getBoundingClientRect();
    document.body.append(card);
    if (card.animate && !matchMedia('(prefers-reduced-motion: reduce)').matches) {
      await card.animate([
        {transform:'translate(-50%,-50%) scale(2)'},
        {transform:`translate(${destination.left + destination.width / 2 - x}px,${destination.top + 44 - y}px) translate(-50%,-50%) rotate(15deg) scale(.72)`}
      ], {duration:620,easing:'ease-in',fill:'forwards'}).finished.catch(()=>{});
    }
    card.remove();
    if (serial !== animationId) return;
    const discarded = document.createElement('span');
    discarded.className = 'discarded-card';
    discarded.textContent = amount;
    bin.querySelector('.bin-body').replaceChildren(discarded);
    bin.classList.remove('open');
    sound(true);
    if (panel.open) void loadTrash();
  }

  document.addEventListener('click', event => {
    const card = event.target.closest?.('#dfcLabGiftUser008 .dfc-z31-gift-choice');
    const status = document.getElementById('dfcLabGiftStatus008');
    if (!card || !status || card.disabled) return;
    const rect = card.getBoundingClientRect();
    const amount = card.querySelector('.dfc-reward-amount,.dfc-z32-card-amount')?.textContent || 'Cofre vencido';
    if (typeof armAudioFromGesture === 'function') armAudioFromGesture(false);
    const observer = new MutationObserver(() => {
      const text = status.textContent.trim();
      if (!text || text === 'Canjeando tarjeta…') return;
      observer.disconnect();
      clearTimeout(timeout);
      if (/(?:tarjeta|cofre) Flash ?Coin ha vencido/i.test(text)) void discard(rect, amount);
    });
    const timeout = setTimeout(() => observer.disconnect(), 30000);
    observer.observe(status, {childList:true,subtree:true,characterData:true});
  }, true);
})();

/* Arte de tarjeta y adornos de temporada en la portada. */
(function () {
  const style = document.createElement('style');
  style.textContent = `
    html body #dfcLabGiftCard018 {
      background-image:linear-gradient(0deg,#071e3a 0%,#082747 72%,transparent 100%),var(--dfc-card-art019)!important;
      background-color:#09234b!important;
      background-position:left bottom,center!important;
      background-size:34% 47%,100% 100%!important;
      background-repeat:no-repeat!important;
    }
    html body #dfcLabGiftOverlay008 #dfcLabGiftUser008 button.dfc-z31-gift-choice,
    html body #dfcZ32GiftFullScreen button.dfc-z32-native-announcement,
    html body .dfc-expired-gift-card {
      background-color:#09234b!important;
      background-image:linear-gradient(0deg,#071e3a 0%,#082747 72%,transparent 100%),var(--dfc-card-art019)!important;
      background-position:left bottom,center!important;
      background-repeat:no-repeat!important;
      background-size:34% 47%,100% 100%!important;
    }
    #dfcLabGiftOverlay008 .dfc-lab-gift-sheet {
      min-height: 0;
      -webkit-overflow-scrolling: touch;
      max-height: calc(100dvh - 28px);
      overflow-y: auto !important;
      overscroll-behavior-y: contain;
      touch-action: pan-y !important;
    }
    #dfcLabGiftOverlay008 #dfcLabGiftUser008,
    #dfcLabGiftOverlay008 #dfcLabGiftUser008 button.dfc-z31-gift-choice {
      touch-action: pan-y !important;
    }
    .dfc-expired-gift-card {
      display:flex;flex-direction:column;justify-content:flex-end;align-items:flex-start;gap:2px;
      width:min(100%,210px);aspect-ratio:5/3;box-sizing:border-box;margin:8px auto;padding:10px;
      color:#fff;border:1px solid #80ceff;border-radius:10px;text-shadow:0 1px 3px #07111f;
      font:600 12px/1.15 system-ui;text-align:left;
    }
    .dfc-expired-gift-card strong,.dfc-expired-gift-card span,.dfc-expired-gift-card small {max-width:63%;overflow-wrap:anywhere}
    .dfc-gift-origin {display:block;align-self:center;justify-self:start;text-align:left;max-width:52%;padding:2px 4px;
      color:#eaf7ff;background:#082747;border-radius:4px;font:700 clamp(8px,1.5vmin,12px)/1.15 system-ui;overflow-wrap:anywhere}
    html body #dfcLabGiftUser008 .dfc-gift-origin {grid-row:2}
    #appView #promotersInfoBtn .dfc012x-prom-icon,#appView #promotersInfoBtn .dfc09-tool-icon,
    #appView #groupBtn .dfc012x-wa-logo,#appView #groupBtn .dfc09-tool-icon {position:relative;overflow:visible!important}
    #appView #promotersInfoBtn :is(.dfc012x-prom-icon,.dfc09-tool-icon)::after,
    #appView #groupBtn :is(.dfc012x-wa-logo,.dfc09-tool-icon)::after {
      display:block!important;position:absolute;right:-.5em;top:-.42em;z-index:2;
      transform:rotate(12deg);font-size:clamp(13px,2.5vmin,19px);line-height:1;pointer-events:none
    }
    #appView #promotersInfoBtn :is(.dfc012x-prom-icon,.dfc09-tool-icon)::after {content:'🎅'}
    #appView #groupBtn :is(.dfc012x-wa-logo,.dfc09-tool-icon)::after {content:'🦌'}
  `;
  document.head.append(style);
  const dates = window.dfcZ32GiftDates;
  const giftByDate = new WeakMap();
  const chestAmount = {format:v=>window.dfcZ57Amount?window.dfcZ57Amount(v,2,'en-US'):new Intl.NumberFormat('en-US',{minimumFractionDigits:2,maximumFractionDigits:6}).format(v)};
  const chestDate = new Intl.DateTimeFormat('es-DO',{
    timeZone:'America/Santo_Domingo',day:'2-digit',month:'2-digit',year:'numeric',
    hour:'2-digit',minute:'2-digit',hourCycle:'h23'
  });
  function dateOnChest(value){
    const time = new Date(value || '');
    return Number.isFinite(time.getTime()) ? chestDate.format(time).replace(/,\s*/g,' ') : '—';
  }
  if(dates?.render){
    window.dfcZ32GiftDates = Object.freeze({...dates,render(gift){
      const fields=dates.render(gift);
      giftByDate.set(fields.issued,gift);
      return fields;
    }});
  }
  function labelChest(card){
    if(card.classList.contains('dfc-reward-package'))return;
    const amount=card.querySelector('.dfc-z32-card-amount');
    if(!amount)return;
    const [issued,expires]=card.querySelectorAll('.dfc-z32-card-date');
    const gift=giftByDate.get(issued)||{
      amount:Number(amount.textContent.replace(/[^\d.]/g,'')),
      created_at:issued?.dateTime,
      expires_at:expires?.dateTime
    };
    if(!Number.isFinite(Number(gift.amount))||Number(gift.amount)<=0)return;
    dfcRewardPackage.flash(card,gift,'$'+chestAmount.format(gift.amount),[
      'Em. '+dateOnChest(gift.created_at),gift.expires_at?'Vto. '+dateOnChest(gift.expires_at):'Sin vencimiento'
    ]);
  }
  function connect(){
    const cards=document.getElementById('dfcLabGiftUser008');
    if(!cards)return false;
    const labelCards=()=>cards.querySelectorAll(':scope > button.dfc-z31-gift-choice').forEach(labelChest);
    new MutationObserver(labelCards).observe(cards,{childList:true});
    labelCards();
    return true;
  }
  if(!connect()){
    const observer=new MutationObserver(()=>{if(connect())observer.disconnect();});
    observer.observe(document.body,{childList:true});
  }
})();


/* Cofres de diamantes. */
(function () {
  'use strict';
  const home=document.getElementById('appView');
  const flashcoin=document.getElementById('dfcLabGiftCard018');
  if(!home||!flashcoin)return;
  const artwork='data:image/webp;base64,UklGRupCAABXRUJQVlA4IN5CAACQIQGdASqKAgABPpVCm0olo6MrqHPsgXASiWJuc+A8zdANhvbwOZpadpi/Mr5Fb4Q5Uft3Hl/9fzwuP++z5h+G9jP+n4kfTf93zbPa++L/2fWB+t/Ya/Xz1N+o/zZft3+5Pvn+l//a+oN/ofT49Wb0IPOb/+vs9/3z/zdQB///bX1GNpKv9rsn63bDwFPbnoex3nFPvZ9p9KGat+B6gHnZ39vrnsB/qH/r+0P/qeTP699hL9hvTi///uZ/d///+7l+5H//E715OZm1g5Z9q/6LI/p4fmaO3MraayXXipumFJ28d2Rv76Q83TsbhDMWcaUiTu6AHGe4QkKkFC4GqsOmxmhx9TCMaMt+BFHHO/BN89BYcamZmlhsYPJUzPj61/btGaHv4XXWWeNNFj4hegj5FbM413ARizsmI1IBlYwvPC02HLFRdMHSzBwE43+08In74KxZsw/Tklim+hmVDNrHGAqh11rDGpOFRrYEiG5G/waTq3ufwUI+PaXuRIS3uU4aaeyd+JcgFAWp7qdW6veCnsss2BuW3Pb1svyy5jSB+xsEXimh3jGfl8zV8rC/xmTHsVTk2tZv6XLokKch1xFfWoRp2YgQD64ogb0ANYO2a7hP5/H8HLBS+dNzuZzGpNK/uta6am+pTekPnAGauj+BUeGbfIvU/Rl9kDZ/yNPI1xftrr7I7tX2wc8V6PssYuLuk/RSqAcrBLHEIV3Rl02cfQsrjpUSD970WZHLJOaRnbVv06Tcu3nPRVTVN6FLgcoTc9VU9Dvr5+v0ucuaDADK4n25LZDTTzRrWsqoYnlPbY8Xf8P63mGgP29D/BvQBWmcD1Em9M/LbsCLog1VNwhupDqZDpE5jJR80e/AZdTKTEpe5pXaEqiwzWuEEGNmjfV+0s47uQ3kkcfMUICMdHRU/gMqZ8qeJS1aR0Glyz0pZ4FDB+s8uT5ndX5YDTq5+DCQJ8RciS2wsn7JC9R7GPy9DHAKf5EdCpuCGi4trcbpxYoKdm9/EhN4LFMlOxrk8o7gsZ9kVudPjt06EJcDN++M2OAtErH+io1RZHZyooKAVkTLZ3X1ONkP6R4W2sESLgjdMuWlOeI6LqtKBdyjU673+6GV0FfrrUmFNcaLBQQVD5bEdVA9G0/TVunZddjWKakLFPvyk8Hncdjjt9yFny6582PZUpLR9yIeCCXKZQrytj/xw5YlIxCMepBJfG9YOm0r9UPxjAwY7T10oPoL6dAjl5Wv0/qXw3vKv3iGbLV4iFp5uYn49M/X/q8C54hzWWw21pQxH4i51VQ8KjB9npKcXm+fA3wNXxGO6NsTovv1SfEdOEpvgX85ztRwfp79I3VgktztzuHUGo5iRrN2fNx8HQOzhzZcgJfhRZ7o2Wd9Sk79dCP5hJwAR75EqKDmrxJ38YaK0xAhwjELzEIfxMFPOV74mEFCpzgKT64eb/4OYmImm7p82b7inQsLjhsgoL1mZ9iejPSMG0/7X+uAacXkYhkBf5unZCJRpgTdN7SnVkx5Nxhf/+viKHkimvmdwnBbIbkAB78w9l//9V/iNiYeGy1oVg7juUQ0/cXzVt43o5T/khObL9uWsyvhBbPjZ+CEDMNidR3MxzkIw/eRBqZqR+oCyNfGbuDQU41FjaKRDaB6RvCEV5VgQjZ+WL3C4rNKtIsNLSU4x98Flbd7qQLpsbktwqcIsV9JqlRpyvFVH/uwd55AbjkEge8R2/4zHLMDSjg27JMsXXvoV3/r/+scd9mpx1zqGSoejG2VJ1adrw2M6MsYEoDKQjWoxWLgVHu3YvsZ+vbBACV7RThv4N3rrnCqipWn+D8mTMq5JSRK8hhMsBx/ZNNYUMHIF4NxADC8sMl0b+zcrdrf4PwCfc2VYowhJOO4OSF2wf3dab1B9AMbDNX5Il0btILlDBuKkKvSCPGiVBcqnuEy1M+bja332FVN5g+Ewat8J1ZQsFemGE0+JMvyYFFMFzxpvl+PESX2uN+U5fmYJlh9HACw7qOtkYuZqY/kLmiaLhmN0/wSOt/Puj66MzJFJvBvFJLMgVBiXeYHe8q1NM9hFAPvsGAnkqEOW9VFcKQGY/PNHi5xqXQ7jPM4S4TyH8rQulr1XZsU3iWoeGTg+UQyMi8wh9TfPUnaY8yq2EQ0w7Njm1EZuoTd75IsxJvAtopmTRSekShtpw63PGkYC3NKPLtHw4E8NWTc3fd0o3XRMGyzFhZJ3pvmO0Qn3bjzTfN4sivBdWsr4rhZKp7eewTeS8XwxBvSBQU/PMbXQdnIqCAphkSxA6YVG58xNYjM54VjO5x9YDvCKXA66askk8ywtqZPWWp221rs62dcY9JYccDBRI2xLt6t91IYfa2XavGR9N66lFNxO6CvH6z4n/wkdwV3p/RjzcWsX7zCgYmXfj7//iBjz7WNkABYLQ79VoE413jWucS1LflaWLPZWFGjwqgQ9K507+Vts5D10LE5wt8ZZjxhi3VrxkgoyjQjMcBeTpEGTvevxc6Sw230VL6xwBtql9YgL/bihZQfh1PE85MTHNbov9JcKQaBL3R5dshTs+hQIH7oIuCIQJeuv1G5+ibnFOdf80Oa7O0v3rwN5+RlDouApdQOsWcqqXR1terqlTVRx9FF1VG9mE64og/jq5kSKXoqTui9PNEhcwAEZkv1PQ6NdQolGJcmuSSrnOoewiOu433rrZa6Ez+KYpzxM4329aaupSk8cQbLcLIHUUr0bbZjyfO0bnlELO1cYdpqGOD95LGfL0Ms1FNmGUMsY9lNHNnIYOUvOUb5xRgU05zqmv6p2G/Pztw34xZzCNS3DLTfRko+U33g22z5//wf/rUsQCo1gRbVUn8DItfIjLljXfMVM4+DtGZRIYTy+4DuJjIZQrGGwZpHE7lw2jKAW2VXoQdhgxLs41zTqtpr8Ijcq9VAUsMjQSPnJ1fs6EbbjB0ImKhVXMEGhntmWjthYql/4VVFwaA1Gkr2pHoZRnkEVu3Z4+ZD4sGtyW8PACvEi05hJBHKt+UJws4jCe1HehRO7PQ3Tn2nRkoL/SeYV8G5HysZLpjpQlI9aw4fSsGyhOKEOEnuhvqxXaSPKTkLPLqDQDkxg0PJHAAA/vm/MNF6xSG1A86sBobzKDPxgy+Mdvr3WO+hLQ8g+LZXNISo/Nt/ewCl3Z3O/29gC8FhQLGuj1dkqAfi32EfFuKWSXK7g9relCigFokjxgSqv5I/nPdA+FjWkXr5uW2akOfGEqlM+ldeVp63CwgGTVbX9YOBSFJAtcCkpElsyqBnOMxv9hEkNeeKqWudt4czLCE0kmOvrf5muYX55LqsQkKHOTI8Yvu7CTiqqli0j1ceIulaNOWV5pzyeYE++oZxdM7tEkKNzW1Cp2YHA+mNp2NJiFOadF2aaSZLjM2Jj+EoBE6VjKCpcKpW+UEMOmeftNWYMLhI/WkDxKLV9mH6Ezhy/jJRvedHPP6TMezkUIwZN7pxVKzt7lnepsIX1dfOMHHZF84COwF9D9D0teR1ElnrIgJfUUeEg5EXvY+mQPvggrUdBKA5nPvBHORSdGI3V5bPv+sYiGikg0FudNQT1o5ISKt0fTxvihIH+RgfsCSI6OtE2sGElgV7lInSymgVx5JOShlhJnoJfoxE4VhKCNbGrRWCyNYm1oTTdI+t5loFLz9dePLqMxNhHt/RNYyiUuyRY2mHwl/ube2q6yVVJN582tGDWT/KRMZ/zZ2sSR1s49vFvnzqLPMM+pWf4Pn0BUQ0chYmwGectkBV7SwP4WVePg/GgRfYnPI+JIDcF9WpUR8XhxJRRWoRZc9x5GwlLvD/UeVCm7YUxLFA7IhoZYNOut2SIIJGeiJj+LHCVjC91yL/NPY4P5t2MC0Cfetq3YuUl75Aqj/1XKpUFU+Dov/Zzu4q6Ex6lIIllKxO/QQmQY/Y73WxMnAF8QsUJDvbHJW0sR5+G6OhUOGIcrDgqOkd+h2a7W496N4MLt5hMVfXc0NG0l5JyRLhaGwvbY1f2qyb2z1+jbCeBPmBeUTMiu6wg9Cu0NjFVNh/kZ3M9BaZSmF6j83v3G8vM/bD7rxXteMhvKcvnxiAn1GG9ztWV79IqmDUodbRz9FAAZkPWNMPLqPdefs9IN502mUi7RTjTkE1imNp5P0wXfKsfeAUK9DWi3/AXIALLzK8vCwCfLV1VA9ANsymuSArHWxmpaCEzs99IExdLExJBa6zFHZKymM+VlHV6vUgkUtTTFlnlTkxe5YqdX8jz/RikyRKzu1uIP3aidmN1r0j8RYGLa4jXi4RB2rQvHu4jTeVO8CnyIRZhuDEYXLNt9EKFUxE+Y8pZkwWJO+v1DJrfEQqmSZiGDLA1acRuG9pkTlAz9qZe7R23twNpNr54VbxhyG4Ung7d/Nx3DZIh5d6LFHYiYO8Obo1eggrXLWid5x+eCxWvvifm77DGF87BkY7V2oRM4vr5s3L7+m+wqt6mNzCCVYA5LoHwHy/gcMCBF6/Nr7WFsF6v870Ijf0hQBhDfWqoK0U8cUOS7ZXnLrTTZa30jR4KULm/kPXE07Dx34fK1yLQRXpQKP/sxBIRdf23ag0IiHuGRyRKzBPBfrGnCmiBMaq3OVkkb+QLvQN7szNc7v13CdBhSmO9K3zVU6ol6yVjmnXxb7Yf8tatcWVc9n8bXDCIHUQ4byrRMy1cpFZO+bwXjwRC4jBFBwTS4kGy5dEv4E1nDoaVA0SeTsWWx8Z+zhcBtchY78aB9oiOad5cy2NBQ2XzzNgMzyQnUt5MQNQ/OwxFkToBwkJtwq8171/JyMQr+2bPCwcVdHsj7hiog5QrTsMWEWM8tB0LdGUuVRnevdwuwAOBYOZNsiUXGJl/Ie1auuM3lvBEGtmQ5LPN3CqtfxeynW2+f4RIrxnITv7s6H9fj0a75MFBdaDq44zysI/LUy9m1t9FXAHf8odu+P6qF5XVdYX9gKOz5RnnQexcJFmIKAqVf1G/58xEX5TPx+Yz2W9R7M/2G7YuNqXcNtrYfGKQcFBUio8E/zXhN5KZ9DTllGiMbL1aTjkiPa4ZbbiaEgNHyn1iqcvqosNjUketwsbTTn/6mnmFrI8H5YyJsSLCxrNT/HGTc+squlm1tIzCaVxOJzAopbS17mXGoThZdyZuZH8rPdP982eIvXZEii3sSH9N7EOW/FQhL3XsXzsLCTh2c5C1NiH520Vx1Ggvu4y7VN2jtujVpSnFgnevBB5QDP8zteqEfRuQuBD9CvhopZb8/L9G+SBG6bDnhNiV3jDimxAowO6XnwHQeN0mqAuvIGf4EduYB84ZuqLBdLDxa3ODKsP8IyPdHDaL3q/UmI9+v3aZNWLszo9HrdGTruiB5rOg4ewqeapmZ5nt0N7gjm9236kaYXcEN/hdR3qffC67fXbH7LTKSOdVotqWzF2mHiJ5DHjw1i/x2+JQaaPuD7s/rvxzSKkpcmkfhW46NlBe5+hBVZstlHqtHDVW8jwhmFkjpngXGYs8AlL6uUQKIbFyIAvrQUbUYilAAGaPuupFMsGnAETU1Udc++iEfDMtPTH7hgXW0HbBbijBlclxa5IsNXxPABqm5m7QPWdMS24IhxwyUQ7Cn2QmWIKN2KYiZlQLJFIld5p+YWYWOdE5hWghpWaj98ugS377YB2SWX93rbXjOBzVKbqi8TjrKy6MFw6cuPGwX/MILuGWJP0Bn7jJ0PM4YUuZbCWR7n5KDojVAgkiJKdfuei7AXdG38nQML4jdFXhxJgwbukeQRhlVDyL8TKGJgcWbLVIN4bT8ZrJAAImwNyw1muyJVs7KT5Tzi6JpzSDHbMrS/1ua9IXTOA12cswlPgtMtA2y3YERdTcY8H/T7ysLSKgIfriV7tNFQFbDkpy1CHXhSIqbSl/bp71rCzpNo//RkvWr2Q/wdfDK35pblhDmiVt/AeM36/qDU1lEkTMHXTb/Jq43wtZiaI2LlNII2mJeWDw3JJ6aGynryBwkUpiPAAJIjfETashVUCqJidfxH5b9ufwjcIhKlbVSckG0PV6vYU80v2L/U0A1igCTcQ08OvUdOxsDNvEWIFa4XY03XIjlJaomGYRY72k0L/2CGK1vlr7Un17DPFOUHX/c0T0iq1QCuobc2Rfy/8Zf31B2yNeCqKcqS0ie8hdifKcc9YX6hxvz2+2+lRAebT00prY0Qu+2rn5oE2rAtxPrwEk+JKC8aYm70YEUXU73aZomQ5c/Zttk0J8KRp1cLq5FjRZNilZ3nIcBTjis96jFWKI+OgEyS09VRAiQPx5rDuGx4GkupTbejRvXu4Ejr/WXZSxYwKiM0wCrKJUDtsYmkoI5XR3G+5YVnKz4jxvVy5eMbAbWOOfDz9klgzDThmBntt+32x2YPb+LCT69T9/sxB1CjYaxWNZB4p4eg0cIJKy86aFDvbxyaE6zjs8PUeVjbTb96/AOnOAspKQckc/X9HJqWNgljoiKEN7IwffZGU2jc+4zLtIlnVYyEMEDTHaO0UOtwgrsaJZbK8+AyP7anGEY4TNt0UbeL6m+Jd14upRLIK5SvzfQ6R8chfgF8RkJrKRRumSyIGJeFZsvyCF9z5Fvnu2LFHIUHF+kUNLl/CEnl4Dj+3/NMzsckKMmtheflF6Pcn48Flln6Q1DE6o8NlEowfgUvMaA0aMLyVvyDymNVxM71Z8HpuqQhbrDW19qOSlMDtOTMcMncYABckChpPTPxvUFolywVSRAEa/BnOVaZFAmqBbg3TS1xrr+8hPSyZmT94ION7OvaSTR83np23P3s+2gm9cXZSKxxM+pTxM9gVcokYJq2RGBsuAjH210JrgP5NPlrzV6MP5R9pwg5XcdurqdTebBmmRFprpuN73OXcDNHsTorOmJWdGR8VH2BR5HhX+jnn9JuLELtVa1uXlPcyNBbSAL2lpZ/yBwHuRn12VPiicS4gIgScIHGQA/aD9ke9/mwxpsiD+60FfWBLrAc6a0b7h7fO9K9fTozsBvWxi4tDYn+XP8XAkpAuYQExpuFLOvAUxiUmdHjEkmuOD9QfAtsZg0E5M13mRKU89WKXLjlV5BqCqUpu+PdHPMe9NVxLMbuv1G4CZ1En68IWlED05Ir/EKKtkLAvVYJQRQv+TS0wKUR9kk0GUpd829RnPTm+2ge2t4GrBKc+E2X0FXZa7xJ4z/2xmKRCQDljO0mM0Zo+MFlQyVRUf7njkH6czvtylkoG+iEhWcos2lXHU9OO04WOyrI4t8cLGVBzdxPmlyIHVSE6tshSQ4d418vFjs4YpKhBCxvwfqpxxuFC8U5oapzFFCCeEcmv7JCcJDn+RgDvrsdDgCFmQpkJxZ4nbprca+SSvf4uct/Hk8y0n2GdsSB+ZGKh+3KgGdfankEhPpTdb3C6lfVG/optRl37izGmJqrRNW3LCLWRgke0SdkkRr+I2ebsdLOk7fhz8va2FhcPu4o3fq0u2PVBaPe2BKkTvkt8/USkAPebUASp5eTJR86imLGkh4tiNPKZ20qQXYZJwYKKvrypV0GYmnpC5wTtp6rS9USCll2fclKVBo6Q+mJz7esNGcLFCzNG7I99LiL0LAYh+GqjRVfRdX9PLcQZGGmDxjf7njJ4SR7UdqEQjg/CL8Z94TKIs03kEZHhNoqQCnV9hi6/oE+aBIA+Dx/19pdvHzkYjSGLGz7xV9ty1b3gcucsA+JpTlluD5v/aMerApefIGGdRHRY2eIoKs3QdKh85LJ5fNpO4whHJ0Qr1paY8jQKmC7r2hGPbwb2KTuMS4Nx/nrgbMSukCUJ2cYHUb9EBf0jOhSNMZMRWNFrOBgK4sauCihbFrGtlddv3wQFpfqKHi3QUY6KuN/PFfcAmAUu7BCy6S8uvZCVZ0awS3L/aCiEq/aCm0gX6GaNCZyfxeGxEJQX12sI6Y1sEFO3qhWgb3/z828XAFZo43p24DqMVmT3bsh8kV0Gs5IfgrGf1Q/ap4Qoq6/dF1GxDzuqQo1WHk0p5mYAMyQavw5WYH0Be0JtC1Ykx6OLTNu8SongB/ISj5pYAvHf1axAMH4ob5j7lHfVIYDgWhvlRH6SHw+t+yQuQXPnbaU06Grviz2TPoLT0XO+I9SC/14yn9qwWYlseRF1VctX2vB0Owyi+s87KftWCZX5ZqQXRjLrOSNwdmpTHYupMv1pynS7X3/43dOA3JJ+u0ILgGN7cSeKiHLNv2uK+SM7H8ND1kLtiB7N6hahjID+dyHtKyMI6QoboT3KtJWN7jimHVdv5O8hQET6lJ2NT4p3hCcLHtvVK/gjzSKQy+PP/6qRMKx6q45Y7ZFgrHRpB6GcQ8orgCLo9ZXm2wcdbQiTwqf8LvVXV/d15dE+Q7Xa78KkVf9LST+F4UF9eLxL/vSZ5LSrkBmcdd4daT5rlH4xCZTW3Csk+Va2m9xu5ebJsxLsdBQIpUw26Sj3g6oKPEGjdFL0uGyhaT7KVIrEx+MbmfAyPcwh8SaAI6gdGT0Y0Us+jtjSxglEiFX74yWKvW5ZPgfij9Peb7Fz+x0tz6jZvWRGECt4A1JP9BPm1H/dKVH3UghyY4V3lqXG+j1eMbHMvwWPRn1xouiQ0o469EugeCSBQsL6RtnDBr1m0gG/MuCIavq2bu08DvfvEpxm8aqGrYzZIORjxkEN5YDA5JOho47eTKbzwEHdM+9uZLWo1pJ53sz5PfJ2lWA37Hr2tcidepnlDcO+hX543Y1oxcjziLzEJaO/0tUsbPR/1DlaZT34iFQ0eOaI/A4dFLrwTtKfcX8q4mKp+5Age7ML5PRy+PTzAD/B/8awU/5SfIeH8wHz+8FLKTGqWSy/kVUJ0MDGPhdTFvDNzl/8KDHhogAwtTUTkuuwQztpuylmh8dNRwcdnAXgCz3QpoGT2fgOUkx7/X5/+QlQM53D5Y5taoBQPuhKxzcWvSv+j3wQ8QKTtWMlpihE1b803DAidkrMNfjTuIXM3dnrU1kug08lKUwmsJLfc9ooYTM6/aBe08mflowEfT1hBwMtfbtNx13fAQ657yvbbmnjpukQ/WrUjcIwNLZjHe40J8XP0sMHBGzdzZoZyt3sdQlnDfS/2GL+ai24evTtEYK4feiA1eB+mmY7UDfrirQ/dkZ/wDM+vp+cvHbMafRVyexhU+bg7lc16/hCHX0m0bmIDpOJK7ygnHrs/MMkurcNNpfVYn5DRIroVtyw7U4aScTTs7ShRDiqwTbY5mKJ9L6tu18LdttViwJE5CP3J+ZZ5RQmf+VjsSU3s9Xw5w/CUc0jf5QE0tUwCeTkYQe8ipYij2F8TDgJht+py/dAtdmthJxOMBcda9uYPKFVnYa4Gfjt7crt1of1Fsf7R+9lbX6I4/SFvePhpQGJOU7/FFDzAprfBJQ4NmARB3vrVAzMTV7TBKvrQ56IAytViFScK+pE5epXyH6gTTl8/Qc9EtdqR9u+trp1zVHw9jKAoqNzaIPP3JHJx5PUN3vsohNFciIB1MN86JdzqWpuK2Rn+emEBY8pxxFzQg8w0qxhAzaeQw0rZgyxbFYOi/VGkEOD5iXu/57izcG0hox33YY1MMKvCyq4fxwP1AG8gtIISdj7VFiizgAfWvBqVxXy7SB1+s5/g63H/9q9X/9Ra8erHT4MX6vF266r/JLkZ///KpneaFG3GicPCJOP9RGSOHeiHmoX4t64oEc1lRvNrSqg5rPtGEB4ZqYx77z/7+r9j/rlon8gvnh89UbLgeesXu6E5l4GMTPj/DRpKPUhXMosUd2ekCt9bID75ff/o28MfCXLrNMIiOrPeLtiPrlbCl3yvElRmAuudgZ0su1iNkM4syyOR+zK1rzs6sBh3QRp9oGKjvvhI1F4Ejr8IuHyu3D1sby1+SDjqkXv85iA0CtjTr+B7CsDrrG3K6OAns82u0MXDROOcC+HHsWIzzlQBFiqRWg6kv3OUPvf+mLQrJuene35f/NRDN/sJK8EfY4BI+OYFGVbH+LCTB1d8pk2f438qnyUywTPXjFVuldNbxI4hcZV3opgK2R9SC+WK1AwaoBndon1mYdkG9tfgOtANenetth4S1Cs/eVVAxDSKujd8Hn3P38bAz8RrJ9pdgK9faepdpE0bHACH/cnaqDotK+K5/JQyMTfFx049cNcNzIj0lAgaCR0ktzQjh2OJWm/5kxA6OtVi51yhhMo7CmDYJuK2bNsqhNwYme9v3p2N7dhRL1gm8agAkvM3TM8KfAQF1uDQUdDmimgoRef6hq/rv1oiu9245vy+NzzCp3oBTzqTxsrebhmTJ9PDjAsMcdlwlnpNBpC7l4aoiN8cA43JBmU1SLwLCVu1dfKf0DGq53Dyph4vzJwv/Vl0PmKlaWA2dXpLQiy7FG6iOprPTQ/dXspxtaCTWZN/Giz3uA/+/Mbcqgomtd5Vkk/4r9Q5H4g+xjq72pI5lzNrQbQ4DtvpO7jVWed87h3viy9BHYNO0b/JhkuFEv33uKw69vH/yZrscGW5i4Y3edW0S2MjSIkSaCto9ngfzdtJrIk9NRG4vqGUuNkiEgm0LVL7wvYU6hR7VjTMeXhTpRgVTk7v2tNIdSyYoEH2OEVX4E/HR6hiFEt7wx4E/hB8c9DwlBXxggsqkUha5IrrSQPmAGsVY2j9KCIm8PJnLGB+/vBwaXqAZu3MIicrKfWr8I8lR6RzPj4+PmLKYOHAit1X3+ZJnNRW7rIVKOUZttu+DOu2schgCjiVZ9XCPJY02aDZiKFwD7h3I7mPEUb13+XFElNUZ8bz8bmxzEKOp3rt+8QlQwkRQc6uDhyJelCp5fr22np7a/A5/sMfeYd0KlWaW8Yg6q4ZF+v9w2HYB+oOnFMfmTeUyf0dpHBtGUPdjPMeLo06LF0g9HX+6RJNT5B4/LALJyhxpro8+vbCiQDe3gO7vqcHgrslJfQyzAgd8ksSlmo+a+VmLRTWAeL6LdAaleoZWz40JlQjj3HH3/bBOZPlZsM9S3APjmMf9FHAxVC7gnOG4/c10hDWtsXuPq8y5ouzobPNOUGhA3NTEjjjv+xmZW8deY5y8l/X92TzAysmC80LFMxqXvV+eEWP8PJGzrIQSca0KTU8mmnVInwhGps9Hk9pRLCCnRvCQQBhNMo28OFGV/yJnv1RmBobO83vuAI3MnNn2tuacdkQtl3Tb4IwMyaZ3FM+xc+D4MtyXdiqUx82OnCvGi6+/99jVJHQSG04EIZeSk/UwnnAennQazMxZhQJLK3a0TRtRfmrRQkg68jNDFjC0CsG2PtMxHf+20NS3PFkhtxn02HxqXoXo4k0M101/+kyJsHV/wI6grViN5Ewh/jiN0hIezEu9mfOxjnHAPjJA6n9WCssyqQU8rJ0xAngN4tUgw8mtnHixa31nVpi47ekyZ6KmIOC3ThyxCoZG2xFU5a9KsxdVvxbeCOFgizN9tq/ubZ8YWvtlO2P0aGHIRETt9zORDuT7W/nksQTmRMmXPSHpoUgsaOIWicKrCES7bnv/cJBdUpIjVM+I6R1qjxnANpqRcmSKJGzr1yEcpndm5m9x+AQ0tgMCuzxCFvj5h7kaBHZ1bPAajVJiM8CbHfJN9ZVJSrKzpv6VfCNQcXNLMfEMnE6w9+tSKzxJdXoDYWc75Yn2IepV76VdVWWbZqZW4YiM1SwJG9NOcVTRoFzDBF+Z5TDEx2b0woqawmW1lfF1cmXuSs3k/bZSmJDhUivlIbPFZrGnKiLeI5SZj1aNWqdaDGly7R6yMJX/e5oOHa0HL+nf6D4F/qgC1Ip9emBlQJHcJkKAv2mxHXQ194VLMhA3OqlKozWYiDTvq7NvMCEffVb4vqNfAXtCky3FrQwVDe21U1W1xV9L9xCTKwpc6QV4y7r7GbnLnRHaKAF+tlNUbraFRwrBTYl1Boh7f2p+eSdMRnLKJw3tqa9gRK4n9LeaB9pXoyHfdIHpDuplnmjQAo/xThZDuX4x5/UGSlibH9RcuHfUHXsEap3ZfNIHjxGnadcwheQXlHQltiziATFtli+xXFsBTiakduW7ToAhd9Gs99Orf+5T8ivrINMZwL4NWLywTm8ME+LKhD0Qz+fsoEiQhHnRJteTmTgUSdzFuZFpUKuz6DTKCF+qn7oG758sz8N1nvQrKwdT3PEoc77eHdCua4YpeJBH1I/GvYUsEuvxkvmlfjUqIjfxYeWxpQalYqUCZ46l9bO/l9cyZgmOHnloBBybv3JFVUy989ngJ8r2v7Wd2467DAEBSUEx5QZOcTtJlve9b4I8rca2CvDCl9f6JEFB60MmqWTMABjScLfpTvcGreauTi4o8uLDUV1W9aRlHsbCy5wTz471SzZp6rH7kvvRsn1uOfDOGUV437OeAv1FSrEJA4mF/bntQbkQVIy2y21+HeVpxauUye/O5IOaMMsZKF+SVH4FF3vHB5QOp1uKxyKctht65RBPjLoIRXFG2mxo3josXutJWL+sMevwnFAiW8O9y+RHALt51/VtgSclAcs0Ge7C6kYVcbUK/WPyJaKRP7dfxNI3M4KL00nliJG9UVYRyUTjxQct5NWyhJANsswy5yMP3FLCJO1FPezPbOttkczDK/xjqUWwiUidUy9ckdeTYVRoMR3roX7SuF/8D8EfbYZTU35E8395/+muwj08WHsYWv4nUq8bMzoi6dDeo3HovR+ijCMfotVYP2c2Na6482gt20ek57u/3LN6awvPmRD/De/AaRX2Uz0mC62tb7jeoLgyVD9xiQt9MBUBSfykTP0S+jCzK+nDDKevjORQu0AYeF6e4N+IrbQMpS+xsGYaXojiK6sN56xq1nTnY1aVHfdlaNTXzTmLAXSVftK/WH0MH/1TZo4hVDWB6HR9xNqel9kcBDQcHBSA+0LfN2jOfN+FhAT5W9BdTHSSlG47izzXbb/xFpOQSsC7kPlHpuLKniPeLOCesychjLKV3o3fwHDcTRb/V5lXiVrrvnvXi8skn9v3JjG2u8f+JYfKyu9Fv0gahKijSWBk+BqqTpgsK9w6lG5D+uowVx4wD8RXHEob5fGB1QsoG6KjT1WHaAO+oEMXeaux3O6pov8LPCmUmw+UNgY1BHIxj0Xl4zUU1lmFzyA7/uH0eyFpnUvKQ1emYh/3lQSXVg1ohCoVzU0vxkUFOycLs45eYZClWaw08gTzR9Y1ISwjyZLxFUdiMK9fPVuR6+2GNiPwolAz09xJ0dw/4/uD+yrIb+M9507IkNnsPurA2x94sGha6DwlqLW/4S7I2AA5VBbkaKV+tDCFfVGqC33DTDBHlicx31ZIw5tRPNt8HePOyHlqEmwvlqvkCrSYhNZRp6uzSo4EJfNsjSfPeR8AHmIZK2Ulym0BNsgPeqeC2m3gMnJSwW4M0J/35LRBwLfIXvt2qB9Qb0oY5905WYoxUZk17xDLd13lLg10sHKqESq2SmDVAZHAY3mpXeqIJ0ku3sGZ7IsP5dY0dqfhFQ+0gHrT8qwtY7iNrxMSLRpLzvhP7o6kH9wEoSRJBOARM8twTMs4TxIeRGejN2jU3lwiAPUcAUEadB6L75M3a9+w2t+nlcau1qkNb3MmxHuoPqVuWVR3AB+mdRwkFNQz6wGchLITjVIqlTU62mOoQUFCn/fO1eGWKY7eizjIjxjKSMpwXL75ueKVRS4t5AvGtVOzTFpRsM+L4fzOAI7xRiXrrDc0MTVB9qUKjuw+ZcqTCCyK+Ob2TVwUJYabEMzYepcLSyrh5VEuqohCHSlaLXCmFrwySgQDik1ETuCxER3gr2BfLTYLTL8V2BYXBmGBJi/4paZVocMG+AlnminGhbNPFLzm7B+79EJo3Ps/AYvSNAYCSQtDKG+eJ0MZdhkQkbQQTPX5IDpZpmwt139NVW7A5qZw3FZpoh4otDeqMWdCDSdyVKdVUtNH9pb+y5+14xBF4tuKw3WufW/Z8+6ei/zKcYqeoD3dhk2h4OIPtvysmD/7jWLxWUFywhTJVbKItXsEEH4SbFizfWjb8JUg4lJIwhu6V07gV6cEHCF13c9pMTPy6BgaSpNP8e7yrFDdJxwIi/QWpA6uTX00z5DstP0sXliSywD5lwqZ1PBgbYKNAAGS9wpBAS8kXDNV1yzhtuxIOAHvwk2VQjk3+H3kHrYuvNpSYXIAPFm12BtVyCUNiMoABrUZK7jj9RoZvjpYFcXVoJ39hyE1HcgzfZ9P5XAxR4ci5if7G/F9uSk2e0V/sQ3HCaTFQIR0R+ZnlmkQhA6pEcjFeoae/EG/U7orQpZMEZhLZEzO6XbivREAn0e9UR6iujSsslfm5fCpEF/bvAXGDPBIHKa8Eivo4Il7941VGAlc3G/ORiQkFLEREFL3T73LpxyBSDNdh5VgVWckzeQZL9fPpBlY+PElKBy7RxFbeUzGm1zxQeP8A6DEzG35A1WHJGYxp1k/6hkSwKTRUqxJDjKd5dzh711XbGlZfLKmRFJ4vSgYVAaO9RNM+2anRixiFVJ5y0XAj1YyNIoR0vstSPky655bIafALhG5tdINZASE2mNuF5DYwKSuuaU/mbAlg7htFPKm47K+iTJG7yU9yT06aMBxynYWaD3DUElsZcAzbEq4VfEYAOBPqc5LtnY8tGHIBN799lDP8vE93K3oh/xx2+rKxkSAEF5RX3Kxvmq6q0ostNlMM98R0xOu1i4hz2vOpJMhs3TL0He1OoNEIDXSodkkVU59yhQP0JqbOEPT8+HSWRmhSJJuE6tM2tDoVgXVDJxZKOPveJ38od3yiGu00KS2FpWu7+BVCID571oDqwhhPlfOGpGBt63H5+NFbcPJMPC0WPkU766OLfRKecFnx6YhXqt0mADKA5OoHAIV5VuuekAvrLycl9AvoB2efn40q1/Fmres5TcSNOnfkKDfbo7tFKA/6/xwn8EsdRuW/fRfJODSIvkN/kNf0pCqi3cXdZFAQkW6Jocj9Kc+tmR8mN+ByraUmehThvqPxu/Yr1nGJqOsdx5+4Mt1+RIDPv/OIQdfdOuTyVhi4PtaH9TLkwqp1YsXyCmYBBDUm9gVbzW8OTR3BkKz4NYIfoVLK+OSXYOJi+DyOLeGP9gTrosDPdCQayrZkqcpiCBYcQMwat7p8h2t52JEMw903dVB72zwQhUzZG/wfbaxzZfbq75m5bplqKxjnQINBKPkf2YX69+ve9U6ImKR4NKuc9yw0RVDz7X0KXs7i9SYR4zUuKxKlELQR+YanoWtsb8yvlpLjaZV1OkLmrBe5nKDvOH8gjUOXyh5cB7h9A5LlBLwHTVNbrTGSAIU9vnw9cScsC6zGytEfHP/9UekmyvIBgwmqBjq7Tekvxy12PTA5ccjfe/Y837nA4T94be/5J6rmiJj4RU0BpWNLUC+X1JGb5ioL7pMfsxun26QWQtVp1NfMnnyrECEz9vrtCVsnet7o0/RtMpJC06zCHTOzElJ/fiW/58fd1oTkjcoyUXMFKoo0rry8O47PjsYreB5LN96kujUp7OZSyxcUqNBrSCKpjbOW/LohcqgPtKQeOyfJCu84clSf1yaQn2Ou1mvqqVlvpeW/Z6KpYU8/tvOFlpdsbUQETquVkJCCuBIy3Vc+C0TOZjxjnlphP4UjNho7/JZawPhw6Jod0gdJyPoIHqXZQxwheao5VcME7m3rqQNGI5NqFfnFhUiih3bGS2o5V2OCdfzkxQPTmUjxpXv17UVZ9qhSzNcPHrJuLd6mXlA+2fnsSlbpQ6lAKj7sXxQ4y3opDhn8MEl+D5IZGNClvsa1RLYuRpryEz0mAiEWTF99ZRe4dLM78UmB7xCRny53ep5Ft7d5hfqWHlRAhA2FRK4ENacRSQBusxJMTuT6QwNF8xMdJ5aAck7d+wkDZ0mBKVFRtT45Adn/rle2OQrXq+K30V4W6z9+2pqHxZz+NmfXGUlxqXB3BEKAMsIM1WUOScV/EkmrdZOGovM6pX9/96BWuvdy2ZdC8Ed2TYQd28iXhb9kaAAHkIHnEdObL+gVnsa1Pcx8C+fA+k6iRwvvL9EmsNPElFVIRe/i950v6iRm7aQF9hBf7JS7oVQLrZ9Swp5YFmfBu+DoYTzZTs/0oQ+MAhTtkteprcgz1UXQNrXnj0LQBMffS/LuhIaCtRLCh1xe/lT9ocpTvHIc6kpC4W6qBDaftRsQEP8fsnIoJwkMtcSySufP5pcc6AcXPYIMizHpnDYybuqZ5piBfSudJxlEf7AHlPlZenav850l991G6M1hAIM6jCU5MurLEi/0tFlvpXduV9ugDlkzH3k0OZ3gjQiFJNnJaWYzKlnaa2KzfkOC2muI0szkSYCLOReCUloDLSXy/fOpz033zDZ3fISSH+JqXGn5f7oSODzwNYdcEUnYBeEpV89/oKSsTrHa9T4j66R4HGoRE4o2skajsNeoGMMqodKx5X+/ugbS3Rk1JO9BdAcqVtKNw8iFeoBxEyYgXh3qlZ48+LaNYnrIvvh4JZPiIln/jgh6GolmgN/axxbf4jkDTBsJh8KAds7FNM/iBvLfw95Yrn+V8CTMvzKZQITNZwzMbFrYuNPVBnprkzlkUYSxDL/DIJdVv0cHMfFm4k+Ek5jerlU6P44gPC30nZoA+kPPIiPEoGgi887s7TraRzrA0lU1lfjGkFJQbmuqEO1h1DGu5ETG5KPVTqTQvA/OCRcw3pXTjoTlqOMRGgFM6d5b2ncog+gUi1J2EJBKhwXLwDRMeafFP7yVGn23JoDDpdIo+S2wMV5l1dBT/MchTqbOJEtOAdT/qsL4bU/2+u7bx/W+TwGwPvhffpR7VAevqmvlC+p3meJdsGndl7u3bhwvM5SD2M8bBcLC+RJ+W354AsLZJPp2PaSntOkxOSjWx+PeZjxvEfBKhmn0ws+MBeKM/3pvS7XKrZQA1szllSIFpTcd+wCko7DBOHMLlJZoAvsAJJ1EB7emXBsL/YPRb0K9+VyGwajJWI3/Uhg4IlREeWSJremtemNZ7ku7gK1Hy7bPYhj3XDHVon1I40/j9QTrKz2F9xQnVbcxayiXR2nwbo7ctpAD7+bzLt9pObP+HoJgti+JqEwKLfkNyBP3AK816TN5qPgZMRk2ii5KRJ3PfIZTZRtPdacIIg4oRGX6ilmdcM6I+WpYlBOKbUtI+6h1USyRkt/pGcjB8Y2vSyrbT7lZjHEqUI7SBmkif74gL0Br/0XHjOPfWyM2iupy8XE69UsEIXLA4L90Us6CSw2VCZU26ocR3/RfrbebhOL+Yl+S6k266I8LWT0qngUskN2tfxNKi+jATWIazHEbm8nnxdE6U710+JAsLmBSQOtwJywR/LOVO8MHZKcJtwhZcpg8o1lV43tfHq3OJr+591lPNv1Ywt05o3OPwb2QSe/vJcNXIjamAACa2qr6sEnamUjBtHoVleKeD1rIDPh6IIhM1h1pfvuuCppd5KLXl21iL/f5OXNTabs5Ia6Jxh5ctTFK3yGjroVq6JJcDGU1qib3SPJzr8OW83XtItm6UwGO50vY7RuOPJ6tonz7NXI5CZSLZthijzXvgosxiVpnQhyribqnJWNCRWHdrVJA2AsQY0U4M96cVLb94TbZViWwTCeheBEuYvfrgCvRo5hdIsKLm8dxHmFU794qpodiEhVMV4LEecyWNQ3MmP+MDweMAj+IbLoJrJAvH1227iE+u2HFMV7HE5b+NE9qaLiPU9NcKttEdeDFhbLpkWbRfTJ5DNr3VVzh+GkFM26e+Egqw3a4kJjFpDMFA0VibimdklZEJs9UZo06ag2vQAXxCrYfGOeb78wGiZRkcJFjoONwZZsgDgF4Q1P8fFqdyZFpdGOGPb1zwGYJRqxPXfdU+x9MD/ezVHO0j1Ojg+XMP9cdlT8hlT2LLa1FtXnFw9US4gQdG9fTEviQvh255QjhNO98lpcvRBeQPYD83a8jfBC91uI2PTJXTQPh4JMu3aXZR912G0pPl6WDdqdQmXG9MM968TnUY8CpkqgIdxCggubwMV2gHNu7zM/psFpOXPp73DYm6taUhF3X0gt8774ZR086bDJjv0yfA6feEd6RWRONg1U3+nGczJgiXI7Q4Kp8/LEH5ccy3qrNx7YWMks417T6Ltimny6rzTpxGAnCyX6SdJ1JvixnmPB/iOYYWCNbgDFObWvc7FullNjvF/0p4iGJwCkMUU8iSFl65iQhcgILgrd100WwOpPdJBhF2A0l8N2/phYFW9NxqJbzr9fM/YPGRB+s9ZXkBdnMWdwHQoj+RuT2rH5AMrJAqow3yVVl+Bnt+SVeCl8H9fHFzKnR0y+U0vBMymdiFjkGU6RV7MwpLnLK1HK8sYob7h/2U+wja6kbjKVfc/cSrSCKytbIQfAOaRCcY3uo7zemDG0e5JlsWDHMwI0TSsBn3RGmIfto/Ctve18t4fIJdZGNFeM/5FUqRN1vXNev4TlPGwtDjBhug3n2NZVz7zg/ksvlozfGyGHq3itjcVgR4VfVcxQYItXO4W9N+AG4URrj9XB9CX+LKqgDggebEvPvjkvs5yspufhzKMUYpm7BoSw7XPtqO5M1lX9ORCkZbjd1MkVHUJLmeF0w7JuPJyAwJvRbHnQviy2zOPCnlWKbxR0CCJk5rxw2cSVDDlmE2euFkTc7RWMl0cKcsD8fEVvUbbKdt4LI5kSUCo9RlY3MaChivdF5YGI1/+JJcMboDZEs0hDbVQiruJ9JPq6XPBUyJjKHYpijfHJ67FgyGbWvK7UusF1M0WCM11NziPIH0mCemVMF6pN8fupi5PmLIcjB3zAlIHkNWpUrp349Ao+6cV9a4Bm3SOO2s5CvpSWeDOxua+EQ6Veaf0MkBbyZxFi7mtUiPCcBWZMWSyUL4FVhLNjMBn9AVpT3frQW0YTO7bImmyqLwH7+4XDpRZtT9mGdaqqdst7AQxFKx5OhttXo4BjhZFxFjWTRPQaI3pfw1Z50tdY9OtMg/8A9MMqbjCE22mv7gmAgfvIJQzpn+9MzgQLi/3QQ+tcGCCHU+Bs8+caxvuN6ooa96XU/nCBY9ZPZRg66U9F38IwoJwBQsnjFddWIFqn71v0j8edurXJ0XjZxmOo29dW8xKOaU4FMy/4Ioi4QmkN3e6xHj2s/SY9QDzt2J8zdh/gvQLBnntO9gH43yJYSbKEEt4RidU9HvKeqcd5GPm5P6Ln2LI1pSZw9fdGMpINsnMDNvZ8pMhe1QOZHLPV8QXw8PhbevhocLNMzj2F35i5G4ckNLUpX7dKkuHqfp8DsZ9GF9rMnuApLi6kP1bcC3Xl8xyWGDNYYA9tuEwEI+te2Z+ooQF7IySQs2KehDT8rwZXRodi7dhyACr5UG4Vaf0PciXMb7KR8S+ZDJlNAZE0d5N7ocQBHtO4SxmxBg+qnd6ENfnDb+lnp8e0R+iGMd0siHsaA3HxSXrKTk+T1Vq6yBldOyIC0xa8PUNYlm0Pt6UVYMUl+s/dcd8sJgUBs0OmX7vqAd8ehGx78BWcrLDtOmtxgI4UJUvgbzPR/Rqqnajm6kzB1Y1dUnlp/UaG8E9iaCV9fJGc+geCcfXZJ4CQKL+s9sbH1/Kz3VOMEDhe5mD7TROCrLx9jhKzJRVJYwOpgVHkk55EvPRAAtFTh5Xg/zI8W+QgJs7BOpqNhosa20UCn73ESewvdYHJZhGFqKRZCrSWgMcZ8xVi+LjqXCP1NYguxqbbYkZ8vsPIYE0ra7yOifIpSzhd3tAomnzHkz1o8ixkgf+4IGqAAu23F0lt97mwrBSNNWTX07KN0SSdpXjQJG+Vk5YDvxx2j8GVonZkhz6laWBLFdO9lWJj0+u2MJJBgEJMoGMe0GI8uiKxoysBB7gJxy3f4y7wvWk43u4KWfSIipxiHiBh69fIuJ8qwUhF7PpKZzoryU9r8lSsI2iRhgygIdyjqA2SFGO/5qvhU21zU4ZnitmvH2lgmboA1Ln2H46gOL50CsUzWaloFNMKK2eRNfN/sivPHJ4zUxAerTgARg8q9Br2Une4seXzacqFjmv4I74pYG6vewATdD6nMHuwUQzOOh0wlRJJrlxHqXEvWUAXtxCe1IZC25HZP23mLZsKp8ZXP2CHtb2Xe1FuMQKPz/S4jhenyy8smm+aZdX4mJFTcC0alKYuxfL2tiZ11LRnM7vwjVqxe/rPsoas/k2KkYuABvNAcFH4pcvxEjXkUUkZBapk6yd7nWB+P8Bb1Ksvy2WNX5JY0aGS0qS/+6NnLhj55VoJuvRyXYt0t+Ae58cfsx1uWjZOW6Z4IenGJBu5L7GaimCC/AAGP+/rwbASojM4NfTCTFMDeR5Jf9FmoPQUU6kvfuPr3f0eSbBIlHKEGuZdBNC0Um950kiQQRwkBmk01w0+YGlgBBItvSaEMGzlfNFECaJhtjaUhSVS1l//E8AywGFwU90BHDjbpzXAnme6RK0h2lAbTqFNQQHfxUp9S57zVmLUEFKZTdvcYXgVuFxN2IRfV8NmnSkSGJdtOFByOScOniF2eH5YV8m7fVM7y0KJb8EXKySGUJ1wv5Rp5t2zW9jlpL3LwGn4sgchXhwNgHOYr/5Rluqly6GqIHovuGJyAMlgk1eB4AAtMK24joqh6dC5tK+6bahB47ndADXohXlMWmZiEffhg8+q1cwOeDiWM5yR5V0heAaLv5p5IjC6EAT6c6+HACXnNYGAWlOSasdyvS57Vj/RMWUgKsuscMpND6QPpFHNrQYaWE2MTIoflvL8344rK1TX1tANhJRzsVzVkOBv7sq6OCFfof7QhaKVv1x+gA4Jt203IGMJMzzSR5wl8lF4h9CbyA80F+7d4YZeoeLRpAQMH9jzVEt5Ov/tCxAk7jarj98fj6spm5tDJImUaoinPP8jsHLmyVDRVYxBPD2mKE9PiQsgrSgXJ3000TK7QlIsuW0wo4LrehJoODBFj+1PWYQ9iXK9BAC1uRkh0cNyCb+mg+ci0ajalzlVyMoEZgAmxY+WSm/UMrMpQT+THtgBw0aBRRRc+ofl6acxqj8A003AKV3rUiICFGWE/NHJwbm71q/byrsaUi4GSd6MN0otPSOaj1YAgz3Z/ABEOSZFhcj5FaA8M2B3gkj8B34s953LE/CxtN1gFOkONMUiUjV1dl30ReeVWSeO2s2uquSXX42UwCkL3ekAv+kveqXlgQnSMBJim3raSef4Gdlemf9kEumyuxwW9CIk8pcQd2b9k2JK60bLmr/vBARzVi+Gy15WPSIpZZs+BtJvWNqA6TvIg8spSsSPFAGS9WWxksTE3GWbWBl3suHxPXzLjKFtXcgEc0XBHZcAI6r3vdBGWPCYp7zObUeDhjvkTON2XAUjqj4YBjl6qK5sQs2KWLTketKR592Z0XY0VQQMrvigevQkXt6ZB652+Rcsvug+QIqAVU0SjGellc7FPKWDjJMfkKlp05Ru0q33G95wDqQEx7LfoeHNoAEiBKd6MiO/pcviPlsGxK7CxpveyjX+uoEDjBRQibtyN1iMDcW6AIAsASziGpUNJMJjWDBFeCZnnOPtS+839cJC9AdhhBiRIeBmgUrgCYlzYQMAFuKRADg5imht2Gu6pNk0bHuf13X2FuRppMvH3ynA/brjjVU1n1t7anlrdG1bPDTdNbVXDmNr1oX6lxaG/TRBIA5sOLyWNL9G7q92R4SBukr1jqO1upo+0xaS1GAydEuyj6OAnCEq8D9Nu2bwdlg7bfeKKk5/G2wKOfAUVxc1YnmXvIk8YOsDvGalzP++kodR7dvBiSxwiRRmEnqEWAfqRvEx2OognMDyrA+LGhiww/sVYfvkLOspgQN0dfSW2AATeHmaCbAa+TWoVWKZAGq+6VdNQFpwwxYDrDeJSU2JKeyTfrdC0Yj37P/ZFiz5oH0JoCTXciCmPYTjFrRbJgib6vWJjiGfhCe5pND9FVnJx9NrmecG/ciCd8gqqZK+9oDyPht59W7JZIYY6hbST/MPrhTUVYgOe7H3RGr1BNpwH2+6JuclyQcef4dpV+07ZMf/Yqq68ssj1k2vmlDqA9OCRov+y/w70iiCOMVWppRyDBYtoLg2hifdC1TvvsjSjNGD2bEefsDm/CbuVkIg4nbuqaAeNig+ITnR3LgQn82tauslteoHFYTA9gYRBpejRHY/jHSarcFnh2FSBhx+6zyG8GOZDNXGcmWFzWx68niBM5fcHAC94pAZn/76CWNdwUVoaZS3krJ+4RbqjYVUzXeTNlBurz7GGVGJYEF4Ksxz1Ai2FUAHQHce5kFIw3BYEzjPMZXnCoYwaf5v3WDWgjgChJFI+jaWGjJnbT9sm9YeGCF7+Cbc+DHvPtqYIq4ORLKEoY/WKJj4A3+oA6O5u/JKTHQMSla5G9Y7uZzPWsFgesrHozJh+1VxVdvZiGGlaWyVvkXhms72gdm18BbXfJz/bUivedyiK2LbcEuBmmjqeutmu36gNHb5xOofeLv0MPjdiBYyct52Q/NfUkNm+OC+zq+87Mz80/QCCTZsAp4YQf5tgwHVnGlNNWQJPf4BrNNQBScSmfFH0Aza62OdCcqbGZ4WefjOd9onwkKu9weyp8VzaIx8owZ6zkzSCKv5CKyO1RFhL50r7/y1AxKLoBaDwpj5PZRjvShzriRGm/B5RDLl0eoGCn+J0p1HMiHv5mvRLlOppE3p2Gl4uT1iJnUlFX5btxml618CN04azdrNeQ2CoY6eqZH1nm7QhbyJAs3YeazxoAODu+TGkIqHsa1IjIumb9LkHZZShBp0OqLAlBG0n8Db4qhXji/7+ex0oTKTxN/Qm/BmO4lSWgLaE37LtDHVyiQuvwQkNpGLaDdHN7jZas88MFf0PzygNqgbIAKUgT7zEXBzuI64tmIVxxpypZJHdswuRgdc0mOcvjbJ1SBFGpovqNF/zRjHk1QrfPnn7hvYcNCSoLrPhMT/UAAAA=';
  const format=new Intl.NumberFormat('es-DO');
  const dates=new Intl.DateTimeFormat('es-DO',{dateStyle:'medium',timeZone:'UTC'});
  const style=document.createElement('style');
  style.textContent=`
    :root{--dfc-violet-card:url("${artwork}")}
    html body #dfcDiamondFlashcardHome,html body #dfcDiamondFlashcardPanel .dfc-diamond-flashcard{box-sizing:border-box;background:#281b67 var(--dfc-violet-card) center/100% 100% no-repeat!important;color:#fff;border:1px solid #bfadff;border-radius:9px;text-align:center;text-shadow:0 1px 4px #0c0839;cursor:pointer}
    #dfcDiamondFlashcardHome{position:fixed;z-index:2147482999;aspect-ratio:2.54;animation:dfcLabGiftBounce018 3s ease-in-out infinite;padding:0 2px 3px;display:grid;align-items:end;font:800 clamp(7px,1.15vmin,11px)/1 system-ui}
    #dfcDiamondFlashcardHome .dfc-diamond-count{position:absolute;top:-5px;right:-5px;min-width:17px;padding:3px;border:1px solid #eee6ff;border-radius:99px;background:#4a2692;color:#fff;font:800 10px/1 system-ui;text-align:center}
    #dfcDiamondFlashcardPanel .dfc-diamond-flashcard{position:relative;isolation:isolate;overflow:hidden}
    #dfcDiamondFlashcardPanel .dfc-diamond-flashcard > .dfc-diamond-art{display:block!important;position:absolute;inset:0;width:100%;height:100%;object-fit:fill;z-index:-1;pointer-events:none}
    #dfcDiamondFlashcardPanel .dfc-diamond-flashcard > :is(strong,span,small){position:relative;background:#170d43b8;border-radius:4px;padding:1px 4px}
    #dfcDiamondFlashcardHome[hidden],#dfc-z9-floating{display:none!important}
    #dfcDiamondFlashcardPanel #dfc-z9-modal{position:static;inset:auto;padding:0;background:transparent}
    #dfcDiamondFlashcardPanel #dfc-z9-modal .dfc-z9-sheet{width:100%;max-height:none}
    #dfcDiamondFlashcardPanel[data-tools] > :not(#dfc-z9-modal){display:none!important}
    #dfcDiamondFlashcardPanel[data-arrival] .dfc-diamond-actions{display:none}
    #dfcDiamondFlashcardPanel .dfc-diamond-actions{display:flex;flex-wrap:wrap;gap:8px;margin:8px 0}
    #dfcDiamondFlashcardPanel{width:min(90vw,580px);max-height:calc(100dvh - 24px);box-sizing:border-box;overflow-y:auto;overscroll-behavior-y:contain;touch-action:pan-y;-webkit-overflow-scrolling:touch;border:1px solid #aa94ee;border-radius:14px;background:#161333;color:#fff;padding:12px}
    #dfcDiamondFlashcardPanel::backdrop{background:#09051add}
    #dfcDiamondFlashcardPanel[data-arrival]{width:min(96vw,760px);padding:16px}
    #dfcDiamondFlashcardPanel header{display:flex;justify-content:space-between;align-items:center;gap:10px}
    #dfcDiamondFlashcardPanel .dfc-diamond-cards{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,185px),1fr));gap:10px}
    #dfcDiamondFlashcardPanel .dfc-diamond-flashcard{display:flex;flex-direction:column;justify-content:flex-end;align-items:center;gap:3px;min-height:106px;padding:5px;width:100%;aspect-ratio:2.54;font:700 clamp(10px,2vmin,16px)/1.15 system-ui}
    #dfcDiamondFlashcardPanel[data-arrival] .dfc-diamond-flashcard{min-height:150px;max-height:65dvh;font-size:clamp(12px,2.9vmin,20px)}
    #dfcDiamondFlashcardPanel .dfc39-diamond-opened{background:linear-gradient(150deg,#170e39,#32205e);border:1px solid #b59ae8;border-radius:12px;padding:8px;text-align:center;color:#eee5ff;min-width:0;overflow-wrap:anywhere}
    #dfcDiamondFlashcardPanel .dfc39-diamond-opened svg{display:block;width:100%;height:auto;max-height:110px}
    #dfcDiamondFlashcardPanel .dfc39-diamond-opened strong,#dfcDiamondFlashcardPanel .dfc39-diamond-opened small{display:block}
    @media(prefers-reduced-motion:reduce){#dfcDiamondFlashcardHome{animation:none}}
  `;
  document.head.append(style);
  const button=document.createElement('button');
  button.id='dfcDiamondFlashcardHome';
  button.className='dfc-diamond-flashcard';
  button.type='button';
  button.hidden=true;
  button.setAttribute('aria-label','Cofres de diamantes');
  const badge=document.createElement('span');
  badge.className='dfc-diamond-count';
  badge.textContent='0';
  button.append(badge);
  function showCount(value){
    const count=Math.max(0,Number(value)||0);
    badge.textContent=format.format(count);
    button.setAttribute('aria-label','Cofres de diamantes, '+count+' pendientes');
  }
  home.append(button);
  const dialog=document.createElement('dialog');
  dialog.id='dfcDiamondFlashcardPanel';
  dialog.addEventListener('touchmove',event=>event.stopPropagation(),{passive:true});
  dialog.innerHTML='<header><strong>Cofres de diamantes</strong><button type="button" data-close>Cerrar</button></header><nav class="dfc-diamond-actions" aria-label="Opciones de diamantes"><button type="button" data-diamond-tool="send">Enviar diamantes</button><button type="button" data-diamond-tool="history">Historial</button><button type="button" data-diamond-all hidden>Reclamar todas</button></nav><p role="status"></p><div class="dfc-diamond-cards"></div>';
  document.body.append(dialog);
  const status=dialog.querySelector('[role=status]');
  const list=dialog.querySelector('.dfc-diamond-cards');
  const all=dialog.querySelector('[data-diamond-all]');
  let busy=false,request=0,openedFor='',toolsPanel=null,toolsObserver=null;
  let cardsOwner='';
   const diamondKey=card=>card.prize_id!=null?'prize:'+card.prize_id:'daily:'+card.created_on;
  const signalDiamond=()=>document.dispatchEvent(new CustomEvent('dfc:diamondStateChanged'));
  const settledDiamond=(owner,key)=>document.dispatchEvent(new CustomEvent('dfc:reward-settled',{detail:{owner,key}}));
  async function verifyOwner(uid){
    const client=window.dfcSupabase||window.sb;
    const session=await client?.auth?.getSession?.();
    if(!uid||uid!==account()||session?.data?.session?.user?.id!==uid)throw Error('La sesión ha cambiado.');
  }
  function returnToCards(){
    toolsObserver?.disconnect();
    if(toolsPanel){
      toolsPanel.classList.remove('open');
      document.body.append(toolsPanel);
      toolsPanel=null;
    }
    delete dialog.dataset.tools;
    if(dialog.open)void refresh();
  }
  for(const control of dialog.querySelectorAll('[data-diamond-tool]')){
    control.onclick=()=>{
      const legacy=document.getElementById('dfc-z9-modal');
      const tab=legacy?.querySelector('[data-dfc-z9-tab="'+control.dataset.diamondTool+'"]');
      if(!legacy||!tab){status.textContent='Las opciones de diamantes todavía están cargando.';return;}
      toolsPanel=legacy;
      dialog.dataset.tools='';
      dialog.append(legacy);
      legacy.classList.add('open');
      tab.click();
      void window.dfcZ9Refresh?.();
      toolsObserver=new MutationObserver(()=>{
        if(!legacy.classList.contains('open'))returnToCards();
      });
      toolsObserver.observe(legacy,{attributes:true,attributeFilter:['class']});
    };
  }
  dialog.addEventListener('click',event=>{
    if(!toolsPanel||!event.target.closest?.('[data-dfc-z9-tab="cards"]'))return;
    event.stopPropagation();
    returnToCards();
  },true);
  dialog.addEventListener('close',returnToCards);
  all.onclick=async()=>{
    if(busy)return;
    busy=true;all.disabled=true;
    const uid=account();
    let total=0,count=0,message='';
    try{
      await verifyOwner(uid);
      const pending=await rpc('dfc_diamond_flashcards_pending_v1');
      if(!Array.isArray(pending))throw Error('No se pudo consultar las tarjetas.');
      for(const day of new Set(pending.map(x=>x.created_on).filter(Boolean))){
        await verifyOwner(uid);
        const result=await rpc('dfc_diamond_flashcard_claim_v1',{p_created_on:day});
        await verifyOwner(uid);
        if(result?.redeemed===true){count++;total+=Number(result.amount)||0;settledDiamond(uid,'daily:'+day);}
      }
      message=count?format.format(total)+' diamantes acreditados en tu tarro.':'No quedan tarjetas diarias pendientes en esta consulta.';
    }catch(error){message='Canje interrumpido. Se actualizará el estado del servidor. '+(error?.message||'');}
    finally{
      busy=false;all.disabled=false;
      if(uid===account()){
        void window.dfcZ9Refresh?.();await refresh();status.textContent=message;
      }
      signalDiamond();
    }
  };
  const account=()=>typeof me==='undefined'?'':me?.id||'';
  async function rpc(name,args){
    const client=window.dfcSupabase||window.sb;
    if(!client)throw Error('Sin conexión');
    const {data,error}=await client.rpc(name,args);
    if(error)throw error;
    return data;
  }
  function place(){
    const rect=flashcoin.getBoundingClientRect();
    button.hidden=flashcoin.hidden||!rect.width||!account()||home.classList.contains('hidden');
    if(button.hidden)return;
    button.style.width=rect.width+'px';
    button.style.height=rect.height+'px';
    button.style.left=(rect.right+6+rect.width<=innerWidth?rect.right+6:Math.max(4,rect.left-rect.width-6))+'px';
    const flashTop=getComputedStyle(flashcoin).top;
    button.style.top=flashTop==='auto'?rect.top+'px':flashTop;
    const original=flashcoin.getAnimations?.().find(animation=>animation.animationName==='dfcLabGiftBounce018');
    const copy=button.getAnimations?.().find(animation=>animation.animationName==='dfcLabGiftBounce018');
    if(original&&copy&&typeof original.startTime==='number'&&copy.startTime!==original.startTime+480)copy.startTime=original.startTime+480;
  }
  function draw(card,action){
    const element=document.createElement('button');
    element.type='button';element.dataset.dfcDiamondKey=diamondKey(card);
    const source=String(card.origin||'').trim();
    const room=source.match(/^Premio\s*·\s*(.+)$/i)?.[1];
    const daily=/recompensa diaria/i.test(source);
    dfcRewardPackage.receipt(element,'diamonds',format.format(card.amount)+' diamantes',
      room||(daily?'Dominó Flash Coin':source||'Sin registrar'),
      daily?'Recompensa diaria':card.prize_id?(card.origin==='Tienda de la copa'?'Canje de puntos':/^Premio (?:extra )?de torneo\s*·/i.test(source)?'Premio de torneo':'Premio de partida'):'Sin registrar',
      [card.created_on&&Number.isFinite(Date.parse(card.created_on))?'Recibido: '+dates.format(new Date(card.created_on)):'Emisión: no informada',
       card.expires_at===null?'Sin vencimiento':card.expires_at&&Number.isFinite(Date.parse(card.expires_at))?'Caducidad: '+dates.format(new Date(card.expires_at)):'Caducidad: no informada']);
    element.onclick=()=>action(element,card);
    return element;
  }
  async function refresh(announce=false,silent=false){
    if(announce&&(document.hidden||dialog.open||document.getElementById('dfcZ32GiftFullScreen')||document.getElementById('dominoTablePanel')?.classList.contains('active')))return;
    const id=++request;
    const uid=account();
    if(!uid)return;
    if(cardsOwner!==uid){cardsOwner=uid;list.replaceChildren();}
    if(!announce&&!silent){status.textContent='Consultando cofres…';}
    try{
      const [daily,prizes,wallet]=await Promise.all([
        rpc('dfc_diamond_flashcards_pending_v1'),
        rpc('dfc_z37_diamond_prizes_pending'),
        rpc('dfc_z9_status').catch(()=>null)
      ]);
      if(id!==request||uid!==account())return;
      const cards=[...daily,...prizes];
      showCount((wallet?.cards_pending??daily.length)+prizes.length);
      if(announce){
        if(silent)return;
        const card=cards.at(-1);
        if(!card||dialog.open||document.getElementById('dfcZ32GiftFullScreen'))return;
        const key='dfc-diamond-arrival:'+uid;
        const noticeId=card.prize_id||card.created_on;
        try{if(localStorage.getItem(key)===noticeId)return;localStorage.setItem(key,noticeId)}catch{}
        dialog.dataset.arrival='';
        status.textContent='Toca el cofre para guardarlo.';
        list.replaceChildren(draw(card,()=>dialog.close()));
        dialog.showModal();
        return;
      }
      if(!dialog.open||dialog.hasAttribute('data-arrival')||dialog.hasAttribute('data-tools'))return;
      const pendingCards=[...new Map(cards.map(card=>[diamondKey(card),card])).values()];
      list.replaceChildren(...pendingCards.map(card=>draw(card,claim)));
      all.hidden=daily.length<2;
      all.textContent=Number(wallet?.cards_pending)>daily.length?'Reclamar diarias disponibles':prizes.length?'Reclamar todas las diarias':'Reclamar todas';
      status.textContent=pendingCards.length?'Toca un cofre para reclamar sus diamantes.':'No tienes cofres de diamantes pendientes.';
    }catch(e){if(id===request&&!announce)status.textContent=e.message}
  }
  async function claim(element,card){
    if(busy)return;
    busy=true;element.disabled=true;
    const uid=account();
    const r=element.getBoundingClientRect();
    const jar=document.querySelector('#dfc-z9-home .dfc-z9-jar')?.getBoundingClientRect();
    try{
      await verifyOwner(uid);
      const result=card.prize_id?await rpc('dfc_z37_diamond_prize_redeem',{p_prize_id:card.prize_id}):
        await rpc('dfc_diamond_flashcard_claim_v1',{p_created_on:card.created_on});
      await verifyOwner(uid);
      if(result?.redeemed===true){
        settledDiamond(uid,card.prize_id?'prize:'+card.prize_id:'daily:'+card.created_on);
        if(jar&&!matchMedia('(prefers-reduced-motion: reduce)').matches){
          const layer=document.createElement('div');
          layer.style.cssText='position:fixed;inset:0;pointer-events:none;z-index:2147483647';
          dialog.append(layer);
          for(let index=0;index<12;index++){
            const gem=document.createElement('span');
            const x=r.left+r.width/2,y=r.top+r.height/2;
            const angle=index*Math.PI/6;
            gem.textContent='💎';
            gem.style.cssText='position:absolute;left:'+x+'px;top:'+y+'px';
            layer.append(gem);
            gem.animate([
              {transform:'translate(0,0)'},
              {transform:'translate('+Math.cos(angle)*80+'px,'+Math.sin(angle)*65+'px)'},
              {transform:'translate('+(jar.left+jar.width/2-x)+'px,'+(jar.top+jar.height/2-y)+'px) scale(.3)',opacity:0}
            ],{duration:730});
          }
          setTimeout(()=>layer.remove(),760);
        }
        window.dfcZ32Audio?.play('flashcoin');
        void window.dfcZ9Refresh?.();
      }
      if(result?.redeemed===true||result?.redeemed===false)element.remove();
      await refresh();
      status.textContent=result.redeemed?'Diamantes acreditados en tu tarro.':'Este cofre ya fue reclamado.';
    }catch(e){
      if(uid===account()){await refresh();status.textContent='No se pudo confirmar el canje. Consulta el estado actualizado. '+(e?.message||'');}
    }
    finally{busy=false;element.disabled=false;signalDiamond();}
  }
  button.onclick=()=>{
    delete dialog.dataset.arrival;
    if(!dialog.open)dialog.showModal();
    void refresh();
  };
  dialog.querySelector('[data-close]').onclick=()=>dialog.close();
  function update(){
    place();
    const uid=account();
    if(uid&&!home.classList.contains('hidden')&&openedFor!==uid){openedFor=uid;void refresh(true);}
    if(!uid){openedFor='';request++;showCount(0);if(dialog.open)dialog.close();}
  }
  new MutationObserver(update).observe(flashcoin,{attributes:true,attributeFilter:['hidden','style']});
  new MutationObserver(update).observe(home,{attributes:true,attributeFilter:['class']});
  addEventListener('resize',place);
  function syncDiamond(){
    if(!account()||document.hidden||busy)return;
    if(dialog.open&&!dialog.hasAttribute('data-arrival')&&!dialog.hasAttribute('data-tools'))void refresh(false,true);
    else if(!dialog.open)void refresh(true,true);
  }
  const removeSettledDiamond=event=>{
     const {owner,key}=event.detail||{};
     if(!owner||String(owner)!==String(account())||!key||!/^(daily|prize):/.test(key))return;
     for(const card of list.querySelectorAll('button[data-dfc-diamond-key]'))if(card.dataset.dfcDiamondKey===key)card.remove();
     if(!busy)syncDiamond();
   };
   document.addEventListener('dfc:reward-settled',removeSettledDiamond);
   document.addEventListener('dfc:reward-remote-settled',removeSettledDiamond);
   document.addEventListener('dfc:diamondStateChanged',syncDiamond);
  document.addEventListener('visibilitychange',()=>{if(!document.hidden){update();syncDiamond();}});
  window.addEventListener('online',syncDiamond);
  setInterval(()=>{
    if(home.classList.contains('hidden')||!account()||document.hidden||busy)return;
    if(dialog.open)syncDiamond();else void refresh(true);
  },20000);
  update();
})();

/* Tipografía integrada en el arte de ambas tarjetas. */
(function () {
 const style=document.createElement('style');
 style.textContent=`
  #dfcDiamondFlashcardPanel button.dfc-diamond-flashcard {gap:2px;padding:5px 8px}
  #dfcDiamondFlashcardPanel button.dfc-diamond-flashcard > :is(strong,span,small) {
   background:none;color:#f0e5ff;line-height:1.13;text-shadow:0 1px 2px #1b104d,0 0 6px #180f41;
   padding:0 3px;letter-spacing:.015em
  }
  #dfcDiamondFlashcardPanel button.dfc-diamond-flashcard > strong {
   color:#f6eaff;font-size:1.14em;font-weight:850;font-variant-numeric:tabular-nums;letter-spacing:.025em
  }
  #dfcDiamondFlashcardPanel button.dfc-diamond-flashcard > span {font-size:.84em;font-weight:650}
  #dfcDiamondFlashcardPanel button.dfc-diamond-flashcard > small {font-size:.76em;color:#e1d4ff}
  #dfcLabGiftUser008 .dfc-z31-gift-choice .dfc-z32-card-date,
  #dfcZ32GiftFullScreen .dfc-z32-native-announcement .dfc-z32-card-date {
   background:none;color:#dbf0ff;padding:1px 4px;
   font-size:clamp(9px,1.55vmin,12px);text-shadow:0 1px 3px #001225
  }
  #dfcLabGiftUser008 .dfc-z31-gift-choice .dfc-z32-card-amount,
  #dfcZ32GiftFullScreen .dfc-z32-native-announcement .dfc-z32-card-amount {
   color:#ecfaff;font-size:clamp(13px,2.8vmin,22px);font-weight:850;
   letter-spacing:.025em;font-variant-numeric:tabular-nums;text-shadow:0 1px 2px #001728,0 0 6px #08244e
  }
  #dfcLabGiftUser008 .dfc-z31-gift-choice .dfc-gift-origin,
  #dfcZ32GiftFullScreen .dfc-z32-native-announcement .dfc-gift-origin {
   background:none;color:#daeeff;font-weight:700;text-shadow:0 1px 3px #001225
  }
 `;
 document.head.append(style);
})();

/* Importe visible en las facetas de la tarjeta de diamantes. */
(function () {
 const style=document.createElement('style');
 style.textContent=`
  #dfcDiamondFlashcardPanel button.dfc-diamond-flashcard {container-type:inline-size}
  #dfcDiamondFlashcardPanel button.dfc-diamond-flashcard > strong {
   position:absolute;inset:30% auto auto 50%;transform:translate(-50%,-50%);
   max-width:35%;padding:0;white-space:nowrap;
   color:#fff;font-size:clamp(24px,13cqi,76px);font-weight:900;line-height:1;
   letter-spacing:-.055em;-webkit-text-stroke:1px #432363;
   text-shadow:0 2px 1px #281052,0 0 6px #371b6d,0 0 10px #6b46ac
  }
  #dfcDiamondFlashcardPanel button.dfc-diamond-flashcard > span {
   color:#f0e5ff;font-size:clamp(12px,6.2cqi,34px);font-weight:850;line-height:1.05
  }
  #dfcDiamondFlashcardPanel button.dfc-diamond-flashcard > small {
   color:#ebdfff;font-size:clamp(9px,3.9cqi,16px);line-height:1.15;max-width:94%
  }
 `;
 document.head.append(style);
})();


/* Marcador y cierre de mano de las mesas por puntos. */
(function(){
 'use strict';
 const panel=document.getElementById('dominoTablePanel');
 const stage=document.getElementById('dominoStage');
 const controls=stage?.querySelector('.domino-live-top-controls');
 if(!panel||!controls)return;
 const style=document.createElement('style');
 style.textContent=`
 #dfcPointsScore,:is(#dfcPointsResult,#dfcStandardResult) {color:#fff;background:#101f3af5;border:1px solid #dabf70;border-radius:9px;font:700 clamp(10px,2vmin,15px)/1.22 system-ui}
 #dfcPointsScore {display:grid;gap:2px;padding:4px 7px;max-width:min(42vw,270px);white-space:nowrap;overflow:hidden;text-overflow:ellipsis;font-variant-numeric:tabular-nums}
 #dominoStage .domino-inside-pot[data-dfc-points-pot] > :not(#dfcPointsPots){display:none!important}
 #dfcPointsPots{display:grid;gap:3px;white-space:nowrap;font-variant-numeric:tabular-nums}
 #dfcPointsPots[hidden]{display:none}
 #dominoTablePanel[data-dfc-points-playing] #dominoSurrenderBtn,
 body:has(#dominoTablePanel.active[data-dfc-points-playing]) #dominoExitBtn,
 #dominoTablePanel[data-dfc-points-replay] #dominoSurrenderBtn,
 body:has(#dominoTablePanel.active[data-dfc-points-replay]) #dominoExitBtn{display:none!important}
 #dominoBuyinPanel .domino-buyin-card,#dominoTablePanel .dfc012j-dialog,#dominoTablePanel #dfc012z8-end-dialog .dfc012z8-card,#dfc012q-consent .dfc012q-confirm-card{
   color:#eaf7ff!important;background:linear-gradient(155deg,#092c46,#031624 72%)!important;
   border:2px solid #16bfff!important;border-radius:clamp(13px,2.6vmin,22px)!important;
   box-shadow:0 0 19px #079fe867,inset 0 0 20px #0476b734,0 12px 42px #01121dbb!important;
   max-height:90dvh;overflow:auto
 }
 #dominoBuyinPanel .domino-buyin-card h2,#dominoTablePanel .dfc012j-dialog h3{color:#eaf7ff!important;border-inline-start:4px solid #00c9f2;padding-inline-start:.45em}
 #dominoBuyinPanel #dominoBuyinValue,#dominoTablePanel .dfc012j-dialog strong{color:#ffd36c!important}
 #dominoTablePanel #dfc012z8-end-dialog.dfc012z8-open{
   inset:auto 8px 8px auto!important;padding:0;background:none;backdrop-filter:none;
 }
 #dominoTablePanel #dfc012z8-end-dialog .dfc012z8-card{width:auto;max-width:min(42vw,300px);padding:6px 8px}
 #dominoTablePanel #dfc012z8-end-dialog p,#dominoTablePanel #dfc012z8-end-dialog h2{display:none}
 #dominoTablePanel #dfc012z8-seconds{font-size:clamp(13px,2.5vmin,20px)}
 #dominoTablePanel #dfc012z8-end-dialog button{min-height:28px;font-size:clamp(9px,2vmin,13px);padding:4px 7px}
 #dominoSeats .dfc-seat-points{display:inline-grid;place-items:center;vertical-align:middle;margin-inline-start:.35em;min-width:2.9em;aspect-ratio:1;border-radius:50%;box-sizing:border-box;padding:.2em;color:#fff;border:1px solid #bc9ee7;background:linear-gradient(180deg,#7358a2,#50377f 45%,#2d224e 51%,#392d62);box-shadow:inset 0 1px 4px #fff5,0 2px 6px #160d2b99;font:800 clamp(9px,1.7vmin,14px)/1 system-ui;font-variant-numeric:tabular-nums}
 #dominoSeats .domino-seat.empty .dfc-seat-points{display:none}
 #dfcPointsReplay,#dfcPointsTopup{position:absolute;inset:50% auto auto 50%;transform:translate(-50%,-50%);z-index:182;width:min(94%,780px);max-height:95%;overflow:auto;box-sizing:border-box;display:grid;gap:clamp(3px,1.5vmin,12px);padding:clamp(6px,2vmin,18px);text-align:center;background:radial-gradient(ellipse at 50% 0,#103d72,#06152d 65%);color:#edf8ff;border:2px solid #1bd5ff;border-radius:clamp(10px,3vmin,22px);box-shadow:0 0 22px #0bb7ee66,0 10px 30px #000a;font:700 clamp(11px,2.81vmin,19px)/1.2 system-ui}
 #dfcPointsTopup{width:min(68%,650px);gap:clamp(4px,1.6vmin,12px);box-shadow:0 0 0 100vmax #020a1980,0 0 20px #17d3ff80,inset 0 0 24px #16518e45}
 #dfcPointsReplay h2,#dfcPointsTopup h2{margin:0;color:#ffdc7a;font-size:clamp(19px,6.48vmin,41px);line-height:1.05}
 #dfcPointsTopup h2{padding-block:3px;font-size:clamp(18px,6.05vmin,37px);text-shadow:0 2px 8px #96611c86}
 #dfcPointsTopup .dfc-topup-balances{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));margin:0;padding-block:5px;border-block:1px solid #1ca3cf8c}
 #dfcPointsTopup .dfc-topup-balances div+div{border-inline-start:1px solid #1ca3cf}
 #dfcPointsTopup .dfc-topup-balances dd,#dfcPointsTopup .dfc-topup-projection dd{margin:2px 0 0;color:#ffdd78;font-size:clamp(16px,4.75vmin,31px);font-variant-numeric:tabular-nums}
 #dfcPointsTopup .dfc-funding-strip{width:min(90%,440px);margin-inline:auto;border-color:#55e4ff;box-shadow:0 0 10px #17d3ff62}
 #dfcPointsTopup .dfc-funding-strip button,#dfcPointsTopup .dfc-funding-strip output{font-size:clamp(15px,4.97vmin,30px)}
 #dfcPointsTopup .dfc-topup-projection{display:flex;align-items:center;justify-content:center;flex-wrap:wrap;gap:3px 12px;margin:0;padding-block:3px;border-block:1px solid #1ca3cf8c}
 #dfcPointsTopup .dfc-topup-projection dd{margin:0}
 #dfcPointsTopup [role=status]:empty{display:none}
 #dfcPointsTopup button:focus-visible{outline:2px solid #e9f8ff;outline-offset:-3px}
 @media(orientation:portrait){#dfcPointsTopup{width:min(92%,520px)}}
 .dfc-funding-grid{display:grid;grid-template-columns:1fr 1fr;gap:clamp(5px,2vmin,16px);align-items:center}
 .dfc-funding-ledger{display:grid;gap:3px;margin:0}
 .dfc-funding-ledger div{display:flex;justify-content:space-between;align-items:center;gap:5px;padding:3px 5px;text-align:left;border-bottom:1px solid #4b9ac773}
 .dfc-funding-ledger dd{margin:0;white-space:nowrap;color:#ffdc7a}
 .dfc-funding-ledger .dfc-funding-total{border-radius:6px;background:linear-gradient(#ffe5a4,#e9aa28);color:#102339}
 .dfc-funding-ledger .dfc-funding-total dd{color:inherit}
 .dfc-funding-right{min-width:0;display:grid;gap:4px;align-content:center;border-inline-start:1px solid #23abd2;padding-inline-start:clamp(4px,1.6vmin,16px)}
 .dfc-funding-strip{display:grid;grid-template-columns:1fr 2fr 1fr;align-items:center;border:1px solid #32d9ff;border-radius:9px;overflow:hidden;background:#08274a;color:#ffe080}
 .dfc-funding-strip output{white-space:nowrap;font-variant-numeric:tabular-nums}
 .dfc-funding-strip button{min-height:32px;border:0;background:#124875;color:#effaff;font:inherit;cursor:pointer}
 .dfc-funding-strip button:disabled{opacity:.48}
 .dfc-funding-note{color:#c1deef;font-size:.85em}
 .dfc-funding-warning{color:#ffe080;font-size:.95em}
 .dfc-funding-actions{display:grid;grid-template-columns:2fr 1fr;gap:6px}
 #dfcPointsReplay progress{appearance:none;width:100%;height:7px;border:0;border-radius:10px;overflow:hidden;background:#244364;color:#10d8f3}
 #dfcPointsReplay progress::-webkit-progress-bar{background:#244364}
 #dfcPointsReplay progress::-webkit-progress-value{background:#10d8f3}
 #dfcPointsReplay progress::-moz-progress-bar{background:#10d8f3}
 #dfcPointsAddBalance{border:1px solid #71d7ff;border-radius:9px;padding:4px 7px;background:#092c50;color:#f1faff;font:700 clamp(9px,1.9vmin,13px) system-ui;cursor:pointer}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-panel-close,#dfcPointsReplay .dfc-panel-close,#dfcPointsTopup .dfc-panel-close{min-height:32px;padding:4px 12px;border:1px solid #71d7ff;border-radius:10px;background:linear-gradient(#1b4a74,#061f3b);box-shadow:inset 0 1px 0 #a0e4ff48;color:#f1faff;font:inherit;cursor:pointer}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-panel-close{margin:7px auto 0;display:block}
 .dfc-funding-confirm{min-height:32px;padding:4px 12px;border:1px solid #ffe6a0;border-radius:10px;background:linear-gradient(#ffe293,#e8a825);color:#142947;font:inherit;cursor:pointer}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-panel-close:focus-visible,#dfcPointsReplay button:focus-visible{outline:2px solid #e9f8ff;outline-offset:3px}
 #dfcPointsReplay [hidden],#dfcPointsReplay[hidden],#dfcPointsTopup[hidden],#dfcPointsAddBalance[hidden],#dfcPointsScore[hidden],:is(#dfcPointsResult,#dfcStandardResult)[hidden]{display:none!important}
 @media(max-width:480px) and (orientation:portrait){.dfc-funding-grid{grid-template-columns:1fr}.dfc-funding-right{border-inline-start:0;padding-inline-start:0}}
 :is(#dfcPointsResult,#dfcStandardResult) {position:absolute;inset:12% auto auto 50%;transform:translateX(-50%);width:min(84%,570px);max-height:76%;box-sizing:border-box;overflow:auto;z-index:180;padding:10px;text-align:center;box-shadow:0 8px 25px #0009}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-points-prize{display:block;position:relative;container-type:inline-size;width:min(100%,260px);aspect-ratio:3/2;margin:10px auto 4px;padding:0;border:0;border-radius:14px;background:var(--dfc-official-fc-card) center/contain no-repeat;filter:drop-shadow(0 5px 16px #1187f9a8);cursor:pointer}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-points-prize:disabled{opacity:1;cursor:default}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-points-prize-amount{position:absolute;box-sizing:border-box;left:25%;right:13%;top:48%;height:31%;display:grid;place-items:center;border:2px solid #00e6ff;border-radius:13px;background:radial-gradient(ellipse at 50% 20%,#006acb 0%,#001956 70%);box-shadow:0 0 20px #00d2fa;color:#ffd65d;white-space:nowrap;font-weight:1000;font-size:clamp(13px,10.8cqi,28px);text-shadow:1px 3px 2px #714300,0 0 10px #f6b843}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-points-prize-status{display:block;color:#c3f0ff;text-align:center}
 :is(#dfcPointsResult,#dfcStandardResult) p{margin:4px 0}
 :is(#dfcPointsResult,#dfcStandardResult) h2{font-size:1.4em;margin:4px 0 7px}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-points-tiles {display:flex;flex-wrap:wrap;justify-content:center;gap:4px}
 #dominoTablePanel.active[data-dfc-points-mode] #dominoStage :is(#mf196TranqueOverlay,#dfc012m-tranque-near,#dfc011v-layer,#dfc012j-tranque-coins,#dfc011-last,#mf110WinnerOverlay,#dominoVictory){display:none!important;visibility:hidden!important}
 :is(#dfcPointsResult,#dfcStandardResult)[data-hand-result]{inset:50% auto auto 50%;transform:translate(-50%,-50%);width:min(74%,980px);max-height:87%;padding:clamp(9px,2.3vmin,23px) clamp(12px,3.1vmin,30px);border:2px solid #16bfff;border-radius:clamp(13px,2.6vmin,22px);background:linear-gradient(155deg,#092c46,#031624 72%);box-shadow:0 0 19px #079fe867,inset 0 0 20px #0476b734,0 12px 42px #01121dbb;font-size:clamp(11px,2.54vmin,21px);z-index:181}
 :is(#dfcPointsResult,#dfcStandardResult)[data-hand-result] h2{font-size:clamp(19px,6.16vmin,48px);line-height:1.05;text-align:left;margin:0 0 clamp(6px,1.6vmin,13px);padding-inline-start:.45em;border-inline-start:.2em solid #00c9f2}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-hand-result-summary{display:grid;grid-template-columns:1.24fr 1.05fr .75fr;align-items:center;padding:clamp(4px,1.6vmin,14px) 0;min-width:0;border-top:1px solid #4b9ac746}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-hand-result-summary>div{min-width:0;padding:0 clamp(4px,1.5vmin,14px)}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-hand-result-summary>div:first-child{text-align:left;padding-inline-start:0}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-hand-result-summary>div+div{border-inline-start:1px solid #4b9ac77a}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-hand-result-summary small{display:block;color:#b8d3e6;font-size:clamp(10px,2.59vmin,22px)}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-hand-result-summary strong{display:block;margin-top:2px;font-size:clamp(14px,4.64vmin,42px);line-height:1.15;overflow-wrap:anywhere}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-hand-result-summary .dfc-hand-result-gain strong{color:#ffd36c;white-space:nowrap;font-size:clamp(14px,5.51vmin,49px);text-shadow:0 2px 8px #8b451252}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-hand-result-summary .dfc-hand-result-score strong{font-size:clamp(14px,3.89vmin,35px);font-variant-numeric:tabular-nums}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-hand-result-badge{display:inline-block;color:#ffe086;border:1px solid #eab854;border-radius:12px;padding:.1em .45em;font-size:.78em;vertical-align:middle;white-space:nowrap}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-hand-result-tally{font-variant-numeric:tabular-nums;color:#bad3e6}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-hand-result-details .dfc-hand-result-player-score{color:#fff;font-variant-numeric:tabular-nums}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-hand-result-details [data-winner] .dfc-hand-result-player-score{color:#ffe086}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-hand-result-progress{appearance:none;display:block;width:100%;height:clamp(5px,1.35vmin,11px);margin:2px 0 0;overflow:hidden;border:0;border-radius:999px;background:#22394e;color:#00d2e9}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-hand-result-progress::-webkit-progress-bar{background:#22394e}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-hand-result-progress::-webkit-progress-value{background:linear-gradient(90deg,#05b9fb,#00ddec);border-radius:999px}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-hand-result-progress::-moz-progress-bar{background:#00cbee;border-radius:999px}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-hand-result-details{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,86px),1fr));gap:5px;margin-top:clamp(7px,2vmin,16px);padding-top:clamp(6px,1.8vmin,15px);border-top:1px solid #4b9ac77a}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-hand-result-details>div{min-width:0;padding:0 4px}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-hand-result-details>div+div{border-inline-start:1px solid #4b9ac756}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-hand-result-details p{margin:0 0 2px;overflow-wrap:anywhere;color:#bad3e6}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-hand-result-details strong{color:#fff}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-hand-result-details .dfc-points-tiles{margin-top:clamp(5px,1.3vmin,12px)}
 #dominoTablePanel :is(#dfcPointsResult,#dfcStandardResult) .dfc-hand-result-tile.hand-piece{border-radius:6px!important;background:#f8f5ec!important;border:1px solid #aec3d9!important;box-shadow:0 4px 8px #0009!important;opacity:1!important;filter:none!important;pointer-events:none}
 :is(#dfcPointsResult,#dfcStandardResult)[data-match-victory]{inset:50% auto auto 50%;transform:translate(-50%,-50%);width:min(92%,980px);max-height:90%;padding:clamp(10px,3vmin,28px);border:2px solid #16bfff;border-radius:20px;background:radial-gradient(ellipse at 90% 12%,#11417d,#06152d 68%);}
 :is(#dfcPointsResult,#dfcStandardResult)[data-match-victory] h2{color:#ffda78;font-size:clamp(22px,6.48vmin,54px);margin:0;line-height:1.05}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-victory-winner{font-size:clamp(17px,4.54vmin,36px);color:#eef7ff;overflow-wrap:anywhere}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-victory-trophy{display:block;margin:0 auto 4px;font-size:clamp(27px,8.64vmin,64px);line-height:1.1;animation:dfc-victory-bounce .7s ease-out both}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-victory-grid,:is(#dfcPointsResult,#dfcStandardResult) .dfc-victory-standings,:is(#dfcPointsResult,#dfcStandardResult) .dfc-victory-continue{position:relative;z-index:1}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-victory-standings{margin:8px 0;font-size:clamp(13px,3.24vmin,22px)}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-victory-standings h3{margin:2px 0 6px}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-victory-standings ol{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,215px),1fr));gap:6px;list-style:none;margin:0;padding:0;text-align:left}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-victory-standings li{display:flex;align-items:center;gap:7px;padding:5px 8px;border:1px solid #2876a0;border-radius:10px;background:#0b2544;color:#fff}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-victory-standings li[data-champion]{border-color:#e7b950;color:#ffe69a}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-victory-avatar{display:grid;place-items:center;flex:0 0 auto;width:clamp(26px,7vmin,50px);aspect-ratio:1;border-radius:50%;overflow:hidden;background:#205783;color:white}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-winner-identity{display:flex;align-items:center;justify-content:center;gap:8px;min-width:0}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-hand-result-summary .dfc-winner-identity{justify-content:flex-start}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-victory-avatar img{width:100%;height:100%;object-fit:cover}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-victory-place{white-space:nowrap;color:#ffdf81;font-weight:800}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-victory-player{flex:1;min-width:0;overflow-wrap:anywhere}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-victory-player small{display:block;color:#cae9fd}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-victory-continue{display:block;margin:8px auto 0;min-height:36px;padding:5px 26px;font-size:clamp(14px,3.67vmin,23px)}
 .dfc-victory-confetti,.dfc-victory-confetti span,.dfc-victory-flying-coin{pointer-events:none}
 .dfc-victory-confetti{position:absolute;inset:0;overflow:hidden}
 .dfc-victory-confetti span{position:absolute;top:6%;width:6px;height:9px;border-radius:1px}
 .dfc-victory-flying-coin{position:fixed;z-index:2147483000;font-size:21px;color:#ffda74;filter:drop-shadow(0 0 5px #ffad35)}
 @keyframes dfc-victory-bounce{0%,78%,100%{transform:translateY(0)} 48%{transform:translateY(-9px) rotate(-5deg)}}
 @media(prefers-reduced-motion:reduce){:is(#dfcPointsResult,#dfcStandardResult) .dfc-victory-trophy{animation:none}}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-victory-grid{display:grid;grid-template-columns:1.4fr 1fr;align-items:center;gap:clamp(6px,2vmin,18px);margin:8px 0}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-victory-facts{display:grid;grid-template-columns:1fr auto;align-items:center;gap:8px;padding:8px;border:1px solid #17a8da;border-radius:12px}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-victory-stats{min-width:0;margin:0}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-victory-stat{display:flex;justify-content:space-between;align-items:center;gap:6px;padding:5px 0;text-align:left}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-victory-stat+.dfc-victory-stat{border-top:1px solid #4b9ac746}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-victory-stat dd{margin:0;color:#ffdb7c;text-align:right;white-space:nowrap}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-victory-facts .dfc-points-tiles{margin-top:5px}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-victory-facts:not(:has(.dfc-points-tiles)){grid-template-columns:1fr}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-victory-grid:not(:has(.dfc-victory-prize)){grid-template-columns:1fr}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-victory-prize{min-width:0}
 :is(#dfcPointsResult,#dfcStandardResult) .dfc-victory-prize .dfc-points-prize{width:min(100%,clamp(105px,40vmin,260px));margin:0 auto 4px}
 @media(max-height:480px){:is(#dfcPointsResult,#dfcStandardResult)[data-hand-result]{width:min(82%,980px)}}
 @media(max-width:440px) and (orientation:portrait){:is(#dfcPointsResult,#dfcStandardResult)[data-hand-result]{width:94%} :is(#dfcPointsResult,#dfcStandardResult) .dfc-hand-result-summary{grid-template-columns:1.16fr .94fr .76fr}}
 @media(max-width:440px) and (orientation:portrait){:is(#dfcPointsResult,#dfcStandardResult) .dfc-victory-grid{grid-template-columns:1fr}}

 .dfc-point-bonus-copy{margin:4px 0;color:#ffe5a4;font-weight:700}
 #dfcRoundPassNotice{position:absolute;top:24%;left:50%;transform:translateX(-50%);z-index:24490;
   display:grid;gap:3px;text-align:center;padding:8px 16px;border:1px solid #ffdf79;border-radius:14px;
   background:#122954;color:#fff5d9;box-shadow:0 0 16px #edba5980;pointer-events:none;font:700 clamp(12px,3vmin,18px)/1.2 system-ui}
 #dfcRoundPassNotice b{color:#ffdb7c;font-size:1.25em;white-space:nowrap}
 .dfc-z40-point-ball{position:fixed;z-index:2147483646;pointer-events:none;display:grid;place-items:center;transform:translate(-50%,-50%);width:clamp(66px,15vmin,100px);aspect-ratio:1;border:3px solid #fff1a3;border-radius:50%;background:radial-gradient(circle at 32% 26%,#fff8bd,#e9af30 56%,#a96013);color:#462600;box-shadow:0 0 20px #ffce63;font:900 clamp(19px,5vmin,32px) system-ui}
 .dfc-z40-hand-tally{display:inline-grid;margin-inline-start:.3em;border-radius:999px;background:#51377d;color:#fff1ad;border:1px solid #e3c078;padding:3px 6px;font:800 clamp(10px,2vmin,14px) system-ui;white-space:nowrap}
 .dfc-point-coin {position:fixed;pointer-events:none;z-index:2147483646;color:#503100;background:radial-gradient(circle at 35% 26%,#fff5a3,#efb338 55%,#c58319);border:2px solid #ffdf79;border-radius:50%;width:25px;height:25px;display:grid;place-items:center;font:900 11px system-ui}
 `;
 document.head.append(style);
 const score=document.createElement('div');
 score.id='dfcPointsScore';score.hidden=true;score.setAttribute('aria-label','Marcador por puntos');
 stage.append(score);
 const basePot=stage.querySelector('.domino-inside-pot');
 const pots=document.createElement('div');
 pots.id='dfcPointsPots';pots.hidden=true;pots.setAttribute('aria-label','Botes de la mesa');
 const flashCoinPot=document.createElement('b');
 const diamondPot=document.createElement('b');
 pots.append(flashCoinPot,diamondPot);
 basePot?.append(pots);
 const result=document.createElement('section');
 result.id='dfcPointsResult';result.hidden=true;result.setAttribute('role','region');result.setAttribute('aria-label','Resultado de mano');
 stage.append(result);
 const standardResult=document.createElement('section');
 standardResult.id='dfcStandardResult';standardResult.hidden=true;
 standardResult.setAttribute('data-hand-result','');standardResult.setAttribute('role','region');
 standardResult.setAttribute('aria-label','Resultado de mano');
 stage.append(standardResult);
 new MutationObserver(()=>{
   if(!panel.classList.contains('active')){
     standardResult.hidden=true;
     delete standardResult.dataset.handKey;delete standardResult.dataset.pendingKey;
   }
 }).observe(panel,{attributes:true,attributeFilter:['class']});
 const replay=document.createElement('div');
 replay.id='dfcPointsReplay';replay.hidden=true;
 replay.setAttribute('role','region');replay.setAttribute('aria-label','Nuevo aporte');
 const replayTitle=document.createElement('h2');
 replayTitle.textContent='Nuevo aporte';
 const replayTable=text('div','',replay);
 replay.prepend(replayTitle);
 const replayGrid=text('div','',replay);replayGrid.className='dfc-funding-grid';
 const ledger=text('dl','',replayGrid);ledger.className='dfc-funding-ledger';
 const entryAmount=fundingRow(ledger,'Aporte de la partida');
 const extraAmount=fundingRow(ledger,'Recarga al saldo de mesa');
 const totalAmount=fundingRow(ledger,'Total a descontar',true);
 const diamondAmount=fundingRow(ledger,'Diamantes');
 const replayFunding=text('div','',replayGrid);replayFunding.className='dfc-funding-right';
 text('strong','Agregar al saldo de mesa',replayFunding);
 const replayShortage=text('span','',replayFunding);replayShortage.className='dfc-funding-warning';
 const replayStrip=fundingStrip(replayFunding,(change)=>{replayExtra+=change;replayError='';drawReplay();});
 const replayWallet=text('span','',replayFunding);replayWallet.className='dfc-funding-note';
 const replayTerms=text('div','',replay);replayTerms.className='dfc-funding-note';
 const replayText=text('div','',replay);replayText.setAttribute('role','status');
 const replayProgress=text('progress','',replay);
 replayProgress.max=10;replayProgress.setAttribute('aria-label','Tiempo para decidir');
 const actions=text('div','',replay);actions.className='dfc-funding-actions';
 const replayButton=document.createElement('button');
 replayButton.type='button';replayButton.className='dfc-funding-confirm';replayButton.textContent='Confirmar y seguir';
 const exitButton=document.createElement('button');
 exitButton.type='button';exitButton.textContent='Abandonar';exitButton.className='dfc-panel-close';
 exitButton.setAttribute('aria-label','Cerrar y salir de la revancha');
 actions.append(replayButton,exitButton);
 const replayExitNote=text('small','Al cerrar, sales de la revancha',replay);replayExitNote.className='dfc-funding-note';
 stage.append(replay);
 const addBalance=text('button','Agregar saldo de mesa',controls);
 addBalance.id='dfcPointsAddBalance';addBalance.type='button';addBalance.hidden=true;
 const topup=text('div','',stage);topup.id='dfcPointsTopup';topup.hidden=true;
 topup.setAttribute('role','region');topup.setAttribute('aria-label','Agregar saldo de mesa');
 text('h2','Agregar saldo de mesa',topup);
 const topupBalances=text('dl','',topup);topupBalances.className='dfc-topup-balances';
 const tableBalance=fundingRow(topupBalances,'Saldo de mesa');
 const personalBalance=fundingRow(topupBalances,'Saldo personal');
 text('strong','Importe a agregar',topup);
 const topupStrip=fundingStrip(topup,change=>{topupExtra+=change;topupRequest=null;topupStatus.textContent='';drawTopup();});
 const topupProjection=text('dl','',topup);topupProjection.className='dfc-topup-projection';
 text('dt','Nuevo saldo de mesa',topupProjection);
 const projectedBalance=text('dd','',topupProjection);projectedBalance.setAttribute('aria-live','polite');
 const topupStatus=text('div','',topup);topupStatus.setAttribute('role','status');
 const topupActions=text('div','',topup);topupActions.className='dfc-funding-actions';
 const topupConfirm=text('button','Agregar FlashCoin',topupActions);topupConfirm.type='button';topupConfirm.className='dfc-funding-confirm';
 const topupClose=text('button','Cerrar',topupActions);topupClose.type='button';topupClose.className='dfc-panel-close';
 let replayState=null,replayOffset=0,confirming=false,confirmedMatch='',replayError='',retryReplayAt=0;
 let replayExtra=0,topupExtra=0,topupRequest=null,topupBusy=false,topupUncertain=false;
 const step=100;
 function units(amount){return Math.round((Number(amount)||0)*1000);}
 function fc(amount){return money.format(amount/1000)+' FC';}
 function fundingRow(root,label,total=false){
   const row=text('div','',root);
   if(total)row.className='dfc-funding-total';
   text('dt',label,row);
   return text('dd','',row);
 }
 function fundingStrip(root,change){
   const strip=text('div','',root);strip.className='dfc-funding-strip';
   const minus=text('button','−',strip);minus.type='button';minus.setAttribute('aria-label','Reducir recarga');
   const value=text('output','',strip);
   const plus=text('button','+',strip);plus.type='button';plus.setAttribute('aria-label','Aumentar recarga');
   minus.onclick=()=>change(-step);
   plus.onclick=()=>change(step);
   return {minus,value,plus};
 }
 function updateFundingText(node,value){if(node.textContent!==value)node.textContent=value;}
 function drawFundingStrip(strip,amount,min,max,locked){
   updateFundingText(strip.value,fc(amount));
   strip.minus.disabled=locked||amount<=min;
   strip.plus.disabled=locked||amount>=max;
 }
 function drawReplay(){
   panel.toggleAttribute('data-dfc-points-replay',Boolean(replayState));
   if(victoryClosing||!replayState||!result.hidden||window.dfcClosingPreview?.delay(replayState.last_hand?.id)>0){replay.hidden=true;return;}
   const now=Date.now()+replayOffset;
   const deadline=Date.parse(replayState.replay_deadline);
   const opens=Date.parse(replayState.replay_opens);
   if(now<opens){replay.hidden=true;return;}
   const needsFunding=replayState.replay_funding_required===true;
   const manualChoice=replayState.victory_manual===true&&!replayState.victory_auto&&replayState.config_id!=='b3abde40-ea42-4a52-ab24-0ce93c090200';
   const choosing=manualChoice||needsFunding||now<deadline;
   if(replaySoundMatch!==replayState.match_id&&choosing&&!replayState.replay_seat_released){
     replaySoundMatch=replayState.match_id;
     playPanelSound('replay');
   }
   replay.hidden=false;
   updateFundingText(replayTitle,needsFunding?'Nuevo aporte':'Revancha');
   replay.setAttribute('aria-label',replayTitle.textContent);
   const seconds=Math.max(0,Math.ceil((deadline-now)/1000));
   const confirmed=replayState.replay_confirmed||confirmedMatch===replayState.match_id;
   const terms=replayState.replay_terms;
   const funding=replayState.my_table_funding;
   const seatReleased=replayState.replay_seat_released;
   const canConfirm=Boolean(terms&&replayState.replay_can_confirm);
   const entry=units(terms?.entry_fc);
   const minimum=units(funding?.missing_fc);
   const wallet=units(funding?.wallet_fc);
   const maximum=Math.max(0,Math.min(10000000,wallet-entry));
   const shortfall=entry+minimum-wallet;
   if(!confirmed&&!confirming)replayExtra=needsFunding?Math.max(minimum,Math.min(maximum,replayExtra)):0;
   const locked=confirming||confirmed||!choosing||!canConfirm||!funding||seatReleased;
   replayGrid.hidden=!canConfirm;
   replayFunding.hidden=!needsFunding;
   extraAmount.parentElement.hidden=!needsFunding;
   updateFundingText(replayTable,terms?terms.players+' jugadores · Meta de '+terms.target_points+' puntos':'');
   replayTerms.hidden=!canConfirm;
   if(canConfirm){
     updateFundingText(entryAmount,fc(entry));
     updateFundingText(extraAmount,fc(replayExtra));
     updateFundingText(totalAmount,fc(entry+replayExtra));
     updateFundingText(diamondAmount,format.format(terms.entry_diamonds)+' diamantes');
     updateFundingText(replayShortage,minimum>0?'Te faltan '+fc(minimum)+' de saldo de mesa':'Puedes agregar más');
     updateFundingText(replayWallet,funding?'Saldo personal disponible · '+fc(wallet):'Comprobando el saldo de mesa…');
     drawFundingStrip(replayStrip,replayExtra,minimum,maximum,locked);
     const passFee=Number(terms.pass_fee_fc)||0;
     const passPrice=passFee>0?money.format(passFee)+' FlashCoin por pase':'Pase normal';
     updateFundingText(replayTerms,(terms.scoring_mode==='individual'?'Individual':'Unido')+' · '+passPrice+' · Comisión '+format.format(terms.admin_pct)+' % FC / '+format.format(terms.diamond_admin_pct)+' % diamantes');
   }
   replayProgress.hidden=needsFunding||manualChoice;
   replayProgress.value=Math.max(0,Math.min(10,(deadline-now)/1000));
   replayButton.hidden=!canConfirm||confirmed||!choosing||seatReleased;
   exitButton.hidden=confirmed||!choosing||seatReleased;
   replayExitNote.hidden=exitButton.hidden;
   actions.hidden=replayButton.hidden&&exitButton.hidden;
   replayButton.disabled=locked||shortfall>0||replayExtra>maximum;
   exitButton.disabled=confirming;
   const status=replayError||(confirmed?'Aporte confirmado · Esperando a los demás':
     !canConfirm?(replayState.replay_closed_reason==='capacity'?'Cambió el cupo · Revancha cerrada':'Mesa desactivada · Revancha cerrada'):
     needsFunding?'':manualChoice?'Elige Confirmar o Abandonar.':seconds?seconds+' s para decidir':'Cerrando la revancha…');
   const message=funding&&shortfall>0&&!confirmed&&!replayError&&choosing
     ?[status,'Te faltan '+fc(shortfall)+' en tu saldo personal.'].filter(Boolean).join(' · '):status;
   if(replayText.textContent!==message)replayText.textContent=message;
   if(!confirmed&&!confirming&&(seatReleased||now>=opens)&&Date.now()>=retryReplayAt){
     if(seatReleased||!choosing)void chooseReplay('timeout');
   }
 }
 async function chooseReplay(choice){
   if(confirming||!replayState)return;
   const match=replayState.match_id,token=epoch,terms=replayState.replay_terms||null;
   confirming=true;replayError='';drawReplay();
   try{
     const client=window.sb||window.dfcSupabase;
     const {data,error}=await client.rpc('dfc_points_replay_choice_with_balance',{
       p_match_id:match,p_choice:choice,p_terms:terms,p_add_fc:choice==='confirm'?replayExtra/1000:0
     });
     if(error)throw error;
     if(token!==epoch)return;
     if(data?.state==='confirmed'){confirmedMatch=match;refreshAfterClose();}
     if(data?.state==='pending'){
       retryReplayAt=Date.now()+1800;
       if(choice==='exit')replayError='El asiento sigue ocupado. Toca Abandonar para volver a intentar.';
     }
     if(data?.state==='insufficient')replayError=data.message||'Saldo insuficiente para la revancha.';
     if(data?.state==='topup_required'){
       replayExtra=Math.max(replayExtra,units(data.missing_fc));
       replayError='El saldo de mesa cambió. Revisa la recarga y confirma de nuevo.';
       refreshAfterClose();
     }
     if(data?.state==='left'){
       if(Number(data.missing_fc)>0){
         replayError='Saldo insuficiente. Te faltan '+money.format(data.missing_fc)+' FlashCoin.';
         drawReplay();
         await new Promise(resolve=>setTimeout(resolve,2200));
       }
       if(token!==epoch)return;
       await leaveFinishedPoints();
     }
   }catch(error){
     if(token===epoch){replayError=error.message||'No se pudo completar la revancha.';retryReplayAt=Date.now()+2500;refreshAfterClose();}
   }finally{
     if(token===epoch){confirming=false;drawReplay();}
   }
 }
 async function leaveFinishedPoints(){
   await window.dfcLeaveConfirmedTable(Number(dominoCurrentTableId)||0);
 }
 replayButton.onclick=()=>chooseReplay('confirm');
 exitButton.onclick=()=>{if(!confirming)void chooseReplay('exit');};
 function drawTopup(){
   const funding=last?.my_table_funding;
   const available=current()===table&&last?.state==='playing'&&funding&&result.hidden&&!window.dominoSpectatorMode;
   addBalance.hidden=!available;
   if(!available){topup.hidden=true;return;}
   if(topup.hidden)return;
   const max=Math.max(0,Math.min(10000000,units(funding.wallet_fc)));
   if(!topupBusy&&!topupUncertain)topupExtra=Math.max(0,Math.min(max,topupExtra));
   const currentBalance=units(funding.table_balance);
   updateFundingText(tableBalance,fc(currentBalance));
   updateFundingText(personalBalance,fc(units(funding.wallet_fc)));
   const preview=fc(currentBalance+topupExtra);
   if(projectedBalance.textContent!==preview)projectedBalance.textContent=preview;
   drawFundingStrip(topupStrip,topupExtra,0,max,topupBusy||topupUncertain);
   topupConfirm.disabled=topupBusy||!topupExtra||(!topupUncertain&&topupExtra>max);
   updateFundingText(topupConfirm,topupUncertain?'Verificar recarga':'Agregar FlashCoin');
   topupClose.disabled=topupBusy;
 }
 function resetFunding(){
   replayExtra=0;topupExtra=0;topupRequest=null;topupBusy=false;topupUncertain=false;
   topupStatus.textContent='';topup.hidden=true;addBalance.hidden=true;
 }
 addBalance.onclick=()=>{topup.hidden=false;drawTopup();};
 topupClose.onclick=()=>{topup.hidden=true;};
 topupConfirm.onclick=async()=>{
   if(topupConfirm.disabled||topupBusy||current()!==table||last?.state!=='playing')return;
   const token=epoch, match=last.match_id;
   topupRequest??=crypto.randomUUID();
   topupBusy=true;topupStatus.textContent='Verificando recarga…';drawTopup();
   try{
     const client=window.sb||window.dfcSupabase;
     const {data,error}=await client.rpc('dfc_points_add_table_balance',{
       p_match_id:match,p_request_id:topupRequest,p_amount_fc:topupExtra/1000
     });
     if(error)throw error;
     if(!data?.ok)throw Error('El servidor no confirmó la recarga.');
     if(token!==epoch||last?.match_id!==match)return;
     topupRequest=null;topupExtra=0;topupUncertain=false;
     Object.assign(last.my_table_funding,{table_balance:data.table_balance,wallet_fc:data.wallet_fc});
     topupStatus.textContent=fc(units(data.amount_fc))+' agregados al saldo de mesa.';
     refreshAfterClose();
     if(typeof loadDominoState==='function')void loadDominoState(false,true).catch(()=>{});
   }catch(error){
     if(token!==epoch||last?.match_id!==match)return;
     const rejected=typeof error.code==='string'&&/^[A-Z0-9]{5}$/.test(error.code);
     topupUncertain=!rejected;
     if(rejected)topupRequest=null;
     topupStatus.textContent=rejected?error.message:'No pudimos confirmar la recarga. Usa «Verificar recarga» para consultar la misma solicitud.';
   }finally{
     if(token===epoch&&last?.match_id===match){topupBusy=false;drawTopup();}
   }
 };
 setInterval(()=>{
   if(document.hidden||current()!==table||!last)return;
   if(last.state==='settled')drawConclusion();
   if(replayState)drawReplay();
   const available=Boolean(last.state==='playing'&&last.my_table_funding&&result.hidden&&!window.dominoSpectatorMode);
   if(!topup.hidden||addBalance.hidden===available)drawTopup();
 },400);
 let table=0,epoch=0,pending=false,retryAfter=0,last=null;
 let shown='',observedClosure='',closureRefreshQueued=false;
 let pointFlow=null;const completedFlows=new Set();
 const shownRoundPasses=new Set();
 const panelDuration=25000;
 const resultAfterPreviewWindow=5000;
 let handResultTimer=0, victoryExitTimer=0, closeHandResult=null;
 let dismissedVictory='',replaySoundMatch='',victorySoundMatch='',victoryClosing='';
 const panelNotes={
   victory:[523,659,784,1047],
   replay:[587,784]
 };
 const format=new Intl.NumberFormat('es-DO',{maximumFractionDigits:2});
 const money=new Intl.NumberFormat('es-DO',{minimumFractionDigits:2,maximumFractionDigits:3});
 const reduce=()=>matchMedia('(prefers-reduced-motion: reduce)').matches;

 /* Información de partidas y celebración: exclusivamente presentación de datos confirmados. */
 const infoHistory=new Map();
 const infoVisits=new Map();
 const infoTTL=86400000;
 let infoAccount='';
 const serverHistory=new Map();
 let historyLoaded=false,historyLoading=false,historyError='',historyGeneration=0,lastHistoryFetch=0;
 function historyRedraw(){
   if(infoPanel.hidden)return;
   const offset=infoPanel.scrollTop,opened=new Set([...infoPanel.querySelectorAll('details[open][data-history-hand]')].map(e=>e.dataset.historyHand));drawInfo();for(const e of infoPanel.querySelectorAll('details[data-history-hand]'))e.open=opened.has(e.dataset.historyHand);infoPanel.scrollTop=offset;
 }
 async function loadHistory(){
   const account=pruneInfo();
   if(!account||historyLoading)return;
   const client=window.sb||window.dfcSupabase;
   if(!client?.rpc)return;
   const generation=++historyGeneration;
   historyLoading=true;historyError='';lastHistoryFetch=Date.now();historyRedraw();
   const collected=new Map(), collectedIds=new Set();let cursor=null;
   try{
     for(;;){
       const {data,error}=await client.rpc('dfc_domino_history_24h',{p_before_hand:cursor});
       if(generation!==historyGeneration||pruneInfo()!==account||infoPanel.hidden||document.hidden)return;
       if(error||!Array.isArray(data))throw Error(error?.message||'Respuesta de historial inválida');
       for(const hand of data){
         if(!hand?.id||!hand.table_id||collectedIds.has(String(hand.id)))continue;
         collectedIds.add(String(hand.id));
         const key=String(hand.table_id);
         if(!collected.has(key))collected.set(key,[]);
         collected.get(key).push(hand);
       }
       if(data.length<50)break;
       const next=String(data.at(-1)?.id||'');
       if(!/^\d+$/.test(next)||(cursor!==null&&BigInt(next)>=BigInt(cursor)))throw Error('No se pudo continuar el historial');
       cursor=next;
     }
     if(generation!==historyGeneration||pruneInfo()!==account)return;
     serverHistory.clear();for(const [id,hands] of collected)serverHistory.set(id,hands);
     historyLoaded=true;
     if(!infoTable||(!serverHistory.has(String(infoTable))&&!infoHistory.has(String(infoTable))))infoTable=Number(serverHistory.keys().next().value||infoHistory.keys().next().value||0);
   }catch(error){
     if(generation===historyGeneration)historyError='No se pudo actualizar el historial. Reintenta cuando tengas conexión.';
   }finally{
     if(generation===historyGeneration){historyLoading=false;historyRedraw();}
   }
 }
 // Z63: retain the 24-hour history, without cloning unchanged rows on each tick.
 let lastHistoryPrune=-Infinity;
 function pruneInfo(force=false){
   const account=typeof me==='undefined'?'':String(me?.id||'');
   if(account!==infoAccount){infoHistory.clear();infoVisits.clear();serverHistory.clear();historyLoaded=false;historyLoading=false;historyError='';lastHistoryFetch=0;historyGeneration++;infoAccount=account;lastHistoryPrune=-Infinity;}
   const now=Date.now();
   if(!force&&now>=lastHistoryPrune&&now-lastHistoryPrune<60000)return account;
   if(!force&&window.dfcZ61TouchBusy?.())return account;
   lastHistoryPrune=now;const cutoff=now-infoTTL;
   for(const [key,hands] of serverHistory){
     let changed=false;const remaining=[];
     for(const h of hands){
       const moves=h.moves||[],expired=moves.some(m=>!(Date.parse(m.created_at)>cutoff));
       const kept=expired?moves.filter(m=>Date.parse(m.created_at)>cutoff):moves;
       if(!(Date.parse(h.created_at)>cutoff||Date.parse(h.settled_at)>cutoff||kept.length)){changed=true;continue;}
       if(expired){changed=true;remaining.push({...h,moves:kept});}else remaining.push(h);
     }
     if(!remaining.length)serverHistory.delete(key);else if(changed)serverHistory.set(key,remaining);
   }
   for(const [key,entry] of infoHistory){
     for(const [id,hand] of entry.hands)if((hand.observedAt||0)<cutoff)entry.hands.delete(id);
     if(!entry.hands.size&&(entry.observedAt||0)<cutoff){infoHistory.delete(key);infoVisits.delete(key);}
   }
   return account;
 }
 const homeInfo=document.createElement('button');
 homeInfo.id='dfc39-history-button';homeInfo.type='button';homeInfo.className='action dark';homeInfo.textContent='ⓘ Historial de partidas';
 homeInfo.hidden=true;
 const historyAnchor=document.getElementById('dfcHomeAction');
 if(historyAnchor)historyAnchor.after(homeInfo);else document.getElementById('appView')?.prepend(homeInfo);
 const bonusPlayed=new Set();
 let infoTable=0, bonusLayer=null, activeSpeech=null, speechTimer=0;
 const roundPassBaseline=new Set();
 const infoButton=document.createElement('button');
 infoButton.type='button';infoButton.textContent='ⓘ Partidas';infoButton.setAttribute('aria-label','Información de partidas');
 infoButton.style.cssText='font:700 11px system-ui;color:white;background:#152843;border:1px solid #dabf70;border-radius:7px;padding:5px 7px;white-space:nowrap';
 controls.append(infoButton);
 const infoPanel=document.createElement('section');
 infoPanel.hidden=true;infoPanel.setAttribute('role','dialog');infoPanel.setAttribute('aria-label','Información de partidas');
 infoPanel.style.cssText='position:absolute;inset:8% 12%;z-index:2147483000;background:rgba(13,25,44,.96);color:white;border:1px solid #dabf70;border-radius:12px;padding:12px;overflow:auto;font:15px system-ui;box-shadow:0 6px 30px #0008';
 stage.append(infoPanel);
 function stopBonusSpeech(){
   clearTimeout(speechTimer);speechTimer=0;
   if(activeSpeech){activeSpeech=null;try{window.speechSynthesis?.cancel();}catch(_){}}
 }
 function stopBonusVisual(){
   bonusLayer?.remove();bonusLayer=null;
   stopBonusSpeech();
 }
 document.addEventListener('dfc:voice-capture',event=>{if(event.detail?.active)stopBonusSpeech();});
 function recordInfo(id,match,hand,players,kind,winner,details){
   const account=pruneInfo();
   if(!id||!account||window.dominoSpectatorMode)return;
   const state=typeof dominoState==='undefined'?null:dominoState;
   if(!state?.seats?.some(p=>String(p.user_id)===account))return;
   const key=String(id);
   let entry=infoHistory.get(key);
   if(!entry){entry={hands:new Map(),players:[],match:null,observedAt:Date.now()};infoHistory.set(key,entry);}
   entry.observedAt=Date.now();
   if(!infoVisits.has(key))infoVisits.set(key,Date.now());
   if(match!=null)entry.match=match;
   if(players?.length)entry.players=players.map(p=>({name:p.name||p.full_name||'Jugador',avatar:p.avatar||p.avatar_url||'',points:p.points}));
   if(hand?.id){
     const settled=Date.parse(hand.settled_at);
     if(Number.isFinite(settled)&&settled<infoVisits.get(key)-3000&&!entry.hands.has(String(hand.id)))return;
     const handKey=String(hand.id);
     const previous=entry.hands.get(handKey)||{};
     entry.hands.set(handKey,{...previous,id:handKey,observedAt:previous.observedAt||Date.now(),date:hand.settled_at||previous.date,kind:kind||previous.kind,winner:winner?.name||winner?.full_name||previous.winner,avatar:winner?.avatar||winner?.avatar_url||previous.avatar,...details});
   }
   if(!historyLoaded&&!historyLoading&&!infoPanel.hidden&&infoTable===Number(id))historyRedraw();
 }
 function drawInfo(){
   pruneInfo();
   const available=new Set([...serverHistory.keys(),...infoHistory.keys()]);
   if(!available.has(String(infoTable))&&available.size)infoTable=Number(available.values().next().value);
   if(!available.size&&!current())infoTable=0;
   const entry=infoHistory.get(String(infoTable));
   infoPanel.replaceChildren();
   const close=text('button','Cerrar ×',infoPanel);close.type='button';close.style.cssText='float:right;padding:6px;background:#254361;color:white;border:1px solid #dabf70;border-radius:6px';
   close.onclick=()=>{sound(660,.07);infoPanel.hidden=true;};
   text('h3',infoTable?'Información de partidas · Mesa '+infoTable:'Historial de partidas',infoPanel);
   const selector=document.createElement('select');selector.setAttribute('aria-label','Elegir mesa');
   selector.style.cssText='max-width:100%;padding:6px;background:#152843;color:white;border:1px solid #dabf70';
   const ids=available;
   for(const id of ids){const opt=document.createElement('option');opt.value=id;opt.textContent='Mesa '+id;selector.append(opt);}
   if(selector.options.length){selector.value=String(infoTable);selector.onchange=()=>{infoTable=Number(selector.value);drawInfo();};infoPanel.append(selector);}
   const refresh=text('button',historyLoading?'Actualizando…':'Actualizar historial',infoPanel);refresh.type='button';refresh.disabled=historyLoading;refresh.onclick=()=>void loadHistory();
   const hasConfirmed=historyLoaded&&serverHistory.has(String(infoTable));
   text('p',historyError||(historyLoading?'Recuperando jugadas confirmadas…':hasConfirmed?'Historial personal confirmado por el servidor · últimas 24 horas.':entry?.hands.size?'Historial local provisional · últimas 24 horas.':historyLoaded?'No hay registros confirmados de esta mesa en las últimas 24 horas.':'Historial local provisional · últimas 24 horas.'),infoPanel);
   if(hasConfirmed){
     const hands=serverHistory.get(String(infoTable))||[];
     text('h4','Manos y movimientos confirmados',infoPanel);
     if(!hands.length)text('p','No hay manos disponibles de esta mesa en las últimas 24 horas.',infoPanel);
     const reasons={domino:'Dominó',ultima_ficha:'Dominó',capicua:'Capicúa','capicúa':'Capicúa',trancazo:'Tranque',tranque:'Tranque',blocked:'Tranque'};
     for(const h of hands){
       const row=text('div','',infoPanel);row.style.cssText='border-top:1px solid #57708a;padding:6px 0';
       const reason=String(h.reason||'').trim().toLowerCase();
       text('strong',h.winner?h.winner+' · '+(reasons[reason]||'Mano terminada'):'Mano '+(h.settled_at?'terminada':'en juego'),row);
       text('p','Mano #'+h.id+' · '+new Date(h.settled_at||h.created_at).toLocaleString('es-DO'),row);
       const local=entry?.hands.get(String(h.id));
       if(local?.points!=null)text('p','Puntos acreditados: '+local.points,row);
       if(local?.bonus!=null)text('p','Bonificación: '+local.bonus+' puntos',row);
       if(local?.diamonds!=null)text('p','Diamantes del bote: '+local.diamonds,row);
       const list=text('details','',row);list.dataset.historyHand=String(h.id);const moves=Array.isArray(h.moves)?h.moves:[];
       text('summary','Movimientos ('+moves.length+')',list);
       for(const mv of moves){
         const action={PLAY:'Ficha',AUTO_PLAY:'Ficha automática',PASS:'Pase',AUTO_PASS:'Pase automático',WIN:'Victoria'}[mv.action]||mv.action;
         const tile=Array.isArray(mv.tile)&&mv.tile.length===2?mv.tile.join('–'):'';
         text('p',new Date(mv.created_at).toLocaleTimeString('es-DO')+' · '+mv.name+' · '+action+(tile?' · '+tile:'')+(Number(mv.amount)>0?' · '+mv.amount+' FC':''),list);
       }
     }
     return;
   }
   if(entry?.match!=null)text('p','Partida '+entry.match,infoPanel);
   if(entry?.players.length){
     text('h4','Jugadores y marcador',infoPanel);
     for(const p of entry.players){const row=text('div','',infoPanel);row.style.cssText='display:flex;align-items:center;gap:6px;padding:4px';resultAvatar(p,row);text('span',p.name+(p.points!=null?' · '+p.points+' puntos':''),row);}
   }
   text('h4','Manos observadas localmente',infoPanel);
   if(!entry?.hands.size)text('p','Todavía no hay manos confirmadas disponibles.',infoPanel);
   for(const h of [...(entry?.hands.values()||[])].reverse()){
     const row=text('div','',infoPanel);row.style.cssText='border-top:1px solid #57708a;padding:6px 0';
     const name=h.winner||'Ganador no disponible';resultAvatar({name,avatar:h.avatar},row);
     text('strong',name+' · '+(h.kind||(h.date?'Mano terminada':'Mano observada')),row);
     text('small',' Mano #'+h.id+(h.date&&Number.isFinite(Date.parse(h.date))?' · '+new Date(h.date).toLocaleString('es-DO'):''),row);
     if(h.points!=null)text('p','Puntos acreditados: '+h.points,row);
     if(h.bonus!=null)text('p','Bonificación: '+h.bonus+' puntos',row);
     if(h.fc!=null)text('p','Premio confirmado: '+money.format(h.fc)+' FC',row);
     if(h.diamonds!=null)text('p','Diamantes del bote: '+h.diamonds,row);
     if(h.moves?.size){const list=text('details','',row);text('summary','Movimientos observados ('+h.moves.size+')',list);for(const mv of h.moves.values())text('p',mv.name+' · '+mv.action+(mv.tile?' · '+mv.tile:'')+(mv.amount!=null?' · '+mv.amount+' FC':''),list);}
   }
 }
 infoButton.onclick=()=>{
   const id=current();if(!id)return;
   sound(660,.07);
   if(!infoPanel.hidden){infoPanel.hidden=true;return;}
   infoTable=id;
   stage.append(infoPanel);infoPanel.style.position='absolute';
   const state=typeof dominoState==='undefined'?null:dominoState;
   if(!panel.hasAttribute('data-dfc-points-mode'))recordInfo(id,null,null,state?.seats||[]);
   drawInfo();infoPanel.hidden=false;void loadHistory();
 };
 homeInfo.onclick=()=>{
   if(!pruneInfo(true))return;
   infoTable=Number(serverHistory.keys().next().value||[...infoHistory.keys()].at(-1)||0);
   document.body.append(infoPanel);infoPanel.style.position='fixed';drawInfo();infoPanel.hidden=false;void loadHistory();
 };
 function captureHistoryMove(st){
   const id=current(),account=pruneInfo();
   if(!id||!account||window.dominoSpectatorMode||!st?.seats?.some(p=>String(p.user_id)===account))return;
   const key=String(id);if(!infoVisits.has(key))infoVisits.set(key,Date.now());
   const mv=st.last_move,handId=mv?.hand_id??st.hand?.id;
   if(!mv?.id||!handId||!st.hand)return;
   const age=Date.parse(mv.created_at);
   if(!Number.isFinite(age)||age<infoVisits.get(key)-3000)return;
   // A repeated authoritative snapshot must not rebuild the same history row.
   if(infoHistory.get(key)?.hands.get(String(handId))?.moves?.has(String(mv.id)))return;
   recordInfo(id,null,null,st.seats);
   const entry=infoHistory.get(key);if(!entry)return;
   const hk=String(handId),hand=entry.hands.get(hk)||{id:hk,observedAt:Date.now(),moves:new Map()};
   hand.moves??=new Map();
   if(!hand.moves.has(String(mv.id))){
     const seat=st.seats.find(p=>String(p.user_id)===String(mv.user_id));
     const action=String(mv.action||'').toUpperCase();
     const x=mv.a??mv.tile_a??mv.tile?.[0],y=mv.b??mv.tile_b??mv.tile?.[1];
     if(action.includes('PLAY')||action.includes('PASS'))hand.moves.set(String(mv.id),{name:seat?.full_name||seat?.name||'Jugador',action:action.includes('PASS')?'Pase':'Ficha',tile:x!=null&&y!=null?x+'–'+y:'',amount:action.includes('PASS')&&mv.amount!=null?mv.amount:null});
   }
   entry.hands.set(hk,hand);
   if(!infoPanel.hidden&&infoTable===Number(id)&&!serverHistory.has(key))historyRedraw();
 }
 if(typeof renderDominoState==='function'){
   const renderHistoryOriginal=renderDominoState;
   renderDominoState=function(st){const value=renderHistoryOriginal.apply(this,arguments);captureHistoryMove(st);return value;};
 }
 setInterval(()=>{const account=pruneInfo();const hidden=!account||Boolean(current());if(homeInfo.hidden!==hidden)homeInfo.hidden=hidden;if(!account){if(!infoPanel.hidden)infoPanel.hidden=true;return;}if(!document.hidden&&!infoPanel.hidden&&Date.now()-lastHistoryFetch>30000)void loadHistory();},1000);
 window.addEventListener('online',()=>{if(!infoPanel.hidden)void loadHistory();});
 function celebrateThirty(key,kind){
   if(document.hidden||!current()||bonusPlayed.has(key))return;
   try{if(sessionStorage.getItem('dfc30:'+key)==='1')return;sessionStorage.setItem('dfc30:'+key,'1');}catch(_){}
   bonusPlayed.add(key);
   if(bonusPlayed.size>256)bonusPlayed.delete(bonusPlayed.values().next().value);
   stopBonusVisual();
   const layer=document.createElement('div');bonusLayer=layer;
   layer.setAttribute('aria-hidden','true');
   layer.style.cssText='position:fixed;inset:0;z-index:2147483001;pointer-events:none;overflow:hidden;display:grid;place-items:center';
   document.body.append(layer);
   const label=document.createElement('strong');label.textContent=kind==='capicua'?'¡CAPICÚA! +30 PUNTOS':'+30 PUNTOS';
   label.style.cssText='color:#ffe58a;font:900 clamp(24px,7vmin,55px) system-ui;text-shadow:0 2px 6px #111,0 0 18px #f4b933';layer.append(label);
   if(!reduce()&&typeof label.animate==='function'){
     label.animate([{opacity:0,transform:'scale(.4)'},{opacity:1,transform:'scale(1.1)',offset:.25},{opacity:1,transform:'scale(1)',offset:.75},{opacity:0,transform:'scale(.7)'}],{duration:kind==='capicua'?1500:2500,fill:'both'});
     for(let i=0;i<42;i++){
       const gem=document.createElement('span');gem.textContent='💎';gem.style.cssText='position:absolute;left:50%;top:50%;font-size:'+ (12+i%4*5)+'px;filter:drop-shadow(0 0 7px #6ce8ff)';
       layer.append(gem);const angle=i*2.39996,dx=Math.cos(angle)*innerWidth*.47,dy=Math.sin(angle)*innerHeight*.45;
       gem.animate([{transform:'translate(-50%,-50%) scale(.1)',opacity:0},{transform:'translate('+dx+'px,'+dy+'px) scale(1.15)',opacity:1,offset:.38},{transform:'translate('+dx*.8+'px,'+dy*.8+'px) scale(.8)',opacity:1,offset:.68},{transform:'translate(-50%,-50%) scale(.1)',opacity:0}],{duration:kind==='capicua'?1350:2300,delay:i%5*35,easing:'ease-in-out',fill:'both'});
     }
   }
   setTimeout(()=>{layer.remove();if(bonusLayer===layer)bonusLayer=null;},kind==='capicua'?1500:2500);
   if(!window.dfcVoiceRecording&&typeof dominoSoundIsEnabled==='function'&&dominoSoundIsEnabled()&&window.dfc012lAudioPrefs?.().celebration!==false){
     sound(1047,.18);
     if(window.speechSynthesis&&window.SpeechSynthesisUtterance){
       try{
         const voice=new SpeechSynthesisUtterance(kind==='capicua'?'¡Treinta, capicúa!':kind==='opening'?'¡Treinta, pase de salida!':'¡Treinta, pase redondo!');
         voice.lang='es-DO';voice.volume=1;voice.rate=1.03;voice.pitch=1.24;
         const voices=speechSynthesis.getVoices();const selected=voices.find(v=>v.lang==='es-DO')||voices.find(v=>/^es[-_]/i.test(v.lang));
         if(selected)voice.voice=selected;
         activeSpeech=voice;
         voice.onend=voice.onerror=()=>{if(activeSpeech===voice){activeSpeech=null;clearTimeout(speechTimer);}};
         speechSynthesis.speak(voice);
         speechTimer=setTimeout(()=>{if(activeSpeech===voice){speechSynthesis.cancel();activeSpeech=null;}},4500);
       }catch(_){}
     }
   }
 }
 document.addEventListener('visibilitychange',()=>{if(document.hidden){stopBonusVisual();infoPanel.hidden=true;}});
 window.addEventListener('pagehide',stopBonusVisual);
 // El volumen multimedia del sistema actúa en la salida final; no se añade un control interno.
 // Mantener las ganancias relativas de cada efecto para evitar saturación.
 function useSystemMediaVolume(){
   try{
     const capture=Boolean(window.dfcVoiceRecording),gain=capture?0:1,mode=capture?'play-and-record':'playback';
     if(typeof audioMasterGain!=='undefined'&&audioMasterGain&&audioMasterGain.gain.value!==gain)audioMasterGain.gain.value=gain;
     if(navigator.audioSession&&navigator.audioSession.type!==mode)navigator.audioSession.type=mode;
   }catch(_){}
 }
 document.addEventListener('dfc:voice-capture',useSystemMediaVolume);
 document.addEventListener('pointerdown',useSystemMediaVolume,{passive:true});
 document.addEventListener('click',useSystemMediaVolume,{passive:true});
 document.addEventListener('visibilitychange',()=>{if(!document.hidden)useSystemMediaVolume();});
 useSystemMediaVolume();

 function reset(id){
   infoPanel.hidden=true;stopBonusVisual();
   if(table!==id)infoVisits.delete(String(table));
   table=id;epoch++;last=null;pending=false;retryAfter=0;shown='';observedClosure='';pointFlow=null;stage.querySelectorAll('.dfc-z40-hand-tally').forEach(x=>x.remove());document.querySelectorAll('.dfc-z40-point-ball').forEach(x=>x.remove());
   closureRefreshQueued=false;
   window.dfcZ37UI?.syncSpectator(null,id);
   delete panel.dataset.dfcPointsPlaying;
   delete panel.dataset.dfcPointsReplay;
   delete panel.dataset.dfcPointsMode;
   clearTimeout(handResultTimer);clearTimeout(victoryExitTimer);
   stage.removeAttribute('data-dfc-points-closing');
   closeHandResult=null;
   dismissedVictory='';replaySoundMatch='';victorySoundMatch='';victoryClosing='';
   result.removeAttribute('data-hand-result');
   result.removeAttribute('data-match-victory');
   retryReplayAt=0;
   stage.querySelectorAll('.dfc-seat-points').forEach(label=>label.remove());
   score.hidden=true;result.hidden=true;result.replaceChildren();
   pots.hidden=true;basePot?.removeAttribute('data-dfc-points-pot');
   replayState=null;confirmedMatch='';confirming=false;replayError='';replay.hidden=true;
   resetFunding();
   document.querySelectorAll('.dfc-point-coin').forEach(coin=>coin.remove());
   stage.querySelector('#dfcRoundPassNotice')?.remove();
 }
 function current(){
   return panel.classList.contains('active')&&typeof dominoCurrentTableId!=='undefined'?Number(dominoCurrentTableId)||0:0;
 }
 function drawScore(data){
   score.hidden=false;
   const labels=['Meta · '+data.target+' puntos'];
   const settled=data.state==='settled';
   dfcR17Text(flashCoinPot,money.format((settled?data.pot_fc:data.live_pot_fc)??0)+' FC');
   dfcR17Text(diamondPot,format.format((settled?data.pot_diamonds:data.live_pot_diamonds)??0)+' diamantes');
   if(basePot&&!basePot.hasAttribute('data-dfc-points-pot'))basePot.setAttribute('data-dfc-points-pot','');
   pots.hidden=false;
   window.dfcTablePots?.syncPoints(data,current(),typeof me!=='undefined'?me?.id:'');
   if(data.state==='waiting'&&Number(data.capacity)===3){
     const missing=Math.max(0,3-data.players.length);
     if(missing)labels.unshift(missing===1?'Esperando 1 jugador':'Esperando '+missing+' jugadores');
   }
   if(score.dataset.summary!==labels.join('|')){
     score.dataset.summary=labels.join('|');
     score.replaceChildren(...labels.map(label=>{
       const row=document.createElement('span');
       row.textContent=label;
       return row;
     }));
   }
   panel.toggleAttribute('data-dfc-points-playing',data.state==='playing'&&!window.dominoSpectatorMode);
   for(const seat of stage.querySelectorAll('#dominoSeats .domino-seat')){
     let label=seat.querySelector('.dfc-seat-points');
     const player=data.players.find(entry=>String(entry.seat)===seat.dataset.realSeat);
     const balance=seat.querySelector('.seat-bal');
     if(!player||!balance){label?.remove();continue;}
     if(!label){
       label=document.createElement('span');
       label.className='dfc-seat-points';
       balance.after(label);
     }
     dfcR17Attr(label,'data-points-seat',String(player.seat));
     const value=pointFlow?.match===data.match_id&&pointFlow.values.has(String(player.seat))?pointFlow.values.get(String(player.seat)):player.points;
     const formatted=format.format(value);
     dfcR17Text(label,formatted);
     dfcR17Attr(label,'aria-label',formatted+' puntos');
     dfcR17Attr(label,'title',formatted+' puntos');
   }
 }
 function text(tag,value,root=result){
   const item=document.createElement(tag);item.textContent=value;root.append(item);return item;
 }
 function playPanelSound(kind){
   if(window.dfcVoiceRecording||typeof playOscTone!=='function'||(typeof dominoSoundIsEnabled==='function'&&!dominoSoundIsEnabled()))return;
   panelNotes[kind].forEach((note,index)=>playOscTone(note,.19,.075,index===0?'triangle':'sine',null,index*.065,'domino'));
 }
 function refreshAfterClose(){
   if(pending){closureRefreshQueued=true;return;}
   retryAfter=0;
   void update();
 }
 /* DFC_RESULT_VISUAL_GATE_BEGIN */
 async function waitForResultVisuals({valid,pending,minWait=0,limit=15000,clock=()=>Date.now(),sleep=ms=>new Promise(resolve=>setTimeout(resolve,ms))}){
   const started=clock(),notBefore=started+Math.max(0,minWait);
   while(valid()){
     const now=clock();
     if(now>=notBefore&&!pending())return true;
     if(now-started>=limit)return false;
     await sleep(Math.min(50,Math.max(1,limit-(now-started))));
   }
   return false;
 }
 /* DFC_RESULT_VISUAL_GATE_END */
 function tableImportsPending(id,handId){
   return stage.hasAttribute('data-dfc-closing-preview')||!!window.dfcZ58Visuals?.pending()||document.body.hasAttribute('data-dfc-z40-fc-motion')||
     !!document.querySelector('.dfc-tg45-flight')||!!window.dfcCopaImportQueue?.pending?.(id,handId);
 }
 function addPanelClose(data,handId,duration){
   if(data.victory_auto){
     const advance=()=>{
       if(last?.match_id!==data.match_id||closeHandResult!==advance)return;
       closeHandResult=null;
       result.hidden=true;
       drawConclusion();
     };
     closeHandResult=advance;
     handResultTimer=setTimeout(advance,duration);
     return;
   }
   const button=text('button','Cerrar');
   const status=text('p','');
   status.setAttribute('role','status');
   button.type='button';
   button.className='dfc-panel-close';
   const close=async automatic=>{
     if(button.disabled||last?.match_id!==data.match_id||closeHandResult!==close)return;
     button.disabled=true;
     clearTimeout(handResultTimer);
     const token=epoch;
     if(automatic)result.hidden=true;
     if(data.state!=='settled'){
       result.hidden=true;
     }
     if(token!==epoch||last?.match_id!==data.match_id)return;
     try{
       const client=window.sb||window.dfcSupabase;
       if(data.state!=='settled'){
         try{await window.dfcZ32UniversalGiftAnnouncement?.finishHand(table,handId);}catch(_){}
         const valid=()=>token===epoch&&current()===table&&last?.match_id===data.match_id&&!document.hidden&&!window.dominoSpectatorMode;
         const ready=await waitForResultVisuals({valid,pending:()=>pointFlow?.key===String(data.match_id)+':'+String(handId)||tableImportsPending(table,handId)});
         if(!ready){if(!valid())return;
           window.dfcZ62Perf?.note('visualGateRecovered');
           window.dfcZ58Visuals?.reset();
           if(pointFlow?.key===String(data.match_id)+':'+String(handId))releasePointFlow(pointFlow);
           window.dfcCopaImportQueue?.recover?.(table,handId);
           window.dfcZ71RecoverFC?.(table,handId);
           // Clear visual preview for this confirmed hand, never change an award or replay a write.
           window.dfcClosingPreview?.finish?.(handId);
         }
       }
       const {data:accepted,error}=await client.rpc('dfc_points_close_panel',{
         p_match_id:data.match_id,p_hand_id:handId,p_phase:'hand'
       });
       if(error||!accepted)throw Error(error?.message||'No se pudo cerrar el importe.');
       result.hidden=true;
       closeHandResult=null;
     }catch(error){
       if(token!==epoch||last?.match_id!==data.match_id)return;
       closeHandResult=null;
       if(!automatic){
         status.textContent=error.message+' Intenta de nuevo.';
         button.disabled=false;
         result.hidden=false;
         closeHandResult=close;
       }
     }finally{
       if(token===epoch&&current()===table)refreshAfterClose();
     }
   };
   closeHandResult=close;
   button.onclick=()=>void close(false);
   handResultTimer=setTimeout(()=>void close(true),duration);
 }
 function celebrateVictory(){
   if(reduce())return;
   const layer=text('div','');
   layer.className='dfc-victory-confetti';
   layer.setAttribute('aria-hidden','true');
   const colors=['#ffd56a','#58ddfc','#f19adb','#f9f6dc'];
   for(let i=0;i<22;i++){
     const spark=text('span','',layer);
     const left=i%2===0;
     spark.style.left=(left?2+i%5:93+i%5)+'%';
     spark.style.background=colors[i%colors.length];
     spark.animate([
       {transform:'translateY(-12px) rotate(0deg)',opacity:0},
       {opacity:1,offset:.2},
       {transform:'translate('+((left?1:-1)*(4+i%11))+'px,'+(75+i%6*20)+'px) rotate(220deg)',opacity:0}
     ],{duration:750+i%5*100,delay:i%7*30});
   }
   setTimeout(()=>layer.remove(),1500);
 }
 function resultAvatar(player,root){
   const avatar=text('span','',root);
   avatar.className='dfc-victory-avatar';
   avatar.setAttribute('aria-hidden','true');
   const seat=typeof dominoState==='undefined'?null:dominoState?.seats?.find(entry=>Number(entry.seat_no)===Number(player.seat));
   avatar.innerHTML=dominoAvatarHTML({avatar_url:player.avatar||seat?.avatar_url},player.name,player.mine);
 }
 function matchWinners(data){
   if(data.state!=='settled'||data.winner_team==null)return [];
   return data.players.filter(player=>player.team===data.winner_team);
 }
 function matchWinnerTitle(champions){
   const names=new Intl.ListFormat('es-DO').format(champions.map(player=>player.name));
   return names+(champions.length===1?' ganó la partida':' ganaron la partida');
 }
 function showVictoryStandings(data,champions){
   const standings=text('section','');
   standings.className='dfc-victory-standings';
   const count=data.players.length;
   text('h3',count+(count===1?' jugador':' jugadores'),standings);
   const list=text('ol','',standings);
   const players=[...data.players].sort((a,b)=>(a.place??99)-(b.place??99)||b.points-a.points||a.seat-b.seat);
   const places=[...new Set(players.map(player=>player.points))];
   for(const player of players){
     const row=text('li','',list);
     if(champions.some(champion=>champion.seat===player.seat))row.setAttribute('data-champion','');
     text('span',(player.place??places.indexOf(player.points)+1)+'.º',row).className='dfc-victory-place';
     resultAvatar(player,row);
     const identity=text('div','',row);
     identity.className='dfc-victory-player';
     text('strong',player.name,identity);
     text('small',format.format(player.points)+' puntos',identity);
     if(player.final_table_balance!=null){
       text('small','Saldo de mesa · '+money.format(player.final_table_balance)+' FC',identity);
     }
   }
 }
 function resultTiles(values,root){
   if(!values?.length)return;
   const row=text('div','',root);
   row.className='dfc-points-tiles';
   const template=document.createElement('template');
   for(const value of values){
     const tile=Array.isArray(value)?value:[value?.a,value?.b];
     if(tile.length!==2||!tile.every(pip=>Number.isInteger(pip)&&pip>=0&&pip<=6))continue;
     template.innerHTML=dominoPiece(tile,0,false,true,'dfc-hand-result-tile');
     const piece=template.content.firstElementChild;
     piece.classList.replace('board-piece','hand-piece');
     piece.classList.remove('domino-double');
     piece.setAttribute('role','img');
     piece.setAttribute('aria-label','Ficha '+tile.join('–'));
     row.append(piece);
   }
 }
 function winningTile(tile,root){
   if(!tile)return null;
   const holder=text('span','',root);
   holder.className='dfc-domino-winning-tile';
   resultTiles([tile],holder);
   const piece=holder.querySelector('.hand-piece');
   if(!piece)holder.remove();
   return piece;
 }
 function showRemainingPlayers(players,root,{countPoints=false}={}){
   if(!players?.length)return;
   const detail=text('div','',root);
   detail.className='dfc-hand-result-details';
   for(const player of players){
     const seat=text('div','',detail);
     const name=player.name||player.full_name||'Jugador';
     resultAvatar({name,avatar:player.avatar||player.avatar_url},seat);
     text('strong',name,seat);
     if(countPoints&&Number.isFinite(player.points))text('p',format.format(player.points)+' puntos',seat);
     if(player.tiles?.length)resultTiles(player.tiles,seat);
     else text('small','Sin fichas',seat);
   }
 }
 async function showStandardHandResult(state,kind,wait,closingTile,remainingTiles,diamondActivity,confirmedClosingTile){
   const hand=state.last_result;
   const tableId=current();
   const resultKey=tableId+':'+hand.id;
   if(standardResult.dataset.handKey===resultKey)return true;
   if(standardResult.dataset.pendingKey===resultKey)return false;
   standardResult.dataset.pendingKey=resultKey;
   const winner=state.seats?.find(seat=>String(seat.user_id)===String(hand.winner_user_id));
   const name=winner?.full_name||winner?.name||hand.winner_name||'Jugador ganador';
   const title=kind==='capicua'?'Capicúa':kind==='trancazo'?'Tranque':'Dominó';
   const tournament=dfcIsTournamentState(state);
   const fast=tournament&&state?.tournament?.result_timing_v2===true;
   const amount=hand.pot!=null&&hand.commission!=null?Math.max(0,Number(hand.pot)-Number(hand.commission)):NaN;
   const share=tournament?null:Number(hand.player_count)===4?Math.round(amount*500)/1000:amount;
   recordInfo(tableId,null,hand,state.seats||[],title,{...winner,name},kind!=='trancazo'&&Number.isFinite(share)?{fc:share}:{});
   const client=window.sb||window.dfcSupabase;
   let remaining=[],verifiedAmount=null,diamonds=null,ready=false,closed=false,awardPending=true,standardBurstStarted=false;
   const accountAtStart=typeof me==='undefined'?null:me?.id;
   const stillCurrent=()=>current()===tableId&&(standardResult.dataset.handKey===resultKey||standardResult.dataset.pendingKey===resultKey)&&
     !panel.hasAttribute('data-dfc-points-mode')&&(typeof me==='undefined'?null:me?.id)===accountAtStart;
   let detailFrame=0;
   const updateDetails=()=>{
     if(!ready||closed||!stillCurrent()||detailFrame)return;
     detailFrame=requestAnimationFrame(()=>{detailFrame=0;if(!ready||closed||!stillCurrent())return;
       const scrollTop=standardResult.scrollTop;draw();standardResult.scrollTop=scrollTop;beginStandardBurst();
     });
   };
   if(client){
     void Promise.resolve(confirmedClosingTile).then(value=>{if(!closingTile&&value&&kind!=='trancazo'){closingTile=value;updateDetails();}}).catch(()=>{});
     void Promise.resolve(diamondActivity).then(value=>{if(value&&Number(value.entries)>0){diamonds=value;updateDetails();}}).catch(()=>{});
     void Promise.resolve(remainingTiles).then(rows=>{
       if(Array.isArray(rows)){remaining=rows;updateDetails();}
     });
     if(!tournament&&kind==='trancazo'&&!window.dominoSpectatorMode){
       void (async()=>{
         for(let attempt=0;attempt<3&&stillCurrent()&&!closed;attempt++){
           try{
             const {data,error}=await client.rpc('rf_domino_tranque_user_award_v16',{p_hand_id:Number(hand.id)});
             if(!stillCurrent()||closed)return;
             if(!error&&data?.amount!=null&&Number.isFinite(Number(data.amount))){
               verifiedAmount=Number(data.amount);awardPending=false;updateDetails();return;
             }
           }catch(error){console.warn('[Z40 tranque]',error?.message||error);}
           if(attempt<2)await new Promise(resolve=>setTimeout(resolve,650*(attempt+1)));
         }
         awardPending=false;updateDetails();
       })();
     }
   }
   function beginStandardBurst(){
     if(standardBurstStarted||!ready||closed||!stillCurrent()||remaining.length<2||!remaining.every(r=>r.points!=null&&Number.isFinite(Number(r.points))))return;
     const winnerRow=remaining.find(r=>String(r.user_id)===String(hand.winner_user_id));
     if(!winnerRow)return;
     const total=remaining.reduce((sum,r)=>sum+Math.max(0,Math.trunc(Number(r.points))),0);
     if(!total)return;
     const target=stage.querySelector('#dominoSeats .domino-seat[data-real-seat="'+String(winnerRow.seat_no)+'"]');
     if(!target)return;
     const badge=text('span','0 pts',target.querySelector('.seat-bal')?.parentElement||target);
     badge.className='dfc-z40-hand-tally';badge.title='Puntos en fichas de esta mano';
     standardBurstStarted=true;
     void burstPoints(total,()=>badge,()=>stillCurrent()&&!closed&&badge.isConnected,v=>{badge.textContent=v+' pts';},fast).finally(()=>setTimeout(()=>badge.remove(),fast?300:2800));
   }
   let timer;
   const canAcknowledge=!window.dominoSpectatorMode&&state.seats?.some(seat=>String(seat.user_id)===String(state.me));
   async function acknowledgeAfterImports(){
     if(!canAcknowledge||window.dominoSpectatorMode)return;
     const settled=Date.parse(hand.settled_at);
     const now=typeof mfDominoNow==='function'?mfDominoNow():Date.now();
     const minWait=Number.isFinite(settled)?Math.max(0,settled+(fast?3000:8000)-now):0;
     const ready=await waitForResultVisuals({valid:()=>stillCurrent()&&!document.hidden&&!window.dominoSpectatorMode,pending:()=>tableImportsPending(tableId,hand.id),minWait});
     if(!ready)return;
     for(let i=0;i<4&&stillCurrent()&&!document.hidden&&!window.dominoSpectatorMode;i++){
       try{
         const {data,error}=await client.rpc('dfc_acknowledge_domino_result',{p_table_id:Number(tableId),p_hand_id:Number(hand.id)});
         if(!error&&data===true)return;
         if(error?.code==='PGRST202')return; // Older server retains the legacy deadline.
       }catch(_){}
       if(i<3)await new Promise(resolve=>setTimeout(resolve,400));
     }
   }
   function close(){
     if(closed||!stillCurrent())return;
     closed=true;
     if(detailFrame){cancelAnimationFrame(detailFrame);detailFrame=0;}
     clearTimeout(timer);
     standardResult.hidden=true;
     void (async()=>{
       if(!tournament&&!window.dominoSpectatorMode){
         try{await window.dfcZ32UniversalGiftAnnouncement?.finishHand(tableId,hand.id);}catch(_){}
       }
       await acknowledgeAfterImports();
     })();
   }
   function draw(){
     standardResult.replaceChildren();
     text('h2',title,standardResult);
     const summary=text('div','',standardResult);
     summary.className='dfc-hand-result-summary';
     const identity=text('div','',summary);
     identity.className='dfc-winner-identity';
     const winnerProfile=remaining.find(player=>String(player.user_id)===String(hand.winner_user_id));
     resultAvatar({name,seat:winner?.seat_no,avatar:winner?.avatar_url||winnerProfile?.avatar_url,mine:state.me===hand.winner_user_id},identity);
     text('strong',(winnerProfile?.full_name||name)+' ganó la mano',identity);
     if(kind==='domino'||kind==='capicua')winningTile(closingTile,identity);
     const shownAward=kind==='trancazo'?verifiedAmount:share;
     if(tournament){
       text('small','Mano del torneo',summary);
       if(state.tournament?.diamonds!=null&&Number.isFinite(Number(state.tournament.diamonds)))text('strong','Saldo de torneo: '+format.format(Number(state.tournament.diamonds))+' diamantes',summary);
       else text('small','Saldo del torneo pendiente de actualización.',summary);
     }
     else if(Number.isFinite(shownAward)){
       const gain=text('div','',summary);
       gain.className='dfc-hand-result-gain';
       const label=kind==='trancazo'?'Tu premio':Number(hand.player_count)===4?'Premio por jugador de la pareja':'Premio de la mano';
       text('small',label,gain);
       text('strong',money.format(shownAward)+' FC',gain);
     }else if(kind==='trancazo'&&!window.dominoSpectatorMode){
       text('small',awardPending?'Consultando el importe…':'Sin importe confirmado para tu cuenta.',summary);
     }else if(!tournament){text('small','Importe de la mano no informado.',summary);}
     if(!tournament&&diamonds&&Number.isFinite(Number(diamonds.net))){
       const net=Number(diamonds.net);
       text('small','Tus diamantes en esta mano: '+(net>0?'+':'')+net.toLocaleString('es-DO',{maximumFractionDigits:3}),summary);
     }
     if(closingTile&&kind!=='trancazo'&&kind!=='domino'&&kind!=='capicua'){
       const holder=text('div','',summary);
       text('small','Ficha de cierre',holder);
       resultTiles([closingTile],holder);
     }
     showRemainingPlayers(remaining,standardResult,{countPoints:true});
     if(remaining.length&&remaining.every(r=>r.points!=null&&Number.isFinite(Number(r.points))))text('small','Total de puntos en fichas: '+format.format(remaining.reduce((sum,r)=>sum+Number(r.points),0)),summary);
     const button=text('button','Cerrar',standardResult);
     button.type='button';
     button.className='dfc-panel-close';
     button.onclick=close;
   }
   return new Promise(resolve=>setTimeout(()=>{
     if(!stillCurrent()||document.hidden){if(standardResult.dataset.pendingKey===resultKey)delete standardResult.dataset.pendingKey;resolve(false);return;}
     ready=true;
     draw();
     standardResult.dataset.handKey=resultKey;delete standardResult.dataset.pendingKey;
     standardResult.scrollTop=0;
     standardResult.hidden=false;
     beginStandardBurst();timer=setTimeout(close,fast?2500:8000);resolve(true);
   },wait));
 }
 window.dfcShowStandardHandResult=showStandardHandResult;
 function handKind(hand){
   return ['target_reached','different_ends_required'].includes(hand?.bonus_reason)?'capicua':hand?.kind;
 }
 function describeHandBonus(hand,host){
   if(hand?.bonus_points==null)return null;
   const points=Number(hand.bonus_points);
   const label=handKind(hand)==='trancazo'?'Pase corrido':'Capicúa';
   const bonus=text('p',label+' · +'+format.format(points)+' puntos de bonificación',host);
   bonus.className='dfc-point-bonus-copy';
   const reasons={
     target_reached:'La bonificación alcanzaría o superaría la meta de la mesa.',
     different_ends_required:'La ficha final debe conectar dos extremos distintos.',
     blocked_hand:'La mano terminó en tranque.'
   };
   if(points===0&&reasons[hand.bonus_reason])text('small',reasons[hand.bonus_reason],host);
   return bonus;
 }
 function flyBonus(origin,seat,points){
   if(!origin||points<=0||reduce()||typeof origin.animate!=='function')return;
   const target=stage.querySelector('.dfc-seat-points[data-points-seat="'+seat+'"]');
   if(!target?.getClientRects().length||!origin.getClientRects().length)return;
   const from=origin.getBoundingClientRect();
   const to=target.getBoundingClientRect();
   const coin=text('span','+'+format.format(points),document.body);
   coin.className='dfc-point-coin';
   coin.setAttribute('aria-hidden','true');
   coin.style.left=(from.left+from.width/2-12)+'px';
   coin.style.top=(from.top+from.height/2-12)+'px';
   const dx=to.left+to.width/2-from.left-from.width/2;
   const dy=to.top+to.height/2-from.top-from.height/2;
   const flight=coin.animate([
     {transform:'scale(.7)',opacity:.85},
     {transform:`translate(${dx*.5}px,${dy*.5-18}px) scale(1.1)`,opacity:1},
     {transform:`translate(${dx}px,${dy}px) scale(.6)`,opacity:.8}
   ],{duration:1100,delay:550,easing:'ease-in-out',fill:'both'});
   const token=epoch;
   void flight.finished.then(()=>{if(token===epoch)sound(620,.13);},()=>{}).finally(()=>coin.remove());
 }
 const passBonusQueue=[];
 let passBonusBusy=false;
 function showNextPassBonus(){
   if(passBonusBusy||!result.hidden||stage.hasAttribute('data-dfc-closing-preview')||stage.hasAttribute('data-dfc-points-closing'))return;
   const item=passBonusQueue.shift();
   if(!item)return;
   if(item.table!==current()||item.epoch!==epoch||item.match!==last?.match_id||Date.now()-item.queuedAt>15000){showNextPassBonus();return;}
   passBonusBusy=true;
   stage.querySelector('#dfcRoundPassNotice')?.remove();
   const notice=text('aside','',stage);
   notice.id='dfcRoundPassNotice';
   notice.setAttribute('role','status');
   text('strong',item.kind==='opening'?'¡Pase de salida!':'¡Pase redondo!',notice);
   const amount=text('b','+30 puntos',notice);
   text('small',item.winner,notice);
   celebrateThirty('pass:'+item.key,item.kind==='opening'?'opening':'pass');
   flyBonus(amount,item.seat,30);
   setTimeout(()=>{notice.remove();passBonusBusy=false;showNextPassBonus();},3000);
 }
 function announceRoundPasses(data){
   const matchKey=String(data.match_id);
   const initial=!roundPassBaseline.has(matchKey);
   roundPassBaseline.add(matchKey);
   if(roundPassBaseline.size>128)roundPassBaseline.delete(roundPassBaseline.values().next().value);
   for(const award of data.round_pass_awards||[]){
     const key=data.match_id+':'+award.id;
     if(shownRoundPasses.has(key)||Number(award.points)!==30)continue;
     shownRoundPasses.add(key);
     if(shownRoundPasses.size>128)shownRoundPasses.delete(shownRoundPasses.values().next().value);
     const occurred=Date.parse(award.created_at||award.awarded_at||award.settled_at||'');
     if(initial&&(!Number.isFinite(occurred)||Math.abs(Date.now()+replayOffset-occurred)>8000))continue;
     const winner=data.players.find(player=>String(player.seat)===String(award.seat));
     if(!winner)continue;
     if(passBonusQueue.length<16)passBonusQueue.push({key,match:data.match_id,table:current(),epoch,kind:award.kind,winner:winner.name,seat:award.seat,queuedAt:Date.now()});
   }
   showNextPassBonus();
 }
 function showHand(data,hand,winner){
   result.replaceChildren();
   result.removeAttribute('data-match-victory');
   result.setAttribute('data-hand-result','');
   const kind=handKind(hand);
   const reason=kind==='trancazo'?'Tranque':kind==='capicua'?'Capicúa':'Dominó';
   text('h2',reason);
   const champions=matchWinners(data);
   if(champions.length){
     const identity=text('div','');
     identity.className='dfc-winner-identity dfc-victory-winner';
     for(const champion of champions)resultAvatar(champion,identity);
     text('strong',matchWinnerTitle(champions),identity);
   }
   const remaining=new Map((hand.remaining||[]).map(row=>[row.seat,row]));
   const teams=data.points_are_paired??(Number(data.capacity)===4&&data.players.length===4&&data.scoring_mode!=='individual');
   const awarded=Number(hand.points);
   const handPoints=data.players
     .filter(entry=>kind==='trancazo'||(!teams?entry.seat!==winner.seat:entry.team!==winner.team))
     .map(entry=>remaining.get(entry.seat)?.points);
   const allKnown=handPoints.length>0&&handPoints.every(points=>Number.isFinite(points));
   const pipTotal=handPoints.reduce((sum,points)=>sum+(points??0),0);
   const scoreLine=(entry,gain)=>format.format(entry.points-gain)+' + '+format.format(gain)+' = '+format.format(entry.points);
   const summary=text('div','');
   summary.className='dfc-hand-result-summary';
   const player=text('div','',summary);
   player.className='dfc-winner-identity';
   resultAvatar(winner,player);
   text('strong',winner.name+' ganó la mano',player);
   const winnerTile=(kind==='domino'||kind==='capicua')?winningTile(hand.deciding_tile,player):null;
   const gain=text('div','',summary);
   gain.className='dfc-hand-result-gain';
   text('small','Puntos acreditados',gain);
   text('strong','+'+format.format(awarded)+(awarded===1?' punto':' puntos'),gain);
   if(allKnown){
     const tally=handPoints.map(points=>format.format(points)).join(' + ')+' = '+format.format(pipTotal);
     text('p','Fichas que suman: '+tally,gain).className='dfc-hand-result-tally';
   }
   const bonus=describeHandBonus(hand,gain);
   const total=text('div','',summary);
   total.className='dfc-hand-result-score';
   text('small',teams?'Marcador de la pareja ganadora':'Marcador del ganador',total);
   text('strong',scoreLine(winner,awarded),total);
   text('small','Meta: '+format.format(data.target)+' puntos',total);
   const progress=text('progress','');
   progress.className='dfc-hand-result-progress';
   progress.max=Math.max(1,Number(data.target)||1);
   progress.value=Math.max(0,Math.min(progress.max,winner.points));
   progress.setAttribute('aria-label','Avance hacia la meta');

   const details=text('div','');
   details.className='dfc-hand-result-details';
   if(hand.deciding_tile&&kind!=='domino'){
     const finalTile=text('div','',details);
     text('p','Última ficha jugada',finalTile);
     resultTiles([hand.deciding_tile],finalTile);
   }
   for(const entry of data.players){
     const holder=text('div','',details);
     const won=entry.seat===winner.seat;
     const row=remaining.get(entry.seat);
     resultAvatar(entry,holder);
     const name=text('strong',entry.name,holder);
     if(won){
       holder.setAttribute('data-winner','');
       text('span',' 🏆 Ganador',name).className='dfc-hand-result-badge';
     }
     if(row)text('p',format.format(row.points)+(row.points===1?' punto en fichas':' puntos en fichas'),holder);
     const receivesPoints=won||(teams&&entry.team===winner.team);
     const label=teams?'Marcador de pareja: ':'Marcador: ';
     text('p',label+scoreLine(entry,receivesPoints?awarded:0),holder).className='dfc-hand-result-player-score';
     if(row?.tiles?.length)resultTiles(row.tiles,holder);
     else if(Array.isArray(row?.tiles))text('small','Sin fichas',holder);
   }
   if(window.dominoSpectatorMode){clearTimeout(handResultTimer);const localToken=epoch,localKey=String(hand.id);handResultTimer=setTimeout(()=>{if(localToken===epoch&&shown===localKey)result.hidden=true;},6500);}else addPanelClose(data,String(hand.id),data.state==='settled'?5000:Math.max(1000,Math.min(8000,24000-(Date.now()+replayOffset-Date.parse(hand.settled_at)))));
   result.scrollTop=0;
   result.hidden=false;
   const closureAge=Date.now()+replayOffset-Date.parse(hand.settled_at);
   if(closureAge>=-3000&&closureAge<20000){
     window.dfcClosingPreview?.announceClosure(hand.id,kind);
     if((kind==='domino'||kind==='capicua')&&data.state==='settled'&&closureAge<10000)
       window.dfcClosingPreview?.settledBurst(hand.id,hand.deciding_tile,winnerTile,kind);
   }

   // The unified burst includes the bonus once.
 }
 function showVictory(data,hand,champions){
   result.hidden=true;
   result.replaceChildren();
   result.removeAttribute('data-hand-result');
   result.setAttribute('data-match-victory','');
   const trophy=text('span','🏆');
   trophy.className='dfc-victory-trophy';
   trophy.setAttribute('aria-hidden','true');
   const identity=text('div','');
   identity.className='dfc-winner-identity dfc-victory-winner';
   for(const champion of champions)resultAvatar(champion,identity);
   text('h2',matchWinnerTitle(champions),identity);
   const grid=text('div','');
   grid.className='dfc-victory-grid';
   const facts=text('div','',grid);
   facts.className='dfc-victory-facts';
   const stats=text('dl','',facts);
   stats.className='dfc-victory-stats';
   const score=format.format(champions[0].points)+' / '+format.format(data.target);
   const rows=[
     ['Marcador final',score],
     ['Bote ganado',money.format(data.pot_fc)+' FC'],
     ['Diamantes ganados',format.format(data.pot_diamonds)]
   ];
   for(const [label,value] of rows){
     const row=text('div','',stats);
     row.className='dfc-victory-stat';
     text('dt',label,row);
     const amount=text('dd',value,row);
     if(label==='Diamantes ganados'&&Number(data.pot_fc)>0&&!reduce()){
       amount.animate?.([{opacity:0},{opacity:1}],{delay:600,duration:250,fill:'backwards'});
     }
   }
   const bonus=describeHandBonus(hand,facts);

   if(hand?.bonus_points!=null)text('small','Puntos de la mano: +'+format.format(hand.points),facts);
   let winnerTile=null;
   if(hand?.deciding_tile){
     const tile=text('div','',facts);
     const finisher=data.players.find(player=>player.seat===hand.seat);
     if(['domino','capicua'].includes(handKind(hand))&&finisher){
       tile.className='dfc-winner-identity';
       resultAvatar(finisher,tile);
       text('strong',finisher.name+' hizo '+(handKind(hand)==='capicua'?'capicúa':'dominó'),tile);
       winnerTile=winningTile(hand.deciding_tile,tile);
     }else{
       text('small','Ficha de cierre',tile);
       resultTiles([hand.deciding_tile],tile);
     }
   }
   if(hand?.remaining?.length){
     const playersBySeat=new Map(data.players.map(player=>[player.seat,player]));
     const remaining=hand.remaining.map(row=>({...playersBySeat.get(row.seat),...row}));
     showRemainingPlayers(remaining,result,{countPoints:true});
   }
   showVictoryStandings(data,champions);
   const status=text('p','');
   status.setAttribute('role','status');
   const next=text('button','Continuar');
   next.type='button';
   next.className='dfc-funding-confirm dfc-victory-continue';
   next.onclick=async()=>{
     if(next.disabled||last?.match_id!==data.match_id)return;
     next.disabled=true;status.textContent='';
     const token=epoch;
     try{
       result.hidden=true;
       victoryClosing=data.match_id;
       const client=window.sb||window.dfcSupabase;
       const {data:accepted,error}=await client.rpc('dfc_points_close_panel',{
         p_match_id:data.match_id,p_hand_id:0,p_phase:'victory'
       });
       if(error||!accepted){
         const checked=await client.rpc('dfc_points_scoreboard_victory',{p_table_id:table});
         const verified=checked.data;
         if(checked.error||!verified||!(String(verified.match_id)!==String(data.match_id)||verified.victory_closed===true||verified.replay_seat_released===true))
           throw Error(error?.message||'El servidor no confirmó el cierre. Intenta de nuevo.');
       }
       if(token!==epoch||last?.match_id!==data.match_id)return;
       dismissedVictory=data.match_id;
       result.hidden=true;
       await window.dfcZ32UniversalGiftAnnouncement?.finishHand(table,hand?.id,data.my_prize?.redeemed?null:data.my_prize?.id);
       if(token===epoch&&last?.match_id===data.match_id)refreshAfterClose();
     }catch(error){
       if(token!==epoch||last?.match_id!==data.match_id)return;
       if(last?.victory_closed||dismissedVictory===data.match_id){result.hidden=true;return;}
       result.hidden=false;
       status.textContent=error.message;
       next.disabled=false;
     }finally{
       if(token===epoch&&victoryClosing===data.match_id){victoryClosing='';refreshAfterClose();}
     }
   };
   result.scrollTop=0;
   result.hidden=false;
   const closureAge=Date.now()+replayOffset-Date.parse(hand?.settled_at);
   if(hand?.id&&closureAge>=-3000&&closureAge<20000){
     window.dfcClosingPreview?.announceClosure(hand.id,handKind(hand));
     if(['domino','capicua'].includes(handKind(hand))&&winnerTile&&closureAge<10000)
       window.dfcClosingPreview?.settledBurst(hand.id,hand.deciding_tile,winnerTile,handKind(hand));
   }
   if(victorySoundMatch!==data.match_id){victorySoundMatch=data.match_id;playPanelSound('victory');}
   if(data.victory_auto){
     next.remove();
     clearTimeout(victoryExitTimer);
     const token=epoch;
     victoryExitTimer=setTimeout(()=>{
       if(token!==epoch||last?.match_id!==data.match_id||current()!==table)return;
       result.hidden=true;
       void leaveFinishedPoints();
     },15000);
   }
   void animateHandPoints(hand,epoch);
   celebrateVictory();
 }
 function drawConclusion(){
   if(window.dominoSpectatorMode){result.hidden=true;return;}
   if(last.state!=='settled'||!last.match_settled_at||closeHandResult||victoryClosing||window.dfcClosingPreview?.delay(last.last_hand?.id)>0)return;
   if(last.victory_closed||dismissedVictory===last.match_id){result.hidden=true;return;}
   const champions=matchWinners(last);
   if(!champions.length){result.hidden=true;return;}
   if(!result.hasAttribute('data-match-victory'))showVictory(last,last.last_hand,champions);
 }
 function sound(freq,length){
   if(!window.dfcVoiceRecording&&typeof playOscTone==='function'&&(typeof dominoSoundIsEnabled!=='function'||dominoSoundIsEnabled()))
     playOscTone(freq,length,.06,'triangle',freq*.67,0,'domino');
 }
 function pointKey(data,hand){return String(data.match_id)+':'+String(hand.id);}
 function rememberFlow(key){completedFlows.add(key);if(completedFlows.size>200)completedFlows.delete(completedFlows.values().next().value);}
 function preparePointFlow(data,hand){
   if(!hand?.id||hand.closed||data.victory_closed||!Number.isSafeInteger(Number(hand.points))||Number(hand.points)<=0)return;
   const key=pointKey(data,hand);
   if(pointFlow?.key===key||completedFlows.has(key))return;
   const age=Date.now()+replayOffset-Date.parse(hand.settled_at);
   if(!Number.isFinite(age)||age< -3000||age>panelDuration)return;
   if(pointFlow){rememberFlow(pointFlow.key);pointFlow=null;}
   const winner=data.players.find(p=>String(p.seat)===String(hand.seat));if(!winner)return;
   const values=new Map(),starts=new Map(),ends=new Map(),amount=Number(hand.points);
   for(const p of data.players){
     const eligible=String(p.seat)===String(winner.seat)||((data.points_are_paired??(Number(data.capacity)===4&&data.players.length===4&&data.scoring_mode!=='individual'))&&p.team===winner.team);
     const end=Number(p.points);if(!eligible||!Number.isFinite(end))continue;
     const start=Math.max(0,end-amount);
     values.set(String(p.seat),start);starts.set(String(p.seat),start);ends.set(String(p.seat),end);
   }
   if(values.size)pointFlow={key,match:data.match_id,values,starts,ends,amount,started:false,expires:Date.now()+panelDuration};
 }
 function releasePointFlow(flow){
   if(pointFlow!==flow)return;rememberFlow(flow.key);pointFlow=null;
   if(last?.match_id===flow.match&&current()===table)drawScore(last);
 }
 const sleepPoints=ms=>new Promise(resolve=>setTimeout(resolve,ms));
 async function burstPoints(total,getTarget,isValid,onArrival,fast=false){
   if(!Number.isSafeInteger(total)||total<=0)return;
   const visualGeneration=window.dfcZ58Visuals?.epoch(),originalValid=isValid;
   isValid=()=>visualGeneration===window.dfcZ58Visuals?.epoch()&&originalValid();
   let ball=null,release=null;const coins=new Set();
   try{
     await sleepPoints(fast?120:500);if(!isValid())return;
     release=window.dfcZ58Visuals?await window.dfcZ58Visuals.acquire('points',isValid):()=>{};
     if(!release||!isValid())return;
     if(reduce()||typeof Element.prototype.animate!=='function'){onArrival(total);return;}
     const rect=stage.getBoundingClientRect(),cx=rect.left+rect.width/2,cy=rect.top+rect.height/2;
     ball=document.createElement('span');ball.className='dfc-z40-point-ball';ball.textContent='+'+total;
     ball.setAttribute('aria-hidden','true');ball.style.left=cx+'px';ball.style.top=cy+'px';document.body.append(ball);
     await Promise.race([ball.animate([{transform:'translate(-50%,-50%) scale(.45)',opacity:0},{transform:'translate(-50%,-50%) scale(1.17)',opacity:1,offset:.65},{transform:'translate(-50%,-50%) scale(1)',opacity:1}],{duration:fast?280:530,fill:'forwards'}).finished.catch(()=>{}),sleepPoints(fast?350:650)]);
     if(!isValid())return;ball.remove();sound(950,.15);
     // Keep the total exact; group coins to bound DOM/compositor work on mobile.
     const count=Math.min(total,window.dfcZ58Visuals?.budget(fast?8:12,fast?4:6)??(fast?8:12));let landed=0;
     const target=getTarget();if(!isValid()||!target?.getClientRects().length)return;
     const r=target.getBoundingClientRect(),dx=r.left+r.width/2-cx,dy=r.top+r.height/2-cy;
     await Promise.all(Array.from({length:count},async(_,index)=>{
       const batch=Math.floor(total*(index+1)/count)-Math.floor(total*index/count);
       if(!isValid())return;
       const angle=index*2.39996,spread=Math.min(rect.width,rect.height)*(.12+(index%5)*.025);
       const coin=document.createElement('span');coin.className='dfc-point-coin';coin.textContent=batch;coin.setAttribute('aria-hidden','true');
       coin.style.left=(cx-12)+'px';coin.style.top=(cy-12)+'px';document.body.append(coin);coins.add(coin);
       try{
         const delay=Math.round(index*(fast?160:550)/Math.max(1,count-1));
         await Promise.race([coin.animate([{transform:'scale(.25)',opacity:0},{transform:'translate('+Math.cos(angle)*spread+'px,'+Math.sin(angle)*spread+'px) scale(1) rotate(110deg)',opacity:1,offset:.38},{transform:'translate('+dx+'px,'+dy+'px) scale(.35) rotate(410deg)',opacity:1}],{duration:fast?480:900,delay,fill:'both',easing:'ease-in-out'}).finished.catch(()=>{}),sleepPoints((fast?550:1050)+delay)]);
       }finally{coin.remove();coins.delete(coin);}
       if(isValid()){landed+=batch;onArrival(landed);}
     }));
     if(isValid())onArrival(total);
   }finally{ball?.remove();for(const coin of coins)coin.remove();release?.();}
 }
 async function animateHandPoints(hand,token){
   const flow=pointFlow;if(!hand?.id||!flow||flow.started||!last||flow.key!==pointKey(last,hand))return;
   flow.started=true;
   const live=()=>token===epoch&&pointFlow===flow&&current()===table&&last?.match_id===flow.match&&!document.hidden;
   try{
     await burstPoints(flow.amount,()=>stage.querySelector('.dfc-seat-points[data-points-seat="'+String(hand.seat)+'"]'),live,landed=>{
       for(const [seat,start] of flow.starts)flow.values.set(seat,Math.min(flow.ends.get(seat),start+landed));
       if(live())drawScore(last);
     });
   }finally{releasePointFlow(flow);}
 }

 async function update(){
   const id=current();
   if(id!==table){
     window.dfcZ37UI?.syncSpectator(null,id);
     reset(id);
   }
   if(!id||pending||Date.now()<retryAfter||document.hidden||stage.hasAttribute('data-tournament'))return;
    if(window.dfcZ61TouchBusy?.())return;
   if(last?.state==='settled'&&last.victory_auto&&!window.dominoSpectatorMode)return;
   const client=window.sb||window.dfcSupabase;
   if(!client?.rpc)return;
   pending=true;const token=epoch;
   const requestStarted=Date.now();
   try{
     const {data,error}=await (window.dfcZ71Read?.(client,'dfc_points_scoreboard_victory',{p_table_id:id})??client.rpc('dfc_points_scoreboard_victory',{p_table_id:id}));
     if(token!==epoch||current()!==id||stage.hasAttribute('data-tournament'))return;
     if(error){console.warn('[Z40 puntos] No se pudo actualizar el marcador:',error.message||error);retryAfter=Date.now()+1000;return;}
     if(!data){
       window.dfcZ37UI?.syncSpectator(null,id);
       // An empty response can occur while seating or rotating a match.
       retryAfter=last?0:Date.now()+(window.dfcZ68Local?.nonPoints(id)&&window.dfcZ68Local?.quiet(id)?15000:10000);
       return;
     }
     if(last&&last.match_id!==data.match_id){
       shown='';replayError='';pointFlow=null;
       clearTimeout(handResultTimer);closeHandResult=null;
       result.hidden=true;
       result.removeAttribute('data-match-victory');
       resetFunding();
     }
     panel.toggleAttribute('data-dfc-points-mode',!window.dominoSpectatorMode);
     window.dfcZ37UI?.syncSpectator(data,id);
     replayState=!window.dominoSpectatorMode&&!data.victory_auto&&data.state==='settled'&&data.replay_deadline?data:null;
     const serverTime=Date.parse(data.server_time);
     if(Number.isFinite(serverTime)&&(last?.match_id!==data.match_id||last.state!=='settled')){
       replayOffset=serverTime-(requestStarted+Date.now())/2;
     }
     const visualHand=data.last_hand||data.visual_hand;
     if(visualHand?.id&&!visualHand.closed&&handKind(visualHand)==='capicua'&&Number(visualHand.bonus_points)===30){
       const age=Date.now()+replayOffset-Date.parse(visualHand.settled_at);
       if(age>=-3000&&age<6000)celebrateThirty('cap:'+data.match_id+':'+visualHand.id,'capicua');
     }
     if(pointFlow&&(pointFlow.match!==data.match_id||Date.now()>pointFlow.expires))releasePointFlow(pointFlow);
     if(visualHand)preparePointFlow(data,visualHand);
     last=data;
     window.dfcZ40SearchSync?.(data);
     panel.toggleAttribute('data-dfc-points-playing',data.state==='playing'&&!window.dominoSpectatorMode);
     drawScore(data);
     if(window.dominoSpectatorMode){
       const h=data.visual_hand||data.last_hand;
       if(h?.id&&String(h.id)!==shown&&Date.now()+replayOffset-Date.parse(h.settled_at)<20000){
         const winner=data.players.find(p=>String(p.seat)===String(h.seat));
         if(winner){showHand(data,h,winner);shown=String(h.id);void animateHandPoints(h,token);}
       }
       return;
     }
     if(!window.dominoSpectatorMode)announceRoundPasses(data);
     const hand=data.last_hand;
     const historyWinner=hand&&data.players.find(player=>player.seat===hand.seat);
     recordInfo(id,data.match_id,hand,data.players,hand?({domino:'Dominó',capicua:'Capicúa',trancazo:'Tranque'}[handKind(hand)]||'Mano terminada'):null,historyWinner,hand?{points:hand.points,bonus:hand.bonus_points,...(data.state==='settled'?{diamonds:data.pot_diamonds}: {})}:{});
     if(data.state==='settled'&&!window.dominoSpectatorMode){
       const preview=window.dfcClosingPreview;
       if(!data.victory_closed&&!data.victory_auto&&hand?.id&&Date.now()+replayOffset-Date.parse(hand.settled_at)<6000){
         const state=typeof dominoState==='undefined'?null:dominoState;
         const kind=handKind(hand);
         const source=await Promise.race([preview?.loadFrame(state,hand.id,kind,{tile:hand.deciding_tile}),new Promise(resolve=>setTimeout(()=>resolve(null),1200))]);
         if(token!==epoch||current()!==id)return;
         const winner=data.players.find(player=>player.seat===hand.seat);
         const rows=hand.remaining?.map(row=>({...data.players.find(player=>player.seat===row.seat),...row}));
         preview?.show(hand.id,hand.deciding_tile,kind,source,winner,rows);
       }
       if(preview?.delay(hand?.id)>0){drawReplay();drawTopup();return;}
       window.dfcClosingPreview?.finish(hand?.id);
       if(hand?.id&&!data.victory_closed){
         window.dfcZ32UniversalGiftAnnouncement?.beginHand(id,{id:hand.id,settled_at:hand.settled_at});
       }
       const winner=hand&&data.players.find(player=>player.seat===hand.seat);
       if(data.victory_auto&&winner){
         dominoStopPolling();
         if(shown!==String(hand.id)||!closeHandResult){
           clearTimeout(handResultTimer);
           shown=String(hand.id);
           showHand(data,hand,winner);
           void animateHandPoints(hand,token);
         }
       }else{
         clearTimeout(handResultTimer);
         closeHandResult=null;
         drawConclusion();
       }
       drawReplay();
       drawTopup();
       return;
     }
     if(!observedClosure||(hand?.id&&BigInt(hand.id)>=BigInt(observedClosure))){
       stage.removeAttribute('data-dfc-points-closing');
     }
     const preview=window.dfcClosingPreview;
     const handId=hand?.id==null?'':String(hand.id);
     const settledAt=Date.parse(hand?.settled_at);
     const outdatedHand=()=>{
       if(observedClosure&&BigInt(handId)<BigInt(observedClosure))return true;
       const live=typeof dominoState==='undefined'?null:dominoState?.hand;
       return live?.id&&['shuffling','playing'].includes(live.status)&&BigInt(live.id)>BigInt(handId);
     };
     if(handId&&!outdatedHand()&&data.victory_closed!==true&&
        Date.now()+replayOffset-settledAt<6000){
       window.dfcZ32UniversalGiftAnnouncement?.beginHand(id,{id:hand.id,settled_at:hand.settled_at});
       if(!hand.closed&&preview&&shown!==handId){
         const state=typeof dominoState==='undefined'?null:dominoState;
         const kind=handKind(hand);
         const source=await Promise.race([preview.loadFrame(state,hand.id,kind,{tile:hand.deciding_tile}),new Promise(resolve=>setTimeout(()=>resolve(null),1200))]);
         if(token!==epoch||current()!==id)return;
         if(!outdatedHand()){
           const winner=data.players.find(player=>player.seat===hand.seat);
           const rows=hand.remaining?.map(row=>({...data.players.find(player=>player.seat===row.seat),...row}));
           preview.show(hand.id,hand.deciding_tile,kind,source,winner,rows);
         }
       }
     }
     drawReplay();
     drawTopup();
     if(!handId){result.hidden=true;return;}
     if(window.dominoSpectatorMode){
       // Spectators see only the server-confirmed settled hand; they never close a player panel.
       const latestAge=Date.now()+replayOffset-settledAt;
       if(handId!==shown&&Number.isFinite(latestAge)&&latestAge>=-3000&&latestAge<=25000&&preview?.delay(handId)<=0){
         const winner=data.players.find(player=>player.seat===hand.seat);
         if(winner){shown=handId;showHand(data,hand,winner);void animateHandPoints(hand,token);}
       }
       return;
     }
     // A scoreboard response for the previous hand must not hide a newer result.
     if(observedClosure&&BigInt(handId)<BigInt(observedClosure)){preview?.finish(handId);return;}
     if(hand.closed||outdatedHand()){
       if(pointFlow?.key===pointKey(data,hand)&&!pointFlow.started)releasePointFlow(pointFlow);
       preview?.finish(handId);
       if(shown===handId&&hand.closed&&closeHandResult){clearTimeout(handResultTimer);closeHandResult=null;}
       shown=handId;result.hidden=true;return;
     }
     if(handId===shown||preview?.delay(handId)>0||closeHandResult)return;
     const winner=data.players.find(player=>player.seat===hand.seat);
     if(!winner)return;
     // Only mark this hand after its result has actually been rendered.
     // A preview started within the opening window can run past the server
     // timestamp cutoff. Give its result a short window after the reveal.
     if(Date.now()+replayOffset>=settledAt+panelDuration&&
        !preview?.completedWithin(handId,resultAfterPreviewWindow)){
       if(pointFlow?.key===pointKey(data,hand)&&!pointFlow.started)releasePointFlow(pointFlow);
       return;
     }
     showHand(data,hand,winner);
     shown=handId;
     void animateHandPoints(hand,token);
   }finally{
     if(token===epoch){
       pending=false;
       if(closureRefreshQueued){
         closureRefreshQueued=false;
         // Una respuesta vacía anterior al cierre puede haber restablecido la espera.
         retryAfter=0;
         if(current()===id)void update();
       }
     }
   }
 }
 window.dfcRefreshPointsOnClosure=state=>{
   const id=current();
   if(!id)return;
   if(table!==id)reset(id);
   const closure=(state?.hand?.status==='settled'?state.hand.id:null)??state?.last_result?.id;
   if(closure==null||(observedClosure&&BigInt(closure)<=BigInt(observedClosure)))return;
   observedClosure=String(closure);
   if(panel.hasAttribute('data-dfc-points-mode')||window.dfc012rIsPointTable?.(id)===true){
     stage.setAttribute('data-dfc-points-closing','');
   }
   retryAfter=0;
   if(pending){
     closureRefreshQueued=true;
     return;
   }
   void update();
 };
  let dfcZ68PointsStructure='';
  window.dfcZ68Local?.subscribe(e=>{if(current()!==e.tid||stage.hasAttribute('data-tournament'))return;const structure=e.key+':'+e.structuralRevision;if(!last&&e.playing&&window.dfcZ68Local?.nonPoints(e.tid)&&structure===dfcZ68PointsStructure)return;dfcZ68PointsStructure=structure;retryAfter=0;if(pending)closureRefreshQueued=true;else void update();});
  document.addEventListener('dfc:closing-preview-end',refreshAfterClose);
  new MutationObserver(()=>void update()).observe(panel,{attributes:true,attributeFilter:['class']});
 setInterval(()=>{if(!document.hidden&&navigator.onLine!==false&&panel.classList.contains('active'))void update();},1800);
 document.addEventListener('visibilitychange',()=>{if(!document.hidden)void update();});
})();


/* Show the separate points-prize balance in the FlashCoin card panel. */
(function showPendingFlashCoinBalance() {
 const connect=()=>{
   const overlay=document.getElementById('dfcLabGiftOverlay008');
   const cards=document.getElementById('dfcLabGiftUser008');
   if(!overlay||!cards)return false;
   const balance=document.createElement('p');
   balance.hidden=true;
   balance.style.cssText='margin:6px 0;text-align:center;font-weight:700';
   cards.before(balance);
   const format={format:v=>window.dfcZ57Amount?window.dfcZ57Amount(v):new Intl.NumberFormat('es-DO',{minimumFractionDigits:2,maximumFractionDigits:6}).format(v)};
   let version=0,expiryTimer;
   async function refresh(){
     const request=++version;
     clearTimeout(expiryTimer);
     if(overlay.hidden||cards.hidden){balance.hidden=true;return;}
     const client=window.sb||window.dfcSupabase;
     if(!client?.rpc)return;
     const {data,error}=await client.rpc('dfc_flashcoin_pending_total');
     if(request!==version)return;
     if(error||!data){balance.hidden=true;return;}
     balance.textContent='Saldo de cofres Flash Coin · '+format.format(data.total)+' FC';
     balance.hidden=false;
     if(data.next_expiry){
       const delay=Date.parse(data.next_expiry)-Date.parse(data.server_time);
       expiryTimer=setTimeout(refresh,Math.min(2147483647,Math.max(100,delay)));
     }
   }
   const observer=new MutationObserver(()=>void refresh());
   observer.observe(overlay,{attributes:true,attributeFilter:['hidden']});
   observer.observe(cards,{attributes:true,attributeFilter:['hidden'],childList:true});
   void refresh();
   return true;
 };
 if(connect())return;
 const observer=new MutationObserver(()=>{if(connect())observer.disconnect();});
 observer.observe(document.body,{childList:true});
})();

/* Confirm the first turn as soon as the shared deal animation finishes. */
(function syncFirstDominoTurn() {
  const stage = document.getElementById('dominoStage');
  if (!stage) return;
  let pendingHand = '';
  let completedHand = '', lastAttemptKey='', nextAttemptAt=0;
  function scheduleTurnCheck() {
    if(document.hidden)return;
    const hand = dominoState?.hand;
    const tableId = dominoCurrentTableId;
    if (!tableId || !hand?.id || !hand.me_in_hand || hand.status !== 'shuffling'){window.dfcZ62Perf?.note('dealCheckIdle');return;}
    if(completedHand !== String(hand.id) && stage.querySelector('#dfc012c-scene .phase-title')?.textContent !== 'INICIANDO LA PARTIDA')return;
    const key = String(tableId) + ':' + String(hand.id);
    if (pendingHand === key || (lastAttemptKey===key&&Date.now()<nextAttemptAt)) return;
    pendingHand = key;
    const startsAt = Date.parse(hand.play_starts_at);
    const wait = Number.isFinite(startsAt) ? Math.max(0, startsAt - mfDominoNow()) : 0;
    const sameHand = () => String(dominoCurrentTableId) === String(tableId) &&
      String(dominoState?.hand?.id) === String(hand.id) &&
      dominoState?.hand?.status === 'shuffling';
    async function check(attempt) {
      try {
        if (!sameHand() || document.hidden) return;
        const result = await sb.rpc('rf_domino_progress_v012i', {p_table_id: Number(tableId)});
        if (result.error) throw result.error;
        if (sameHand()) await loadDominoState(true, true);
      } catch (_) {
        // The server worker and regular state refresh remain available.
      } finally {
        if (sameHand() && !document.hidden && attempt < 1) {
          setTimeout(() => void check(attempt + 1), 1200);
        } else if (pendingHand === key) {
          pendingHand = '';lastAttemptKey=key;nextAttemptAt=Date.now()+3000;
        }
      }
    }
    if (wait > 0) setTimeout(() => void check(0), wait);
    else void check(0);
  }
  document.addEventListener('dfc:domino:deal-complete', event => {
    completedHand = String(event.detail?.handId || '');
    scheduleTurnCheck();
  });
  new MutationObserver(()=>{if(!(document.documentElement.classList.contains('dfc-android-native')||/Android/i.test(navigator.userAgent||''))||dominoState?.hand?.status==='shuffling')scheduleTurnCheck();}).observe(stage, {childList: true, subtree: true});
  document.addEventListener('visibilitychange', scheduleTurnCheck);
})();

document.addEventListener('dfc:giftRedeemed', event => {
  const value = event.detail?.balance;
  if(event.detail?.owner && (typeof me==='undefined'||me?.id!==event.detail.owner))return;
  if (value == null || !Number.isFinite(Number(value))) return;
  const balance = Number(value);
  if (typeof me !== 'undefined' && me) me.balance = balance;
  if (typeof setBalanceDisplay === 'function') setBalanceDisplay(balance);
});

/* Cargar el módulo de mensajes de mesa en la revisión web. */
(function(){if(document.getElementById('dominoVoiceBtn')||document.querySelector('script[data-dfc-table-chat]'))return;const script=document.createElement('script');script.dataset.dfcTableChat='';script.src='./domino-table-chat.js?v=z39-voz-7dias';script.async=false;document.head.append(script);})();

/* Pending-only Flash Coin chests; the server keeps the redemption ledger. */
(function dfcPendingGiftOnly(){
  function removeClaimed(owner,id){
    if(!owner||!id||typeof me==='undefined'||String(me?.id)!==String(owner))return;
    const root=document.getElementById('dfcLabGiftUser008');
    if(!root)return;
    for(const card of root.querySelectorAll('button[data-dfc-gift-id]')){
      if(card.dataset.dfcGiftId===String(id))card.remove();
    }
  }
  document.addEventListener('dfc:giftRedeemed',event=>{
    const d=event.detail||{};removeClaimed(d.owner,d.giftId||d.gift_id);
  });
  const removeSettledFlash=event=>{
    const d=event.detail||{};if(String(d.key||'').startsWith('flash:'))removeClaimed(d.owner,String(d.key).slice(6));
  };
  document.addEventListener('dfc:reward-settled',removeSettledFlash);
  document.addEventListener('dfc:reward-remote-settled',removeSettledFlash);
})();

/* Z40 - approved C search panel and read-only Flash Coin movement choreography. */
(function dfcZ40TableMotion(){
 'use strict';
 const $=id=>document.getElementById(id);
 const panel=$('dominoTablePanel'),stage=$('dominoStage');
 if(!panel||!stage)return;
 const css=document.createElement('style');
 css.textContent=`
 #dfcZ40Search[hidden]{display:none!important}
 #dfcZ40Search{position:absolute;z-index:24500;top:26%;left:50%;transform:translateX(-50%);width:min(63%,220px);box-sizing:border-box;padding:5px 7px;border:1px solid #e9ba50;border-radius:12px;background:linear-gradient(145deg,#193a82ed,#091638ed 68%,#0c255aed);box-shadow:0 2px 8px #0006;display:grid;grid-template-columns:24px minmax(0,1fr) 23px;gap:4px;align-items:center;color:#fff;text-align:center;font:700 clamp(9px,2.1vmin,12px) system-ui}
 #dfcZ40Search h3{grid-column:1/-1;margin:0;color:#ffe086;font:850 clamp(10px,2.5vmin,13px)/1.1 system-ui} #dfcZ40Search [data-count]{display:block;color:#ffe086;font-size:13px;line-height:1.15} #dfcZ40Search [data-copy]{overflow-wrap:anywhere} #dfcZ40Search .dfc-z40-orbit{max-width:24px} #dfcZ40Search .dfc-z40-tiles b{font-size:8px!important} #dfcZ40Search .dfc-z40-tiles b span{font-size:6px!important} #dominoTablePanel:has(#dfcPointsResult:not([hidden])) #dfcZ40Search,#dominoTablePanel:has(#dfcStandardResult:not([hidden])) #dfcZ40Search,#dominoStage[data-dfc-closing-preview] #dfcZ40Search{display:none!important}
 #dfcZ40Search .dfc-z40-orbit{position:relative;width:100%;aspect-ratio:1;border:4px solid #1269be;border-top-color:#76eaff;border-right-color:#22c9ff;border-radius:50%;box-shadow:0 0 12px #11adff,inset 0 0 9px #1675fa}
 #dfcZ40Search .dfc-z40-orbit:before{content:'';position:absolute;inset:-4px;border:4px solid transparent;border-top-color:#c5f7ff;border-radius:50%;animation:dfcZ40Orbit 2s linear infinite}
 #dfcZ40Search .dfc-z40-tiles{position:absolute;inset:12%;display:grid;align-items:center;justify-items:center;animation:dfcZ40Orbit 3.5s linear infinite}
 #dfcZ40Search .dfc-z40-tiles b{display:grid;place-items:center;position:absolute;width:42%;height:66%;border-radius:4px;border:1px solid #fff0a0;background:linear-gradient(145deg,#fff5b2,#d89a1d);color:#352006;font-size:clamp(14px,4vmin,30px);box-shadow:0 0 8px #ffca37}
 #dfcZ40Search .dfc-z40-tiles b span{display:grid;place-items:center;width:100%;height:100%;font-size:clamp(9px,2.7vmin,21px);line-height:1} #dfcZ40Search .dfc-z40-tiles b span+span{border-top:1px solid #754900} #dfcZ40Search .dfc-z40-tiles b:first-child{transform:translate(-30%,-17%) rotate(-38deg)}
 #dfcZ40Search .dfc-z40-tiles b:last-child{transform:translate(31%,19%) rotate(36deg)}
 #dfcZ40Search button{background:linear-gradient(#df5d62,#950e23);border:1px solid #ffbf8c;color:#fff;border-radius:50%;width:22px;aspect-ratio:1;font:900 15px/1 system-ui;cursor:pointer;padding:0}
 #dfcZ40Search small{display:block;color:#ffe4a4;font-size:.8em;margin-top:3px}
 #dominoTablePanel[data-dfc-z40-search] #dominoCenterStatus,#dominoTablePanel[data-dfc-z40-search] #dfcPointsWaitingStatus{visibility:hidden!important;pointer-events:none!important}
 #dfcDominoEntryLoading{background:transparent!important;pointer-events:auto!important;align-items:flex-start!important;padding-top:clamp(48px,18vh,110px)!important}
 #dfcDominoEntryLoading .dfc-loading-card{pointer-events:auto;max-width:220px!important;padding:8px!important;border:1px solid #e9ba50!important;border-radius:12px!important;background:linear-gradient(145deg,#193a82ed,#091638ed 68%,#0c255aed)!important;box-shadow:0 2px 8px #0006!important;font:700 12px system-ui!important;display:grid;grid-template-columns:24px minmax(0,1fr);align-items:center;gap:4px}
 #dfcDominoEntryLoading .dfc-loading-card strong{color:#ffe086}#dfcDominoEntryLoading .dfc-loading-card p{grid-column:2;margin:0}
 #dfcDominoEntryLoading .dfc-z40-orbit{grid-row:1/3;position:relative;width:24px;height:24px;border:3px solid #1269be;border-top-color:#76eaff;border-right-color:#22c9ff;border-radius:50%;box-shadow:0 0 8px #11adff}
 #dfcDominoEntryLoading .dfc-z40-tiles{position:absolute;inset:2px;display:grid;place-items:center;animation:dfcZ40Orbit 3.5s linear infinite}
 #dfcDominoEntryLoading .dfc-z40-tiles b{position:absolute;background:#efba45;border-radius:2px;color:#352006;font-size:6px;line-height:1;display:grid}
 #dfcDominoEntryLoading .dfc-z40-tiles b:first-child{transform:translateX(-3px) rotate(-35deg)}#dfcDominoEntryLoading .dfc-z40-tiles b:last-child{transform:translateX(3px) rotate(35deg)}
 @media(prefers-reduced-motion:reduce){#dfcDominoEntryLoading .dfc-z40-tiles{animation:none}}
 @keyframes dfcZ40Orbit{to{transform:rotate(360deg)}}
 @media(prefers-reduced-motion:reduce){#dfcZ40Search .dfc-z40-tiles,#dfcZ40Search .dfc-z40-orbit:before{animation:none}}
 .dfc-z40-fc-ball{position:fixed;z-index:2147483645;pointer-events:none;display:grid;place-items:center;transform:translate(-50%,-50%);width:clamp(78px,20vmin,120px);aspect-ratio:1;border:3px solid #fff0a0;border-radius:50%;background:radial-gradient(circle at 32% 28%,#fff6b5,#efa92c 60%,#a8640a);color:#422200;box-shadow:0 0 24px #ffcb36;font:950 clamp(14px,4vmin,25px)/1 system-ui;text-align:center}
 .dfc-z40-fc-ball small{font:800 clamp(8px,2vmin,12px)/1 system-ui}
 .dfc-z40-fc-coin{position:fixed;z-index:2147483646;pointer-events:none;width:28px;height:28px;border:2px solid #fff2a8;border-radius:50%;background:var(--fc-coin-image,radial-gradient(circle at 35% 25%,#fff4a0,#df971c)) center/cover;box-shadow:0 0 5px #ffb92a}
 body[data-dfc-z40-fc-motion] .domino-win-coin,body[data-dfc-z40-fc-motion] .dfc012j-real-coin{visibility:hidden!important}
 `;
 document.head.append(css);
 const entryLoading=$('dfcDominoEntryLoading');
 if(entryLoading){const card=entryLoading.querySelector('.dfc-loading-card'),loader=card?.querySelector('.dfc-loading-spin');if(loader){loader.className='dfc-z40-orbit';loader.innerHTML='<div class="dfc-z40-tiles"><b><span>⚂</span><span>⚄</span></b><b><span>⚃</span><span>⚁</span></b></div>';}}
 const search=document.createElement('section');search.id='dfcZ40Search';search.hidden=true;search.setAttribute('role','status');
 search.innerHTML='<h3>BUSCANDO JUGADORES</h3><div class="dfc-z40-orbit" aria-hidden="true"><div class="dfc-z40-tiles"><b><span>⚂</span><span>⚄</span></b><b><span>⚃</span><span>⚁</span></b></div></div><div><b data-count>0/4</b><div data-copy>Esperando jugadores</div></div><div><button type="button" aria-label="Cancelar búsqueda">×</button><small>Cancelar</small></div>';
 stage.append(search);const cancel=search.querySelector('button'),copy=search.querySelector('[data-copy]'),seatCount=search.querySelector('[data-count]');
 let pointState=null,matchBusy=false,nextMatch=0,tableKey='',snap=null,previousSnap=null,fetchBusy=false,nextFetch=0,lastFetchAt=0,moveQueue=[],inFlight=false,visualEpoch=0,dfcZ66VisualDemand=0;
 const seen=new Set(),holds=new Map(),resultSeen=new Set();
 const table=()=>panel.classList.contains('active')&&typeof dominoCurrentTableId!=='undefined'?Number(dominoCurrentTableId)||0:0;
 const account=()=>typeof me==='undefined'?'':String(me?.id||'');
 const db=()=>window.sb||window.dfcSupabase;
 const money=n=>typeof mfCash==='function'?mfCash(n):Number(n).toFixed(3)+' FC';
 const sleep=ms=>new Promise(r=>setTimeout(r,ms));
 const seat=id=>[...stage.querySelectorAll('#dominoSeats .domino-seat[data-seat-user]')].find(n=>String(n.dataset.seatUser)===String(id));
 const label=id=>seat(id)?.querySelector('.seat-bal');
 function active(){return table()&&!document.hidden}
 function ensureContext(){const k=account()+':'+table();if(k===tableKey)return;tableKey=k;nextFetch=0;lastFetchAt=0;visualEpoch++;snap=null;previousSnap=null;pointState=null;moveQueue=[];holds.clear();seen.clear();resultSeen.clear();inFlight=false;document.body.removeAttribute('data-dfc-z40-fc-motion');document.querySelectorAll('.dfc-z40-fc-ball,.dfc-z40-fc-coin').forEach(x=>x.remove());}
 function resultBusy(){
   const closure=pointState?.last_hand||pointState?.visual_hand||snap?.last_result;
   const key=closure?.id==null?'':String(closure.id);
   const visible=id=>{const n=$(id);return !!n&&!n.hidden&&n.getClientRects().length>0;};
   const showingResult=visible('dfcPointsResult')||visible('dfcStandardResult')||visible('dominoVictory');
   if(showingResult&&key){resultSeen.add(key);if(resultSeen.size>40)resultSeen.delete(resultSeen.values().next().value);}
   // A confirmed closure may precede its result panel: do not flash the waiting indicator in that gap.
   const age=(typeof mfDominoNow==='function'?mfDominoNow():Date.now())-Date.parse(closure?.settled_at||'');
   const pendingResult=key&&!closure?.closed&&!resultSeen.has(key)&&Number.isFinite(age)&&age>=-3000&&age<15000;
   return !!(pendingResult||showingResult||stage.hasAttribute('data-dfc-closing-preview')||inFlight||moveQueue.length>0||
      ['dfcPointsReplay','dfcPointsTopup','dfcRoundPassNotice'].some(visible));
 }
 function waiting(){
   if(!active()||!account()||window.dominoSpectatorMode||!snap||resultBusy())return null;
   const seats=Array.isArray(snap.seats)?snap.seats.filter(s=>s.user_id&&s.state==='active'):[];
   if(!seats.some(s=>String(s.user_id)===account())||!seat(account())||!seat(account()).getClientRects().length)return null;
   if(snap.hand?.status==='playing'&&snap.hand.me_in_hand!==false)return null;
   if(panel.hasAttribute('data-dfc-points-mode')||pointState){
     const p=pointState;
     if(!p||!p.players?.some(x=>x.mine))return null;
     if(p.state!=='waiting'&&snap.hand?.status!=='shuffling'&&!(snap.hand?.status==='playing'&&snap.hand.me_in_hand===false))return null;
     const capacity=Math.min(4,Math.max(2,Number(p.capacity)||4)),n=Math.min(capacity,p.players.length);
     const needed=p.allow_short_start?2:capacity;
     return {n,capacity,msg:p.verifying_contributions?'Verificando aportes…':snap.hand?.status==='playing'?'Esperando la próxima mano…':n>=needed||snap.hand?.status==='shuffling'?'Preparando reparto…':'Esperando jugadores'};
   }
   const n=Math.min(4,seats.length);
   if(n===0)return null;
   if(snap.hand?.status==='playing'&&snap.hand.me_in_hand===false)return {n,capacity:4,msg:'Esperando la próxima mano…'};
   if(snap.hand?.status==='shuffling'||(!snap.hand&&n>=2))return {n,capacity:4,msg:'Preparando reparto…'};
   if(snap.hand)return null;
   return {n,capacity:4,msg:'Esperando jugadores'};
 }
 function drawSearch(){
   const status=navigator.onLine===false||window.dfc012jReadFailed?null:waiting();
   const visible=status?.msg==='Esperando jugadores';
   if(search.hidden===visible)search.hidden=!visible;
   if(panel.hasAttribute('data-dfc-z40-search')!==visible)panel.toggleAttribute('data-dfc-z40-search',visible);
   if(cancel.parentElement.hidden)cancel.parentElement.hidden=false;
   if(!status)return;
   const value=status.n+'/'+status.capacity;
   if(seatCount.textContent!==value)seatCount.textContent=value;
   if(copy.textContent!==status.msg)copy.textContent=status.msg;
 }
 const resultObserver=new MutationObserver(()=>{ensureContext();drawSearch();});
 resultObserver.observe(panel,{attributes:true,attributeFilter:['class']});
 resultObserver.observe(stage,{attributes:true,attributeFilter:['data-dfc-closing-preview']});
 for(const id of ['dfcPointsResult','dfcStandardResult','dfcPointsReplay','dfcPointsTopup','dominoVictory']){
   const n=$(id);if(n)resultObserver.observe(n,{attributes:true,attributeFilter:['hidden','class']});
 }
 cancel.onclick=()=>{if(!table()||window.dominoSpectatorMode||cancel.disabled)return;cancel.disabled=true;try{if(typeof show==='function')show('dominoExitConfirmPanel');}finally{cancel.disabled=false;}};
 async function findReplay(p){
   if(matchBusy||Date.now()<nextMatch||!active()||window.dominoSpectatorMode||p?.state!=='waiting'||p.players?.length!==1||!p.players[0].mine)return;
   matchBusy=true;nextMatch=Date.now()+4500;const from=table(),uid=account();
   try{
     const {data,error}=await db().rpc('dfc_z40_find_replay_table',{p_match_id:p.match_id});if(error)throw error;
     if(!data?.moved||!Number(data.table_id)||uid!==account()||from!==table())return;
     const target=Number(data.table_id);
     // Recover the confirmed server seat without issuing another join or charge.
     dominoStopPolling();await dominoStopRealtime();
     if(uid!==account()||from!==table())return;
     dominoCurrentTableId=target;dominoViewAway=false;dominoResetTableEffects();
     const resumed=await db().rpc('rf_domino_resume_v11',{p_table_id:target});
     if(resumed.error)throw resumed.error;
     dominoStartPolling();await dominoHeartbeat(true);await dominoStartRealtime();await loadDominoState(true);
   }catch(error){console.warn('[Z40 búsqueda compatible]',error?.message||error);if(table()&&typeof dominoStartPolling==='function')dominoStartPolling();}
   finally{matchBusy=false;}
 }
 window.dfcZ40SearchSync=p=>{ensureContext();pointState=p;drawSearch();if(!resultBusy())void findReplay(p);};
 function applyHolds(){for(const [uid,n] of holds){const node=label(uid);if(window.dfcZ56Credit)window.dfcZ56Credit.write(node,money(n),true);else dfcR17Text(node,money(n));}}
 function mark(key){seen.add(key);if(seen.size>256)seen.delete(seen.values().next().value);}
 function eventHand(e){
   const current=String(snap?.hand?.id||snap?.last_result?.id||'');
   const explicit=e.hand_id??e.hand;
   if(explicit!=null)return String(explicit)===current?current:'';
   const occurred=Date.parse(e.occurred_at||''),start=Date.parse(snap?.hand?.play_starts_at||'')-14000;
   if(Number.isFinite(occurred)&&Number.isFinite(start)&&occurred<start-150)return '';
   return current;
 }
 function enqueue(e){
   if(!e?.event_key||seen.has(e.event_key)||!(Number(e.amount)>0))return;
   mark(e.event_key);
   const visualHand=eventHand(e);if(!visualHand)return;
   if(!seat(e.target_user))return; // Never animate money to a nonexistent seat.
   const find=(state,uid)=>Number(state?.seats?.find(s=>String(s.user_id)===String(uid))?.table_balance);
   const end=find(snap,e.target_user),before=find(previousSnap,e.target_user),payer=find(snap,e.source_user),payerBefore=find(previousSnap,e.source_user),amount=Number(e.amount);
   e={...e,visualHand,targetBefore:Number.isFinite(before)&&Number.isFinite(end)&&Math.abs(end-before-amount)<.0005?before:null,targetEnd:end,sourceBefore:Number.isFinite(payerBefore)&&Number.isFinite(payer)&&Math.abs(payerBefore-payer-amount)<.0005?payerBefore:null,sourceEnd:payer};
   if(!inFlight&&e.destination==='seat'&&e.targetBefore!==null)holds.set(String(e.target_user),e.targetBefore);
   moveQueue.push(e);if(moveQueue.length>24)moveQueue.shift();document.body.setAttribute('data-dfc-z40-fc-motion','');
   drawSearch();void drain();
 }
 async function fetchEvents(){
   ensureContext();const now=Date.now();if(!active()||!account()||!snap||fetchBusy||now<nextFetch||now-lastFetchAt<1800||!db()?.rpc||dfcIsTournamentState(snap))return;
   fetchBusy=true;lastFetchAt=now;nextFetch=now+5000;const key=tableKey,id=table(),demand=dfcZ66VisualDemand;
   let timer;const controller=new AbortController();
   try{const rpc=db().rpc('dfc_z40_fc_visual_events',{p_table_id:id});const {data,error}=await Promise.race([typeof rpc.abortSignal==='function'?rpc.abortSignal(controller.signal):rpc,new Promise(resolve=>{timer=setTimeout(()=>{resolve({error:{message:'Importes visuales pendientes'}});controller.abort();},6500)})]);if(error)throw error;
     if(key!==tableKey||id!==table())return;for(const e of data||[])enqueue(e);
     if(!data?.length&&demand===dfcZ66VisualDemand)nextFetch=Math.max(nextFetch,Date.now()+(window.dfcZ68Local?.quiet(id)?8000:5000));
   }catch(error){if(key===tableKey)nextFetch=Date.now()+6500;console.warn('[Z40 visual FC]',error?.message||error);}finally{clearTimeout(timer);fetchBusy=false;}
 }
 function position(el){const r=el?.getBoundingClientRect();return r?.width&&r?.height?{x:r.left+r.width/2,y:r.top+r.height/2}:null;}
 async function animate(e,token){
   const amount=Number(e.amount),targetId=String(e.target_user),sourceId=String(e.source_user||'');
   const visualGeneration=window.dfcZ58Visuals?.epoch();
   const good=()=>visualGeneration===window.dfcZ58Visuals?.epoch()&&token===visualEpoch&&active()&&account()&&tableKey===account()+':'+table()&&String(snap?.hand?.id||snap?.last_result?.id||'')===e.visualHand;
   const isPass=e.kind==='pass',toSeat=e.destination==='seat';
   if(!isPass){for(let i=0;i<12&&stage.hasAttribute('data-dfc-closing-preview')&&good();i++)await sleep(250);}
   const release=window.dfcZ58Visuals?await window.dfcZ58Visuals.acquire('flashcoin',good):()=>{};
   if(!release)return;if(!good()){release();return;}
   const target=()=>toSeat?label(targetId):seat(targetId);
   const nowBal=uid=>Number(snap?.seats?.find(s=>String(s.user_id)===uid)?.table_balance);
   const end=nowBal(targetId),start=toSeat&&e.targetBefore!==null&&Number.isFinite(e.targetBefore)&&Math.abs(end-e.targetEnd)<.0005?e.targetBefore:null;
   const payer=nowBal(sourceId),holdPayer=isPass&&e.sourceBefore!==null&&Number.isFinite(e.sourceBefore)&&Math.abs(payer-e.sourceEnd)<.0005;
   if(holdPayer&&label(sourceId))holds.set(sourceId,e.sourceBefore);
   if(start!==null&&label(targetId))holds.set(targetId,start);
   applyHolds();
   let ball=null;const coins=new Set();
   try{
     // The result/importe is shown before the scatter begins.
     if(!isPass)await sleep(350);if(!good())return;
     const dest=position(target()),center=position(stage);if(!dest||!center)return;
     document.body.setAttribute('data-dfc-z40-fc-motion','');
     if(holdPayer){holds.set(sourceId,payer);applyHolds();}
     ball=document.createElement('span');ball.className='dfc-z40-fc-ball';ball.setAttribute('aria-hidden','true');
     const val=document.createElement('b');val.textContent=money(amount);const note=document.createElement('small');note.textContent=isPass?'PASE FLASH COIN':e.destination==='chest'?'PREMIO AL COFRE':'BOTE GANADO';ball.append(val,note);
     const sourceName=snap?.seats?.find(s=>String(s.user_id)===sourceId);
     if(isPass)note.textContent='PASE · '+String(sourceName?.full_name||sourceName?.name||sourceName?.public_id||seat(sourceId)?.querySelector('.seat-name')?.textContent||'Jugador').trim().slice(0,28);
     const origin=position(isPass?label(sourceId):stage.querySelector('.domino-inside-pot'))||center;
     const at=isPass?{x:Math.max(55,Math.min(innerWidth-55,origin.x)),y:Math.max(55,Math.min(innerHeight-55,origin.y))}:center;
     ball.style.left=at.x+'px';ball.style.top=at.y+'px';document.body.append(ball);
     const reduced=matchMedia('(prefers-reduced-motion:reduce)').matches;
     if(reduced||typeof ball.animate!=='function'){await sleep(isPass?550:1500);return;}
     if(!isPass)await Promise.race([ball.animate([{transform:'translate(-50%,-50%) translate('+(origin.x-center.x)+'px,'+(origin.y-center.y)+'px) scale(.48)',opacity:.3},{transform:'translate(-50%,-50%) scale(1.06)',opacity:1}],{duration:550,fill:'both'}).finished.catch(()=>{}),sleep(700)]);
     if(!good())return;await sleep(isPass?400:550);if(!good())return;ball.remove();
     const count=window.dfcZ58Visuals?.budget(isPass?8:12,isPass?5:8)??(isPass?8:12);let landed=0;
     await Promise.all(Array.from({length:count},async(_,i)=>{
       if(!good())return;const c=document.createElement('span');c.className='dfc-z40-fc-coin';c.setAttribute('aria-hidden','true');c.style.left=(at.x-14)+'px';c.style.top=(at.y-14)+'px';document.body.append(c);coins.add(c);
       const angle=i*2.39996,r=43+(i%5)*15,dx=dest.x-at.x,dy=dest.y-at.y,delay=i*(isPass?45:60);
       try{await Promise.race([c.animate([{transform:'scale(.2)',opacity:0},{transform:'translate('+Math.cos(angle)*r+'px,'+Math.sin(angle)*r+'px) scale(1) rotate(120deg)',opacity:1,offset:.36},{transform:'translate('+dx+'px,'+dy+'px) scale(.3) rotate(410deg)',opacity:1}],{duration:isPass?320:950,delay,fill:'both'}).finished.catch(()=>{}),sleep((isPass?400:1100)+delay)]);}
       finally{c.remove();coins.delete(c);}
       if(good()&&start!==null){landed++;holds.set(targetId,landed===count?end:start+amount*landed/count);applyHolds();window.dfcZ56Credit?.pulse(label(targetId));}
     }));
   }finally{
     ball?.remove();for(const c of coins)c.remove();
     if(token===visualEpoch){holds.delete(sourceId);holds.delete(targetId);for(const uid of [sourceId,targetId]){const n=nowBal(uid);if(Number.isFinite(n)&&label(uid))label(uid).textContent=money(n);}}
     release();
   }
 }
 window.dfcZ71RecoverFC=(id,hand)=>{
   if(Number(id)!==table()||String(snap?.hand?.id||snap?.last_result?.id||'')!==String(hand))return;
   visualEpoch++;moveQueue=[];inFlight=false;
   for(const uid of holds.keys()){const n=Number(snap?.seats?.find(s=>String(s.user_id)===uid)?.table_balance);if(Number.isFinite(n)&&label(uid))label(uid).textContent=money(n);}
   holds.clear();document.body.removeAttribute('data-dfc-z40-fc-motion');
   document.querySelectorAll('.dfc-z40-fc-ball,.dfc-z40-fc-coin').forEach(n=>{for(const a of n.getAnimations?.()||[])try{a.cancel()}catch(_){}n.remove()});
 };
 async function drain(){
   if(inFlight)return;inFlight=true;const token=visualEpoch;
   try{while(moveQueue.length&&token===visualEpoch&&active()){const e=moveQueue.shift();if(Date.now()-Date.parse(e.occurred_at)>20000||String(snap?.hand?.id||snap?.last_result?.id||'')!==e.visualHand)continue;await animate(e,token);}}
   finally{if(token===visualEpoch){for(const uid of holds.keys()){const n=Number(snap?.seats?.find(s=>String(s.user_id)===uid)?.table_balance);if(Number.isFinite(n)&&label(uid))label(uid).textContent=money(n);}holds.clear();inFlight=false;document.body.removeAttribute('data-dfc-z40-fc-motion');drawSearch();}}
 }
 const prior=window.renderDominoState;
 if(typeof prior==='function')window.renderDominoState=function(st){ensureContext();previousSnap=snap;snap=st;const mv=st?.last_move;
   // Ordinary PLAY events already carry the board, and do not need the expensive payment-history query.
   if(st?.hand?.id!==previousSnap?.hand?.id||st?.last_result?.id!==previousSnap?.last_result?.id||(mv?.id!==previousSnap?.last_move?.id&&/PASS|WIN/i.test(String(mv?.action||'')))){++dfcZ66VisualDemand;nextFetch=0;}const pass=!dfcIsTournamentState(st)&&mv?.id&&['PASS','AUTO_PASS','BOT_PASS'].includes(String(mv.action).toUpperCase())&&Number(mv.amount)>0&&mv.recipient_user_id;
   if(pass&&Date.now()-Date.parse(mv.created_at)<6500&&!seen.has('pass:'+mv.id))document.body.setAttribute('data-dfc-z40-fc-motion','');
   if(table())window.dfcTablePots?.prepareCredit?.(st,table(),account());
   if(pass&&Date.now()-Date.parse(mv.created_at)<6500)enqueue({event_key:'pass:'+mv.id,kind:'pass',source_user:mv.user_id,target_user:mv.recipient_user_id,amount:mv.amount,destination:'seat',occurred_at:mv.created_at,hand_id:st?.hand?.id});
   const r=prior.apply(this,arguments);applyHolds();drawSearch();
   if(table())window.dfcTablePots?.syncState(st,table(),account(),window.dfc012rIsPointTable?.(table())===true||panel.hasAttribute('data-dfc-points-mode'));else window.dfcTablePots?.reset();
   if(!inFlight)document.body.removeAttribute('data-dfc-z40-fc-motion');
   void fetchEvents();return r;
 };
 setInterval(()=>{if(document.hidden||navigator.onLine===false||window.dfcZ61TouchBusy?.())return;ensureContext();if(active()){drawSearch();void fetchEvents();}},1800);
})();


/* Z40.2 — cartera administrativa unificada. No usa saldos locales. */
(() => {
  'use strict';
  const root = document.getElementById('adminWalletPanel');
  if (!root || document.getElementById('dfcZ40Wallet')) return;
  const panel = root.querySelector('.panel');
  if (!panel) return;
  const box = document.createElement('section');
  box.id = 'dfcZ40Wallet';
  box.className = 'card';
  box.innerHTML = `
    <h3>💼 Cartera Administrativa · Flash Coin y diamantes</h3>
    <div class="row" style="flex-wrap:wrap;gap:8px">
      <div style="flex:1;min-width:125px"><small>⚡ Saldo Flash Coin</small><h3 id="z40FcBalance">—</h3></div>
      <div style="flex:1;min-width:125px"><small>💎 Saldo diamantes</small><h3 id="z40DiamondBalance">—</h3></div>
    </div>
    <div id="dfcZ40Scheduled"><h4>Regalos programados</h4>
    <label for="z40FcSchedule">🎁 Cofre Flash Coin</label>
    <select class="field" id="z40FcSchedule"><option value="off">Desactivado</option><option value="daily">Diario</option><option value="weekly" disabled>Semanal (lunes, hora RD)</option></select>
    <p class="tiny" id="z40ScheduleNote"></p>
    <label for="z40DailyAmount">Importe por usuario (FC)</label>
    <input class="field" id="z40DailyAmount" inputmode="decimal" type="number" min="0.001" step="0.001">
    <label style="display:block;margin:12px 0"><input id="z40DailyDiamond" type="checkbox"> 💎 Diamantes diarios (10 por usuario)</label>
    <button class="action blue" id="z40SaveWallet" type="button">Guardar programación</button>
    <p class="tiny" id="z40DailyCost"></p></div>
    <div id="dfcZ40Manual"><h4 id="dfcZ40ManualTitle">Enviar desde la cartera</h4>
    <label for="z40SendKind">Tipo de envío</label>
    <select class="field" id="z40SendKind"><option value="fc">⚡ Flash Coin directo</option><option value="diamond">💎 Diamantes directos</option><option value="chest">🎁 Cofre Flash Coin</option></select>
    <label for="z40Ids">ID público (uno o varios, separados por coma)</label>
    <textarea class="field" id="z40Ids" rows="2" placeholder="123456, 234567"></textarea>
    <label style="display:block;margin:10px 0"><input id="z40AllUsers" type="checkbox"> Todos los usuarios reales</label>
    <label for="z40SendAmount">Importe por destinatario</label>
    <input class="field" id="z40SendAmount" type="number" inputmode="decimal" min="0.001" step="0.001">
    <button class="action green" id="z40SendWallet" type="button">Confirmar envío</button>
    <p class="tiny">Cada operación descuenta la cartera correspondiente. Los cofres vencidos que fueron financiados regresan a la cartera automáticamente.</p></div>
    <p id="z40WalletStatus" role="status" aria-live="polite"></p>
    <h4>Historial permanente</h4>
    <select class="field" id="z40HistoryKind"><option value="fc">Movimientos Flash Coin</option><option value="diamond">Movimientos diamantes</option></select>
    <div id="z40HistoryRows" class="wallet-history" style="max-height:350px;overflow:auto"></div>
    <button class="action" id="z40HistoryMore" type="button">Ver movimientos anteriores</button>
    <button class="action" id="z40RefreshWallet" type="button">Actualizar saldo</button>
  `;
  const oldCard = panel.querySelector('.card');
  if (oldCard) oldCard.after(box); else panel.append(box);
  const $ = id => document.getElementById(id);
  const status = message => { $('z40WalletStatus').textContent=message; };
  const rpc = async (name, args={}) => {
    const client = typeof sb !== 'undefined' ? sb : window.sb;
    if (!client?.rpc) throw Error('No hay conexión con el servidor');
    const {data,error} = await client.rpc(name,args);
    if(error) throw Error(error.message || 'Error del servidor');
    return data;
  };
  const valid = value => /^\d+(\.\d{1,3})?$/.test(value) && Number(value)>0 && Number.isFinite(Number(value));
  const fmt = v => Number(v).toLocaleString('es-DO',{minimumFractionDigits:3,maximumFractionDigits:3});
  const controls=['z40SaveWallet','z40SendWallet','z40FcSchedule','z40DailyDiamond','z40DailyAmount','z40SendKind','z40Ids','z40AllUsers','z40SendAmount','z40HistoryMore'];
  let busy=false, ready=false, cursor=null, historyEpoch=0, scheduleReady=false;
  function enable(on) {controls.forEach(id=>$(id).disabled=!on);$('z40Ids').disabled=!on||$('z40AllUsers').checked;}
  async function history(reset=true) {
    const epoch=++historyEpoch;
    const kind=$('z40HistoryKind').value;
    const list=$('z40HistoryRows');
    if(reset){cursor=null;list.replaceChildren();}
    const rows=await rpc('dfc_z40_wallet_history',{p_currency:kind,p_before:cursor});
    if(epoch!==historyEpoch)return;
    for(const row of rows||[]){
      const item=document.createElement('div');
      item.className='card';
      const title=document.createElement('strong');
      title.textContent=(Number(row.delta)>0?'+':'')+fmt(row.delta)+' · '+row.movement_type;
      const body=document.createElement('div');
      body.className='tiny';
      body.textContent='Saldo: '+fmt(row.balance_after)+' · '+new Date(row.created_at).toLocaleString('es-DO',{timeZone:'America/Santo_Domingo'})+' · '+(row.reference||'');
      item.append(title,body);list.append(item);
    }
    if(rows?.length)cursor=rows[rows.length-1].id;
    if(!list.children.length)list.textContent='No hay movimientos registrados.';
    $('z40HistoryMore').disabled=!rows||rows.length<100;
  }
  async function refresh(){
    const result=await rpc('dfc_z40_wallet_status');
    $('z40FcBalance').textContent=fmt(result.fc)+' FC';
    $('z40DiamondBalance').textContent=fmt(result.diamonds)+' 💎';
    scheduleReady=['off','daily','weekly'].includes(result.fc_schedule);
    $('z40FcSchedule').querySelector('option[value="weekly"]').disabled=!scheduleReady;
    $('z40FcSchedule').value=scheduleReady?result.fc_schedule:(result.fc_daily===true?'daily':'off');
    $('z40ScheduleNote').textContent=scheduleReady?'Semanal: lunes, hora de República Dominicana.':'La opción semanal aún no está habilitada en el servidor.';
    $('z40DailyDiamond').checked=result.diamond_daily===true;
    $('z40DailyAmount').value=String(result.fc_amount);
    const count=Number(result.real_users||0);
    const fcCost=count*Number(result.fc_amount),diamondCost=count*10;
    $('z40DailyCost').textContent='Usuarios reales: '+count+' · Por reparto: '+fmt(fcCost)+' FC o '+fmt(diamondCost)+' 💎 según lo activado.';
    ready=true;enable(!busy);await history();
  }
  async function load(){
    if(busy)return;
    ready=false;enable(false);status('Consultando saldos...');
    try{await refresh();status('');}
    catch(e){ready=false;enable(false);status('Cartera no disponible: '+e.message);}
  }
  async function save(){
    if(busy||!ready)return;
    const amount=$('z40DailyAmount').value.trim();
    if(!valid(amount)){status('Introduce un importe válido de hasta tres decimales.');return;}
    busy=true;enable(false);
    try{
      const mode=$('z40FcSchedule').value;
      if(!['off','daily','weekly'].includes(mode)||(!scheduleReady&&mode==='weekly'))throw Error('La opción semanal aún no está habilitada en el servidor.');
      const p={p_diamond:$('z40DailyDiamond').checked,p_amount:amount};
      await (scheduleReady?rpc('dfc_z40_wallet_schedule_config',{...p,p_fc_schedule:mode}):rpc('dfc_z40_wallet_config',{...p,p_fc:mode==='daily'}));
      await refresh();status('Configuración guardada.');
    }
    catch(e){status('No se guardó: '+e.message);}
    finally{busy=false;enable(ready);}
  }
  let pending=null, pendingActor=null;
  const storageKey=()=>{const actor=typeof me!=='undefined'?me?.id:null;return actor?'dfcZ40WalletPending:'+actor:null;};
  function getPending(payload){
    const key=storageKey();
    if(key!==pendingActor){pending=null;pendingActor=key;}
    if(key){try{const saved=JSON.parse(localStorage.getItem(key)||'null');if(saved)pending=saved;}catch(_){}}
    const serialized=JSON.stringify(payload);
    if(pending&&pending.payload!==serialized)throw Error('Existe un envío sin confirmar. Reintenta con los mismos datos antes de hacer otro envío.');
    if(!pending){pending={payload:serialized,request:crypto.randomUUID()};if(key){try{localStorage.setItem(key,JSON.stringify(pending));}catch(_){}}}
    return pending.request;
  }
  function clearPending(){const key=storageKey();if(key){try{localStorage.removeItem(key);}catch(_){}}pending=null;}
  async function send(){
    if(busy||!ready)return;
    const all=$('z40AllUsers').checked;
    const ids=all?[]:[...new Set($('z40Ids').value.trim().split(/[\s,;]+/).filter(Boolean))].sort();
    const amount=$('z40SendAmount').value.trim();
    const currency=$('z40SendKind').value;
    if(!valid(amount)||(!all&&(!ids.length||ids.some(id=>!/^\d{6}$/.test(id))))){status('Verifica los ID y el importe (hasta tres decimales).');return;}
    const payload={p_currency:currency,p_ids:ids,p_all:all,p_amount:amount};
    const unit={fc:'FC',diamond:'diamantes',chest:'FC en cofre'}[currency];
    if(!unit||!confirm('¿Confirmar '+amount+' '+unit+' por destinatario a '+(all?'TODOS los usuarios reales':ids.length+' usuario(s)')+'?'))return;
    busy=true;enable(false);
    try{
      const request=getPending(payload);
      const r=await rpc('dfc_z40_wallet_send',{...payload,p_request_id:request});
      if(!r?.ok)throw Error('El servidor no confirmó el envío');
      clearPending();$('z40SendAmount').value='';
      try{await refresh();}catch(_){ready=false;}
      status('Envío confirmado a '+r.recipient_count+' usuario(s). Referencia: '+request+(ready?'':' · Actualiza el saldo.'));
      if(typeof loadLeaderWallets==='function')loadLeaderWallets().catch(()=>{});
    }catch(e){
      // Si el servidor respondió con un rechazo inequívoco, no hubo movimiento.
      if(/saldo.*insuficiente|destinatario no válido|envío inválido|importe inválido|selecciona entre|cantidad de destinatarios/i.test(e.message))clearPending();
      status('Envío no confirmado: '+e.message);
    }finally{busy=false;enable(ready);}
  }
  $('z40AllUsers').addEventListener('change',()=>{$('z40Ids').disabled=$('z40AllUsers').checked;});
  $('z40SaveWallet').onclick=save;
  $('z40SendWallet').onclick=send;
  $('z40RefreshWallet').onclick=load;
  $('z40HistoryKind').onchange=()=>history().catch(e=>status(e.message));
  $('z40HistoryMore').onclick=()=>history(false).catch(e=>status(e.message));
  enable(false);
  new MutationObserver(()=>{if(root.classList.contains('active'))void load();else{delete root.dataset.dfcRemit;ready=false;enable(false);}}).observe(root,{attributes:true,attributeFilter:['class']});
  if(root.classList.contains('active'))void load();
})();

/* Z40.4: activity is shown only in the leader panel; offline play is isolated. */
(()=>{'use strict';
 const $=id=>document.getElementById(id);
 const style=document.createElement('style');style.textContent=`
 #dfcDominoEntryLoading{position:fixed!important;inset:auto 12px 18px auto!important;width:auto!important;max-width:calc(100% - 24px)!important;padding:0!important;background:transparent!important;pointer-events:none!important}
 #dfcDominoEntryLoading .dfc-loading-card{display:flex;align-items:center;gap:7px;width:auto!important;max-width:230px!important;padding:7px 10px!important;border-radius:12px!important;font-size:11px!important;box-shadow:0 2px 8px #0005!important}
 #dfcDominoEntryLoading .dfc-loading-spin{width:16px!important;height:16px!important;border-width:2px!important;margin:0!important;flex:0 0 16px}
 #dfcDominoEntryLoading .dfc-loading-card strong{display:none} #dfcDominoEntryLoading p{margin:0!important}
 body:has(#dominoTablePanel.active) #dfcDominoEntryLoading{display:none!important}
 #onlinePublic,#onlineUsersBtn .dfc09-online-suffix,.live-game-counts,#dominoPlayingPublic,#roulettePlayingPublic{display:none!important}
 #dfcZ404Stats[hidden]{display:none!important} #dfcZ404Stats .stat-grid{grid-template-columns:repeat(2,minmax(0,1fr))}
 .dfc-z404-offline-link{display:flex!important;align-items:center;justify-content:center;position:relative;z-index:2;text-align:center;box-sizing:border-box;width:fit-content;max-width:100%;min-height:36px;margin:5px auto 3px;padding:5px 12px;border:1px solid #51cabc;border-radius:9px;background:#116b68;color:#fff!important;font:700 12px/1.2 system-ui;text-decoration:none;box-shadow:none}
 `;document.head.append(style);
 const loading=$('dfcDominoEntryLoading'),tablePanel=$('dominoTablePanel');let loadingTimer;
 if(loading)new MutationObserver(()=>{clearTimeout(loadingTimer);if(loading.classList.contains('dfc-on')){if(tablePanel?.classList.contains('active'))loading.classList.remove('dfc-on');else loadingTimer=setTimeout(()=>loading.classList.remove('dfc-on'),8000);}}).observe(loading,{attributes:true,attributeFilter:['class']});
 const onlineBtn=$('onlineUsersBtn');if(onlineBtn){onlineBtn.title='Lista de usuarios';onlineBtn.setAttribute('aria-label','Lista de usuarios');}
 $('promOnline')?.closest('.stat')?.style.setProperty('display','none','important');$('adminOnline')?.closest('.stat')?.style.setProperty('display','none','important');
 const leader=$('leaderPanel'),root=leader?.querySelector('.panel');if(!root)return;
 const box=document.createElement('section');box.id='dfcZ404Stats';box.className='card';box.hidden=true;
 box.innerHTML='<h3>Actividad en línea</h3><div class="stat-grid"><div class="stat"><b data-k="online">—</b><small>Personas conectadas</small></div><div class="stat"><b data-k="seated">—</b><small>Asientos ocupados (incluye bots)</small></div><div class="stat"><b data-k="playing">—</b><small>Asientos en mesas con mano activa (incluye bots)</small></div><div class="stat"><b data-k="bots">—</b><small>Bots activos</small></div></div><p class="tiny" data-status role="status">Consultando…</p>';
 (root.querySelector('.stat-grid')||root.firstElementChild)?.after(box);
 const put=(k,v)=>{const n=box.querySelector('[data-k="'+k+'"]');if(n)n.textContent=String(v);};const status=box.querySelector('[data-status]');let busy=false,epoch=0;
 const authorized=()=>typeof me!=='undefined'&&me?.role==='leader'&&leader.classList.contains('active')&&!document.hidden;
 function reset(){epoch++;box.hidden=true;for(const k of ['online','seated','playing','bots'])put(k,'—');}
 async function refresh(){if(!authorized()){reset();return;}box.hidden=false;if(busy)return;busy=true;const token=epoch,uid=me.id;
  try{const client=typeof sb!=='undefined'?sb:window.sb;if(!client?.rpc)throw Error('Sin conexión');
   const [l,b]=await Promise.all([client.rpc('dfc_z20_admin_table_catalog'),client.rpc('rf_domino_bot_online_v197')]);if(token!==epoch||!authorized()||me.id!==uid)return;
   const people=typeof onlineUsers!=='undefined'&&Array.isArray(onlineUsers)?new Set(onlineUsers.map(u=>String(u.user_id||'')).filter(Boolean)):null;
   const bots=!b.error&&Array.isArray(b.data)?new Set(b.data.map(u=>String(u.user_id||'')).filter(Boolean)):null;
   const presenceReady=typeof presenceChannel!=='undefined'&&presenceChannel?.state==='joined';
   put('online',presenceReady&&people&&bots?[...people].filter(x=>!bots.has(x)).length:'—');put('bots',bots?bots.size:'—');
   const rows=!l.error&&Array.isArray(l.data?.tables)?l.data.tables:null;
   const valid=rows&&rows.every(t=>t.id!=null&&t.occupied!=null&&Number.isInteger(Number(t.occupied))&&Number(t.occupied)>=0&&Number(t.occupied)<=4&&typeof t.playing==='boolean');
   if(valid){const unique=[...new Map(rows.map(t=>[String(t.id),t])).values()];put('seated',unique.reduce((a,t)=>a+Number(t.occupied),0));put('playing',unique.filter(t=>t.playing).reduce((a,t)=>a+Number(t.occupied),0));}else{put('seated','—');put('playing','—');}
   status.textContent=l.error||b.error||!presenceReady?'Datos parciales · — indica sin confirmación':'Actualizado: '+new Date().toLocaleTimeString('es-DO');
  }catch(e){if(token===epoch&&authorized()){for(const k of ['online','seated','playing','bots'])put(k,'—');status.textContent='No se pudo confirmar la actividad.';}}finally{busy=false;}}
 new MutationObserver(()=>{if(authorized())void refresh();else reset();}).observe(leader,{attributes:true,attributeFilter:['class']});
 document.addEventListener('visibilitychange',()=>{if(authorized())void refresh();else reset();});setInterval(()=>{if(authorized())void refresh();else if(!box.hidden)reset();},12000);
})();

/* DFC_AUTO_EXIT_RECONCILE_BEGIN */
(()=>{
 'use strict';
 // UI reconciliation only: never changes seats, balances or tournament assignments.
 function createExitReconciler({context,check,leave}){
  let inflight=false,lastKey='',lastAt=0;
  return async function reconcile(){
   const c=context();
   if(!c||!c.account||!c.table||!c.visible||c.spectating||!c.needsCheck||inflight)return false;
   const key=c.account+':'+c.table,now=Date.now();
   if(lastKey===key&&now-lastAt<2500)return false;
   lastKey=key;lastAt=now;inflight=true;
   try{
    const result=await check();
    const fresh=context();
    if(!fresh||fresh.account!==c.account||fresh.table!==c.table||!fresh.visible||fresh.spectating||!fresh.needsCheck)return false;
    if(result?.error||result?.data?.ok!==true||result.data.state!=='free'||Number(result.data.table_id||0)||Number(result.data.waiting_table_id||0))return false;
    await leave(c.table);return true;
   }catch(error){return false;}finally{inflight=false;}
  };
 }
 window.dfcCreateExitReconciler=createExitReconciler;
 const context=()=>{
  const account=typeof me!=='undefined'?String(me?.id||''):'';
  const table=typeof dominoCurrentTableId!=='undefined'?Number(dominoCurrentTableId)||0:0;
  const st=typeof dominoState!=='undefined'?dominoState:null;
  const seats=st?.seats;
  const own=Array.isArray(seats)?seats.find(s=>String(s.user_id)===account):null;
  return {account,table,visible:!document.hidden&&!!document.getElementById('dominoTablePanel')?.classList.contains('active'),
   spectating:!!window.dominoSpectatorMode,
   needsCheck:window.dfc012jReadFailed===true||(Array.isArray(seats)&&(!own||own.state==='leave_after_hand'||own.state==='abandoned'))};
 };
 const reconcile=createExitReconciler({context,check:()=>{
  const db=window.sb||window.dfcSupabase||(typeof sb!=='undefined'?sb:null);
  return db?.rpc('rf_domino_012r_my_seat');
 },leave:table=>window.dfcLeaveConfirmedTable(table)});
 window.dfcZ54ReconcileExit=reconcile;
 setInterval(()=>void reconcile(),3000);
 document.addEventListener('visibilitychange',()=>{if(!document.hidden)void reconcile();});
 window.addEventListener('pageshow',()=>void reconcile());
})();
/* DFC_AUTO_EXIT_RECONCILE_END */
