/* Visual azul eléctrico. Las rutas conservan los controles y servicios de Z39. */
(() => {
  'use strict';
  const $ = id => document.getElementById(id);
  const root = document.documentElement;
  // Keyboard changes the visible panel, not the scale of the page behind it.
  const textField='input:not([type=hidden],[type=button],[type=submit],[type=reset],[type=checkbox],[type=radio],[type=range],[type=file],[type=color],[type=date],[type=datetime-local],[type=month],[type=week],[type=time]),textarea';
  const autoKeyboard=new WeakSet();
  // Board/hand tiles and transient particles never contain navigation or keyboard fields.
  const gameplayOnly=node=>!!node?.closest?.('#dominoBoard,#dominoHand,.dfc-z48-drag-ghost,.dfc-tg45-flight,.dfc-z40-fc-ball,.dfc-z40-fc-coin,.dfc-z53-remote-drag')||((document.documentElement.classList.contains('dfc-android-native')||/Android/i.test(navigator.userAgent||''))&&!!node?.closest?.('.domino-turn-seconds,.dfc011-count,.dfc011-pass,.domino-seat-back-tile,.domino-back-none,.dfc-standing-back,.mix-tile,.dfc-seat-cup-amount,.dfc-seat-cup-percent,.dfc-cup-fx-particle'));
  function configureKeyboard(el){
    if(!el?.matches?.(textField)||el.hasAttribute('inputmode')&&!autoKeyboard.has(el))return;
    autoKeyboard.add(el);
    if(el.tagName==='TEXTAREA'){el.inputMode='text';return;}
    if(el.type==='number'){
      const step=el.getAttribute('step')||'1',min=el.getAttribute('min')||'0';
      el.inputMode=step==='any'||(/[.eE]/.test(step)&&!Number.isInteger(Number(step)))||!Number.isInteger(Number(min))?'decimal':'numeric';
    }else if(el.type==='tel')el.inputMode='tel';
    else if(el.type==='email')el.inputMode='email';
    else if(el.type==='url')el.inputMode='url';
    else if(el.type==='search')el.inputMode='search';
    else if(el.type==='text'){
      const p=el.getAttribute('pattern')||'';
      const key=(el.name||el.id||'').toLowerCase();
      const publicHint=/^id p[úu]blico(?: de 6 d[íi]gitos)?$/i.test((el.getAttribute('placeholder')||'').trim());
      el.inputMode=/^(?:\[0-9\]|\\d)(?:\{\d+(?:,\d*)?\}|[+*])$/.test(p)||publicHint||/^(?:recipient|public_?id|recipient_?id|user_?public_?id)$/.test(key)&&el.maxLength===6?'numeric':'text';
    }
  }
  function configureFields(node){if(node.nodeType!==1||gameplayOnly(node))return;if(node.matches(textField))configureKeyboard(node);node.querySelectorAll(textField).forEach(configureKeyboard);}
  configureFields(document.documentElement);
  new MutationObserver(records=>{for(const record of records)for(const node of record.addedNodes)configureFields(node);}).observe(document.body,{childList:true,subtree:true});
  let editUntil=0,viewportFrame=0,keyboardRelease=0;
  const editing=()=>document.activeElement?.matches?.(textField)&&!document.activeElement.readOnly&&!document.activeElement.disabled||Date.now()<editUntil;
  window.dfc39KeyboardEditing=editing;
  const setRoot=(k,v)=>{if(root.style.getPropertyValue(k)!==v)root.style.setProperty(k,v);};
  function dfc39VisibleViewport(){
    viewportFrame=0;
    const v=window.visualViewport;
    const h=Math.round(v?.height||window.innerHeight),w=Math.round(v?.width||window.innerWidth);
    if(h<=0||w<=0)return;
    const active=editing();
    root.classList.toggle('dfc39-keyboard-editing',active);
    setRoot('--dfc-keyboard-height',h+'px');
    setRoot('--dfc-keyboard-top',Math.max(0,Math.round(v?.offsetTop||0))+'px');
    if(!active||!root.style.getPropertyValue('--dfc-visible-height')){
      setRoot('--dfc-visible-height',h+'px');setRoot('--dfc-visible-width',w+'px');
    }
  }
  function queueViewport(){if(!viewportFrame)viewportFrame=requestAnimationFrame(dfc39VisibleViewport);}
  document.addEventListener('pointerdown',e=>configureKeyboard(e.target),true);
  document.addEventListener('focusin',e=>{if(e.target.matches?.(textField)){configureKeyboard(e.target);clearTimeout(keyboardRelease);editUntil=0;queueViewport();}},true);
  document.addEventListener('focusout',e=>{if(e.target.matches?.(textField)){editUntil=Date.now()+400;clearTimeout(keyboardRelease);keyboardRelease=setTimeout(()=>{queueViewport();window.dispatchEvent(new Event('dfc39:keyboard-settled'));},420);queueViewport();}},true);
  dfc39VisibleViewport();
  window.addEventListener('resize',queueViewport,{passive:true});
  window.visualViewport?.addEventListener('resize',queueViewport,{passive:true});
  window.visualViewport?.addEventListener('scroll',queueViewport,{passive:true});
  // La selección pertenece al carril, nunca a los clones ni al catálogo anterior.
  const focusedRails=new WeakMap();
  window.dfc39FocusRail=function(rail, preferred){
    if(!rail)return null;
    const cards=()=>[...rail.children].filter(el=>el.matches('[data-dfc39-official],.dfc39-points-room')&&!el.hidden);
    const key=el=>el?.dataset.dfc39FocusKey||el?.dataset.tableId||'';
    let state=focusedRails.get(rail);
    if(!state){
      state={nodes:[],key:'',pendingKey:'',moving:false,settleTimer:0,layoutFrame:0,width:rail.clientWidth};
      const delta=el=>{
        const a=rail.getBoundingClientRect(),b=el.getBoundingClientRect();
        return b.left+b.width/2-a.left-a.width/2;
      };
      const nearest=()=>rail.clientWidth?cards().reduce((best,el)=>!best||Math.abs(delta(el))<Math.abs(delta(best))?el:best,null):null;
      const select=active=>{
        if(!active)return;
        for(const el of cards()){
          el.toggleAttribute('data-dfc39-focused',el===active);
          if(el===active)el.setAttribute('aria-current','true');else el.removeAttribute('aria-current');
        }
        state.key=key(active);
      };
      const settle=()=>{
        clearTimeout(state.settleTimer);state.settleTimer=0;
        state.moving=false;state.pendingKey='';
        rail.removeAttribute('data-dfc39-moving');
        if(rail.isConnected)select(nearest());
      };
      const postpone=()=>{
        state.moving=true;
        if(!rail.hasAttribute('data-dfc39-moving'))rail.setAttribute('data-dfc39-moving','');
        clearTimeout(state.settleTimer);
        state.settleTimer=setTimeout(settle,160);
      };
      const center=(el,behavior='auto')=>{
        if(!el||!rail.clientWidth)return;
        const distance=delta(el);
        if(Math.abs(distance)<1.5){if(!state.moving){state.pendingKey='';select(el)}return;}
        if(behavior==='smooth')postpone();
        rail.scrollTo({left:rail.scrollLeft+distance,behavior});
      };
      const schedule=target=>{
        if(state.layoutFrame)cancelAnimationFrame(state.layoutFrame);
        state.layoutFrame=requestAnimationFrame(()=>{
          state.layoutFrame=0;
          if(rail.isConnected&&!state.moving&&cards().includes(target)){
            center(target);select(target);
          }
        });
      };
      state.select=select;state.schedule=schedule;
      state.step=dir=>{
        const list=cards();if(!list.length)return;
        const current=list.find(el=>key(el)===(state.pendingKey||state.key))||nearest()||list[0];
        const i=list.indexOf(current),next=list[Math.max(0,Math.min(list.length-1,i+dir))];
        if(!next||next===current)return;
        state.pendingKey=key(next);
        center(next,matchMedia('(prefers-reduced-motion: reduce)').matches?'auto':'smooth');
      };
      rail.addEventListener('scroll',postpone,{passive:true});
      rail.addEventListener('scrollend',settle,{passive:true});
      for(const event of ['pointerdown','touchstart','wheel'])rail.addEventListener(event,()=>{state.pendingKey='';},{passive:true});
      if(typeof ResizeObserver==='function'){
        new ResizeObserver(()=>{
          const width=rail.clientWidth;
          if(width===state.width)return;state.width=width;
          if(width&&!state.moving)state.schedule(cards().find(el=>key(el)===state.key)||nearest());
        }).observe(rail);
      }
      focusedRails.set(rail,state);
    }
    const list=cards(),changed=list.length!==state.nodes.length||list.some((el,i)=>el!==state.nodes[i]);
    if(changed||preferred!==undefined){
      state.nodes=list;
      if(!state.moving||preferred!==undefined){
        const wanted=preferred===undefined?state.key:preferred;
        const target=list.find(el=>key(el)===wanted)||list[0];
        if(target){state.select(target);state.schedule(target);}
      }
    }
    return state;
  };
  const entry = document.currentScript;
  const cashierArt = new URL('./images2/z39/cajero-promotor.webp', entry?.src || location.href).href;

  // Sonido original de trinquete: una muesca breve, reutiliza el motor de sonido de dominó.
  const ratchetWav='UklGRrYIAABXQVZFZm10IBAAAAABAAEAwF0AAIC7AAACABAATElTVBoAAABJTkZPSVNGVA0AAABMYXZmNjEuNy4xMDMAAGRhdGFwCAAA+v8GAA0ANwAaAAEAJwDb/3r/7v/J/2D/hP/7/1UAFACDAcP/EwCgACn/NAGHAf/9tP2AAnn7qfu2A3/+h/98Ao8CpwAVANwBb/6B/qT/Uv1k/mL/Ev9VAMP++gGy/hYCiQPQ/Q0CS/67/koAWP8K/9T/2f/z/KUA9gADAYAC/v8yAl8ALv7E/iv+5f+F/+ECAgH3/WgBg/08/8oA0P/6AAcBggCT/b0A5f9D/lkArgOV/xn/9QL7/vj+z/3JAX/+Cf1RAzcAHP/TAOsBff/X/43+dv/H/wH/rgC0/xEALv/n/wf/LwDQADgBpwAp//H+AP+D/z8AeQFW/g0A2wLh/ZX+QQCr/KX+mQC4Ac0Av/9hBCr/cQEzAbf8EwGM/iwDewARA8wA6vyYAUz9l/5N/ygBRwEYAi0DkgD4/+H+Z/4R/9P/lv9FABYCOv+T/gECJf41/n8CPwAZACz/HACx/Tn+ogJnAbkAvQEhAQ7+WP7r/+z9CPyZAikArP/DA6oBdQLz/RX+Zv+g/w4BoAFWAMT9Af7t/pQCIwHZARwBr/4P/h3/cQJa/2sAX/4x/NT8hf9zAKT/GQGd/bH9nP0N/lz/Dv7LAowCewRf+XEEpu9PAW/jsBDpCa8KVyVW8mr7XN9nLWfVIws2F8sHi/xt6ccVrNEx98jyYOBC1kAMyS4t9hAeJiPdBh4AMSVXJG7nzBPbJ0vxT/aVBsAJsd3lBnkXzAJq+XgCF/MUzfX5jfHl1xHm8fhfBSUD5BHO/CAREQfGGZ8MigoJGEwhmQtj8VcNtPSR3yLsYNzV6J0BVRg3Ad/1qfx86KLoye1uChgGxvr+ASEHjQD9FX0iyBUHDXQTtP5q+YAPCBTbCWQO9hDx+2MBr//U9lrzvfeY8hjjtems82zrI/DX+ef/5/i2/nb5/fQ4/q8LewwFBPIOoQsgCasKCA+4ARoBmgZ9AQ39sQFoB0kELvh59mz2hPY281j+sf5X8/n71fxo+zT+vQI2BLH3cf7YAEv8WgFpBDwJywKNCG0DU//sBPcE1v0I/poABAONBfwDwgMSADv/5wARAeMAowK9ADj/MvvP/CoDVgMa/wkDtP2u++D6tf6C/fMCBgfvAI/6j/u9AnkGqQcWC4oGG/2VAUwAfv29AOsFnwR5/Q3/SQTLAOUCMgIK/0/8WQKmARIAPwG4AGT8Q/nh+LP4d/w3/Bf9F/is9rX4Vfo3+of46fk4/G//fQK1ByMK+gQeBikGtwQkBwkHuwPAAlwGbQL6/HoA4f0f+9sEiQHW/8ABtQXdA80Bbf40/Pb9IQAuAXr9eP+i/mv+L/si/IP9cf/LADUA+ALg/5/6kfxb/5H6p/6OBcP/oP1B/tYA7/8jAuUFHgRWAXABEP+6+gr85P58AMf/pP7ZAcoDxQPsAdIDTwII/vv7c/r1/Oz+7/1/+oH9YwB3AL79Cv8XAv8DxARxAwkAQ/6UAMP9n/p8+wUAfP/d/1ICCwBI/AP7PP0h/YkA3AKOAIr+MPyo+of8SP/2ASIDqQA6AJb/Bv7VAMIBaANvA4ECHwS2A1MBov/ZAYf/0/1tAQcCqP9jANn/Ff/S/vL9/f5D/9AB7f+Z/38B1QGG/6D+nAF3AdcAfAGjAbX/0f1j/2UB8AHcApcBRAF6/3r+uP5s/fH+Ff8//qv+7f+v/2n/8/19/2QAYgB3Ak4DfAFwAOABfgHVAGwBvQAIAKr+VP1NAGT/cf2t/Qn+OPyy/dH9Tf5lADcB7f9u/40AYv+u/ycBQQFjAmwAngD7/ur9p////0gASwDx////yP3k/9sBsAD9/RX+M/7u/fL+zf59/gv/Rv5+/cz/2wHOA9MBNwA6AFb/x/9LAUsBkQBj/z3+d/8M/4P/aAGPABf/4f7d/W39yfyB/kcBSgIGAoUB+/4I/cYAwQAUAYwB9wBb/1L/f/8V/qD+TAE/AjkB/wEpAgsBGQEhAawATv9iAFAA8/86/wb/qf+N/0f+yP6LAUYBBQAqAWICEAJkAWMBjACfAHMAfAALAAgA3P6O/WL+Gv9A/9r9/v6f/6//6gADAY4Apv80/i3++/4+/00B0wKBAkABwQAOAQcBoAHOAI4Aif/E/7sA8P+K/7P/c/8N/0f+Lf5j/vP9iv1Q/or/UwD//0T/p/64/yUBLgETAZsBBgHW/3j//f43/0AAbgEXAbL/iv8P/8T+Df+2/9j/zP/c/8j/7/+1APAAWAC0/1P//P6P/wkB7QCGAGgA0wASAI7/8v+T/7j/2v+G/7z/AwBb/4n/MgBTADwAm/+c/73/ugBQAeYAHQAhAJEAuwAjAbgADQB3ADUAhv8h/37/f/8p/6z/FwDK/8//3v+E/2P/0P/B/4b/af/9/zAARgCMAEEA/P+///v/3/8uAJYAuwC+AEMALwD5/9b/IAD3/7b/uf/T/7P/XP9o/8n/0P/S/wwAOQABAD8ACwBY/7n/iwCMAGoApgAOAAcAOQBeAD8A0v/q/4//eP/A//P/9f8TABcA1v/C/7f/EgCcAKIAnwBxABcA2/8HAIQArQB1AGUAZgATADMAOQATADoABADS/8//z/+x/8//1//k/+n/5v/y//3/AQArAB4A3v/0/zQAXQBiADEADQD2/77/7/8qABUA7P/k/+P/6v/4/yQAPgAdAA0A+P/K/9P/7f/T/+H/JAAyACAAJAAbAAEA7v/x/wAA+/8MAB4ACwAAAAEACgANAAgABQD2/+X/6P/s/+3/AAAGAAAA+P/z//f/9//3//3//f/3//7/+//3/wQABwACAAIABQACAAUADgARAAcA/f/9//3//v8DAAQA/f/4//n//P///wAAAAD//wAAAwADAAEAAQACAAIAAQABAAEAAAAAAAAA';
  let ratchetBuffer=null,ratchetLoading=null,lastRatchet=-Infinity;
  function carouselSoundAllowed(){
    try{return !document.hidden&&typeof dominoSoundIsEnabled==='function'&&dominoSoundIsEnabled();}catch{return false}
  }
  function prepareRatchet(){
    if(!carouselSoundAllowed()||typeof getAudioContext!=='function')return;
    try{
      const ctx=getAudioContext();
      if(!ctx)return;
      if(ctx.state==='suspended')ctx.resume().catch(()=>{});
      if(!ratchetBuffer&&!ratchetLoading){
        const bytes=Uint8Array.from(atob(ratchetWav),c=>c.charCodeAt(0));
        ratchetLoading=ctx.decodeAudioData(bytes.buffer).then(buffer=>{ratchetBuffer=buffer;}).catch(()=>{}).finally(()=>{ratchetLoading=null;});
      }
    }catch{}
  }
  function carouselTick(){
    if(!carouselSoundAllowed())return;
    const now=performance.now();
    if(now-lastRatchet<65)return;
    prepareRatchet();
    if(!ratchetBuffer)return;
    try{
      const ctx=getAudioContext();
      if(ctx?.state!=='running')return;
      const output=typeof audioOutput==='function'?audioOutput():ctx.destination;
      if(!output)return;
      const source=ctx.createBufferSource(),gain=ctx.createGain();
      source.buffer=ratchetBuffer;
      gain.gain.value=.22;
      source.connect(gain);gain.connect(output);
      source.onended=()=>{source.disconnect();gain.disconnect();};
      source.start();lastRatchet=now;
    }catch{}
  }
  window.dfcCarouselTick=carouselTick;
  window.dfcPrepareCarouselSound=prepareRatchet;
  const scrollRails='.dfc39-card-carousel,#dfc39-lobby #dominoLobbyModes';
  const railStates=new WeakMap();
  function armRail(rail){
    if(!rail||rail.scrollWidth<=rail.clientWidth+4)return;
    railStates.set(rail,{last:rail.scrollLeft,travel:0,until:performance.now()+1800});
    prepareRatchet();
  }
  function railFrom(target){
    return target?.closest?.(scrollRails);
  }
  function armFromControl(target){
    const button=target?.closest?.('button');
    if(!button||button.disabled)return;
    if(button.closest('.dfc39-dots'))armRail($('dfc39-home')?.querySelector('.dfc39-carousel'));
    else if(button.closest('.dfc39-room-controls'))armRail($('dominoLobbyModes'));
    else if(button.matches('[data-step]')&&button.closest('#dfc-z37-screen'))armRail($('dfc-z37-content')?.querySelector('.dfc-z37-points-carousel'));
  }
  for(const eventName of ['pointerdown','touchstart','wheel']){
    document.addEventListener(eventName,event=>{
      if(!event.isTrusted)return;
      if(eventName==='pointerdown'&&!ratchetBuffer)prepareRatchet();
      const rail=railFrom(event.target);
      if(rail)armRail(rail);
      else armFromControl(event.target);
    },{capture:true,passive:true});
  }
  document.addEventListener('click',event=>{if(event.isTrusted)armFromControl(event.target);},{capture:true});
  document.addEventListener('keydown',event=>{
    if(!event.isTrusted)return;
    if(['ArrowLeft','ArrowRight','Home','End','PageUp','PageDown'].includes(event.key))armRail(railFrom(event.target));
    else if(['Enter',' '].includes(event.key))armFromControl(event.target);
  },{capture:true});
  document.addEventListener('scroll',event=>{
    const rail=event.target,state=railStates.get(rail);
    if(!state||performance.now()>state.until)return;
    const pos=rail.scrollLeft;
    state.travel+=Math.abs(pos-state.last);state.last=pos;
    if(state.travel>=26){state.travel%=26;carouselTick();}
  },{capture:true,passive:true});

  function cashierImage() {
    const image = document.createElement('img');
    image.className = 'dfc39-cashier-art';
    image.src = cashierArt;
    image.alt = '';
    image.width = 48;
    image.height = 48;
    return image;
  }

  function addCashierScene(container, attribute) {
    if (!container) return;
    container.setAttribute(attribute, '');
    const light = document.createElement('span');
    light.className = 'dfc39-cashier-light';
    light.setAttribute('aria-hidden', 'true');
    container.prepend(light);
  }

  function prepareFloatingHeader(id, title, emblemClass, glyph) {
    const panel = $(id)?.querySelector('.panel');
    const heading = panel?.querySelector(':scope > h2');
    const back = panel?.querySelector(':scope > button.close');
    if (!heading || !back) return;

    const header = document.createElement('header');
    header.className = 'dfc39-floating-cashier-header';
    const emblem = document.createElement('span');
    emblem.className = 'dfc39-floating-emblem ' + emblemClass;
    emblem.setAttribute('aria-hidden', 'true');
    emblem.textContent = glyph;
    const instructions = heading.nextElementSibling;
    if (id === 'promotersPanel' && instructions?.classList.contains('tiny')) instructions.hidden = true;
    heading.replaceChildren(emblem, title);
    back.setAttribute('aria-label', 'Volver');
    heading.before(header);
    header.append(heading, back);
  }

  function promoterName(value) {
    const name = value.normalize('NFKC').replace(/\p{Variation_Selector}/gu, '').replace(/[^\p{L}\p{M}\p{N}.'’\p{Pd}]+/gu, ' ').trim()
      .replace(/\s+promotor(?:a|es)?\b.*$/iu, '').trim().replace(/(\p{L}{2})\.+$/u, '$1');
    if (name === name.toLocaleUpperCase('es-DO')) {
      return name.replace(/\p{L}{3,}/gu, word => word[0] + word.slice(1).toLocaleLowerCase('es-DO'));
    }
    return name;
  }

  function preparePromoterDirectory() {
    const directory = $('promotersList');
    if (!directory) return;
    prepareFloatingHeader('promotersPanel', 'Promotores', 'dfc39-promoter-trophy', '🏆');

    directory.setAttribute('role', 'list');
    directory.setAttribute('aria-label', 'Promotores disponibles');
    directory.tabIndex = 0;
    function formatRows() {
      for (const card of directory.children) {
        card.setAttribute('role', 'listitem');
        const label = card.querySelector(':scope > strong');
        if (!label || card.classList.contains('dfc39-promoter-row')) continue;
        const name = promoterName(label.textContent);
        const identity = document.createElement('span');
        identity.className = 'dfc39-promoter-identity';
        const initials = document.createElement('span');
        initials.className = 'dfc39-promoter-initials';
        initials.textContent = name.split(/\s+/u).slice(0, 2).map(word => Array.from(word)[0] || '').join('').toUpperCase() || 'P';
        initials.setAttribute('aria-hidden', 'true');
        const role = document.createElement('small');
        role.textContent = 'Promotor';
        const details = label.nextElementSibling;
        if (details?.matches('span.tiny')) details.hidden = true;
        label.textContent = name || 'Promotor';
        label.before(identity);
        identity.append(initials, label, role);
        card.classList.add('dfc39-promoter-row');
        const contact = card.querySelector('.action.wa');
        if (!contact) continue;
        contact.textContent = 'WhatsApp';
        contact.setAttribute('aria-label', name ? 'Contactar a ' + name + ' por WhatsApp' : 'Contactar al promotor por WhatsApp');
      }
    }
    new MutationObserver(formatRows).observe(directory, {childList:true});
    formatRows();
  }

  const modes = [
    ['gane', 'Por gane', 'flashcoin'],
    ['points-individual', 'Mesa por puntos individual', 'points'],
    ['points-unido', 'Mesa por puntos unido', 'points'],
    ['pintintin', 'Pintintín', 'table'],
    ['tournament', 'Torneos', 'trophy'],
  ];

  function button(label, handler, classes = 'dfc39-secondary') {
    const control = document.createElement('button');
    control.type = 'button';
    control.className = classes;
    control.textContent = label;
    control.addEventListener('click', handler);
    return control;
  }

  function clickExisting(id) {
    const target = $(id);
    if (target && !target.disabled) target.click();
  }

  function openWallet() {
    const wallet = $('balanceBtn');
    if (!wallet || wallet.disabled) return;
    // La pantalla clásica redirige el clic del saldo al formulario de envío.
    if (typeof wallet.onclick === 'function') return wallet.onclick.call(wallet);
    wallet.click();
  }

  // Z39: centro de avisos; reutiliza los canjes existentes.
  let coinNoticeDialog, coinNoticeStatus, coinNoticeList, coinNoticeRequest = 0;
  let coinPermissionStatus, coinPermissionButton, coinPermissionPending = false;
  let pushReady=null,pushPreparing=false,pushDeviceState='',pushLocalOwner='',pushAuthDb=null,pushAuthEpoch=0;
  const pushOwnerKey='dfc39-web-push-owner';
  function pushStoredOwner(){
    try{return localStorage.getItem(pushOwnerKey)||pushLocalOwner;}catch(_){return pushLocalOwner;}
  }
  function rememberPushOwner(owner){
    pushLocalOwner=owner;
    try{if(owner)localStorage.setItem(pushOwnerKey,owner);else localStorage.removeItem(pushOwnerKey);}catch(_){}
  }
  function decodePushKey(value){
    const raw=atob(value.replace(/-/g,'+').replace(/_/g,'/'));
    return Uint8Array.from(raw,x=>x.charCodeAt(0));
  }
  function pushSessionId(session){
    try{
      const claim=JSON.parse(atob(session.access_token.split('.')[1].replace(/-/g,'+').replace(/_/g,'/')));
      return validOwner(claim.session_id)?claim.session_id:null;
    }catch(_){return null;}
  }
  function observeCoinPushAuth(db){
    if(!db||pushAuthDb===db||typeof db.auth?.onAuthStateChange!=='function')return;
    pushAuthDb=db;
    db.auth.onAuthStateChange((event,session)=>{
      const previous=pushStoredOwner();
      if(event==='SIGNED_OUT'||(previous&&session?.user?.id&&session.user.id!==previous)){
        ++pushAuthEpoch;pushReady=null;pushDeviceState='';
        syncCoinPermission();
        // No esperar llamadas de Supabase dentro del callback de autenticación.
        setTimeout(async()=>{
          try{
            if(previous&&pushStoredOwner()!==previous)return;
            const reg=await navigator.serviceWorker?.getRegistration();
            const existing=await reg?.pushManager?.getSubscription();
            if(existing&&(!previous||pushStoredOwner()===previous)){
              if(!await existing.unsubscribe())return;
            }
            if(!previous||pushStoredOwner()===previous)rememberPushOwner('');
          }catch(_){}
          finally{void prepareCoinPush();}
        },0);
      }else if(event==='SIGNED_IN')setTimeout(()=>void prepareCoinPush(),0);
    });
  }
  async function prepareCoinPush(){
    if(pushPreparing||coinPermissionPending||!window.isSecureContext||!navigator.serviceWorker||!window.PushManager||!window.Notification||window.Notification.permission==='denied')return;
    pushPreparing=true;
    const epoch=pushAuthEpoch;
    try{
      const db=noticeDb();observeCoinPushAuth(db);
      const session=(await db?.auth.getSession())?.data?.session;
      const uid=session?.user?.id,sid=pushSessionId(session);
      if(!uid||!sid||!db?.from){pushReady=null;pushDeviceState='';return;}
      if(pushReady?.uid!==uid||pushReady?.sid!==sid){pushReady=null;pushDeviceState='';}
      const reg=await navigator.serviceWorker.getRegistration();
      if(!reg?.active||!reg.pushManager){pushReady=null;pushDeviceState='';return;}
      const result=await db.from('dfc_z39_push_config').select('enabled,public_key').eq('singleton',true).maybeSingle();
      if(result.error||!result.data?.enabled||!result.data.public_key){pushReady=null;pushDeviceState='';return;}
      const key=decodePushKey(result.data.public_key);
      if(key.length!==65||key[0]!==4){pushReady=null;pushDeviceState='';return;}
      const existing=await reg.pushManager.getSubscription();
      const current=(await db.auth.getSession())?.data?.session;
      if(epoch!==pushAuthEpoch||current?.user?.id!==uid||pushSessionId(current)!==sid){pushReady=null;pushDeviceState='';return;}
      if(!existing||pushStoredOwner()!==uid)pushDeviceState='';
      pushReady={db,uid,sid,reg,key,existing,epoch};
      if(existing&&pushStoredOwner()===uid&&pushDeviceState!=='registered'&&window.Notification.permission==='granted'){
        const previous=existing.options?.applicationServerKey;
        if(previous&&new Uint8Array(previous).length===key.length&&new Uint8Array(previous).every((v,i)=>v===key[i])){
          coinPermissionPending=true;
          try{await registerCoinPush(pushReady,existing);}catch(_){pushDeviceState='error';}
          finally{coinPermissionPending=false;}
        }
      }
    }catch(_){pushReady=null;pushDeviceState='';}
    finally{pushPreparing=false;syncCoinPermission();}
  }
  async function registerCoinPush(ready,subscription){
    const {db,uid,sid,epoch}=ready;
    const current=(await db.auth.getSession())?.data?.session;
    if(epoch!==pushAuthEpoch||current?.user?.id!==uid||pushSessionId(current)!==sid)throw Error('La sesión ha cambiado.');
    const value=subscription.toJSON();
    const strip=x=>String(x||'').replace(/=+$/,'');
    const result=await db.from('dfc_z39_web_push_devices').upsert({
      endpoint:value.endpoint,user_id:uid,session_id:sid,p256dh:strip(value.keys?.p256dh),
      auth_key:strip(value.keys?.auth),updated_at:new Date().toISOString()
    },{onConflict:'endpoint'});
    if(result.error)throw result.error;
    const latest=(await db.auth.getSession())?.data?.session;
    if(epoch!==pushAuthEpoch||latest?.user?.id!==uid||pushSessionId(latest)!==sid)throw Error('La sesión ha cambiado.');
    ready.existing=subscription;rememberPushOwner(uid);pushDeviceState='registered';
  }
  function syncCoinPermission() {
    if (!coinPermissionStatus || !coinPermissionButton) return;
    const api = window.Notification;
    const state = api?.permission;
    const canRegister=!!pushReady&&pushDeviceState!=='registered';
    coinPermissionButton.hidden = !window.isSecureContext||!(state==='default'||(state==='granted'&&canRegister));
    coinPermissionButton.disabled = coinPermissionPending;
    coinPermissionButton.textContent=state==='granted'?'Activar avisos en este dispositivo':'Permitir notificaciones';
    coinPermissionStatus.textContent = !api || !window.isSecureContext
      ? 'Este entorno no permite solicitar notificaciones web. En iPhone, abre la app instalada en Inicio si es compatible.'
      : state === 'denied' ? 'Notificaciones bloqueadas. Puedes habilitarlas en los ajustes del navegador o del teléfono.'
      : coinPermissionPending ? 'Registrando este dispositivo…'
      : state === 'granted'&&pushDeviceState==='registered' ? 'Dispositivo web registrado. La entrega depende del servicio de envío y del sistema.'
      : state === 'granted'&&pushDeviceState==='retry' ? 'La suscripción anterior se retiró. Toca Activar avisos para registrar este dispositivo.'
      : state === 'granted'&&pushDeviceState==='error' ? 'No se confirmó el registro. Toca Activar avisos para reintentar.'
      : state === 'granted'&&canRegister ? 'Permiso concedido. Activa los avisos en este dispositivo.'
      : state === 'granted' ? 'Permiso concedido. El servicio de registro y envío aún no está disponible.'
      : 'Permite las notificaciones en este dispositivo.';
  }
  async function requestCoinPermission() {
    const state=window.Notification?.permission;
    if(coinPermissionPending||!window.isSecureContext||!['default','granted'].includes(state)){syncCoinPermission();return;}
    const ready=pushReady;
    if(state==='granted'&&(!ready||pushDeviceState==='registered')){void prepareCoinPush();syncCoinPermission();return;}
    coinPermissionPending=true;syncCoinPermission();
    let created=null;
    try {
      if(ready){
        const existing=ready.existing;
        if(existing){
          const oldKey=existing.options?.applicationServerKey;
          const sameKey=oldKey&&new Uint8Array(oldKey).length===ready.key.length&&new Uint8Array(oldKey).every((v,i)=>v===ready.key[i]);
          if(pushStoredOwner()!==ready.uid||!sameKey){
            if(!await existing.unsubscribe())throw Error('No se pudo retirar la suscripción anterior.');
            ready.existing=null;rememberPushOwner('');pushDeviceState='retry';return;
          }
        }
        // subscribe() se llama directamente desde el gesto, sin esperar otra consulta.
        const subscription=existing||await ready.reg.pushManager.subscribe({userVisibleOnly:true,applicationServerKey:ready.key});
        if(!existing)created=subscription;
        await registerCoinPush(ready,subscription);
      }else if(state==='default'&&typeof window.Notification.requestPermission==='function'){
        await window.Notification.requestPermission();
      }
    }catch(_){
      if(created){try{await created.unsubscribe();}catch(_){}if(ready)ready.existing=null;}
      pushDeviceState='error';
    }finally{coinPermissionPending=false;syncCoinPermission();void prepareCoinPush();}
  }
  const coinNoticeDate = value => value && Number.isFinite(Date.parse(value))
    ? new Date(value).toLocaleString('es-DO',{timeZone:'America/Santo_Domingo',day:'2-digit',month:'2-digit',year:'numeric',hour:'2-digit',minute:'2-digit'})
    : 'No informada';
  let coinNoticeOwner = null;
  // One canonical identifier per reward; external links only select a detail.
  const noticeKey = card => card.kind==='countdown'?'countdown:'+card.id:card.kind==='refund'?'refund:'+card.id:card.kind==='terms'?'terms:'+card.revision_id:card.kind==='copa'?'copa:'+card.tournament_id:card.kind==='flash'?'flash:'+card.gift_id:
    card.kind==='transfer'?'transfer:'+card.notification_id:
    card.prize_id?'prize:'+card.prize_id:'daily:'+card.created_on;
  const noticeDb = () => ['sb','dfcSupabase','supabaseClient','rfSupabase'].map(k=>window[k])
    .find(s=>typeof s?.rpc==='function'&&typeof s?.auth?.getSession==='function');
  const validOwner = value => /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value);
  const validRewardKey = value => /^(flash|prize|refund|terms|copa|countdown):[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value)||/^daily:\d{4}-\d{2}-\d{2}$/.test(value)||/^transfer:[1-9]\d*$/.test(value);
  async function clearRewardNotification(owner,key){
    if(!validOwner(owner)||!validRewardKey(key))return;
    try{
      const registration=await navigator.serviceWorker?.getRegistration();
      const tag='dfc-reward:'+owner+':'+key;
      for(const notice of await registration?.getNotifications({tag})||[])notice.close();
    }catch(_){}
  }
  const rewardChannel=typeof BroadcastChannel==='function'?new BroadcastChannel('dfc39-reward-state'):null;
  function settleNotice(owner,key){
    if(!validOwner(owner)||!validRewardKey(key))return;
    document.dispatchEvent(new CustomEvent('dfc:reward-settled',{detail:{owner,key}}));
  }
  async function syncSettledNotice(data,broadcast=false){
    const {owner,key}=data||{};
    if(!validOwner(owner)||!validRewardKey(key))return;
    try{
      const session=await noticeDb()?.auth.getSession();
      if(session?.data?.session?.user?.id!==owner)return;
      await clearRewardNotification(owner,key);
      if(broadcast)rewardChannel?.postMessage({owner,key});
      else document.dispatchEvent(new CustomEvent('dfc:reward-remote-settled',{detail:{owner,key}}));
      void refreshNoticeBadge();
      if(coinNoticeDialog?.open&&!document.querySelector('.dfc39-notice-detail[open]'))void refreshCoinNotices();
    }catch(_){}
  }
  document.addEventListener('dfc:reward-settled',event=>void syncSettledNotice(event.detail,true));
  rewardChannel?.addEventListener('message',event=>void syncSettledNotice(event.data));
  document.addEventListener('dfc:giftRedeemed',event=>{
    const {owner,giftId,gift_id}=event.detail||{};
    if(owner&&(giftId||gift_id))settleNotice(owner,'flash:'+(giftId||gift_id));
  });
  document.addEventListener('dfc:transferNoticeRead',event=>{
    const {owner,id}=event.detail||{};
    if(owner&&id)settleNotice(owner,'transfer:'+id);
  });
  let incomingReward=null,routingReward=false;
  function acceptRewardRoute(data){
    const key=String(data?.key||''),owner=String(data?.owner||'');
    if(!validOwner(owner)||!validRewardKey(key))return;
    incomingReward={key,owner};
    void openIncomingReward();
  }
  async function openIncomingReward(){
    if(!incomingReward||routingReward||document.hidden||document.querySelector('.dfc39-notice-detail[open]'))return;
    routingReward=true;
    try{
      const session=await noticeDb()?.auth.getSession();
      const uid=session?.data?.session?.user?.id;
      if(!uid)return;
      if(uid!==incomingReward?.owner){incomingReward=null;return;}
      openCoinNotices(false);
    }catch(_){}finally{routingReward=false;}
  }
  navigator.serviceWorker?.addEventListener('message',event=>{
    if(event.data?.type==='DFC_OPEN_REWARD')acceptRewardRoute(event.data);
  });
  // Native bridges may forward this same event when installed and configured.
  window.addEventListener('dfc:open-reward',event=>acceptRewardRoute(event.detail));
  const rewardUrl=new URL(location.href);
  if(rewardUrl.searchParams.has('dfc_reward')){
    const route={key:rewardUrl.searchParams.get('dfc_reward'),owner:rewardUrl.searchParams.get('dfc_owner')};
    rewardUrl.searchParams.delete('dfc_reward');rewardUrl.searchParams.delete('dfc_owner');
    history.replaceState(history.state,'',rewardUrl.href);
    queueMicrotask(()=>acceptRewardRoute(route));
  }
  window.addEventListener('focus',()=>void openIncomingReward());
  setInterval(()=>{if(incomingReward&&!coinNoticeDialog?.open)void openIncomingReward();},2000);
  let coinNoticeBadge=null, badgeRequest=0;
  function paintNoticeCount(n,partial=false){if(!coinNoticeBadge)return;const count=n>99?'99+':partial&&n>0?n+'+':n;coinNoticeBadge.textContent=count?'🔔 '+count:'🔔';coinNoticeBadge.setAttribute('aria-label','Notificaciones de Flash Coin'+(count?' · '+count+' avisos pendientes':''));}
  const signedPoints=value=>{try{const p=BigInt(value);return (p>0n?'+':'')+p.toLocaleString('es-DO')+' pts';}catch(_){return '— pts';}};
  function openTournamentNoticeDetail(card,trigger){
    const owner=coinNoticeOwner,detail=document.createElement('dialog');
    detail.className='dfc39-notice-detail';detail.setAttribute('aria-label','Detalle del torneo');
    const title=document.createElement('h2'),body=document.createElement('div'),status=document.createElement('p'),actions=document.createElement('div');
    body.style.cssText='display:grid;gap:8px;max-height:55dvh;overflow:auto;text-align:left';status.setAttribute('role','status');actions.className='dfc39-open-actions';
    let busy=false,finished=false;
    const text=(v)=>{const p=document.createElement('p');p.textContent=v;body.append(p);return p;};
    const close=button('× Salir',()=>{if(!busy)detail.close();});
    const actionButtons=[];
    async function run(name,args,validate){
      if(busy||finished||!detail.open||coinNoticeOwner!==owner)return;
      busy=true;for(const b of [...actionButtons,close])b.disabled=true;status.textContent='Confirmando…';
      try{
        const db=noticeDb();const session=await db?.auth.getSession();if(!db||session?.data?.session?.user?.id!==owner)throw Error('La sesión ha cambiado');
        const r=await db.rpc(name,args);if(r.error)throw r.error;if(!validate(r.data))throw Error('El servidor no confirmó la operación');
        const current=await db.auth.getSession();if(current?.data?.session?.user?.id!==owner)throw Error('La sesión ha cambiado');
        finished=true;status.textContent='Confirmado';settleNotice(owner,noticeKey(card));
        if(card.kind==='refund'){if(card.currency==='diamonds')document.dispatchEvent(new CustomEvent('dfc:diamondStateChanged'));else document.dispatchEvent(new CustomEvent('dfc:giftStateChanged'));}
        if(card.kind==='copa'){document.dispatchEvent(new CustomEvent('dfc:copa-receipt-state'));window.dfcCupVIP?.refreshScore?.();}
        void refreshNoticeBadge();if(coinNoticeOwner===owner&&coinNoticeDialog?.open){trigger.closest('li')?.remove();void refreshCoinNotices();}
        if(card.kind!=='copa'||!String(card.net_points).startsWith('-'))detail.close();
      }catch(err){status.textContent=err?.message||'No se pudo confirmar; reintenta.';}
      finally{busy=false;close.disabled=false;if(!finished)for(const b of actionButtons)b.disabled=false;}
    }
    function addAction(label,fn){const b=button(label,fn,'dfc39-primary');actionButtons.push(b);actions.append(b);return b;}
    if(card.kind==='refund'){
      title.textContent='Devolución de torneo';
      text(card.tournament_name||'Torneo');const value=text(String(card.amount)+(card.currency==='diamonds'?' diamantes':' FC'));value.style.cssText='font-weight:900;font-size:25px;color:#ffe19a';text('Sin vencimiento · '+coinNoticeDate(card.created_at));
      addAction('Reclamar devolución',()=>void run('dfc_web_claim_tournament_refund_candidate',{p_receipt:card.id},d=>d?.id===card.id&&d.currency===card.currency&&!!d.claimed_at&&Number(d.amount)===Number(card.amount)));
    }else if(card.kind==='copa'){
      const negative=String(card.net_points).startsWith('-');title.textContent=negative?'Descuento de Copa':'Puntos de torneo ganados';
      text(card.tournament_name||'Torneo');const value=text(signedPoints(card.net_points));value.style.cssText='font-size:27px;font-weight:900;color:'+(negative?'#ff8b8b':'#80f6a5');
      text(negative?'El descuento ya se aplicó automáticamente a tu Copa personal.':card.applied_at?'Los puntos ya se acreditaron automáticamente a tu Copa personal.':'Confirma la acreditación de los puntos de tu Copa personal.');
      const open=()=>void run('dfc_web_copa_notice_open_candidate',{p_event:card.tournament_id},d=>d?.tournament_id===card.tournament_id&&String(d.net_points)===String(card.net_points)&&!!d.applied_at);
      const b=addAction(negative?'Reintentar lectura':card.applied_at?'Confirmar':'Confirmar puntos',open);if(negative){b.hidden=true;queueMicrotask(()=>{open();b.hidden=false;});}
    }else{
      title.textContent='Confirmar condiciones del torneo';const before=card.previous_terms||{},after=card.proposed_terms||{};
      text(after.name||'Torneo');text('Confirma antes de '+coinNoticeDate(card.confirm_until));
      const summary=document.createElement('div');summary.style.cssText='display:grid;gap:5px;padding:10px;background:#142c50;border-radius:12px';
      for(const [label,oldValue,newValue] of [['Nombre',before.name,after.name],['Descripción',before.description,after.description],['Inicio',coinNoticeDate(before.starts_at),coinNoticeDate(after.starts_at)],['Cierre',coinNoticeDate(before.registration_closes_at),coinNoticeDate(after.registration_closes_at)],['Flash Coin',before.entry_fc,after.entry_fc],['Diamantes',before.entry_diamonds,after.entry_diamonds]]){
        if(String(oldValue??'')===String(newValue??''))continue;const line=document.createElement('p');line.textContent=label+': '+String(oldValue??'—')+' → '+String(newValue??'—');summary.append(line);
      }
      if(Object.prototype.hasOwnProperty.call(after,'max_players')){const line=document.createElement('p');line.textContent='Cupo máximo: '+String(before.max_players??'Sin definir')+' → '+String(after.max_players);summary.append(line);}
      if(after.bot_limits){const line=document.createElement('p');line.textContent='Máximo de bots dentro del cupo: '+String(before.bot_limits?.max_bots??'Sin definir')+' → '+String(after.bot_limits.max_bots);summary.append(line);}
      if(Array.isArray(after.vip_levels)){const header=document.createElement('strong');header.textContent='Nuevas metas de Copa VIP';summary.append(header);const p=document.createElement('p');p.textContent='Puntos por cada pase: '+String(after.vip_pass);summary.append(p);after.vip_levels.forEach((l,i)=>{const line=document.createElement('p');line.textContent='VIP '+(i+1)+': '+String(l.target_points)+' puntos · Premio: '+String(l.reward_amount)+' '+({fc:'Flash Coin',diamonds:'diamantes',none:'sin recompensa'}[l.reward_currency]||'');summary.append(line);});}
      body.append(summary);
      const currency=document.createElement('select');const options=after.signup_mode==='either'?((Array.isArray(after.vip_levels)||after.bot_limits)?[Number(card.old_fc)>0?'fc':'diamonds']:['fc','diamonds']):[after.signup_mode];
      for(const k of options.filter(k=>['free','fc','diamonds','both'].includes(k))){const option=document.createElement('option');option.value=k;option.textContent=({free:'Gratis',fc:'Flash Coin',diamonds:'Diamantes',both:'Flash Coin y diamantes'})[k];currency.append(option);}
      if(after.signup_mode==='either'){const label=document.createElement('label');label.textContent='Moneda de inscripción';label.append(currency);body.append(label);}
      const diff=text('');const amounts=()=>({fc:['fc','both'].includes(currency.value)?Number(after.entry_fc):0,d:['diamonds','both'].includes(currency.value)?Number(after.entry_diamonds):0});
      function paintDiff(){const v=amounts();diff.textContent='Diferencia al aceptar: '+(v.fc-Number(card.old_fc)).toLocaleString('es-DO')+' FC, '+(v.d-Number(card.old_diamonds)).toLocaleString('es-DO')+' diamantes. Un importe negativo se devuelve.';}
      currency.onchange=paintDiff;paintDiff();text('Si cancelas o vence el plazo, se devuelve lo aportado.');
      addAction('Confirmar nuevas condiciones',()=>{const v=amounts();if(!currency.value||!Number.isFinite(v.fc)||!Number.isFinite(v.d)){status.textContent='Importe inválido';return;}void run('dfc_web_confirm_tournament_terms_candidate',{p_revision:card.revision_id,p_currency:currency.value,p_expected_fc:v.fc,p_expected_diamonds:v.d},d=>d?.status==='accepted'&&Number(d.version)===Number(card.version));});
      addAction('Cancelar inscripción',()=>void run('dfc_web_decline_tournament_terms_candidate',{p_revision:card.revision_id},d=>d===true));
    }
    actions.append(close);detail.append(title,body,status,actions);detail.addEventListener('cancel',e=>{if(busy)e.preventDefault();});
    detail.addEventListener('close',()=>{detail.remove();if(trigger.isConnected)trigger.focus({preventScroll:true});if(incomingReward)void openIncomingReward();},{once:true});
    document.body.append(detail);detail.showModal();
  }
  // Avisos de calendario: lecturas y navegación, nunca inscriben ni debitan.
  const countdownRemaining=card=>{const now=Date.parse(card.server_now)||Date.now();const remaining=Math.max(0,Math.ceil((Date.parse(card.starts_at)-now)/60000));return remaining===0?'El torneo comienza ahora':remaining===1?'Falta 1 minuto':'Faltan '+remaining+' minutos';};
  const countdownTableActive=()=>!!document.querySelector('#dominoTablePanel.active');
  async function markCountdown(card,owner){
    const db=noticeDb(),session=await db?.auth.getSession();
    if(session?.data?.session?.user?.id!==owner)throw Error('La sesión ha cambiado');
    const r=await db.rpc('dfc_tournament_countdown_read_r24',{p_event:card.id});
    if(r.error)throw r.error;
    if(r.data!==true)throw Error('El aviso ya cambió o venció. Actualiza el listado.');
    settleNotice(owner,noticeKey(card));
  }
  async function goCountdown(card,owner){
    if(countdownTableActive())throw Error('Estás en una mesa. Finaliza tu partida antes de abrir el torneo.');
    if(!window.dfcZ37UI?.open)throw Error('El catálogo aún no ha cargado. Vuelve a intentar.');
    await markCountdown(card,owner);
    if(countdownTableActive())throw Error('Estás en una mesa. Abre el torneo desde Inicio al terminar.');
    coinNoticeDialog?.close();
    await window.dfcZ37UI.open('tournament',card.tournament_id);
  }
  function openCountdownNoticeDetail(card,trigger){
    const owner=coinNoticeOwner,detail=document.createElement('dialog');detail.className='dfc39-notice-detail';
    detail.setAttribute('aria-label','Aviso de torneo');
    const title=document.createElement('h2'),name=document.createElement('p'),time=document.createElement('strong'),status=document.createElement('p');
    title.textContent='🏆 Aviso de torneo';name.textContent=card.tournament_name||'Torneo';
    time.textContent=countdownRemaining(card)+' · Inicio: '+coinNoticeDate(card.starts_at);status.setAttribute('role','status');
    const actions=document.createElement('div');actions.className='dfc39-open-actions';let busy=false;
    const close=button('Salir',()=>{if(!busy)detail.close();});
    const mark=button('Entendido',()=>void act(false));const view=button('Ver torneo',()=>void act(true),'dfc39-primary');
    async function act(navigate){if(busy)return;busy=true;close.disabled=mark.disabled=view.disabled=true;
      try{if(navigate)await goCountdown(card,owner);else await markCountdown(card,owner);detail.close();if(coinNoticeDialog?.open)void refreshCoinNotices();}
      catch(err){status.textContent=err.message||'No se completó';}
      finally{busy=false;close.disabled=mark.disabled=view.disabled=false;}
    }
    actions.append(view,mark,close);detail.append(title,name,time,status,actions);document.body.append(detail);
    detail.addEventListener('cancel',ev=>{if(busy)ev.preventDefault();});detail.addEventListener('close',()=>{detail.remove();if(trigger.isConnected)trigger.focus({preventScroll:true});},{once:true});detail.showModal();
  }
  // Las transferencias ya acreditadas solo se marcan leídas.
  function openCoinNoticeDetail(card, trigger) {
    if (!coinNoticeDialog?.open || !coinNoticeOwner || document.querySelector('.dfc39-notice-detail[open]')) return;
    if(card.kind==='countdown')return openCountdownNoticeDetail(card,trigger);
    if(['refund','terms','copa'].includes(card.kind))return openTournamentNoticeDetail(card,trigger);
    const detail=document.createElement('dialog');
    detail.className='dfc39-notice-detail';
    detail.setAttribute('aria-label','Detalle de la notificación');
    const title=document.createElement('h2');
    title.textContent=card.is_refund?'Devolución de torneo':card.kind==='flash'?'Cofre Flash Coin':card.kind==='diamond'?(card.prize_id?(card.origin==='Tienda de la copa'?card.origin:'Premio de diamantes'):'Cofre de diamantes'):'Flash Coin recibido';
    const tournamentChest=card.kind==='diamond'&&card.prize_id!=null&&/^Premio (?:extra )?de torneo\s*·/i.test(String(card.origin||''));
    if(tournamentChest)title.textContent='Cofre de diamantes del torneo';
    const amount=window.dfcZ57Amount?window.dfcZ57Amount(card.amount):new Intl.NumberFormat('es-DO',{minimumFractionDigits:2,maximumFractionDigits:6}).format(Number(card.amount));
    const dates=['Recibido: '+coinNoticeDate(card.created_at)];
    if(card.kind!=='transfer')dates.push(card.expires_at===null?'Sin vencimiento':'Caducidad: '+coinNoticeDate(card.expires_at));
    const receipt=document.createElement('div');
    const status=document.createElement('p');status.setAttribute('role','status');
    const owner=coinNoticeOwner;
    if(card.kind==='transfer'){
      receipt.className='transfer-confirm-card';
      const coin=document.createElement('div');coin.className='receipt-coin';
      const symbol=document.createElement('span');symbol.className='fc-coin';coin.append(symbol);
      const value=document.createElement('div');value.className='transfer-amount';value.textContent='+'+amount+' FC';
      const heading=document.createElement('h3');heading.textContent='Transferencia confirmada';
      const description=document.createElement('p');description.className='tiny';description.textContent='Las Flash Coin ya están acreditadas en tu saldo.';
      receipt.append(coin,heading,description,value);
      const fields=[['Origen',card.sender_role==='admin_wallet'?'Cartera Administrativa':card.sender_role==='leader'?'Administrador Líder':card.sender_role==='promoter'?'Promotor':card.sender_role||'Promotor'],['Nombre',card.sender_name||card.promoter_name],['ID origen',card.sender_public_id||card.promoter_public_id],['Comprobante',card.receipt_id==null?null:'FC'+String(card.receipt_id).padStart(10,'0')],['Fecha',coinNoticeDate(card.created_at)],['Saldo resultante',card.balance_after==null?null:String(card.balance_after)+' FC']];
      for(const [name,value] of fields){if(value==null||value==='')continue;const line=document.createElement('div');line.className='transfer-line';const label=document.createElement('span');label.textContent=name;const data=document.createElement('b');data.textContent=String(value);line.append(label,data);receipt.append(line);}
      status.textContent='Transferencia ya acreditada · Abrir para marcar como leída';
    }else{
      const kind=card.kind==='flash'?'flash':'diamonds';
      const formatted=amount+(kind==='flash'?' FC':' diamantes');
      const origin=String(card.origin||'').trim();
      const room=origin.match(/^Premio\s*·\s*(.+)$/i)?.[1];
      const daily=/recompensa diaria/i.test(origin);
      const helper=typeof dfcRewardPackage!=='undefined'?dfcRewardPackage:null;
      if(kind==='flash'&&helper?.flash)helper.flash(receipt,card,formatted,dates);
      else if(helper?.receipt)helper.receipt(receipt,kind,formatted,room||(daily?'Dominó Flash Coin':origin||'Sin registrar'),daily?'Recompensa diaria':tournamentChest?'Premio de torneo':card.prize_id?'Premio de partida':'Sin registrar',dates);
      else{
        receipt.className='dfc-reward-package dfc-reward-'+kind;
        const label=document.createElement('span');label.className='dfc-reward-label';
        const value=document.createElement('strong');value.className='dfc-reward-amount';value.textContent=formatted;
        label.append(value);for(const date of dates){const line=document.createElement('small');line.textContent=date;label.append(line);}receipt.append(label);
      }
      status.textContent=Number.isFinite(Date.parse(card.expires_at))&&Date.parse(card.expires_at)<=Date.now()?'Vencido · Solo consulta':'Pendiente de abrir';
    }
    const expired=card.kind!=='transfer'&&Number.isFinite(Date.parse(card.expires_at))&&Date.parse(card.expires_at)<=Date.now();
    const actions=document.createElement('div');actions.className='dfc39-open-actions';
    const close=button('× Salir',()=>{if(!busy)detail.close();});
    const open=button(card.kind==='transfer'?'Marcar como leída':(card.is_refund||tournamentChest)?'Reclamar':'Abrir cofre',()=>void redeem(),'dfc39-primary');
    let busy=false,finished=false;
    if(card.kind!=='transfer'){receipt.classList.add('dfc-reward-package','dfc-reward-'+(card.kind==='flash'?'flash':'diamonds'));receipt.dataset.reward41=card.kind;}
    async function burst(){
      delete receipt.dataset.dfc39Closed;
      receipt.dataset.dfc39Opened='';
      if(matchMedia('(prefers-reduced-motion: reduce)').matches)return;
      const layer=document.createElement('div');layer.className='dfc39-reward-burst';layer.setAttribute('aria-hidden','true');receipt.append(layer);
      for(let i=0;i<32;i++){
        const coin=document.createElement('span');coin.textContent=card.kind==='diamond'?'💎':'🪙';
        const angle=2*Math.PI*i/32,radius=65+(i%5)*27;
        coin.style.setProperty('--x',Math.round(Math.cos(angle)*radius)+'px');
        coin.style.setProperty('--y',Math.round(Math.sin(angle)*radius-35)+'px');
        coin.style.animationDelay=(i%5)*35+'ms';layer.append(coin);
      }
      try{window.dfcZ32Audio?.play('flashcoin');}catch(_){}
      const orb=document.createElement('b');orb.textContent='+'+amount+(card.kind==='diamond'?' 💎':' FC');
      orb.style.cssText='position:absolute;top:44%;left:50%;transform:translate(-50%,-50%);background:#091937f5;color:#ffe28e;border:2px solid #ffd67b;border-radius:60px;padding:12px;white-space:nowrap;font:900 19px system-ui;box-shadow:0 0 20px #40baff88';
      receipt.append(orb);await new Promise(resolve=>setTimeout(resolve,1250));layer.remove();
      const target=document.querySelector('.dfc-cup-header-marker[data-kind="'+(card.kind==='diamond'?'diamonds':'fc')+'"]')?.getBoundingClientRect();
      if(target?.width&&orb.animate){
       const start=orb.getBoundingClientRect(),x=target.left+target.width/2-start.left-start.width/2,y=target.top+target.height/2-start.top-start.height/2;
       await orb.animate([{translate:'0 0'},{translate:x+'px '+y+'px',opacity:0.1,scale:'.3'}],{duration:450,easing:'ease-in'}).finished.catch(()=>{});
      }
      orb.remove();
    }
    async function redeem(){
      if(busy||finished||expired||!detail.open||coinNoticeOwner!==owner)return;
      busy=true;open.disabled=true;close.disabled=true;receipt.setAttribute('aria-disabled','true');
      status.textContent=card.kind==='transfer'?'Marcando como leída…':'Confirmando importe…';
      try{
        const db=['sb','dfcSupabase','supabaseClient','rfSupabase'].map(k=>window[k]).find(s=>typeof s?.rpc==='function'&&typeof s?.auth?.getSession==='function');
        if(!db)throw Error('Sin conexión');
        const session=await db.auth.getSession();
        if(session?.data?.session?.user?.id!==owner)throw Error('La sesión ha cambiado.');
        let result;
        if(card.kind==='flash'){
          if(card.gift_id==null)throw Error('Cofre sin identificador.');
          result=await db.rpc('dfc_lab_gift_redeem_v008',{p_gift_id:card.gift_id});
          if(result.error)throw result.error;
          const data=result.data;
          if(data?.expired===true||data?.already_redeemed===true){
            if(data.already_redeemed===true&&String(data.gift_id)===String(card.gift_id))settleNotice(owner,noticeKey(card));
            finished=true;status.textContent=data.already_redeemed?'Este cofre ya fue cobrado.':(data.message||'Este cofre ha vencido.');
            trigger.closest('li')?.remove();detail.close();
            document.dispatchEvent(new CustomEvent('dfc:giftStateChanged',{detail:{gift_id:card.gift_id}}));
            void refreshCoinNotices();void refreshNoticeBadge();return;
          }
          if(data?.ok!==true||String(data.gift_id)!==String(card.gift_id)||!(Number(data.amount)>0))throw Error('El servidor no confirmó la acreditación.');
          const current=await db.auth.getSession();
          if(current?.data?.session?.user?.id!==owner)throw Error('La sesión ha cambiado. Consulta el saldo de tu cuenta.');
          if(data.balance_after!=null&&Number.isFinite(Number(data.balance_after))){
            document.dispatchEvent(new CustomEvent('dfc:giftRedeemed',{detail:{balance:Number(data.balance_after),gift_id:card.gift_id,owner}}));
          }
        }else if(card.kind==='diamond'){
          if(card.prize_id==null&&!card.created_on)throw Error('Paquete sin identificador.');
          result=card.prize_id!=null?await db.rpc('dfc_z37_diamond_prize_redeem',{p_prize_id:card.prize_id}):await db.rpc('dfc_diamond_flashcard_claim_v1',{p_created_on:card.created_on});
          if(result.error)throw result.error;
          if(result.data?.redeemed!==true){
            if(result.data?.redeemed===false){
              settleNotice(owner,noticeKey(card));
              finished=true;detail.close();
              document.dispatchEvent(new CustomEvent('dfc:diamondStateChanged'));
              void refreshCoinNotices();void refreshNoticeBadge();
              return;
            }
            throw Error('El servidor no confirmó el canje; actualiza tus avisos.');
          }
          try{void window.dfcZ9Refresh?.();}catch(_){}
          document.dispatchEvent(new CustomEvent('dfc:diamondStateChanged'));
        }else{
          const id=String(card.notification_id);
          if(!/^[1-9][0-9]*$/.test(id))throw Error('Aviso sin identificador.');
          result=await db.rpc('rf_mark_promoter_transfer_read',{p_notification_id:id});
          if(result.error||result.data===false)throw result.error||Error('No se confirmó la lectura.');
          document.dispatchEvent(new CustomEvent('dfc:transferNoticeRead',{detail:{id,owner}}));
        }
        const latest=await db.auth.getSession();
        if(latest?.data?.session?.user?.id!==owner)throw Error('La sesión ha cambiado.');
        settleNotice(owner,noticeKey(card));
        finished=true;
        status.textContent=card.kind==='transfer'?'Transferencia leída':'Importe acreditado';
        if(card.kind!=='transfer')await burst();
        if(card.kind==='flash')document.dispatchEvent(new CustomEvent('dfc:giftStateChanged',{detail:{gift_id:card.gift_id??null}}));
        void refreshNoticeBadge();
        if(coinNoticeOwner===owner&&coinNoticeDialog?.open){
          const position=coinNoticeList.scrollTop;
          trigger.closest('li')?.remove();
          detail.close();
          coinNoticeList.scrollTop=position;
          void refreshCoinNotices();
        }else if(detail.open)detail.close();
      }catch(e){
        status.textContent=e?.message||'No se pudo confirmar. Vuelve a consultar antes de reintentar.';
        if(card.kind==='diamond'){
          document.dispatchEvent(new CustomEvent('dfc:diamondStateChanged'));
          void refreshNoticeBadge();
        }
      }
      finally{busy=false;if(!finished){open.disabled=false;close.disabled=false;receipt.removeAttribute('aria-disabled');}}
    }
    if(!expired){
      receipt.tabIndex=0;receipt.setAttribute('role','button');receipt.setAttribute('aria-label','Abrir importe');
      receipt.addEventListener('click',()=>void redeem());
      receipt.addEventListener('keydown',e=>{if(e.key==='Enter'||e.key===' '){e.preventDefault();void redeem();}});
      actions.append(open);
    }
    actions.append(close);
    detail.addEventListener('cancel',e=>{if(busy)e.preventDefault();});
    detail.append(title,receipt,status,actions);
    detail.addEventListener('touchmove',e=>e.stopPropagation(),{passive:true});
    detail.addEventListener('close',()=>{detail.remove();if(trigger.isConnected)trigger.focus({preventScroll:true});if(incomingReward)void openIncomingReward();},{once:true});
    document.body.append(detail);detail.showModal();
  }
  async function readNoticeSources(db){
    async function rows(name,fallback){
      let result=await db.rpc(name);
      if(result.error&&fallback)result=await db.rpc(fallback);
      if(result.error||!Array.isArray(result.data))throw Error(name);
      return result.data;
    }
    async function optionalRows(name){const result=await db.rpc(name);if(result.error&&['PGRST202','42883'].includes(result.error.code))return [];if(result.error||!Array.isArray(result.data))throw Error(name);return result.data;}
    async function transfers(){
      const all=[];let after='0';
      for(let page=0;page<100;page++){
        const result=await db.rpc('rf_z39_unread_fc_transfers',{p_after_id:after});
        if(result.error){
          if(page===0&&['PGRST202','42883'].includes(result.error.code)){
            const legacy=await rows('rf_get_unread_fc_transfers','rf_get_unread_promoter_transfers');
            legacy.partial=true;return legacy; // La consulta antigua puede omitir transferencias administrativas.
          }
          throw result.error;
        }
        if(!Array.isArray(result.data))throw Error('Consulta de transferencias incompleta.');
        all.push(...result.data);
        if(result.data.length<100)return all;
        const next=String(result.data.at(-1)?.notification_id||'');
        if(!/^[1-9][0-9]*$/.test(next)||BigInt(next)<=BigInt(after))throw Error('Paginación no válida.');
        after=next;
      }
      all.partial=true;return all;
    }
    const sources=await Promise.allSettled([
      rows('dfc_gifts_with_origin','dfc_z32_gift_pending_dates'),
      rows('dfc_diamond_flashcards_pending_v1'),
      rows('dfc_z37_diamond_prizes_pending'),
      transfers(),optionalRows('dfc_web_tournament_refunds_candidate'),optionalRows('dfc_web_pending_tournament_terms_candidate'),optionalRows('dfc_web_copa_notices_candidate'),optionalRows('dfc_tournament_countdown_notices_r24')
    ]);
    // Los dos RPC antiguos tienen un LIMIT 100; no afirmar ausencia si se alcanzó.
    for(const i of [0,1])if(sources[i].status==='fulfilled'&&sources[i].value.length>=100)sources[i].value.partial=true;
    return sources;
  }
  function expiredNoticeCard(card){return ['flash','diamond'].includes(card.kind)&&!!card.expires_at&&Number.isFinite(Date.parse(card.expires_at))&&Date.parse(card.expires_at)<=Date.now();}
  function collectNoticeCards(sources){
    const unique=new Map();
    sources.forEach((source,i)=>{
      if(source.status!=='fulfilled')return;
      if(i===7){for(const x of source.value){if(!validOwner(String(x?.id||''))||!validOwner(String(x?.tournament_id||''))||!Number.isFinite(Date.parse(x?.starts_at))||!Number.isFinite(Date.parse(x?.expires_at)))continue;unique.set('countdown:'+x.id,{...x,kind:'countdown'});}return;}
      if(i>=4){for(const x of source.value){if(!x)continue;const id=i===4?x.id:i===5?x.revision_id:x.tournament_id;if(!validOwner(String(id||'')))continue;if(i===4&&(!['fc','diamonds'].includes(x.currency)||!(Number(x.amount)>0)))continue;if(i===5&&!x.proposed_terms)continue;if(i===6&&(!/^-?[1-9][0-9]*$/.test(String(x.net_points))))continue;const kind=i===4?'refund':i===5?'terms':'copa';unique.set(kind+':'+id,{...x,kind,created_at:x.created_at||x.confirm_until,expires_at:i===5?x.confirm_until:null});}return;}
      source.value.filter(x=>x&&Number.isFinite(Number(x.amount))&&Number(x.amount)>0).forEach(x=>{
        const id=i===0?x.gift_id:i===1?(x.card_id??x.created_on):i===2?x.prize_id:x.notification_id;
        if(id==null)return;
        const kind=i===0?'flash':i===3?'transfer':'diamond';
        unique.set(i+':'+id,{...x,kind,created_at:i===1||i===2?x.created_on??x.created_at:x.created_at});
      });
    });
    return [...unique.values()].sort((a,b)=>(Date.parse(b.created_at)||0)-(Date.parse(a.created_at)||0));
  }
  // Reconciliación entre teléfonos sin canjear ni cambiar saldos: consultar el servidor.
  async function reconcileExternalNotices(db,uid,sources,startedAt){
    try{
      const registration=await navigator.serviceWorker?.getRegistration();
      if(!registration?.getNotifications)return;
      const prefix='dfc-reward:'+uid+':';
      const pending=new Set(collectNoticeCards(sources).map(noticeKey));
      const notices=await registration.getNotifications();
      const session=await db.auth.getSession();
      if(session?.data?.session?.user?.id!==uid)return;
      for(const notice of notices){
        if(!notice.tag?.startsWith(prefix)||!Number.isFinite(notice.timestamp)||notice.timestamp>=startedAt)continue;
        const key=notice.tag.slice(prefix.length);
        if(!validRewardKey(key)||pending.has(key))continue;
        const i=key.startsWith('flash:')?0:key.startsWith('daily:')?1:key.startsWith('prize:')?2:key.startsWith('refund:')?4:key.startsWith('terms:')?5:key.startsWith('copa:')?6:key.startsWith('countdown:')?7:3;
        if(sources[i].status==='fulfilled'&&!sources[i].value.partial)notice.close();
      }
    }catch(_){}
  }
  // Only visual delivery on Home. All value movement remains in the existing
  // claim endpoints; previewing a chest must never invoke a redemption RPC.
  let rewardPreviewBusy=false,rewardPreviewNext=0;
  const rewardPreviewSeen=new Set();
  const rewardHomeVisible=()=>{const home=document.getElementById('dfc39-home'),app=document.getElementById('appView');return !document.hidden&&!document.body.hasAttribute('data-dfc-copa-visual-busy')&&!!home?.isConnected&&!home.hidden&&home.getClientRects().length>0&&!app?.classList.contains('hidden')&&!document.getElementById('dominoTablePanel')?.classList.contains('active')&&!document.querySelector('dialog[open],.dfc-copa-settlement-orb');};
  async function pollTournamentRewardPreviews(force=false){
    if(rewardPreviewBusy||(!force&&Date.now()<rewardPreviewNext)||!rewardHomeVisible())return;
    const db=noticeDb();if(!db)return;
    rewardPreviewBusy=true;rewardPreviewNext=Date.now()+30000;
    try{
      const session=await db.auth.getSession(),uid=session?.data?.session?.user?.id;if(!validOwner(uid))return;
      const r=await db.rpc('dfc_tournament_reward_visuals_r28');
      if(r.error){if(['PGRST202','42883'].includes(r.error.code))rewardPreviewNext=Date.now()+120000;return;}
      if(!Array.isArray(r.data))return;
      const still=()=>rewardHomeVisible()&&(typeof me==='undefined'||!me?.id||String(me.id)===uid);
      const money={format:v=>window.dfcZ57Amount?window.dfcZ57Amount(v,0):new Intl.NumberFormat('es-DO',{maximumFractionDigits:6}).format(v)};
      for(const event of r.data){
        if(!still()||!validOwner(event?.tournament_id))break;
        const key=uid+':'+event.tournament_id;
        if(!rewardPreviewSeen.has(key)){
          const items=[...(Array.isArray(event.diamonds)?event.diamonds:[]).map(x=>({...x,kind:'diamonds'})),...(event.flash?[{...event.flash,kind:'flash'}]:[])].filter(x=>validOwner(x.id)&&Number.isFinite(Number(x.amount))&&Number(x.amount)>0);
          for(const item of items){
            if(!still()||(await db.auth.getSession())?.data?.session?.user?.id!==uid)return;
            const node=document.createElement('div');node.dataset.dfcTournamentRewardPreview=item.kind;node.setAttribute('role','status');node.style.cssText='position:fixed;left:50%;top:46%;transform:translate(-50%,-50%);z-index:2147483000;max-width:min(80vw,320px);pointer-events:none;text-align:center';
            const kind=item.kind,amount=money.format(item.amount)+(kind==='flash'?' FC':' diamantes');
            const title='Premio de torneo · Puesto '+event.position+'.º';
            const helper=typeof dfcRewardPackage!=='undefined'?dfcRewardPackage:null;
            if(helper?.receipt)helper.receipt(node,kind,amount,String(event.tournament_name||'Torneo'),title,['Disponible para reclamar']);
            else node.textContent=title+' · '+amount+' · '+String(event.tournament_name||'Torneo');
            document.body.append(node);
            try{if(node.animate&&!matchMedia('(prefers-reduced-motion: reduce)').matches)node.animate([{opacity:0,transform:'translate(-50%,-50%) scale(.7)'},{opacity:1,transform:'translate(-50%,-50%) scale(1)',offset:.18},{opacity:1,offset:.8},{opacity:0}],{duration:1700,fill:'both'});await new Promise(resolve=>setTimeout(resolve,1700));}
            finally{node.remove();}
            if(!still())return;
          }
          rewardPreviewSeen.add(key);if(rewardPreviewSeen.size>100)rewardPreviewSeen.delete(rewardPreviewSeen.values().next().value);
        }
        if((await db.auth.getSession())?.data?.session?.user?.id!==uid)return;
        const ack=await db.rpc('dfc_tournament_reward_visual_seen_r28',{p_event:event.tournament_id});if(ack.error||ack.data!==true)break;
      }
    }catch(_){}finally{rewardPreviewBusy=false;}
  }
  document.addEventListener('dfc:tournament-copa-visual-complete',()=>void pollTournamentRewardPreviews(true));
  async function refreshNoticeBadge(){
    if(!coinNoticeBadge||document.hidden)return;
    const request=++badgeRequest;
    try{
      const db=['sb','dfcSupabase','supabaseClient','rfSupabase'].map(k=>window[k]).find(s=>typeof s?.rpc==='function'&&typeof s?.auth?.getSession==='function');
      if(!db)return;
      const before=await db.auth.getSession(),uid=before?.data?.session?.user?.id;
      if(!uid){if(request===badgeRequest)paintNoticeCount(0);return;}
      const startedAt=Date.now();
      const sources=await readNoticeSources(db);
      const after=await db.auth.getSession();
      if(request!==badgeRequest||after?.data?.session?.user?.id!==uid)return;
      if(sources.every(s=>s.status==='fulfilled'))paintNoticeCount(collectNoticeCards(sources).filter(card=>!expiredNoticeCard(card)).length,sources.some(s=>s.value.partial));
      void reconcileExternalNotices(db,uid,sources,startedAt);
      void pollTournamentRewardPreviews();
    }catch(_){}
  }
  async function refreshCoinNotices() {
    if (!coinNoticeDialog?.open) return;
    const request = ++coinNoticeRequest;
    coinNoticeStatus.textContent = 'Consultando avisos…';
    // No vaciar la lista al actualizar: evita perder el desplazamiento mientras se consulta.
    try {
      const db = ['sb','dfcSupabase','supabaseClient','rfSupabase'].map(k=>window[k])
        .find(s=>typeof s?.rpc==='function' && typeof s?.auth?.getSession==='function');
      if (!db) throw Error('Sin conexión');
      const session = await db.auth.getSession();
      const uid = session?.data?.session?.user?.id;
      if (!uid) throw Error('Inicia sesión para consultar tus avisos.');
      if (request !== coinNoticeRequest || !coinNoticeDialog.open) return;
      if (coinNoticeOwner !== uid) { coinNoticeList.replaceChildren(); coinNoticeOwner=uid; }
      const sources=await readNoticeSources(db);
      const current = await db.auth.getSession();
      if (request !== coinNoticeRequest || !coinNoticeDialog.open) return;
      if (current?.data?.session?.user?.id !== uid) {
        coinNoticeList.replaceChildren(); coinNoticeOwner=null; throw Error('La sesión ha cambiado.');
      }
      const cards=collectNoticeCards(sources);
      if(sources.every(s=>s.status==='fulfilled'))paintNoticeCount(cards.filter(card=>!expiredNoticeCard(card)).length,sources.some(s=>s.value.partial));
      const fragment=document.createDocumentFragment();
      let targetDetail=null;
      const amount = {format:v=>window.dfcZ57Amount?window.dfcZ57Amount(v):new Intl.NumberFormat('es-DO',{minimumFractionDigits:2,maximumFractionDigits:6}).format(v)};
      for (const card of cards) {
        const li=document.createElement('li');
        li.className='dfc39-notice-card';
        li.dataset.kind=card.kind;
        const art=document.createElement('span');
        art.className='dfc39-notice-art';
        art.setAttribute('aria-hidden','true');
        const copy=document.createElement('div');
        copy.className='dfc39-notice-copy';
        const label=document.createElement('strong');
        label.textContent=card.kind==='countdown'?'🏆 '+(card.tournament_name||'Torneo'):card.kind==='refund'?'Devolución de torneo':card.kind==='terms'?'Nuevas condiciones del torneo':card.kind==='copa'?(String(card.net_points).startsWith('-')?'Descuento de Copa':'Puntos de torneo ganados'):card.is_refund?'Devolución de torneo':card.kind==='diamond'?'Cofre de diamantes':card.kind==='transfer'?'Flash Coin recibido':'Cofre Flash Coin';
        if(card.kind==='transfer') art.textContent='⚡';
        if(card.kind==='refund')art.textContent=card.currency==='fc'?'↩ ⚡':'↩ 💎';
        if(card.kind==='terms')art.textContent='▤';
        if(card.kind==='copa'||card.kind==='countdown')art.textContent='🏆';
        const value=document.createElement('span');
        value.className='dfc39-notice-amount';
        value.textContent=card.kind==='countdown'?countdownRemaining(card):card.kind==='terms'?'Confirmar o cancelar':card.kind==='copa'?signedPoints(card.net_points):card.kind==='refund'?amount.format(card.amount)+(card.currency==='diamonds'?' 💎':' FC'):(card.kind==='transfer'?'+':'')+amount.format(card.amount)+(card.kind==='diamond'?' 💎':' FC');
        if(card.kind==='copa')value.style.color=String(card.net_points).startsWith('-')?'#ff9393':'#9ef4a6';
        const date=document.createElement('small');
        date.style.display='block';
        date.textContent=(card.kind==='transfer'?'Recibido: ':'Emisión: ')+coinNoticeDate(card.created_at);
        const expires=document.createElement('small');
        expires.style.display='block';
        expires.textContent=expiredNoticeCard(card)?'Vencido · Solo consulta · '+coinNoticeDate(card.expires_at):card.expires_at===null?'Sin vencimiento':'Caducidad: '+coinNoticeDate(card.expires_at);
        copy.append(label,value,date);
        if(card.kind==='countdown'){expires.textContent='Inicio: '+coinNoticeDate(card.starts_at);copy.append(expires);}else if(card.kind!=='transfer') copy.append(expires);
        const access=document.createElement('button');
        access.type='button';access.className='dfc39-notice-open';
        access.setAttribute('aria-label','Ver detalle: '+label.textContent+' · '+value.textContent);
        const arrow=document.createElement('span');arrow.className='dfc39-notice-arrow';arrow.setAttribute('aria-hidden','true');arrow.textContent='›';
        access.append(art,copy,arrow);
        access.addEventListener('click',()=>openCoinNoticeDetail(card,access));
        if(incomingReward?.owner===uid&&incomingReward.key===noticeKey(card))targetDetail={card,access};
        li.append(access);fragment.append(li);
      }
      const scrollPosition=coinNoticeList.scrollTop;
      coinNoticeList.replaceChildren(fragment);
      coinNoticeList.scrollTop=scrollPosition;
      if(incomingReward?.owner===uid&&targetDetail&&!document.querySelector('.dfc39-notice-detail[open]')){
        incomingReward=null;
        if(targetDetail.card.kind==='countdown'&&!countdownTableActive()&&window.dfcZ37UI?.open){void goCountdown(targetDetail.card,uid).catch(()=>{if(coinNoticeDialog?.open&&targetDetail.access.isConnected)openCoinNoticeDetail(targetDetail.card,targetDetail.access);});}
        else openCoinNoticeDetail(targetDetail.card,targetDetail.access);
      }
      const incomplete=sources.some(s=>s.status==='rejected'||s.value?.partial);
      const activeCount=cards.filter(card=>!expiredNoticeCard(card)).length;
      coinNoticeStatus.textContent=(activeCount?activeCount+' '+(activeCount===1?'aviso disponible':'avisos disponibles'):incomplete?'Sin resultados confirmados.':'No tienes avisos pendientes.')+(cards.length>activeCount?' · '+(cards.length-activeCount)+' vencidos (solo consulta)':'')+(incomplete?' · Consulta parcial; vuelve a abrir para reintentar.':'');
      if(incomingReward?.owner===uid&&!targetDetail&&!incomplete){
        incomingReward=null;coinNoticeStatus.textContent='Este aviso ya no está pendiente o fue actualizado. Consulta tus avisos o torneos.';
      }
    } catch(e) {
      if (request===coinNoticeRequest && coinNoticeDialog.open) { coinNoticeList.replaceChildren(); coinNoticeOwner=null; coinNoticeStatus.textContent=e.message || 'No se pudieron consultar los avisos.'; }
    }
  }
  function openCoinNotices(requestPermission=true) {
    if (!coinNoticeDialog) {
      const dialog=document.createElement('dialog');
      dialog.id='dfc39-coin-notices';
      dialog.setAttribute('aria-labelledby','dfc39-coin-notices-title');
      // Estilos aislados: solo el centro de notificaciones, sin modificar otras pantallas.
      const style=document.createElement('style');
      style.textContent=`
#dfc39-coin-notices {box-sizing:border-box;position:fixed;inset:0;margin:auto;width:min(640px,calc(100% - 24px));max-width:calc(100% - 24px);height:min(680px,calc(100vh - 24px));height:min(680px,calc(100dvh - 24px));max-height:calc(100% - 24px);padding:14px;overflow:hidden;color:#fff;background:radial-gradient(ellipse at 12% 0%,#0870c9a6,transparent 46%),radial-gradient(ellipse at 100% 30%,#9c266a80,transparent 48%),linear-gradient(145deg,#111c48,#10132e 55%,#29214e);border:1px solid #8794eea6;border-radius:22px;box-shadow:0 18px 75px #000b,inset 0 1px #ffffff40;z-index:10000;font-family:system-ui,sans-serif;text-align:left;}
#dfc39-coin-notices[open]{display:flex;flex-direction:column;gap:8px;}
#dfc39-coin-notices::backdrop{background:#030716b8;}
#dfc39-coin-notices .dfc39-notice-header{flex:none;display:flex;align-items:center;gap:10px;min-width:0;}
#dfc39-coin-notices .dfc39-notice-bell{font-size:26px;flex:none;filter:drop-shadow(0 0 8px #ba9cff);}
#dfc39-coin-notices h2{margin:0;color:#fff;font-size:clamp(18px,4.5vmin,25px);line-height:1.2;font-weight:850;}
#dfc39-coin-notices .dfc39-notice-subtitle{display:block;color:#c7d7fa;font-size:12px;margin-top:2px;}
#dfc39-coin-notices .dfc39-notice-permission{flex:none;display:flex;align-items:center;gap:8px;padding:6px 8px;border:1px solid #ffffff24;border-radius:10px;background:#ffffff0d;}
#dfc39-coin-notices .dfc39-notice-permission p{margin:0;flex:1;min-width:0;font-size:11px;line-height:1.25;color:#d6defa;overflow-wrap:anywhere;}
#dfc39-coin-notices .dfc39-notice-permission button[hidden]{display:none!important;}
#dfc39-coin-notices .dfc39-notice-status{flex:none;margin:0;font-size:13px;font-weight:750;color:#dbe4ff;}
#dfc39-coin-notices .dfc39-notice-list{flex:1 1 0;min-height:0;min-width:0;overflow-y:auto!important;overflow-x:hidden;overscroll-behavior-y:contain;touch-action:pan-y!important;-webkit-overflow-scrolling:touch;list-style:none;padding:2px 5px 4px 0;margin:0;scrollbar-width:thin;scrollbar-color:#a89af4 #151b38;}
#dfc39-coin-notices .dfc39-notice-list::-webkit-scrollbar{width:5px;}
#dfc39-coin-notices .dfc39-notice-list::-webkit-scrollbar-thumb{background:#a89af4;border-radius:10px;}
#dfc39-coin-notices .dfc39-notice-card{display:flex;align-items:center;gap:10px;margin:0 0 8px;padding:9px 10px;min-width:0;list-style:none;border:1px solid #aaa9ff55;border-radius:14px;background:linear-gradient(115deg,#4e6da94f,#8a5fb94a 70%,#68549135);box-shadow:inset 0 1px #ffffff20,0 3px 10px #05081e4d;overflow-wrap:anywhere;}
#dfc39-coin-notices .dfc39-notice-art{flex:0 0 64px;width:64px;height:56px;border-radius:10px;background:#1b244c var(--dfc-flash-package) center/contain no-repeat;box-shadow:0 0 12px #7765d84d;}
#dfc39-coin-notices .dfc39-notice-copy{display:grid;grid-template-columns:minmax(0,1fr) auto;align-items:center;gap:3px 8px;flex:1;min-width:0;}
#dfc39-coin-notices .dfc39-notice-copy strong{font-size:14px;color:#fff;}
#dfc39-coin-notices .dfc39-notice-amount{font-size:16px;font-weight:850;color:#ffdc80;text-align:right;overflow-wrap:anywhere;}
#dfc39-coin-notices .dfc39-notice-copy small{grid-column:1/-1;color:#d8e1ff;font-size:11px;line-height:1.3;}
#dfc39-coin-notices .dfc39-notice-actions{flex:none;display:flex;gap:8px;justify-content:flex-end;}
html.dfc39-electric body #dfc39-coin-notices .dfc39-notice-actions button,html.dfc39-electric body #dfc39-coin-notices .dfc39-notice-permission button{padding:7px 12px;min-height:34px;font-size:12px;line-height:1.2;}
html.dfc39-electric body #dfc39-coin-notices .dfc39-notice-actions .dfc39-primary{background:linear-gradient(135deg,#2865cc,#7840c8)!important;border-color:#b4a3ff!important;}
@media (max-width:350px){#dfc39-coin-notices .dfc39-notice-copy{grid-template-columns:minmax(0,1fr);}#dfc39-coin-notices .dfc39-notice-amount{text-align:left;}#dfc39-coin-notices .dfc39-notice-art{flex-basis:48px;width:48px;}}
@media (orientation:landscape) and (max-height:480px){#dfc39-coin-notices{padding:8px 12px;gap:5px;}#dfc39-coin-notices .dfc39-notice-card{padding:6px 9px;}#dfc39-coin-notices .dfc39-notice-art{height:46px;}#dfc39-coin-notices .dfc39-notice-permission{padding:4px 6px;}}
      `;
      style.textContent+=`
/* Z39: diseño A, azul profundo, violeta y oro. */
html.dfc39-electric body #dfc39-coin-notices {
 width:min(1000px,calc(100% - 20px));height:min(740px,calc(100dvh - 20px));max-height:calc(100% - 20px);
 padding:clamp(10px,2.3vmin,22px);border:2px solid #f7d778;border-radius:24px;
 background:radial-gradient(ellipse at 90% 0%,#3f2388aa,transparent 49%),radial-gradient(ellipse at 5% 18%,#235bd68c,transparent 52%),linear-gradient(145deg,#101b58,#080d2d 55%,#24134b)!important;
 box-shadow:0 0 18px #315fffb0,0 0 5px #ffde84,inset 0 0 22px #8360ff66,0 20px 70px #000d!important;
}
#dfc39-coin-notices .dfc39-notice-header{padding:4px 8px 6px;border-bottom:1px solid #dab66d80;background:linear-gradient(110deg,#122a76a0,transparent 85%);border-radius:12px;gap:12px}
#dfc39-coin-notices .dfc39-notice-header::after{content:'⚄ ϟ';margin-left:auto;color:#f6d47c;font:800 clamp(24px,8vmin,58px)/1 system-ui;text-shadow:0 0 16px #f0b85866;pointer-events:none}
#dfc39-coin-notices .dfc39-notice-bell{font-size:clamp(28px,7vmin,52px);filter:drop-shadow(0 0 8px #e9bc65)}
#dfc39-coin-notices h2{font-size:clamp(20px,5.5vmin,38px);color:#ffdfa0;text-shadow:0 2px 2px #1c1346,0 0 10px #bc7d3560}
#dfc39-coin-notices .dfc39-notice-subtitle{color:#e3e8ff;font-size:clamp(11px,2.7vmin,16px)}
#dfc39-coin-notices .dfc39-notice-permission{background:linear-gradient(100deg,#203d85,#33216a);border-color:#91b5ff90;box-shadow:inset 0 1px #fff4}
#dfc39-coin-notices .dfc39-notice-status{padding:6px 10px;border:1px solid #b9a4ff70;border-radius:10px;background:linear-gradient(100deg,#293b82,#45256c);color:#ffe5a5;font-size:clamp(13px,3vmin,19px)}
#dfc39-coin-notices .dfc39-notice-list{padding:6px 8px;border:1px solid #77b8ffb0;border-radius:15px;background:#070d2c95;scrollbar-color:#f2ca68 #17204b;box-shadow:inset 0 0 14px #1845b144}
#dfc39-coin-notices .dfc39-notice-list::-webkit-scrollbar{width:7px}
#dfc39-coin-notices .dfc39-notice-list::-webkit-scrollbar-thumb{background:linear-gradient(#fff0ae,#be8020);border-radius:10px}
#dfc39-coin-notices .dfc39-notice-card{background:linear-gradient(125deg,#173f87,#151e54 52%,#482571);border-color:#8daaffb5;box-shadow:inset 0 1px #d2d8ff88,inset 0 -1px #8a52ee77,0 3px 9px #0008;padding:clamp(7px,1.7vmin,14px);gap:clamp(7px,2vmin,16px)}
#dfc39-coin-notices .dfc39-notice-art{flex-basis:clamp(48px,15vmin,112px);width:clamp(48px,15vmin,112px);height:clamp(42px,13vmin,88px);background-color:transparent;box-shadow:none;filter:drop-shadow(0 0 6px #b5812f77)}
#dfc39-coin-notices .dfc39-notice-copy{grid-template-columns:minmax(0,1fr) auto;gap:3px 10px}
#dfc39-coin-notices .dfc39-notice-copy strong{font-size:clamp(13px,3.5vmin,22px)}
#dfc39-coin-notices .dfc39-notice-copy small{grid-column:1;font-size:clamp(10px,2.6vmin,15px)}
#dfc39-coin-notices .dfc39-notice-amount{grid-column:2;grid-row:1 / span 3;align-self:center;padding:5px 10px;border:1px solid #edc96d;border-radius:12px;background:linear-gradient(145deg,#49304d,#171633);box-shadow:inset 0 1px #ffdc844d,0 0 10px #f8c05238;color:#ffe08b;font-size:clamp(13px,4vmin,25px);white-space:nowrap}
#dfc39-coin-notices .dfc39-notice-actions{justify-content:center;gap:clamp(5px,2vmin,16px);padding-top:3px}
html.dfc39-electric body #dfc39-coin-notices .dfc39-notice-actions button{flex:1 1 0;max-width:260px;min-width:0;min-height:40px;padding:6px 9px;font-size:clamp(12px,3vmin,19px);font-weight:800;border-radius:16px!important;white-space:normal}
html.dfc39-electric body #dfc39-coin-notices .dfc39-notice-actions .dfc39-primary[data-dfc39-personality="chests"]{background:linear-gradient(#ffe899,#eab33f 45%,#a76307)!important;border-color:#fff0ab!important;color:#332004!important}
@media(max-width:420px){#dfc39-coin-notices .dfc39-notice-header::after{display:none}#dfc39-coin-notices .dfc39-notice-card{gap:6px}#dfc39-coin-notices .dfc39-notice-amount{grid-column:1;grid-row:auto;justify-self:start;text-align:left;padding:2px 6px}#dfc39-coin-notices .dfc39-notice-copy{grid-template-columns:minmax(0,1fr)}}
@media(orientation:landscape) and (max-height:480px){html.dfc39-electric body #dfc39-coin-notices{padding:7px 12px;gap:4px}#dfc39-coin-notices .dfc39-notice-header{padding:0 5px 3px}#dfc39-coin-notices .dfc39-notice-status{padding:3px 8px}#dfc39-coin-notices .dfc39-notice-card{padding:5px 8px;margin-bottom:5px}#dfc39-coin-notices .dfc39-notice-actions button{min-height:34px!important}#dfc39-coin-notices .dfc39-notice-list{padding:4px 6px}}
`;
      style.textContent+=`
/* Desplazamiento nativo aislado; cabecera y acciones quedan fuera de la lista. */
html.dfc39-electric body #dfc39-coin-notices{box-sizing:border-box;max-height:calc(100% - 20px);overflow:hidden;touch-action:pan-y}
#dfc39-coin-notices[open]{display:flex!important;flex-direction:column}
#dfc39-coin-notices .dfc39-notice-list{flex:1 1 0!important;min-height:0!important;overflow-y:auto!important;overflow-x:hidden!important;touch-action:pan-y!important;overscroll-behavior:contain;-webkit-overflow-scrolling:touch}
#dfc39-coin-notices .dfc39-notice-header,#dfc39-coin-notices .dfc39-notice-permission,#dfc39-coin-notices .dfc39-notice-status,#dfc39-coin-notices .dfc39-notice-actions{flex-shrink:0}
#dfc39-coin-notices .dfc39-notice-card[data-kind="diamond"] .dfc39-notice-art{background-image:var(--dfc-diamond-package)}
#dfc39-coin-notices .dfc39-notice-card[data-kind="transfer"] .dfc39-notice-art{display:grid;place-items:center;background-image:none;font-size:clamp(24px,8vmin,46px);color:#ffe08b}
html.dfc39-electric body #dfc39-coin-notices button[data-dfc39-personality="close"]{background:linear-gradient(#e74957,#850918)!important;border-color:#ff9199!important;color:#fff!important}
html.dfc39-electric body #dfc39-coin-notices button[data-dfc39-personality="settings"]{background:linear-gradient(#647eae,#243960)!important;border-color:#adc9fa!important;color:#fff!important}
html.dfc39-electric body #dfc39-coin-notices button[data-dfc39-personality="confirm"]{background:linear-gradient(#159f59,#07552d)!important;border-color:#64e9a0!important;color:#fff!important}
@media (orientation:landscape) and (max-height:380px){
 html.dfc39-electric body #dfc39-coin-notices{padding:5px 9px;gap:3px;border-radius:16px}
 #dfc39-coin-notices .dfc39-notice-header{padding:0 4px 2px}
 #dfc39-coin-notices .dfc39-notice-bell{font-size:24px}
 #dfc39-coin-notices h2{font-size:19px}
 #dfc39-coin-notices .dfc39-notice-header::after{font-size:22px}
 #dfc39-coin-notices .dfc39-notice-permission{padding:3px 5px}
 #dfc39-coin-notices .dfc39-notice-permission p{font-size:10px}
 #dfc39-coin-notices .dfc39-notice-status{font-size:12px;padding:2px 6px}
}
`;
      document.head.append(style);
      const title=document.createElement('h2');
      title.id='dfc39-coin-notices-title';title.textContent='Notificaciones';
      const header=document.createElement('header');header.className='dfc39-notice-header';
      const bell=document.createElement('span');bell.className='dfc39-notice-bell';bell.textContent='🔔';bell.setAttribute('aria-hidden','true');
      const heading=document.createElement('div');
      const subtitle=document.createElement('small');subtitle.className='dfc39-notice-subtitle';subtitle.textContent='Dominó Flash Coin';
      heading.append(title,subtitle);header.append(bell,heading);
      coinNoticeStatus=document.createElement('p');coinNoticeStatus.className='dfc39-notice-status';coinNoticeStatus.setAttribute('role','status');
      coinNoticeList=document.createElement('ul');coinNoticeList.className='dfc39-notice-list';coinNoticeList.tabIndex=0;coinNoticeList.setAttribute('aria-label','Avisos disponibles, desliza para ver más');
      // El HTML bloquea touchmove en document. Detener solo la propagación desde la lista,
      // sin preventDefault, conserva el scroll nativo y no cambia los gestos de las mesas.
      coinNoticeList.addEventListener('touchmove',event=>event.stopPropagation(),{passive:true});
      const actions=document.createElement('div');actions.className='dfc39-notice-actions';
      if ($('settingsBtn')) actions.append(button('Ajustes',()=>{dialog.close();clickExisting('settingsBtn');}));
      actions.append(button('Ver cofres',()=>{dialog.close();clickExisting('dfcLabGiftCard018');},'dfc39-primary'),button('× Salir',()=>dialog.close()));
      coinPermissionStatus=document.createElement('p');
      coinPermissionStatus.setAttribute('role','status');
      coinPermissionButton=button('Permitir notificaciones',()=>void requestCoinPermission());
      const permission=document.createElement('div');permission.className='dfc39-notice-permission';
      permission.append(coinPermissionStatus,coinPermissionButton);
      dialog.append(header,permission,coinNoticeStatus,coinNoticeList,actions);
      dialog.addEventListener('close',()=>{++coinNoticeRequest;coinNoticeOwner=null;coinNoticeList.replaceChildren();coinNoticeStatus.textContent='';});
      document.body.append(dialog);coinNoticeDialog=dialog;
    }
    if (!coinNoticeDialog.open) coinNoticeDialog.showModal();
    syncCoinPermission();
    if(requestPermission)void requestCoinPermission();
    void prepareCoinPush();
    void refreshCoinNotices();
  }

  function mirrorText(selector, update) {
    const observer = new MutationObserver(bind);
    function bind() {
      const source = document.querySelector(selector);
      if (!source) return;
      observer.disconnect();
      const sync = () => update(source);
      new MutationObserver(sync).observe(source, {childList:true,characterData:true,subtree:true,attributes:true,attributeFilter:['hidden']});
      sync();
    }
    observer.observe(document.body, {childList:true,subtree:true});
    bind();
  }

  function lobbySignature(data, mode, getRules) {
    if (!Array.isArray(data?.tables) || !Array.isArray(data?.configs)) return null;
    const configs = new Map(data.configs.map(config => [String(config.id), config]));
    const rows = [];
    for (const table of data.tables) {
      const config = configs.get(String(table.config_id));
      const rules = getRules(table.id);
      if (!config || config.active === false || dfcIsTournamentConfig(config) || dfcIsTournamentTable(table) || table.is_visible === false || table.visible === false || rules?.is_visible === false) continue;
      const gameMode = config.mode === 'paid_pass' || rules?.paid_pass ? 'paid_pass' : (rules?.game_mode || table.game_mode || config.mode);
      if (gameMode === 'points') continue;
      const category = gameMode === 'paid_pass' ? 'pintintin' : 'gane';
      if (category !== mode) continue;
      rows.push([
        String(table.id), String(table.table_no ?? table.number ?? table.id), config.name,
        Number(table.players || 0), ['playing','shuffling'].includes(String(table.hand_status || '')),
        Number(config.min_entry || 0), Number(rules?.config_hand_stake ?? config.hand_stake ?? 0),
        Number(rules?.commission_pct ?? config.commission_pct ?? 0),
        Number(rules?.pass_fee_fc ?? config.pass_fee_fc ?? 0)
      ]);
    }
    rows.sort((left, right) => left[0].localeCompare(right[0]));
    return JSON.stringify([rows, data.my_table ?? null, data.my_state ?? null]);
  }

  function prepareAccount() {
    const auth = $('authView')?.querySelector('.auth-card');
    if (auth) {
      const logo = document.createElement('div');
      logo.className = 'dfc39-art dfc39-login-logo';
      logo.setAttribute('role', 'img');
      logo.setAttribute('aria-label', 'Dominó Flash Coin');
      auth.prepend(logo);
      const email = $('loginEmail');
      const password = $('loginPass');
      email.placeholder = 'Correo electrónico';
      email.setAttribute('aria-label', email.placeholder);
      password.setAttribute('aria-label', 'Contraseña');
      auth.querySelector('#loginForm button[type="submit"]').textContent = 'Entrar';
      const visibility = button('Mostrar', () => {
        const visible = password.type === 'password';
        password.type = visible ? 'text' : 'password';
        visibility.textContent = visible ? 'Ocultar' : 'Mostrar';
        visibility.setAttribute('aria-pressed', String(visible));
      }, 'dfc39-password-toggle');
      visibility.setAttribute('aria-label', 'Mostrar contraseña');
      visibility.setAttribute('aria-pressed', 'false');
      const field = document.createElement('div');
      field.className = 'dfc39-password';
      password.before(field);
      field.append(password, visibility);
      const createAccount = button('Crear cuenta', () => clickExisting('tabRegister'));
      createAccount.classList.add('dfc39-create-account');
      $('loginForm').querySelector('[type="submit"]').after(createAccount);
      if(!$('authView').classList.contains('hidden') && $('registerForm')?.classList.contains('hidden') === false){
        clickExisting('tabLogin');
      }
    }

    const wallet = $('balancePanel')?.querySelector('.panel');
    const walletBalance = $('balancePanelValue');
    if (wallet && walletBalance) {
      wallet.querySelector('h2').textContent = 'Cartera';
      const balanceCard = walletBalance.closest('.card');
      balanceCard.classList.add('dfc39-wallet-card');
      const walletActions = document.createElement('div');
      walletActions.className = 'dfc39-wallet-actions';
      const send = $('dfcGiftOpenBalance004');
      send.textContent = '➤ Enviar Flash Coin';
      const diamondBalance = button('', () => clickExisting('dfc-z9-open'));
      diamondBalance.classList.add('dfc39-wallet-diamonds');
      const actualDiamonds = $('dfc-z9-total');
      const syncDiamonds = () => {
        diamondBalance.textContent = '💎 Diamantes · ' + (actualDiamonds?.textContent || 'Consultar');
      };
      syncDiamonds();
      if (actualDiamonds) new MutationObserver(syncDiamonds).observe(actualDiamonds, {childList:true,characterData:true,subtree:true});
      walletActions.append(button('＋ Recargar', () => {
        wallet.closest('.overlay').classList.remove('active');
        clickExisting('promotersInfoBtn');
      }, 'dfc39-primary dfc39-wallet-recharge'), send);
      balanceCard.after(diamondBalance, walletActions);
      const history = $('ledgerList')?.previousElementSibling;
      if (history?.tagName === 'H3') history.textContent = 'Movimientos';
    }

    const profile = $('settingsPanel')?.querySelector('.panel');
    if (!profile) return;
    const title = profile.querySelector('h2');
    title.textContent = 'Perfil';
    const identity = document.createElement('div');
    identity.className = 'dfc39-profile';
    const portrait = document.createElement('div');
    portrait.className = 'dfc39-profile-photo';
    portrait.setAttribute('aria-hidden', 'true');
    const name = document.createElement('strong');
    const playerId = button('Copiar ID', () => clickExisting('copyMyIdBtn'));
    playerId.classList.add('dfc39-player-id');
    mirrorText('#myPublicId', source => {
      const value = source.textContent.trim();
      playerId.textContent = /\d/.test(value) ? 'Copiar ID · ' + value : 'Copiar ID';
      playerId.disabled = !/\d/.test(value);
    });
    identity.append(portrait, name, playerId);
    const history = button('▤ Historial de partidas', () => {
      if (!$('dfc39-history-button')) return;
      profile.closest('.overlay').classList.remove('active');
      clickExisting('dfc39-history-button');
    });
    history.classList.add('dfc39-profile-action');
    const sound = button('Sonido', () => {
      clickExisting('dominoSoundBtn');
      syncSound();
    }, 'dfc39-profile-action dfc39-sound');
    sound.setAttribute('role', 'switch');
    const syncSound = () => sound.setAttribute('aria-checked', String(
      typeof dominoSoundPreferenceEnabled === 'function' && dominoSoundPreferenceEnabled()
    ));
    const nativeSound = $('dominoSoundBtn');
    if (nativeSound) new MutationObserver(syncSound).observe(nativeSound, {attributes:true,attributeFilter:['aria-pressed']});
    const notifications = button('🔔 Notificaciones', () => {
      profile.closest('.overlay').classList.remove('active');
      openCoinNotices();
    }, 'dfc39-profile-action');
    title.after(identity, history, sound, notifications);
    const updateAndroid = $('dfcAndroidSettings41');
    if(updateAndroid) identity.after(updateAndroid);
    const syncProfile = () => {
      name.textContent = $('dfc161Name')?.textContent || 'Jugador';
      const photo = $('dfc161Avatar')?.querySelector('img');
      if (photo && portrait.firstElementChild?.src !== photo.src) portrait.replaceChildren(photo.cloneNode());
      else if (!photo) portrait.textContent = '♙';
      syncSound();
    };
    const profileSources = [$('dfc161Name'), $('dfc161Avatar')].filter(Boolean);
    const identityChanges = new MutationObserver(syncProfile);
    profileSources.forEach(source => identityChanges.observe(source, { childList: true, subtree: true, characterData: true }));
    new MutationObserver(syncProfile).observe(profile.closest('.overlay'), { attributes: true, attributeFilter: ['class'] });
    syncProfile();
  }

  function bindRoomDetails() {
    document.addEventListener('click', event => {
      const target = event.target.closest?.('.dfc39-room-card,.dfc39-points-room');
      if (!target || target.hasAttribute('data-dfc39-filtered')) return;
      if (event.target.closest('a,button,input,select,textarea,[role="button"]:not(article)') &&
          !event.target.closest('.dfc39-room-detail-trigger')) return;
      if (document.getSelection()?.toString()) return;

      const actions = target.querySelector(':scope > .dfc39-room-actions');
      const title = target.querySelector(':scope > h3, :scope > .dfc28-room-head');
      if (!actions || !title) return;
      const watch = actions.querySelector('.dfc-z11-watch,.dfc13-view,[data-z37-watch]');
      const join = actions.querySelector('.dfc012o-join,.dfc13-seat,[data-z37-point-config]');
      if (!watch && !join) return;
      event.preventDefault();
      event.stopPropagation();

      const dialog = document.createElement('dialog');
      dialog.id = 'dfc39-room-details';
      dialog.className = 'dfc39-room-details';
      dialog.dataset.art = target.dataset.art || 'table';
      dialog.setAttribute('aria-labelledby', 'dfc39-room-detail-title');
      dialog.innerHTML = `<header><h2 id="dfc39-room-detail-title"></h2>
        <button type="button" class="dfc39-secondary dfc39-room-dismiss" autofocus>Cerrar</button></header>
        <div class="dfc39-room-detail-body"><div class="dfc39-art dfc39-room-detail-art" aria-hidden="true"></div>
          <div class="dfc39-room-detail-values"></div></div>
        <p class="dfc39-room-detail-status" role="status"></p>
        <footer class="dfc39-room-detail-actions"></footer>`;
      dialog.querySelector('h2').textContent = title.textContent.trim();
      const body = dialog.querySelector('.dfc39-room-detail-body');
      body.dataset.art = dialog.dataset.art;
      const values = body.querySelector('.dfc39-room-detail-values');
      for (const field of target.querySelectorAll(':scope > .mode-desc, :scope > .table-stats, :scope > .online-line, :scope > .dfc28-room-meta, :scope > .dfc28-room-price, :scope > .dfc39-point-detail')) {
        const copy = field.cloneNode(true);
        copy.removeAttribute('id');
        copy.querySelectorAll('[id]').forEach(element => element.removeAttribute('id'));
        copy.querySelectorAll('button,a,input,select,textarea').forEach(element => element.remove());
        values.append(copy);
      }
      const footer = dialog.querySelector('footer');
      const trigger = title.querySelector('.dfc39-room-detail-trigger');
      function dismiss(restoreFocus = true) {
        dialog.close();
        dialog.remove();
        if (restoreFocus && trigger?.isConnected) trigger.focus();
      }
      for (const [source, label, style] of [[watch, '👁️ Ver mesa', 'dfc39-secondary'], [join, '🪑 Entrar', 'dfc39-primary']]) {
        if (!source) continue;
        const control = button(label, () => {
          if (!source.isConnected || source.disabled || target.hasAttribute('data-dfc39-filtered')) {
            control.disabled = true;
            dialog.querySelector('[role="status"]').textContent = 'La mesa cambió. Cierra este panel y vuelve a abrir la tarjeta.';
            return;
          }
          dismiss(false);
          source.click();
        }, style);
        control.disabled = source.disabled;
        footer.append(control);
      }
      dialog.querySelector('.dfc39-room-dismiss').onclick = () => dismiss();
      dialog.addEventListener('cancel', event => {
        event.preventDefault();
        dismiss();
      });
      document.body.append(dialog);
      dialog.showModal();
    }, true);
  }

  function mount() {
    const app = $('appView');
    const lobby = $('dominoLobbyModes');
    if (!app || !lobby || $('dfc39-app')) return;
    const view = document.createElement('div');
    view.id = 'dfc39-app';
    view.innerHTML = `
      <div class="dfc39-scroll"><div class="dfc39-content">
      <header class="dfc39-header">
        <span class="dfc39-art dfc39-brand" role="img" aria-label="Dominó Flash Coin"></span>
        <div class="dfc39-home-access"></div>
        <div class="dfc39-header-actions"></div>
      </header>
      <div class="dfc39-seat" hidden></div>
      <section id="dfc39-home" aria-labelledby="dfc39-home-title">
        <h1 id="dfc39-home-title">ELIGE TU MODALIDAD DE JUEGO<strong>DOMINÓ FLASH COIN</strong></h1>
        <div class="dfc39-home-cards" aria-label="Tarjetas"></div>
        <div class="dfc39-carousel dfc39-card-carousel" aria-label="Modalidades de dominó"></div>
        <div class="dfc39-dots" aria-label="Elegir modalidad"></div>
      </section>
      <section id="dfc39-lobby" aria-labelledby="dfc39-lobby-title" hidden>
        <h1 id="dfc39-lobby-title"><span>Mesa por gane</span><strong>DOMINÓ FLASH COIN</strong></h1>
        <div class="dfc39-lobby-layout">
          <div class="dfc39-filters" role="group" aria-label="Modalidades de mesa"></div>
          <div class="dfc39-lobby-center">
            <div class="dfc39-lobby-tools"></div>
            <p class="dfc39-lobby-count" hidden></p>
            <p class="dfc39-lobby-status" role="status" hidden>No hay mesas disponibles en esta modalidad.</p>
          </div>
        </div>
      </section>
      </div></div>
      <nav class="dfc39-nav" aria-label="Navegación de Dominó Flash Coin"></nav>`;
    app.prepend(view);
    const home = $('dfc39-home'), rooms = $('dfc39-lobby'), nav = view.querySelector('nav');
    const scrollArea = view.querySelector('.dfc39-scroll');
    const rail = home.querySelector('.dfc39-carousel'), dots = home.querySelector('.dfc39-dots');
    const homeAccess = view.querySelector('.dfc39-home-access');
    const shortcuts = document.createElement('div');
    shortcuts.className = 'dfc39-shortcuts';
    shortcuts.setAttribute('role','group');
    shortcuts.setAttribute('aria-label','Accesos de Inicio');
    const rails = ['left','right'].map(side=>{
      const rail = document.createElement('div');
      rail.className = 'dfc39-shortcut-rail';
      rail.dataset.side = side;
      shortcuts.append(rail);
      return rail;
    });
    const [leftRail,rightRail] = rails;
    const flash = button('', () => clickExisting('dfcLabGiftCard018'), 'dfc39-home-card dfc39-home-flash');
    const diamonds = button('', () => clickExisting('dfcDiamondFlashcardHome'), 'dfc39-home-card dfc39-home-diamonds');
    flash.innerHTML = '<strong><span class="dfc39-home-label-full">Cofre Flash Coin</span><span class="dfc39-home-label-compact" aria-hidden="true">Cofre FC</span></strong><small hidden></small>';
    diamonds.innerHTML = '<strong><span class="dfc39-home-label-full">Cofres de diamantes</span><span class="dfc39-home-label-compact" aria-hidden="true">Diamantes</span></strong><small hidden></small>';
    const homeCards = home.querySelector('.dfc39-home-cards');
    const flashGiftTitle = $('dfcLabGiftOverlay008')?.querySelector('.dfc-lab-gift-top strong');
    if(flashGiftTitle){
      flashGiftTitle.textContent='Cofre Flash Coin';
      flashGiftTitle.id='dfc39-flash-gift-title';
      flashGiftTitle.setAttribute('role','heading');
      flashGiftTitle.setAttribute('aria-level','2');
      flashGiftTitle.closest('[role="dialog"]')?.setAttribute('aria-labelledby',flashGiftTitle.id);
    }
    for (const [id, card] of [['#dfcLabGiftCount020', flash], ['#dfcDiamondFlashcardHome .dfc-diamond-count', diamonds]]) {
      const value = card.querySelector('small');
      const name = card.querySelector('.dfc39-home-label-full').textContent;
      const nameWithCount = () => card.setAttribute('aria-label',value.hidden?name:name+' · '+value.textContent+' pendientes');
      nameWithCount();
      mirrorText(id, source => {
        value.textContent = source.textContent.trim();
        value.hidden = source.hidden || !value.textContent || Number(value.textContent) === 0;
        nameWithCount();
      });
    }
    const filters = rooms.querySelector('.dfc39-filters'), lobbyStatus = rooms.querySelector('.dfc39-lobby-status');
    const lobbyCenter = rooms.querySelector('.dfc39-lobby-center');
    const lobbyCount = rooms.querySelector('.dfc39-lobby-count');
    const headerActions = view.querySelector('.dfc39-header-actions');
    const notices = button('🔔', openCoinNotices);
    notices.setAttribute('aria-label', 'Notificaciones de Flash Coin');
    notices.setAttribute('aria-haspopup','dialog');
    coinNoticeBadge=notices;
    void refreshNoticeBadge();
    void prepareCoinPush();
    const syncNotices=()=>{
      void refreshNoticeBadge();
      if(coinNoticeDialog?.open&&!document.querySelector('.dfc39-notice-detail[open]'))void refreshCoinNotices();
    };
    document.addEventListener('dfc:giftRedeemed',syncNotices);
    document.addEventListener('dfc:giftStateChanged',syncNotices);
    document.addEventListener('dfc:diamondStateChanged',syncNotices);
    document.addEventListener('dfc:transferNoticeRead',syncNotices);
    window.addEventListener('online',syncNotices);
    document.addEventListener('visibilitychange',()=>{if(!document.hidden)syncNotices();});
    setInterval(()=>{if(!document.hidden)syncNotices();},15000);
    headerActions.append(button('⚡ Cartera', () => openWallet()), notices);
    const online = $('onlineUsersBtn');
    if (online) headerActions.append(online);
    lobby.setAttribute('aria-label', 'Mesas disponibles');
    lobby.classList.add('dfc39-card-carousel');
    lobby.tabIndex = 0;
    const roomControls = document.createElement('div');
    roomControls.className = 'dfc39-room-controls';
    roomControls.hidden = true;
    for (const [direction, label] of [[-1, '‹ Anterior'], [1, 'Siguiente ›']]) {
      roomControls.append(button(label, () => {
        window.dfc39FocusRail(lobby)?.step(direction);
      }));
    }
    lobbyCenter.append(lobby, roomControls);
    const notice = $('publicNoticeSide');
    if (notice) home.prepend(notice);
    if ($('dfc161AndroidHost')) home.append($('dfc161AndroidHost'));
    const install = $('dfcPwaInstallRow');
    if (install) home.append(install);

    let active = 0;
    let lobbyMode = 'gane';
    let loading = false;
    let checkingLobby = false;
    let renderedLobby = null;
    let lobbyGeneration = 0;
    const refreshTables = button('↻ Actualizar mesas', () => browse(lobbyMode));
    refreshTables.hidden = true;

    function checkRenderedLobby() {
      const current = typeof dominoLobbyData === 'undefined' ? null : dominoLobbyData;
      if (!current || lobby.querySelector('.domino-spinner,#dominoRetryLobbyBtn')) return;
      const next = lobbySignature(current,lobbyMode,id=>window.dfcZ16InfoFromLobby?.(id));
      if (next !== renderedLobby) {
        renderedLobby = next;
        refreshTables.hidden = true;
      }
    }

    const canCheckLobby = () => !rooms.hidden && !app.classList.contains('hidden') && !document.hidden &&
      !$('dominoTablePanel')?.classList.contains('active') && !$('dfc-z37-screen') && renderedLobby !== null;
    async function checkForLobbyUpdate() {
      if (loading || checkingLobby || !canCheckLobby()) return;
      const client = window.dfcSupabase || (typeof sb === 'undefined' ? null : sb);
      if (!client) return;
      const mode = lobbyMode;
      const current = renderedLobby;
      const generation = lobbyGeneration;
      checkingLobby = true;
      try {
        const [lobbyResult, rulesResult] = await Promise.all([
          client.rpc('rf_domino_get_lobby_v11'),
          client.rpc('rf_domino_012o_table_list')
        ]);
        if (lobbyResult.error || loading || !canCheckLobby() || generation !== lobbyGeneration || current !== renderedLobby || mode !== lobbyMode) return;
        const rules = !rulesResult.error && Array.isArray(rulesResult.data)
          ? new Map(rulesResult.data.map(row => [String(row.table_id),row]))
          : null;
        const latest = lobbySignature(lobbyResult.data,mode,id=>rules ? rules.get(String(id)) : window.dfcZ16InfoFromLobby?.(id));
        if (latest !== null) {
          refreshTables.hidden = latest === current;
          if (latest !== current) await browse(mode, true);
        }
      } catch (error) {
        console.warn('Consulta de cambios en las mesas:', error);
      } finally {
        checkingLobby = false;
      }
    }
    setInterval(checkForLobbyUpdate,20000);
    document.addEventListener('visibilitychange',checkForLobbyUpdate);
    window.addEventListener('dfc:domino-catalog-changed',()=>{if(canCheckLobby())void checkForLobbyUpdate();});
    window.addEventListener('online',checkForLobbyUpdate);
    rooms.querySelector('.dfc39-lobby-tools').append(refreshTables);
    const activeSeat = view.querySelector('.dfc39-seat');
    const seatStatus = document.createElement('span');
    seatStatus.setAttribute('role', 'status');
    const resume = button('Volver a mi mesa', async () => {
      if(resume.disabled)return;
      resume.disabled=true;
      try{
        const client=window.dfcSupabase || (typeof sb==='undefined'?null:sb);
        if(!client)throw Error('Sin conexión');
        const {data,error}=await client.rpc('rf_domino_012r_my_seat');
        if(error||data?.ok!==true)throw error||Error('No se pudo confirmar el asiento.');
        if(!Number(data.table_id)){
          if(typeof dominoLobbyData!=='undefined'&&dominoLobbyData)dominoLobbyData={...dominoLobbyData,my_table:null,my_state:null};
          const control=$('dominoResumeTableBtn');
          if(control){control.disabled=true;control.onclick=null;(control.closest('.dfc28-resume')||control).remove();}
          syncSeat();return;
        }
        if(Number(dominoLobbyData?.my_table)!==Number(data.table_id))await window.openDominoLobby?.();
        clickExisting('dominoResumeTableBtn');
      }catch(error){seatStatus.textContent=error.message||'Vuelve a consultar tu asiento.';}
      finally{resume.disabled=false;}
    }, 'dfc39-primary');
    activeSeat.append(seatStatus, resume);
    function syncSeat() {
      const resumeControl = $('dominoResumeTableBtn');
      const legacySeat = lobby.querySelector('.dfc28-resume');
      const hasSeat=Boolean(typeof dominoLobbyData!=='undefined'&&dominoLobbyData?.my_table);
      const pending = Boolean(hasSeat&&legacySeat && !resumeControl);
      activeSeat.hidden = !(hasSeat&&resumeControl) && !pending;
      resume.hidden = !(hasSeat&&resumeControl);
      seatStatus.textContent = pending ? 'Salida de mesa pendiente de finalización.' : 'Tu asiento sigue activo.';
    }
    window.addEventListener('dfc:points-seat-released',syncSeat);
    const slides = [], selectors = [];
    function select(index) {
      active = index;
      selectors.forEach((dot, n) => dot.setAttribute('aria-current', String(n === index)));
      slides.forEach((slide,n)=>{slide.toggleAttribute('data-dfc39-home-focused',n===index);if(n===index)slide.setAttribute('aria-current','true');else slide.removeAttribute('aria-current');});
    }
    function scrollToSlide(index) {
      const r=rail.getBoundingClientRect(),c=slides[index].getBoundingClientRect();
      const distance=(c.left+c.width/2-r.left-r.width/2)/(r.width/Math.max(1,rail.clientWidth)||1);
      const smooth = !window.matchMedia('(prefers-reduced-motion: reduce)').matches;
      rail.scrollTo({ left: rail.scrollLeft + distance, behavior: smooth ? 'smooth' : 'auto' });
      select(index);
    }
    modes.forEach(([mode, label, art], index) => {
      const slide = button(label, () => openMode(mode), 'dfc39-slide dfc39-card-size');
      slide.dataset.art = art;
      slide.dataset.mode = mode;
      const labelNode = document.createElement('strong');
      labelNode.textContent = label;
      const artNode = document.createElement('span');
      artNode.className = 'dfc39-art';
      artNode.setAttribute('aria-hidden', 'true');
      slide.replaceChildren(artNode, labelNode);
      slides.push(slide);
      rail.append(slide);
      const dot = button('', () => scrollToSlide(index), 'dfc39-dot');
      dot.setAttribute('aria-label', label);
      dots.append(dot);
      selectors.push(dot);
    });
    select(0);
    rail.addEventListener('scroll', () => {
      const r=rail.getBoundingClientRect(),center=r.left+r.width/2;
      const distances = slides.map(slide => {const c=slide.getBoundingClientRect();return Math.abs(c.left+c.width/2-center);});
      select(distances.indexOf(Math.min(...distances)));
    }, { passive: true });
    const play = button('▶ Jugar', () => openMode(modes[active][0]), 'dfc39-primary dfc39-play');


    function setPage(page) {
      if (home.hidden !== (page === 'tables')) scrollArea.scrollTop = 0;
      home.hidden = page === 'tables';
      homeAccess.hidden = home.hidden;
      rooms.hidden = page !== 'tables';
      for (const control of nav.children) {
        if (control.dataset.page === page) control.setAttribute('aria-current', 'page');
        else control.removeAttribute('aria-current');
      }
    }

    function renderTables() {
      // El catálogo moderno es el único propietario del carrusel visible.
      if (lobby.parentElement !== lobbyCenter) lobbyCenter.insertBefore(lobby, roomControls);
      // Solo las tarjetas físicas nuevas son una representación válida. Las capas históricas
      // se conservan fuera de la presentación únicamente si contienen un control de sesión.
      for(const child of [...lobby.children]){
        if(child.matches('.dfc012o-table-card')||child.querySelector('#dominoRetryLobbyBtn,.domino-spinner')||child.matches('.dfc28-resume')||child.querySelector('#dominoResumeTableBtn'))continue;
        if(child.matches('.dfc28-room,.domino-choice-card,[data-config-card],[data-dfc-z36-future],.dfc-z36-coming-card'))child.remove();
      }
      const cards = [...lobby.querySelectorAll(':scope > .dfc012o-table-card')];
      const seen = new Set();
      let shown = 0;
      for (const card of cards) {
        const tableId = card.dataset.tableId;
        const table = typeof dominoLobbyData === 'undefined' ? null : dominoLobbyData?.tables?.find(row => String(row.id) === tableId);
        const config = table && dominoLobbyData.configs?.find(row => String(row.id) === String(table.config_id));
        const rules = table && window.dfcZ16InfoFromLobby?.(table.id);
        const mode = config?.mode === 'paid_pass' || rules?.paid_pass ? 'paid_pass' : (rules?.game_mode || table?.game_mode || config?.mode);
        const paid = mode === 'paid_pass';
        const points = mode === 'points';
        const duplicate = !tableId || seen.has(tableId);
        const featured = !duplicate && !!config && config.active !== false && table.is_visible !== false && table.visible !== false && rules?.is_visible !== false && !points && !dfcIsTournamentConfig(config) && !dfcIsTournamentTable(table) && !card.classList.contains('dfc-tournament-card') && (paid ? 'pintintin' : 'gane') === lobbyMode;
        if (featured) seen.add(tableId);
        card.classList.add('dfc39-room-card', 'dfc39-card-size');
        card.dataset.art = paid ? 'table' : 'flashcoin';
        card.toggleAttribute('data-dfc39-filtered', !featured);
        card.toggleAttribute('data-dfc39-official',featured);
        card.hidden=!featured;
        card.toggleAttribute('inert',!featured);
        if (!featured){card.style.setProperty('display','none','important');card.dataset.dfc39Suppressed='1';continue;}
        if(card.dataset.dfc39Suppressed==='1'){card.style.removeProperty('display');delete card.dataset.dfc39Suppressed;}
        card.classList.remove('dfc-lab-expanded006','dfc-lab-focused007');
        shown++;
        if (!card.querySelector(':scope > .dfc39-room-art')) {
          const artwork = document.createElement('span');
          artwork.className = 'dfc39-art dfc39-room-art';
          artwork.setAttribute('aria-hidden', 'true');
          card.prepend(artwork);
          const title = card.querySelector(':scope > h3, :scope > .dfc28-room-head');
          if (title && !title.querySelector('a,button,input')) {
            const details = document.createElement('button');
            details.className = 'dfc39-room-detail-trigger';
            details.type = 'button';
            details.append(...title.childNodes);
            title.append(details);
          }
          const actions = card.querySelector(':scope > .dfc-z11-lobby-actions') ||
            card.querySelector(':scope > .dfc13-actions');
          if (actions) {
            actions.classList.add('dfc39-room-actions');
            if (title) title.after(actions);
          }
          const join = card.querySelector('.dfc012o-join,.dfc28-room-play');
          const watch = card.querySelector('.dfc-z11-watch');
          for (const [control, label, emoji] of [[join, 'Sentarme', '🪑'], [watch, 'Ver mesa', '👁️']]) {
            if (!control) continue;
            const icon = document.createElement('span');
            icon.textContent = emoji + ' ';
            icon.setAttribute('aria-hidden', 'true');
            control.replaceChildren(icon, label);
          }
        }
      }
      window.dfc39FocusRail(lobby);
      syncSeat();
      checkRenderedLobby();
      lobbyStatus.hidden = loading || shown > 0 || Boolean($('dominoRetryLobbyBtn'));
      roomControls.hidden = shown < 2;
      lobbyCount.hidden = loading || shown === 0 || Boolean($('dominoRetryLobbyBtn'));
      lobbyCount.textContent = shown === 1 ? '1 mesa en el carrusel' : shown + ' mesas en el carrusel';
      filters.querySelectorAll('button').forEach(control => {
        control.setAttribute('aria-pressed', String(control.dataset.mode === lobbyMode));
      });
    }
    new MutationObserver(renderTables).observe(lobby, { childList: true });

    function putLobbyTitle(title) {
      const label = $('dfc39-lobby-title')?.querySelector('span');
      if (label && label.textContent !== title) label.textContent = title;
    }
    async function browse(mode, background = false) {
      if (lobbyMode !== mode) {
        lobby.scrollLeft = 0;
        renderedLobby = null;
        refreshTables.hidden = true;
      }
      lobbyMode = mode;
      const title = mode === 'gane' ? 'Mesa por gane' : mode === 'pintintin' ? 'Mesas Pintintín' : modes.find(item => item[0] === mode)?.[1] || 'Mesas';
      putLobbyTitle(title);
      lobby.setAttribute('aria-label', 'Mesas ' + modes.find(item => item[0] === mode)[1]);
      setPage('tables');
      renderTables();
      if (loading) return;
      loading = true;
      lobbyGeneration++;
      refreshTables.disabled = true;
      lobbyStatus.hidden = true;
      try { await window.openDominoLobby?.(); }
      catch (error) { console.warn('Consulta del listado de mesas:', error); }
      finally {
        loading = false;
        refreshTables.disabled = false;
        renderTables();
        if ($('dominoRetryLobbyBtn')) refreshTables.hidden = true;
        else if(!background) void checkForLobbyUpdate();
      }
    }
    function catalog(mode) {
      if (window.dfcZ37UI?.open) return window.dfcZ37UI.open(mode);
      document.querySelector('#dfc-z37-shortcuts [data-z37="' + mode + '"]')?.click();
    }
    function openMode(mode) {
      if (['points','points-individual','points-unido','tournament'].includes(mode)) void catalog(mode);
      else void browse(mode);
    }
    for (const [mode, label, emoji] of [
      ['points-individual','Por puntos','🎯'],
      ['gane','Por gane','🏆'],
      ['pintintin','Pintintín','💎'],
      ['points-unido','Por puntos','🤝'],
    ]) {
      const tab = button(label, () => openMode(mode));
      const icon = document.createElement('span');
      icon.textContent = emoji;
      icon.setAttribute('aria-hidden', 'true');
      tab.prepend(icon);
      if(mode.startsWith('points-')){const sub=document.createElement('small');sub.textContent=mode==='points-unido'?'Unidos':'Individual';tab.append(sub);}
      tab.dataset.mode = mode;
      filters.append(tab);
    }
    for (const [page, icon, label, action] of [
      ['home', '⌂', 'Inicio', () => setPage('home')],
      ['tables', '⚄', 'Mesas', () => browse(lobbyMode)],
      ['tournaments', '♜', 'Torneos', () => catalog('tournament')],
      ['profile', '♙', 'Perfil', () => clickExisting('settingsBtn')],
    ]) {
      const control = button(label, action, 'dfc39-nav-item');
      const symbol = document.createElement('span');
      symbol.textContent = icon;
      symbol.setAttribute('aria-hidden', 'true');
      control.prepend(symbol);
      control.dataset.page = page;
      nav.append(control);
    }
    for (const [rail,id,label,icon,tone] of [
      [leftRail,'inviteBtn','Invitar','👤⁺','indigo'],
      [leftRail,'promotersInfoBtn','Promotores',null,'amber'],
      [leftRail,'groupBtn','WhatsApp','☎','emerald'],
      [rightRail,'dfcGiftOpen004','Enviar FC','➤','cyan'],
      [rightRail,'copyMyIdBtn','Copiar ID','⧉','purple'],
      [rightRail,'dfc-z9-open','Diamantes','💎','sapphire'],
    ]) {
      const access = button(label, () => clickExisting(id),'dfc39-secondary dfc39-shortcut');
      access.dataset.tone = tone;
      if (id === 'promotersInfoBtn') {
        access.classList.add('dfc39-promoter-shortcut');
        const copy = document.createElement('span');
        copy.className = 'dfc39-promoter-copy';
        copy.textContent = access.textContent;
        access.replaceChildren(cashierImage(), copy);
      } else {
        const symbol = document.createElement('span');
        symbol.className = 'dfc39-shortcut-icon';
        symbol.setAttribute('aria-hidden','true');
        symbol.textContent = icon;
        access.prepend(symbol);
      }
      if (id === 'dfcGiftOpen004') access.setAttribute('aria-label','Enviar Flash Coin');
      if (id === 'dfc-z9-open') access.setAttribute('aria-label','Abrir diamantes');
      if (id === 'copyMyIdBtn') mirrorText('#myPublicId', source => {
        access.disabled = !/\d/.test(source.textContent);
      });
      rail.append(access);
    }
    for (const [id, label] of [['leaderBtn', 'Administrador'], ['promoterBtn', 'Panel Promotor']]) {
      const native = $(id);
      if (!native) continue;
      const access = button(label, () => clickExisting(id));
      const sync = () => { access.hidden = native.hidden || native.classList.contains('hidden'); };
      new MutationObserver(sync).observe(native, { attributes: true, attributeFilter: ['class', 'hidden'] });
      sync();
      if (id === 'leaderBtn') homeAccess.append(access);
      else leftRail.append(access);
    }
    home.append(shortcuts);
    const sideLayout = window.matchMedia('(min-width:1000px), (orientation:landscape) and (min-width:570px)');
    function arrangeHome() {
      homeCards.hidden = sideLayout.matches;
      if (sideLayout.matches) {
        headerActions.before(homeAccess);
        leftRail.prepend(flash);
        rightRail.prepend(diamonds,play);
      } else {
        rail.before(homeCards,homeAccess);
        homeCards.append(flash,diamonds);
        dots.after(play);
      }
      rail.style.marginTop='0px';
    }
    sideLayout.addEventListener('change',arrangeHome);
    arrangeHome();
    setPage('home');
    syncSeat();
    prepareAccount();
    for (const id of [
      'promotersPanel', 'promoterPanel', 'promUserPanel', 'promConfirmPanel',
      'dfcGiftPanel004', 'incomingRequestPanel', 'incomingTransferPanel', 'balancePanel',
      'adminWalletPanel', 'rouletteWalletPanel', 'receiptPanel', 'allUsersPanel',
    ]) addCashierScene($(id), 'data-dfc39-cashier');
    addCashierScene($('leaderTransferId')?.closest('.section'), 'data-dfc39-transfer-section');
    preparePromoterDirectory();
    prepareFloatingHeader('balancePanel', 'Cartera', 'fc-coin', '');
    bindRoomDetails();
    root.classList.add('dfc39-electric');
  }

  function unifyBackButtons(){
    const controls='button,a[href],a[role="button"]';
    const known='#dfc-z37-back,#z37-admin-exit,[data-lab-back005],.dfc-lab-close006,.mf192-back,.mf-admin-return';
    const back=/^(?:[←⬅❮‹↩]\s*)?(?:atr[áa]s|retroceder|regresar|volver)(?:\s+(?:a|al)\s+(?:la pantalla anterior|inicio|el inicio|menú|juegos|las mesas|administrador|historial|(?:panel\s+)?bots))?$/i;
    const generatedNames=new WeakMap();
    function mark(control){
      const label=control.getAttribute('aria-label');
      const generated=label&&generatedNames.get(control)===label;
      const names=[generated?null:label,control.getAttribute('title'),control.textContent]
        .map(value=>value?.trim().replace(/\s+/g,' ')||'');
      if(control.id==='dominoBackBtn'||(!(generated&&control.textContent==='× Salir')&&!control.matches(known)&&!names.some(name=>back.test(name)))){
        control.removeAttribute('data-dfc39-back');
        if(generated){generatedNames.delete(control);control.removeAttribute('aria-label');}
        return;
      }
      if(!control.hasAttribute('data-dfc39-back'))control.setAttribute('data-dfc39-back','');
      const name='Salir · Volver atrás';
      generatedNames.set(control,name);
      if(label!==name)control.setAttribute('aria-label',name);
      if(control.children.length||control.textContent!=='× Salir')control.textContent='× Salir';
    }
    function scan(node){
      if(node.nodeType!==Node.ELEMENT_NODE||gameplayOnly(node))return;
      if(node.matches(controls))mark(node);
      node.querySelectorAll(controls).forEach(mark);
    }
    scan(document.body);
    new MutationObserver(records=>{
      const pending=new Set();
      for(const change of records){
        const origin=change.target.nodeType===Node.ELEMENT_NODE?change.target:change.target.parentElement;
        if(gameplayOnly(origin))continue;
        const target=origin?.closest(controls);
        if(target)pending.add(target);
        if(change.type==='childList')for(const node of change.addedNodes){
          if(node.nodeType!==1||gameplayOnly(node))continue;
          if(node.matches(controls))pending.add(node);
          node.querySelectorAll(controls).forEach(n=>pending.add(n));
        }
      }
      pending.forEach(control=>{if(control.isConnected)mark(control);});
    }).observe(document.body,{subtree:true,childList:true,characterData:true,attributes:true,attributeFilter:['title','aria-label','data-lab-back005']});
  }

  // Identidad visual compartida sin sustituir controles ni sus eventos.
  function unifyButtonPersonalities(){
    const variants=[
      ['home',/^(inicio)$/i,'#278df1','#103b95','#89ceff','#fff','⌂'],
      ['tables',/^(mesas)$/i,'#18af87','#075b51','#8afbd1','#fff','⚄'],
      ['profile',/^(perfil)$/i,'#df598e','#812453','#ffb5d2','#fff','♙'],
      ['invite',/^(invitar)$/i,'#6578e8','#30358d','#b8c6ff','#fff','+'],
      ['wallet',/^(cartera|saldo)$/i,'#d9a02c','#795017','#ffe4a0','#fff','⚡'],
      ['send',/^(enviar fc|enviar flash coin|enviar diamantes)$/i,'#25afcf','#075671','#a2f3ff','#fff','➤'],
      ['notifications',/^(notificaciones|notificaciones de flash coin)(?: · .*)?$/i,'#d7a13e','#79521a','#fff1b4','#fff','🔔'],
      ['close',/^(cerrar)$/i,'#e74957','#850918','#ff9199','#fff','×'],
      ['confirm',/^(confirmar|aceptar|permitir notificaciones|abrir importe)$/i,'#159f59','#07552d','#64e9a0','#fff','✓'],
      ['chests',/^(ver cofres)$/i,'#ffe899','#a76307','#fff0ab','#332004','▣'],
      ['settings',/^(ajustes|configuración)$/i,'#647eae','#243960','#adc9fa','#fff','⚙'],
      ['play',/^(jugar)$/i,'#2684e9','#0d3c9c','#75c9ff','#fff','▶'],
      ['diamonds',/^(diamantes|paquetes de diamantes)$/i,'#18a9c1','#075569','#87efff','#fff','◇'],
      ['tournament',/^(torneo|torneos)$/i,'#a650e5','#4e157f','#d7a0ff','#fff','♜'],
      ['update',/^(actualizar|actualizar mesas|actualizar versión)$/i,'#e98c35','#94370b','#ffbd75','#fff','↻']
    ];
    const selector='button,a[role="button"],input[type="button"],input[type="submit"]';
    const css=document.createElement('style');css.id='dfc39-button-personalities';
    css.textContent=variants.map(([key,,top,bottom,edge,ink,icon])=>{
      const target='html.dfc39-electric body [data-dfc39-personality="'+key+'"]';
      const specific='html.dfc39-electric body #dfc39-app .dfc39-nav-item[data-dfc39-personality="'+key+'"],html.dfc39-electric body #dfc39-app .dfc39-nav-item[data-dfc39-personality="'+key+'"][aria-current="page"],html.dfc39-electric body #dfc39-coin-notices button[data-dfc39-personality="'+key+'"]';
      return target+','+specific+'{--dfc39-button-fill:linear-gradient(180deg,'+top+','+bottom+');--dfc39-button-edge:'+edge+';--dfc39-button-ink:'+ink+';background:linear-gradient(180deg,'+top+','+bottom+')!important;border-color:'+edge+'!important;color:'+ink+'!important;box-shadow:inset 0 1px #ffffff75,inset 0 -2px #0005,0 2px 6px #0006!important;text-shadow:0 1px #0004!important;}'
        +target+'[data-dfc39-personality-icon]::before{content:"'+icon+'";display:inline-block;margin-inline-end:.4em;font-weight:800;pointer-events:none;}';
    }).join('')+'html.dfc39-electric body [data-dfc39-personality]:not(:disabled):active{filter:brightness(1.16)}html.dfc39-electric body [data-dfc39-personality]:disabled{opacity:.55}';
    css.textContent+=`
/* Z39: importe superpuesto sobre el arte; fechas y motivos legibles en el mismo cofre. */
html.dfc39-electric body #dfcLabGiftOverlay008 #dfcLabGiftUser008 > button.dfc-z31-gift-choice.dfc-reward-flash,
html.dfc39-electric body :is(#dfcZ32GiftFullScreen,#dfcDiamondFlashcardPanel) button.dfc-reward-package,
html.dfc39-electric body .dfc39-notice-detail .dfc-reward-package {
 position:relative!important;display:grid!important;grid-template-columns:minmax(0,1fr)!important;grid-template-rows:auto auto!important;
 width:100%!important;max-width:390px!important;aspect-ratio:auto!important;height:auto!important;overflow:visible!important;padding:0!important;min-height:0!important;
 container-type:inline-size;isolation:isolate;background:transparent var(--dfc-reward-art,var(--dfc-flash-package)) center top/100% auto no-repeat!important;
 border:0!important;box-shadow:none!important;border-radius:13px;
}
html.dfc39-electric body .dfc39-notice-detail .dfc-reward-package::before{content:'';grid-area:1/1;display:block;width:100%;aspect-ratio:3/2;}
html.dfc39-electric body #dfcLabGiftOverlay008 #dfcLabGiftUser008 > button.dfc-z31-gift-choice.dfc-reward-flash .dfc-reward-label,
html.dfc39-electric body :is(#dfcZ32GiftFullScreen,#dfcDiamondFlashcardPanel) .dfc-reward-package .dfc-reward-label,
html.dfc39-electric body .dfc39-notice-detail .dfc-reward-package .dfc-reward-label {
 position:static!important;grid-area:2/1;display:grid;gap:3px;width:calc(100% - 12px)!important;margin:0 6px 6px!important;padding:6px!important;
 background:var(--dfc-reward-paper,#fff0d7)!important;color:#19132c!important;border-radius:8px;font:650 12px/1.25 system-ui,sans-serif;text-align:center;
}
html.dfc39-electric body #dfcLabGiftOverlay008 #dfcLabGiftUser008 > button.dfc-z31-gift-choice.dfc-reward-flash .dfc-reward-label > .dfc-reward-amount,
html.dfc39-electric body :is(#dfcZ32GiftFullScreen,#dfcDiamondFlashcardPanel) .dfc-reward-package .dfc-reward-label > .dfc-reward-amount,
html.dfc39-electric body .dfc39-notice-detail .dfc-reward-label > .dfc-reward-amount {
 position:absolute!important;top:35cqw!important;left:23%!important;right:23%!important;width:auto!important;max-width:none!important;
 margin:0!important;display:block!important;text-align:center!important;white-space:normal!important;overflow-wrap:anywhere!important;
 font:950 clamp(11px,5.6cqw,24px)/1.1 system-ui,sans-serif!important;padding:4px 2px!important;
 color:#ffe18b!important;background:#071637e8!important;border:1px solid #eac361!important;border-radius:7px!important;text-shadow:0 1px 2px #000;
}
html.dfc39-electric body #dfc39-coin-notices .dfc39-notice-open{display:flex!important;align-items:center;gap:8px;width:100%;min-width:0;padding:0!important;border:0!important;background:none!important;box-shadow:none!important;text-align:left;color:inherit;cursor:pointer;}
#dfc39-coin-notices .dfc39-notice-arrow{flex:none;font-size:24px;color:#ffe08b}
#dfc39-coin-notices .dfc39-notice-open:focus-visible{outline:2px solid #ffe08b;outline-offset:3px}
html.dfc39-electric body .dfc39-notice-detail{width:min(94vw,460px);max-height:calc(100dvh - 20px);overflow:auto;box-sizing:border-box;padding:12px;border:1px solid #eac361;border-radius:18px;background:linear-gradient(145deg,#101b58,#080d2d 55%,#24134b);color:#f6e7bc;text-align:center;touch-action:pan-y;overscroll-behavior:contain;}
.dfc39-notice-detail[open]{display:flex;flex-direction:column;align-items:center;gap:8px;}
.dfc39-notice-detail::backdrop{background:#03071acc;}
.dfc39-notice-detail h2,.dfc39-notice-detail p{margin:0}
.dfc39-notice-detail .transfer-confirm-card{width:100%;box-sizing:border-box;}
.dfc39-notice-detail .dfc-reward-label > :not(.dfc-reward-amount){display:block;white-space:normal;overflow-wrap:anywhere;}
.dfc39-notice-detail button{min-height:38px;padding:8px 24px;border-radius:12px;}
@media(orientation:landscape) and (max-height:480px){html.dfc39-electric body .dfc39-notice-detail .dfc-reward-package{max-width:230px!important;flex:none}.dfc39-notice-detail{gap:5px}}
`;
    css.textContent+=`
.dfc39-open-actions{display:flex;gap:8px;justify-content:center;flex-wrap:wrap}
.dfc39-notice-detail [role="button"]{cursor:pointer;position:relative}
.dfc39-notice-detail [aria-disabled="true"]{cursor:wait}
.dfc39-notice-detail [role="button"]:focus-visible{outline:2px solid #ffe08b;outline-offset:3px}
/* Z39: todo el contenido de ambos cofres sobre el mismo arte. */
html.dfc39-electric body #dfcLabGiftOverlay008 #dfcLabGiftUser008 > button.dfc-z31-gift-choice:is(.dfc-reward-flash,.dfc-reward-diamonds),
html.dfc39-electric body :is(#dfcZ32GiftFullScreen,#dfcDiamondFlashcardPanel) :is(.dfc-reward-flash,.dfc-reward-diamonds),
html.dfc39-electric body .dfc39-notice-detail :is(.dfc-reward-flash,.dfc-reward-diamonds){
 position:relative!important;display:grid!important;grid-template-rows:minmax(0,1fr)!important;aspect-ratio:3/2!important;
 max-width:390px!important;height:auto!important;overflow:visible!important;
 background-size:100% 100%!important;background-position:center!important;
}
html.dfc39-electric body :is(#dfcLabGiftOverlay008 #dfcLabGiftUser008,#dfcZ32GiftFullScreen,#dfcDiamondFlashcardPanel,.dfc39-notice-detail) :is(.dfc-reward-flash,.dfc-reward-diamonds)::before{
 content:'';grid-area:1/1!important;display:block;width:100%;aspect-ratio:3/2;pointer-events:none;
}
html.dfc39-electric body #dfcLabGiftOverlay008 #dfcLabGiftUser008 > button.dfc-z31-gift-choice:is(.dfc-reward-flash,.dfc-reward-diamonds) .dfc-reward-label,
html.dfc39-electric body :is(#dfcZ32GiftFullScreen,#dfcDiamondFlashcardPanel) :is(.dfc-reward-flash,.dfc-reward-diamonds) .dfc-reward-label,
html.dfc39-electric body .dfc39-notice-detail :is(.dfc-reward-flash,.dfc-reward-diamonds) .dfc-reward-label{
 grid-area:1/1!important;position:absolute!important;inset:48% 25% 17% 27%!important;width:auto!important;height:auto!important;
 margin:0!important;padding:2px 4px!important;display:flex!important;flex-direction:column!important;justify-content:center!important;
 align-items:center!important;gap:1px!important;overflow:auto!important;min-height:0!important;z-index:2;
 background:transparent!important;color:#422500!important;border:0!important;box-shadow:none!important;text-shadow:none!important;
 font:750 clamp(6px,2.55cqw,11px)/1.08 system-ui,sans-serif!important;text-align:center;overflow-wrap:anywhere;
}
html.dfc39-electric body #dfcLabGiftOverlay008 #dfcLabGiftUser008 > button.dfc-z31-gift-choice:is(.dfc-reward-flash,.dfc-reward-diamonds) .dfc-reward-label > .dfc-reward-amount,
html.dfc39-electric body :is(#dfcZ32GiftFullScreen,#dfcDiamondFlashcardPanel) :is(.dfc-reward-flash,.dfc-reward-diamonds) .dfc-reward-label > .dfc-reward-amount,
html.dfc39-electric body .dfc39-notice-detail :is(.dfc-reward-flash,.dfc-reward-diamonds) .dfc-reward-label > .dfc-reward-amount{
 position:static!important;inset:auto!important;order:-1;flex:none;width:100%!important;max-width:none!important;
 margin:0!important;padding:0!important;background:transparent!important;border:0!important;
 font:950 clamp(11px,5cqw,21px)/1.05 system-ui,sans-serif!important;color:#4a2700!important;text-shadow:none!important;
}
html.dfc39-electric body :is(#dfcLabGiftOverlay008 #dfcLabGiftUser008,#dfcZ32GiftFullScreen,#dfcDiamondFlashcardPanel,.dfc39-notice-detail) :is(.dfc-reward-flash,.dfc-reward-diamonds) .dfc-reward-label > :not(.dfc-reward-amount){
 flex:none;max-width:100%;font:inherit!important;color:inherit!important;white-space:normal!important;overflow-wrap:anywhere!important;
}
.dfc39-reward-burst{position:absolute;inset:0;pointer-events:none;z-index:5;overflow:visible}
.dfc39-reward-burst span{position:absolute;top:30%;left:50%;font-size:clamp(16px,5vmin,32px);animation:dfc39-coins-out 1s ease-out both;filter:drop-shadow(0 0 5px #f9c646)}
@keyframes dfc39-coins-out{0%{transform:translate(-50%,0) scale(.2);opacity:0}15%{opacity:1}75%{opacity:1}100%{transform:translate(var(--x),var(--y)) rotate(230deg) scale(.8);opacity:0}}
html.dfc39-electric body .dfc39-notice-detail .dfc-reward-flash[data-dfc39-opened]{overflow:visible!important}
`;
    document.head.append(css);
    const clean=value=>(value||'').normalize('NFC').trim().replace(/^[^\p{L}\p{N}]+/u,'').replace(/\s+/g,' ').trim();
    function mark(control){
      if(control.hasAttribute('data-dfc39-back')||control.classList.contains('dfc-reward-package')){control.removeAttribute('data-dfc39-personality');control.removeAttribute('data-dfc39-personality-icon');return;}
      const visible=control.tagName==='INPUT'?control.value:control.textContent;
      const match=variants.find(v=>[visible,control.getAttribute('aria-label')].some(t=>v[1].test(clean(t))));
      if(!match){control.removeAttribute('data-dfc39-personality');control.removeAttribute('data-dfc39-personality-icon');return;}
      if(control.getAttribute('data-dfc39-personality')!==match[0])control.setAttribute('data-dfc39-personality',match[0]);
      control.toggleAttribute('data-dfc39-personality-icon',control.tagName!=='INPUT'&&!control.children.length&&match[1].test((visible||'').trim()));
    }
    function scan(node){if(node.nodeType!==1||gameplayOnly(node))return;if(node.matches(selector))mark(node);node.querySelectorAll(selector).forEach(mark);}
    scan(document.body);
    new MutationObserver(records=>{
      const pending=new Set();
      for(const record of records){
        const node=record.target.nodeType===1?record.target:record.target.parentElement;
        if(gameplayOnly(node))continue;
        const control=node?.closest(selector);if(control)pending.add(control);
        if(record.type==='childList')for(const added of record.addedNodes){
          if(added.nodeType!==1||gameplayOnly(added))continue;
          if(added.matches(selector))pending.add(added);
          added.querySelectorAll(selector).forEach(n=>pending.add(n));
        }
      }
      pending.forEach(control=>{if(control.isConnected)mark(control);});
    }).observe(document.body,{subtree:true,childList:true,characterData:true,attributes:true,attributeFilter:['aria-label','value','data-dfc39-back']});
  }

  // Z40.3: reuse the stylesheet requested in the HTML head.
  const existingStyle=$('dfc-z40-visual-style');
  const styles=existingStyle||document.createElement('link');
  if(!existingStyle){
    styles.id='dfc-z40-visual-style';
    styles.rel='stylesheet';
    styles.href=new URL('z39-visual.css?v=z40.3',entry?.src||location.href).href;
  }
  let initialized=false;
  function initialize(){
    if(initialized)return;initialized=true;
    try{
      mount();unifyBackButtons();unifyButtonPersonalities();
      if(!$('dfc39-app')||!root.classList.contains('dfc39-electric'))throw Error('Visual incompleta');
      const reveal=()=>{
        if(window.dfcZ40VisualReady)return;
        window.dfcZ40VisualReady=true;
        root.classList.remove('dfc-z40-visual-pending','dfc-z40-visual-failed');
        document.dispatchEvent(new Event('dfc-z40-visual-ready'));
      };
      const art=new Image();
      const finish=()=>{requestAnimationFrame(()=>requestAnimationFrame(reveal));setTimeout(reveal,300);};
      art.onload=()=>{if(art.decode)art.decode().then(finish,finish);else finish();};
      art.onerror=finish;
      art.src=new URL('./images2/z39/visual-electrica.jpeg',entry?.src||location.href).href;
      setTimeout(finish,4000);
    }catch(error){console.error('[Z40.3 visual]',error);window.dfcZ40VisualFailed?.();}
  }
  function whenReady(){
    if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',initialize,{once:true});
    else initialize();
  }
  styles.addEventListener('load',whenReady,{once:true});
  styles.addEventListener('error',()=>window.dfcZ40VisualFailed?.(),{once:true});
  if(!existingStyle)document.head.append(styles);
  else if(styles.sheet)whenReady();
})();

/* Copa VIP feature branch: load independent module after home renderer. */
(()=>{if(document.getElementById('dfc-cup-module'))return;const script=document.createElement('script');script.id='dfc-cup-module';script.src='./cup-vip.js?v=dfc-z83-fluidez';document.head.append(script);})();

// Inicio fijo y descarga web Android. La OTA nativa sigue en native-bridge.
(function(){
 function prepare(){
  const app=document.getElementById('dfc39-app'), home=document.getElementById('dfc39-home');
  if(!app||!home)return false;
  const scroll=app.querySelector('.dfc39-scroll'),content=scroll.firstElementChild,nav=app.querySelector('nav');
  const row=document.getElementById('dfcPwaInstallRow');
  row?.remove();
  const android=/Android/i.test(navigator.userAgent)&&/^https?:$/.test(location.protocol)&&!window.Capacitor?.isNativePlatform?.()&&!['localhost','127.0.0.1'].includes(location.hostname);
  const bar=document.createElement('aside');bar.id='dfc41-download';
  if(android){
   bar.innerHTML='<button class="get41" aria-label="Instalar aplicación Android"><svg width="22" height="20" viewBox="0 0 24 20" aria-hidden="true"><path fill="currentColor" d="M1 17a11 11 0 0 1 5-9L3 3l1-1 3.5 5a12 12 0 0 1 9 0L20 2l1 1-3 5a11 11 0 0 1 5 9Z"/><circle cx="7" cy="12" r="1.3" fill="#06402a"/><circle cx="17" cy="12" r="1.3" fill="#06402a"/></svg><span>Instalar aplicación Android</span></button><button class="min41" aria-label="Minimizar">×</button>';
   const apkButton=bar.querySelector('.get41');
   apkButton.setAttribute('aria-label','Descargar APK Android');
   apkButton.querySelector('span').textContent='Descargar APK Android';
   nav.before(bar);
   const mini=()=>bar.classList.add('mini41');
   try{if(localStorage.getItem('dfc41-r5-mini'))mini()}catch{}
   bar.querySelector('.min41').onclick=()=>{mini();try{localStorage.setItem('dfc41-r5-mini','1')}catch{}fit()};
   bar.querySelector('.get41').onclick=()=>{const link=document.createElement('a');link.href='https://cakon170812-hub.github.io/marketflsh/Domino-Flash-Coin-Z41-R7.apk';link.download='Domino-Flash-Coin-Z41-R7.apk';document.body.append(link);link.click();link.remove()};
  }
  const appView=document.getElementById("appView"),table=document.getElementById("dominoTablePanel");
  const lowAndroid=!!window.dfcZ90IsolatedEnabled&&(/Android/i.test(navigator.userAgent||"")||document.documentElement.classList.contains("dfc-android-native"));
  const homeCovered=()=>lowAndroid&&(appView?.classList.contains("hidden")||table?.classList.contains("active"));
  function fit(){
   if(homeCovered())return;
   const active=!home.hidden;
   if(window.dfc39KeyboardEditing?.())return;
   bar.hidden=!active;
   app.style.gridTemplateRows=active&&bar.isConnected?'minmax(0,1fr) auto auto':'minmax(0,1fr) auto';
   scroll.style.overflow=active?'hidden':'auto';
   if(!active){content.style.zoom='';content.style.minHeight='';return}
   scroll.scrollTop=0;
   if(!scroll.clientHeight)return;
   const wide=matchMedia('(min-width:1000px), (orientation:landscape) and (min-width:570px)').matches;
   content.style.minHeight='0px';
   content.style.zoom='1';
   const scale=Math.min(1,scroll.clientHeight/Math.max(1,content.offsetHeight,content.scrollHeight));
   content.style.zoom=String(scale);
   content.style.minHeight=Math.floor(scroll.clientHeight/scale)+'px';
   if(wide){
    const rail=home.querySelector('.dfc39-shortcut-rail');
    if(rail){
     const extra=Math.max(0,(scroll.clientWidth/scale-content.offsetWidth)/2-rail.offsetWidth-parseFloat(getComputedStyle(content).getPropertyValue('--dfc39-rail-gap'))-Math.max(14,scroll.clientWidth*.026)/scale);
     home.style.setProperty('--side-shift',Math.min(extra,scroll.clientWidth*.045/scale)+'px');
    }
   }
  }
  let frame=0,lastLayout='';
  const layoutKey=()=>[home.hidden,scroll.clientWidth,scroll.clientHeight,content.offsetWidth,content.offsetHeight,content.scrollHeight].join(':');
  function queue(){
   if(window.dfc39KeyboardEditing?.()||frame||homeCovered())return;
   frame=requestAnimationFrame(()=>{frame=0;if(window.dfc39KeyboardEditing?.()||homeCovered())return;const next=layoutKey();if(next===lastLayout)return;fit();lastLayout=layoutKey();});
  }
  const ro=new ResizeObserver(queue);ro.observe(scroll);ro.observe(content);
  new MutationObserver(queue).observe(home,{attributes:true,attributeFilter:['hidden']});
  window.addEventListener('resize',queue);window.addEventListener('dfc39:keyboard-settled',()=>{lastLayout='';queue()});if(lowAndroid){const resume=()=>{lastLayout="";queue()};for(const e of [appView,table])if(e)new MutationObserver(resume).observe(e,{attributes:true,attributeFilter:["class"]});}if(!homeCovered()){fit();lastLayout=layoutKey()}return true
 }
 if(!prepare()){const observer=new MutationObserver(()=>{if(prepare())observer.disconnect()});observer.observe(document.body,{childList:true,subtree:true})}
})();

/* Fondo Infinito y escena de Administración. */
(()=>{const s=document.createElement('script');s.src='./fondo-infinito.js?v=dfc-infinite-r22';document.head.append(s);})();
