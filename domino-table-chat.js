(() => {
  'use strict';
  const panel = document.getElementById('dominoTablePanel');
  const stage = document.getElementById('dominoStage');
  const chat = document.getElementById('dominoChatBtn');
  if (!panel || !stage || !chat || document.getElementById('dominoVoiceBtn')) return;

  const voiceButton = document.createElement('button');
  voiceButton.type = 'button';
  voiceButton.id = 'dominoVoiceBtn';
  voiceButton.setAttribute('aria-label', 'Grabar nota de voz');
  voiceButton.setAttribute('aria-pressed', 'false');
  voiceButton.title = 'Grabar nota de voz';
  voiceButton.textContent = '🎙';
  voiceButton.className = chat.className;
  voiceButton.style.touchAction = 'none';
  voiceButton.style.userSelect = 'none';
  chat.after(voiceButton);
  const chatList = document.getElementById('dominoChatList');
  const voiceHistory = document.createElement('section');
  voiceHistory.className = 'dfc-voice-history';
  voiceHistory.hidden = true;
  function attachHistory(){
    if(chatList && voiceHistory.parentNode!==chatList)chatList.append(voiceHistory);
  }
  attachHistory();
  if(chatList)new MutationObserver(attachHistory).observe(chatList,{childList:true});
  const voiceStyle=document.createElement('style');
  voiceStyle.textContent=`
    #dominoTablePanel #dominoStage .domino-live-actions{max-width:max(31%,136px)!important}
    #dominoTablePanel #dominoStage #dominoEmojiTray:not(.hidden){
      display:grid!important;grid-template-columns:repeat(6,minmax(0,1fr));gap:4px;
      width:min(244px,calc(100% - 20px));max-height:52vh;overflow:auto;
      box-sizing:border-box;z-index:46!important
    }
    #dominoTablePanel #dominoStage #dominoEmojiTray button{
      width:100%;min-width:0;height:36px;padding:0;font-size:20px;line-height:1
    }
    #dominoTablePanel #dominoStage .domino-live-actions > :is(#dominoChatBtn,#dominoVoiceBtn,#dominoEmojiBtn){
      box-sizing:border-box;display:inline-flex!important;position:static!important;
      align-items:center!important;justify-content:center!important;flex-direction:column!important;
      width:40px!important;height:40px!important;min-width:40px!important;min-height:40px!important;
      max-width:40px!important;max-height:40px!important;padding:2px!important;margin:0!important;
      border-radius:12px!important;font-size:19px!important;line-height:1!important
    }
    #dominoTablePanel #dominoStage .domino-live-actions > #dominoVoiceBtn[aria-pressed="true"]{
      background:#137a3c!important;border-color:#9cf6ad!important;color:#fff!important;
      font-size:11px!important;font-variant-numeric:tabular-nums
    }
    .dfc-voice-history{display:grid;gap:7px;padding:4px;min-width:0}
    .dfc-voice-history[hidden]{display:none!important}
    .dfc-voice-note{min-width:0;display:block}
    #dominoChatPanel .dfc-voice-note > .dfc-voice-ui{
      box-sizing:border-box;display:flex;align-items:center;gap:9px;padding:9px 11px;
      border:1px solid #8c7657!important;border-radius:18px;
      background:linear-gradient(115deg,#403227,#181829 78%)!important;
      color:#fff4df!important;text-align:left;font:600 12px/1.25 system-ui,sans-serif;
      min-width:0;box-shadow:0 2px 10px #0003
    }
    .dfc-voice-note .dfc-voice-ui{width:100%;max-width:100%;margin:0}
    #dominoTablePanel #dominoStage > #dominoVoiceCard{
      box-sizing:border-box;display:flex!important;align-items:center;flex-wrap:nowrap;
      position:absolute!important;z-index:45!important;
      left:45.4%!important;top:50%!important;transform:translate(-50%,-50%)!important;
      width:122px!important;height:44px!important;margin:0!important;padding:0!important;
      background:transparent!important;border:0!important;box-shadow:none!important;
      isolation:isolate;pointer-events:none;color:#f0f7ff;
      font:700 12px/1 system-ui,sans-serif;font-variant-numeric:tabular-nums;
      text-shadow:0 1px 3px #000
    }
    #dominoTablePanel #dominoStage > #dominoVoiceCard::before{
      content:'';position:absolute;inset:6px 0;z-index:-1;pointer-events:none;
      border:1px solid #4b759c;border-radius:16px;background:rgba(8,24,49,.88);
      box-shadow:0 2px 8px #030b2059
    }
    #dominoTablePanel #dominoStage > #dominoVoiceCard[hidden]{display:none!important}
    #dominoVoiceCard > button{
      box-sizing:border-box;appearance:none;position:static;
      background:transparent;border:0;box-shadow:none;color:inherit;text-shadow:inherit;
      font:inherit;margin:0;cursor:pointer;height:44px;min-height:44px;padding:0;
      pointer-events:auto
    }
    #dominoVoiceCard > .dfc-voice-strip-play{
      display:flex;align-items:center;justify-content:center;
      flex:1;gap:4px;min-width:0;border-radius:8px
    }
    .dfc-voice-strip-icon{display:grid;place-items:center;flex:0 0 12px;font-size:11px;line-height:1}
    .dfc-voice-strip-wave{
      display:flex;align-items:center;gap:2px;color:#52deff;filter:drop-shadow(0 1px 1px #000b)
    }
    .dfc-voice-strip-wave i{width:2px;height:var(--bar-height);border-radius:3px;background:currentColor}
    .dfc-voice-strip-play[aria-pressed="true"] .dfc-voice-strip-wave{color:#a4edff}
    .dfc-voice-strip-duration{min-width:4ch;text-align:center;white-space:nowrap}
    #dominoVoiceCard > .dfc-voice-close{
      display:grid;place-items:center;flex:0 0 44px;
      border-radius:8px;font-size:20px;line-height:1
    }
    .dfc-voice-ui .dfc-voice-icon{display:grid;place-items:center;width:32px;height:32px;flex:0 0 32px;
      background:#e3f8e9;color:#137b39!important;border-radius:50%;font-size:19px!important;animation:none!important}
    .dfc-voice-ui .dfc-voice-body{display:grid;flex:1;min-width:0;gap:5px;white-space:normal!important}
    .dfc-voice-ui .dfc-voice-meta{display:flex;justify-content:space-between;align-items:center;gap:6px;min-width:0}
    .dfc-voice-ui .dfc-voice-sender{overflow:hidden;text-overflow:ellipsis;white-space:nowrap;min-width:0;font-size:12px!important}
    .dfc-voice-ui .dfc-voice-time,.dfc-voice-ui .dfc-voice-duration{font:500 10px/1.25 system-ui,sans-serif;color:#d7d2c4!important;white-space:nowrap}
    .dfc-voice-ui .dfc-voice-track{display:block;height:7px;background:#394338;border-radius:10px;overflow:hidden;width:100%}
    .dfc-voice-ui .dfc-voice-fill{display:block;height:100%;width:100%;background:#22c55e;border-radius:10px;transition:width 120ms linear}
    .dfc-voice-ui:focus-visible{outline:2px solid #169347;outline-offset:-2px}
    #dominoVoiceCard > button:focus-visible{outline:2px solid #8eeeff;outline-offset:-5px}
    @media(prefers-reduced-motion:reduce){.dfc-voice-fill{transition:none!important}}
  `;
  document.head.append(voiceStyle);
  const emojiTray=document.getElementById('dominoEmojiTray');
  if(emojiTray){
    const reactions=[
      ['👍','Bien'],['👏','Aplausos'],['😎','Genial'],['😂','Risa'],['🔥','Fuego'],['💪','Fuerza'],
      ['🙌','Celebración'],['🎉','Fiesta'],['🤝','Buen juego'],['❤️','Corazón'],['😮','Sorpresa'],['😅','Alivio'],
      ['🤔','Pensando'],['😬','Nervios'],['😢','Tristeza'],['😴','Sueño'],['👀','Atento'],['🤫','Silencio'],
      ['🏆','Trofeo'],['💎','Diamante'],['⚡','Rayo'],['💯','Cien'],['🫡','Saludo'],['👋','Hola']
    ];
    const buttons=reactions.map(([emoji,label])=>{
      const button=document.createElement('button');
      button.type='button';
      button.dataset.dominoReaction=emoji;
      button.setAttribute('aria-label',label);
      button.textContent=emoji;
      return button;
    });
    emojiTray.replaceChildren(...buttons);
    emojiTray.addEventListener('click',async event=>{
      const emoji=event.target.closest('[data-domino-reaction]')?.dataset.dominoReaction;
      if(!emoji)return;
      const tableId=currentRoom();
      if(!tableId)return;
      emojiTray.classList.add('hidden');
      try{
        if(await sendDominoChat(emoji,'reaction')){
          if(tableId===currentRoom()){
            dominoShowBigEmoji(emoji);
            await window.syncDominoTableMessages(true);
          }
        }else if(tableId===currentRoom()){
          dominoShowToast(document.getElementById('dominoChatMsg')?.textContent||'No se pudo enviar el emoji.');
        }
      }catch{
        if(tableId===currentRoom())dominoShowToast('No se pudo confirmar el envío del emoji.');
      }
    });
  }
  const clips = new Map();
  let manualGeneration=0;
  // Do not transcode the recorded bytes. AAC-LC in MP4 is preferred at capture;
  // unsupported Opus containers use a local decoder, not a lower-quality copy.
  const captureFormats=['audio/mp4;codecs=mp4a.40.2','audio/webm;codecs=opus','audio/ogg;codecs=opus','audio/mp4'];
  function chooseCaptureFormat(supports){return captureFormats.find(type=>supports(type));}
  function voiceMime(bytes){
    if(bytes.length<8)return '';
    if(bytes[0]===0x1a&&bytes[1]===0x45&&bytes[2]===0xdf&&bytes[3]===0xa3)return 'audio/webm';
    if(bytes[0]===0x4f&&bytes[1]===0x67&&bytes[2]===0x67&&bytes[3]===0x53)return 'audio/ogg';
    if(bytes[4]===0x66&&bytes[5]===0x74&&bytes[6]===0x79&&bytes[7]===0x70)return 'audio/mp4';
    return '';
  }
  function isOpusContainer(mime){return /^(audio\/(webm|ogg))$/i.test(String(mime||'').split(';')[0]);}
  let decoderLoading=null;
  const decoderBase=new URL('./vendor/ogv-1.9.0/',document.baseURI).href;
  function loadVoiceDecoder(){
    if(typeof window.OGVPlayer==='function')return Promise.resolve();
    if(!decoderLoading)decoderLoading=new Promise((resolve,reject)=>{
      const script=document.createElement('script');
      script.src=new URL('ogv.js',decoderBase).href;script.async=true;
      const timer=setTimeout(()=>finish(Error('El decodificador no respondió')),12000);
      function finish(error){
        clearTimeout(timer);script.onload=script.onerror=null;
        if(error){script.remove();decoderLoading=null;reject(error);}else resolve();
      }
      script.onload=()=>{
        if(typeof window.OGVPlayer!=='function'){finish(Error('Decodificador de voz no disponible'));return;}
        if(window.OGVLoader)window.OGVLoader.base=decoderBase.replace(/\/$/,'');
        finish();
      };
      script.onerror=()=>finish(Error('Falta el decodificador local de voz'));
      document.head.append(script);
    });
    return decoderLoading;
  }
  function historyPlayers(){return [...clips.values()].map(entry=>entry.player);}
  function pauseHistory(except){historyPlayers().forEach(player=>{if(player!==except)player.pause();});}
  function disposeVoicePlayer(player){
    if(!player)return;
    try{player.pause();player.src='';player.removeAttribute('src');player.load();}catch(_){}
    player.remove();
  }
  function nativeAccepts(mime){
    const probe=document.createElement('audio');
    return Boolean(probe.canPlayType(mime));
  }
  async function prepareEntryPlayer(entry,force=false){
    if(entry.decoder||!isOpusContainer(entry.mime)||(!force&&nativeAccepts(entry.mime)))return;
    const version=roomVersion;
    await loadVoiceDecoder();
    if(version!==roomVersion||!clips.has(entry.id))throw Error('La mesa cambió');
    if(entry.decoder)return;
    const next=new window.OGVPlayer({worker:true});
    next.hidden=true;next.setAttribute('aria-hidden','true');next.style.display='none';
    const old=entry.player;
    entry.decoder=true;entry.player=next;
    bindHistoryPlayer(entry,next);entry.row.append(next);
    next.src=entry.url;
    disposeVoicePlayer(old);
  }
  function bindHistoryPlayer(entry,player){
    for(const event of ['loadedmetadata','durationchange','timeupdate','play','pause','ended','error'])
      player.addEventListener(event,()=>{if(entry.player===player)updateVoiceProgress(entry);});
    player.addEventListener('play',()=>{
      if(entry.player!==player)return;
      if(recorder||requesting||document.hidden){player.pause();return;}
      pauseHistory(player);
    });
    player.addEventListener('ended',()=>{
      if(entry.player!==player)return;
      if(tableClip===entry)hideTableVoice();
      void showVoice();
    });
    player.addEventListener('error',()=>{
      if(entry.player!==player||!entry.url)return;
      if(!entry.decoder&&isOpusContainer(entry.mime)){
        entry.forceDecoder=true;
        setVoiceMessage(entry,'Toca para escuchar en modo compatible');
      }else setVoiceMessage(entry,'No se pudo reproducir. Toca para reintentar');
    });
  }
  function formatServerTime(value){
    const date=new Date(value||'');
    if(!Number.isFinite(date.getTime()))return 'Hora pendiente';
    const opts={hour:'numeric',minute:'2-digit'};
    if(date.toDateString()!==new Date().toDateString())Object.assign(opts,{day:'numeric',month:'short',year:'numeric'});
    return new Intl.DateTimeFormat('es-DO',opts).format(date);
  }
  function formatDuration(seconds){
    if(!Number.isFinite(seconds)||seconds<0)return '–:––';
    const whole=Math.floor(seconds);
    return Math.floor(whole/60)+':'+String(whole%60).padStart(2,'0');
  }
  function makeVoiceView(button){
    button.classList.add('dfc-voice-ui');
    const icon=document.createElement('span');icon.className='dfc-voice-icon';icon.textContent='▶';
    const body=document.createElement('span');body.className='dfc-voice-body';
    const meta=document.createElement('span');meta.className='dfc-voice-meta';
    const name=document.createElement('strong');name.className='dfc-voice-sender';
    const time=document.createElement('time');time.className='dfc-voice-time';
    const track=document.createElement('span');track.className='dfc-voice-track';
    const fill=document.createElement('span');fill.className='dfc-voice-fill';track.append(fill);
    const duration=document.createElement('span');duration.className='dfc-voice-duration';duration.textContent='0:00 / –:––';
    meta.append(name,time);body.append(meta,track,duration);button.append(icon,body);
    return {button,icon,name,time,fill,duration};
  }
  function setVoiceMeta(view,meta){
    view.name.textContent=meta.mine?'Tú':(meta.sender_name||'Jugador');
    view.time.textContent=formatServerTime(meta.created_at);
    if(meta.created_at)view.time.dateTime=meta.created_at;else view.time.removeAttribute('datetime');
    view.button.setAttribute('aria-label','Reproducir nota de voz de '+view.name.textContent);
  }
  function drawVoiceProgress(view,player){
    const duration=player?.duration;
    const position=Number(player?.currentTime)||0;
    const valid=Number.isFinite(duration)&&duration>0;
    const playing=Boolean(player&&!player.paused&&!player.ended);
    view.icon.textContent=playing?'Ⅱ':'▶';
    view.button.setAttribute('aria-pressed',String(playing));
    view.fill.style.width=(valid?Math.max(0,Math.min(100,(1-position/duration)*100)):100)+'%';
    view.duration.textContent=formatDuration(position)+' / '+formatDuration(duration);
  }
  function updateVoiceProgress(entry){
    drawVoiceProgress(entry.view,entry.player);
    if(tableClip!==entry)return;
    const playing=entry.view.button.getAttribute('aria-pressed')==='true';
    stripIcon.textContent=playing?'Ⅱ':'▶';
    playVoiceButton.setAttribute('aria-pressed',String(playing));
    playVoiceButton.setAttribute('aria-label',(playing?'Pausar':'Reproducir')+' nota de voz de '+entry.view.name.textContent);
    playVoiceButton.title='';
    stripDuration.textContent=formatDuration(entry.player.duration);
  }
  function setVoiceMessage(entry,message){
    entry.view.duration.textContent=message;
    if(tableClip===entry){
      playVoiceButton.setAttribute('aria-label',message);
      playVoiceButton.title=message;
      stripDuration.textContent=playVoiceButton.disabled?'…':formatDuration(entry.player.duration);
    }
  }
  function needsVoiceDecoder(entry){
    return !entry.decoder&&isOpusContainer(entry.mime)&&(entry.forceDecoder||!nativeAccepts(entry.mime));
  }
  function installBlob(entry,blob){
    if(!entry.url){
      entry.mime=blob.type.split(';')[0];
      entry.url=URL.createObjectURL(blob);
      entry.player.src=entry.url;
      entry.player.load();
    }
  }
  function rememberClip(meta,blob){
    const id=String(meta.id);
    let entry=clips.get(id);
    if(!entry){
      const row=document.createElement('div');row.className='dfc-voice-note';
      const button=document.createElement('button');button.type='button';
      const view=makeVoiceView(button);
      const player=document.createElement('audio');player.preload='metadata';player.hidden=true;
      entry={id,row,view,player,url:'',mime:'',decoder:false,forceDecoder:false,meta:{...meta}};
      clips.set(id,entry);
      bindHistoryPlayer(entry,player);
      button.onclick=()=>void replayClip(entry);
      row.append(button,player);voiceHistory.append(row);voiceHistory.hidden=false;attachHistory();
    }else entry.meta={...entry.meta,...meta,created_at:meta.created_at||entry.meta.created_at};
    setVoiceMeta(entry.view,entry.meta);
    if(blob)installBlob(entry,blob);
    return entry;
  }
  async function getClipBlob(id,tableId){
    const {data,error}=await sb.rpc('dfc_domino_read_voice',{p_table_id:tableId,p_note_id:id});
    if(error||!data)throw Error(error?.message||'La nota ya no está disponible');
    const decoded=atob(data.audio);
    const bytes=new Uint8Array(decoded.length);
    for(let i=0;i<decoded.length;i++)bytes[i]=decoded.charCodeAt(i);
    return new Blob([bytes],{type:data.mime});
  }
  async function fetchVoiceClip(entry){
    if(entry.url)return;
    if(!entry.loading){
      const version=roomVersion,tableId=room;
      entry.loading=getClipBlob(entry.id,tableId).then(blob=>{
        if(version!==roomVersion||tableId!==currentRoom()||!clips.has(entry.id))throw Error('La nota ya no está disponible');
        installBlob(entry,blob);
      }).finally(()=>{entry.loading=null});
    }
    await entry.loading;
  }
  async function replayClip(entry,fromTable=false){
    expireVoiceClips();
    if(!clips.has(entry.id))return;
    if(recorder||requesting||document.hidden||!room)return;
    if(!entry.player.paused){entry.player.pause();return;}
    const version=roomVersion,token=++manualGeneration;
    const isCurrent=()=>version===roomVersion&&token===manualGeneration&&clips.has(entry.id)&&(!fromTable||tableClip===entry);
    try{
      if(!entry.url){
        setVoiceMessage(entry,'Cargando…');
        await fetchVoiceClip(entry);
      }
      if(!isCurrent()||recorder||requesting||document.hidden)return;
      if(needsVoiceDecoder(entry)){
        setVoiceMessage(entry,'Preparando audio compatible…');
        await prepareEntryPlayer(entry,entry.forceDecoder);
        if(!isCurrent())return;
        setVoiceMessage(entry,'Toca para escuchar');
        return; // iOS requires a fresh direct user gesture after asynchronous setup.
      }
      pauseHistory(entry.player);
      if(entry.player.ended)entry.player.currentTime=0;
      await entry.player.play();
    }catch(error){
      if(isCurrent()){setVoiceMessage(entry,'Toca para reintentar');dominoShowToast(error.message||'No se pudo reproducir la nota');}
    }
  }
  function clearClips(){
    manualGeneration++;
    clips.forEach(entry=>{disposeVoicePlayer(entry.player);if(entry.url)URL.revokeObjectURL(entry.url);});
    clips.clear();voiceHistory.replaceChildren();voiceHistory.hidden=true;
  }
  function expireVoiceClips(){
    const cutoff=mfDominoNow()-voiceHistoryMs;
    for(const [id,entry] of clips){
      if(!(Date.parse(entry.meta.created_at)<=cutoff))continue;
      clips.delete(id);
      notifiedVoice.delete(id);
      if(tableClip===entry)hideTableVoice();
      const queued=voiceQueue.indexOf(entry);
      if(queued!==-1)voiceQueue.splice(queued,1);
      disposeVoicePlayer(entry.player);
      if(entry.url)URL.revokeObjectURL(entry.url);
      entry.row.remove();
    }
    voiceHistory.hidden=!clips.size;
  }

  const voiceCard=document.createElement('div');
  voiceCard.id='dominoVoiceCard';
  voiceCard.hidden=true;
  voiceCard.setAttribute('role','group');
  voiceCard.setAttribute('aria-label','Nota de voz en la mesa');
  const playVoiceButton=document.createElement('button');
  playVoiceButton.type='button';
  playVoiceButton.className='dfc-voice-strip-play';
  const stripIcon=document.createElement('span');
  stripIcon.className='dfc-voice-strip-icon';
  stripIcon.setAttribute('aria-hidden','true');
  const stripWave=document.createElement('span');
  stripWave.className='dfc-voice-strip-wave';
  stripWave.setAttribute('aria-hidden','true');
  for(const height of [5,10,17,21,13,8,4]){
    const bar=document.createElement('i');
    bar.style.setProperty('--bar-height',height+'px');
    stripWave.append(bar);
  }
  const stripDuration=document.createElement('span');
  stripDuration.className='dfc-voice-strip-duration';
  playVoiceButton.append(stripIcon,stripWave,stripDuration);
  const closeVoiceButton=document.createElement('button');
  closeVoiceButton.type='button';
  closeVoiceButton.className='dfc-voice-close';
  closeVoiceButton.setAttribute('aria-label','Cerrar nota de voz');
  closeVoiceButton.title='Cerrar nota de voz';
  closeVoiceButton.textContent='×';
  voiceCard.append(playVoiceButton,closeVoiceButton);
  stage.append(voiceCard);

  const maxRecordingMs = 20 * 60 * 1000;
  const maxVoiceBytes = 16 * 1024 * 1024;
  const voiceHistoryMs = 7 * 24 * 60 * 60 * 1000;
  const voiceBitrate = 96000;
  let requesting = false, clockTimer = 0, startedAt = 0;
  let room = 0;
  let roomAccount = '';
  let roomVersion = 0;
  let roomOpenedAt = 0;
  let lastPoll = 0;
  let readingRoom = 0;
  let textTimer = 0;
  let reactionTimer = 0;
  let recorder = null;
  let stream = null;
  let recordingTimer = 0;
  let pendingNote = null;
  let tableClip = null;
  let loadingVoice = null;
  const seen = new Set();
  const notifiedVoice = new Set();
  const textQueue = [];
  const reactionQueue = [];
  const voiceQueue = [];

  function currentRoom() {
    return panel.classList.contains('active') && !window.dominoSpectatorMode
      ? Number(dominoCurrentTableId) || 0 : 0;
  }

  function setRecording(active, label = active ? 'Detener y enviar nota de voz' : 'Grabar nota de voz') {
    voiceButton.toggleAttribute('data-recording', active);
    voiceButton.setAttribute('aria-pressed', String(active));
    voiceButton.setAttribute('aria-label', label);
    voiceButton.title = label;
    if (!active) {clearInterval(clockTimer);clockTimer=0;voiceButton.textContent='🎙';}
  }

  function setVoiceCapture(active) {
    window.dfcVoiceRecording=active;
    try { if(navigator.audioSession) navigator.audioSession.type=active?'play-and-record':'playback'; } catch(_){}
    document.dispatchEvent(new CustomEvent('dfc:voice-capture',{detail:{active}}));
  }
  function releaseMic() {
    setVoiceCapture(false);
    clearTimeout(recordingTimer);
    stream?.getTracks().forEach(track => track.stop());
    stream = null;
  }

  function syncRoom() {
    const nextRoom = currentRoom();
    const account = typeof me === 'undefined' ? '' : String(me?.id || '');
    if (nextRoom === room && account === roomAccount) return;
    room = nextRoom;
    roomAccount = account;
    roomVersion++;
    roomOpenedAt = mfDominoNow();
    lastPoll = 0;
    seen.clear();
    notifiedVoice.clear();
    textQueue.length = reactionQueue.length = voiceQueue.length = 0;
    clearTimeout(textTimer);
    clearTimeout(reactionTimer);
    textTimer = 0;
    reactionTimer = 0;
    dominoClearSeatBubbles();
    document.getElementById('dominoBigEmoji')?.classList.remove('show');
    document.getElementById('dfcZ28ChatFloat')?.remove();
    const recording = recorder;
    recorder = null;
    if (recording?.state === 'recording') recording.stop();
    releaseMic();
    pendingNote = null;
    voiceButton.disabled = false;
    setRecording(false);
    tableClip=null;loadingVoice=null;voiceCard.hidden=true;clearClips();
    document.getElementById('dominoChatList')?.replaceChildren();
    document.getElementById('dominoMiniChatList')?.replaceChildren();
    dominoUserMessageCache.clear();
  }

  function showText() {
    if (textTimer || !textQueue.length || !room) return;
    dfcZ28ShowTableText(textQueue.shift());
    textTimer = setTimeout(() => {
      textTimer = 0;
      showText();
    }, 10000);
  }

  function showReaction() {
    if (reactionTimer || !reactionQueue.length || !room || document.hidden) return;
    const row = reactionQueue.shift();
    dominoShowSeatMessage(row);
    reactionTimer = setTimeout(() => {
      reactionTimer = 0;
      showReaction();
    }, 5000);
  }

  async function showVoice(){
    if(!room||document.hidden||requesting||recorder||loadingVoice||!voiceQueue.length||
       (tableClip&&!tableClip.player.paused&&!tableClip.player.ended))return;
    const entry=voiceQueue.pop();
    voiceQueue.length=0;
    const version=roomVersion;
    tableClip=entry;
    updateVoiceProgress(entry);
    voiceCard.hidden=false;
    playVoiceButton.disabled=true;
    loadingVoice=entry;
    try{
      setVoiceMessage(entry,'Cargando…');
      await fetchVoiceClip(entry);
      if(version!==roomVersion||tableClip!==entry)return;
      if(needsVoiceDecoder(entry))await prepareEntryPlayer(entry,entry.forceDecoder);
      if(version===roomVersion&&tableClip===entry)updateVoiceProgress(entry);
    }catch(error){
      if(version===roomVersion&&tableClip===entry){
        setVoiceMessage(entry,'Toca para reintentar');
        console.debug('Nota de voz de la mesa',error);
      }
    }finally{
      if(loadingVoice===entry)loadingVoice=null;
      if(version===roomVersion){
        if(tableClip===entry)playVoiceButton.disabled=false;
        if(voiceQueue.length)void showVoice();
      }
    }
  }

  playVoiceButton.onclick=()=>{
    if(tableClip)void replayClip(tableClip,true);
  };
  function hideTableVoice(){
    const restoreFocus=voiceCard.contains(document.activeElement);
    tableClip=null;
    voiceCard.hidden=true;
    if(restoreFocus)chat.focus({preventScroll:true});
  }

  closeVoiceButton.onclick=()=>{
    const entry=tableClip;
    loadingVoice=null;
    voiceQueue.length=0;
    hideTableVoice();
    entry?.player.pause();
  };

  async function sendVoice(blob, noteId, version) {
    if (version !== roomVersion || room !== currentRoom()) return;
    if (!blob.size || blob.size > maxVoiceBytes) {
      setRecording(false);
      pendingNote = null;
      dominoShowToast('La nota está vacía o supera el tamaño permitido.');
      return;
    }
    pendingNote = {blob, noteId};
    setRecording(false, 'Enviando nota de voz…');
    voiceButton.disabled = true;
    try {
      const bytes = new Uint8Array(await blob.arrayBuffer());
      if (version !== roomVersion || room !== currentRoom()) return;
      const mime = voiceMime(bytes);
      if(!mime){
        pendingNote = null;
        setRecording(false);
        dominoShowToast('El formato de esta grabación no es compatible.');
        return;
      }
      const parts = [];
      // A multiple of three avoids padding between base64 segments.
      const blockSize = 8190;
      for (let offset = 0; offset < bytes.length; offset += blockSize) {
        parts.push(btoa(String.fromCharCode(...bytes.subarray(offset, offset + blockSize))));
      }
      if (version !== roomVersion || room !== currentRoom()) return;
      const {data, error} = await sb.rpc('dfc_domino_send_voice', {
        p_table_id:room, p_note_id:noteId, p_mime:mime,
        p_audio:parts.join('')
      });
      if (error) throw error;
      if (String(data) !== String(noteId)) throw Error('El servidor no confirmó la nota');
      if (version !== roomVersion || room !== currentRoom()) return;
      pendingNote = null;
      rememberClip({id:noteId,sender_name:'Tú',mine:true,created_at:new Date(mfDominoNow()).toISOString()},blob.slice(0,blob.size,mime));
      void window.syncDominoTableMessages(true).catch(()=>{});
      setRecording(false);
      dominoShowToast('Nota de voz enviada.');
    } catch (error) {
      if (version !== roomVersion) return;
      setRecording(false, 'Reintentar envío de la nota de voz');
      dominoShowToast((error.message || 'Falló el envío de audio') + '. Toca el micrófono para reintentar.');
    } finally {
      if (version === roomVersion) voiceButton.disabled = false;
    }
  }

  async function beginRecording() {
    syncRoom();
    if (!room || !roomAccount || document.hidden || voiceButton.disabled || requesting || recorder) return;
    const version = roomVersion;
    if (pendingNote) {
      await sendVoice(pendingNote.blob, pendingNote.noteId, version);
      return;
    }
    if (!window.isSecureContext) {
      dominoShowToast('Abre Dominó Flash Coin mediante su enlace seguro para usar el micrófono.');
      return;
    }
    if (!window.MediaRecorder || !navigator.mediaDevices?.getUserMedia) {
      dominoShowToast('Este navegador no permite grabar notas de voz.');
      return;
    }

    requesting = true;
    voiceButton.setAttribute('aria-busy','true');
    setRecording(false,'Abriendo el micrófono…');
    voiceButton.textContent = '…';
    manualGeneration++;
    setVoiceCapture(true);
    pauseHistory();
    let microphone;
    try {
      microphone = await navigator.mediaDevices.getUserMedia({audio:{channelCount:{ideal:1},sampleRate:{ideal:48000},echoCancellation:{ideal:true},noiseSuppression:{ideal:true},autoGainControl:{ideal:true}}});
      if (document.hidden || version !== roomVersion || room !== currentRoom()) {
        microphone.getTracks().forEach(track => track.stop());
        return;
      }
      stream = microphone;
      const mime = chooseCaptureFormat(type=>MediaRecorder.isTypeSupported(type));
      const options = mime ? {mimeType:mime, audioBitsPerSecond:voiceBitrate} : {audioBitsPerSecond:voiceBitrate};
      const recording = new MediaRecorder(stream, options);
      recorder = recording;
      const chunks = [];
      recording.ondataavailable = event => { if (event.data.size) chunks.push(event.data); };
      recording.onerror = () => {
        if (recorder !== recording) return;
        recorder = null;
        releaseMic();
        setRecording(false);
        dominoShowToast('Se interrumpió la grabación.');
      };
      recording.onstop = () => {
        if (recorder !== recording) return;
        recorder = null;
        releaseMic();
        if (version !== roomVersion || room !== currentRoom()) return;
        void showVoice();
        const blob = new Blob(chunks, {type:recording.mimeType || chunks[0]?.type});
        const noteId = crypto.randomUUID();
        if (recording.sendOnStop) void sendVoice(blob,noteId,version);
        else setRecording(false);
      };
      recording.start();
      setRecording(true,'Grabando. Toca de nuevo para enviar (máximo 20 minutos)');
      startedAt=Date.now();
      const tick=()=>{const seconds=Math.min(maxRecordingMs/1000,Math.floor((Date.now()-startedAt)/1000));voiceButton.textContent=String(Math.floor(seconds/60)).padStart(2,'0')+':'+String(seconds%60).padStart(2,'0');};
      tick();clockTimer=setInterval(tick,200);
      recordingTimer = setTimeout(() => {
        if (recorder === recording) finishRecording(true);
      }, maxRecordingMs);
    } catch (error) {
      releaseMic();
      recorder = null;
      setRecording(false);
      if (version === roomVersion) {
        if (error.name === 'NotAllowedError' || error.name === 'PermissionDeniedError') {
          showMicrophonePermissionHelp();
        } else if (error.name === 'NotFoundError') {
          dominoShowToast('El teléfono no detectó un micrófono disponible.');
        } else if (error.name === 'NotReadableError') {
          dominoShowToast('El micrófono no está disponible. Cierra otras apps que lo estén usando e inténtalo de nuevo.');
        } else {
          dominoShowToast('No se pudo abrir el micrófono.');
        }
      }
    } finally {
      requesting = false;
      voiceButton.removeAttribute('aria-busy');
      if (!recorder) {
        if (version === roomVersion) setRecording(false);
        setVoiceCapture(false);
        void showVoice();
      }
    }
  }
  function showMicrophonePermissionHelp() {
    const nativeAndroid = window.Capacitor?.getPlatform?.() === 'android';
    const appleMobile = /iPhone|iPad|iPod/i.test(navigator.userAgent) ||
      (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
    const instructions = nativeAndroid
      ? 'Abre Ajustes → Aplicaciones → Dominó Flash Coin → Permisos → Micrófono y selecciona Permitir.'
      : appleMobile
        ? 'Abre los ajustes de este sitio en el navegador y selecciona Permitir en Micrófono. Si el teléfono bloqueó el acceso, revisa Ajustes → Privacidad y seguridad → Micrófono.'
        : 'Abre los permisos de este sitio en el menú de la barra de direcciones y permite el micrófono. Si el teléfono lo bloqueó, revisa los permisos del navegador en Ajustes.';
    window.alert('El micrófono está bloqueado. ' + instructions + '\n\nVuelve a la mesa y toca el micrófono para grabar.');
  }
  function finishRecording(send) {
    if(recorder?.state==='recording'){recorder.sendOnStop=send;recorder.stop();}
  }
  voiceButton.addEventListener('click',()=>{
    if(recorder)finishRecording(true);
    else void beginRecording();
  });
  voiceButton.addEventListener('contextmenu',e=>e.preventDefault());
  voiceButton.addEventListener('keydown',e=>{if(e.repeat&&(e.key===' '||e.key==='Enter'))e.preventDefault();});
  document.addEventListener('visibilitychange',()=>{if(document.hidden){finishRecording(false);pauseHistory();}else{syncRoom();void window.syncDominoTableMessages(true).catch(()=>{});}});
  window.addEventListener('pagehide',()=>finishRecording(false));
  window.addEventListener('online',()=>{
    syncRoom();
    void window.syncDominoTableMessages(true).catch(()=>{});
    if (room && pendingNote && !voiceButton.disabled && !recorder && !requesting) {
      void sendVoice(pendingNote.blob,pendingNote.noteId,roomVersion);
    }
  });

  window.syncDominoTableMessages = async function(force = false) {
    syncRoom();
    expireVoiceClips();
    if (!room || document.hidden || readingRoom === roomVersion || (!force && Date.now()-lastPoll<1600)) return;
    const version = roomVersion;
    const tableId = room;
    readingRoom = version;
    lastPoll = Date.now();
    try {
      const [chatResult, voiceResult] = await Promise.allSettled([
        sb.rpc('rf_domino_chat_list_v150',{p_table_id:tableId,p_limit:40}),
        sb.rpc('dfc_domino_voice_history',{p_table_id:tableId}).then(result=>result.error?sb.rpc('dfc_domino_list_voice',{p_table_id:tableId}):result)
      ]);
      if (version !== roomVersion || currentRoom() !== tableId) return;
      const notes = voiceResult.status === 'fulfilled' ? voiceResult.value.data : null;
      const orderedNotes = Array.isArray(notes) ? [...notes].sort((a,b)=>Date.parse(a?.created_at)-Date.parse(b?.created_at)) : [];
      const now = mfDominoNow();
      for (const note of orderedNotes) {
        if(!note?.id)continue;
        const sentAt=Date.parse(note.created_at);
        if(!Number.isFinite(sentAt)||sentAt<=now-voiceHistoryMs)continue;
        const id=String(note.id);
        const entry=rememberClip(note);
        if(notifiedVoice.has(id))continue;
        if(sentAt>=roomOpenedAt-120000&&sentAt<=now+3000){
          notifiedVoice.add(id);
          voiceQueue.push(entry);
        }
      }
      void showVoice();

      const conversation = chatResult.status === 'fulfilled' ? chatResult.value : null;
      if (!conversation || conversation.error) return;
      await dfcReloadBlocked();
      if (version !== roomVersion || currentRoom() !== tableId) return;
      const rows = dfcZ28ActiveMessages(dfcVisibleMessages(conversation.data || []));
      renderDominoMiniChat(rows);
      attachHistory();
      const orderedRows=[...rows].sort((a,b)=>Date.parse(a.created_at)-Date.parse(b.created_at));
      for (const row of orderedRows) {
        const type = String(row.kind || 'text');
        if (type === 'text' && row.message?.trim()) dominoUserMessageCache.set(String(row.user_id),row);
        const key = 'chat:' + row.message_id;
        if (seen.has(key)) continue;
        seen.add(key);
        const age = mfDominoNow() - Date.parse(row.created_at);
        if (!Number.isFinite(age) || age < -3000 || age > 10500) continue;
        if (type === 'text') textQueue.push(row);
        if (type === 'reaction' && String(row.user_id) !== roomAccount) reactionQueue.push(row);
      }
      dominoUpdateUserMessageButtons();
      showText();
      showReaction();
      if (seen.size>400) for (const key of [...seen].slice(0,200)) seen.delete(key);
    } finally {
      if (version === readingRoom) readingRoom = 0;
    }
  };
  new MutationObserver(syncRoom).observe(panel,{attributes:true,attributeFilter:['class']});
  void window.syncDominoTableMessages(true).catch(()=>{});
})();
