/* Visual azul eléctrico. Las rutas conservan los controles y servicios de Z39. */
(() => {
  'use strict';
  const $ = id => document.getElementById(id);
  const root = document.documentElement;
  const entry = document.currentScript;
  const cashierArt = new URL('./images2/z39/cajero-promotor.webp', entry?.src || location.href).href;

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
    ['points', 'Por puntos', 'points'],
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

  // Z39: centro de avisos de cofres. Solo consulta; nunca reclama ni altera saldos.
  let coinNoticeDialog, coinNoticeStatus, coinNoticeList, coinNoticeRequest = 0;
  const noticeDate=value=>Number.isFinite(Date.parse(value))?new Date(value).toLocaleString('es-DO',{timeZone:'America/Santo_Domingo'}):'No informada';
  function notificationPermission(){
    try{return typeof Notification==='undefined'?'unsupported':Notification.permission;}catch{return 'unsupported';}
  }
  function renderPermission(control){
    const permission=notificationPermission();
    control.hidden=permission==='granted';
    control.disabled=permission==='unsupported'||permission==='denied';
    control.textContent=permission==='denied'?'Notificaciones bloqueadas: habilítalas en Ajustes':
      permission==='unsupported'?'Permiso no disponible en este entorno':'Permitir notificaciones';
  }
  async function requestNoticePermission(control){
    if(notificationPermission()==='default'){
      try{await Notification.requestPermission();}catch{}
    }
    if(control)renderPermission(control);
    document.querySelectorAll('[data-dfc39-notice-permission]').forEach(renderPermission);
  }
  async function refreshCoinNotices() {
    if (!coinNoticeDialog?.open) return;
    const request = ++coinNoticeRequest;
    coinNoticeStatus.textContent = 'Consultando avisos…';
    coinNoticeList.replaceChildren();
    try {
      const db = ['sb','dfcSupabase','supabaseClient','rfSupabase'].map(k=>window[k])
        .find(s=>typeof s?.rpc==='function' && typeof s?.auth?.getSession==='function');
      if (!db) throw Error('Sin conexión');
      const session = await db.auth.getSession();
      const uid = session?.data?.session?.user?.id;
      if (!uid) throw Error('Inicia sesión para consultar tus avisos.');
      const {data,error} = await db.rpc('dfc_z32_gift_pending_dates');
      if (error || !Array.isArray(data)) throw Error('No se pudieron consultar los avisos.');
      const current = await db.auth.getSession();
      if (request !== coinNoticeRequest || !coinNoticeDialog.open) return;
      if (current?.data?.session?.user?.id !== uid) throw Error('La sesión ha cambiado.');
      const unique = new Map(data.filter(x=>x?.gift_id && Number.isFinite(Number(x.amount)) && Number(x.amount)>0)
        .map(x=>[String(x.gift_id),x]));
      const cards = [...unique.values()].sort((a,b)=>(Date.parse(b.created_at)||0)-(Date.parse(a.created_at)||0));
      const amount = new Intl.NumberFormat('es-DO',{minimumFractionDigits:2,maximumFractionDigits:3});
      for (const card of cards) {
        const li=document.createElement('li');
        li.className='dfc39-notice-card';
        const label=document.createElement('strong');
        label.textContent='+'+amount.format(Number(card.amount))+' FC';
        const heading=document.createElement('span');heading.textContent=card.origin_name||'Cofre Flash Coin';
        const date=document.createElement('small');date.textContent='Recibido: '+noticeDate(card.created_at);
        const expiry=document.createElement('small');expiry.textContent=card.expires_at?'Caduca: '+noticeDate(card.expires_at):'Sin caducidad';
        const open=button('',()=>{},'dfc39-notice-entry');
        // Abre el listado original; no reclama el cofre ni altera el saldo.
        open.addEventListener('click',()=>{coinNoticeDialog.close();clickExisting('dfcLabGiftCard018');});
        open.append(heading,label,date,expiry);li.append(open);coinNoticeList.append(li);
      }
      coinNoticeStatus.textContent=cards.length ? cards.length+' '+(cards.length===1?'cofre pendiente':'cofres pendientes') : 'No tienes cofres pendientes.';
    } catch(e) {
      if (request===coinNoticeRequest && coinNoticeDialog.open) coinNoticeStatus.textContent=e.message || 'No se pudieron consultar los avisos.';
    }
  }
  function openCoinNotices() {
    void requestNoticePermission();
    if (!coinNoticeDialog) {
      const dialog=document.createElement('dialog');
      dialog.id='dfc39-coin-notices';
      dialog.setAttribute('aria-labelledby','dfc39-coin-notices-title');
      dialog.className='dfc39-notice-panel';
      const title=document.createElement('h2');
      title.id='dfc39-coin-notices-title';title.textContent='🔔 Notificaciones';
      const header=document.createElement('header');header.className='dfc39-notice-header';
      const back=button('Atrás',()=>dialog.close());back.setAttribute('data-dfc39-back','');back.setAttribute('aria-label','Atrás');header.append(title,back);
      const permission=button('Permitir notificaciones',()=>void requestNoticePermission(permission));
      permission.setAttribute('data-dfc39-notice-permission','');renderPermission(permission);
      coinNoticeStatus=document.createElement('p');coinNoticeStatus.setAttribute('role','status');
      coinNoticeList=document.createElement('ul');coinNoticeList.className='dfc39-notice-list';coinNoticeList.tabIndex=0;coinNoticeList.setAttribute('aria-label','Cofres pendientes');
      const actions=document.createElement('div');actions.className='dfc39-notice-actions';
      actions.append(button('Ver cofres',()=>{dialog.close();clickExisting('dfcLabGiftCard018');},'dfc39-primary'));
      dialog.append(header,permission,coinNoticeStatus,coinNoticeList,actions);
      dialog.addEventListener('close',()=>{++coinNoticeRequest;coinNoticeList.replaceChildren();coinNoticeStatus.textContent='';});
      document.body.append(dialog);coinNoticeDialog=dialog;
    }
    if (!coinNoticeDialog.open) coinNoticeDialog.showModal();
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
      if (!config || Number(config.id) === 7 || table.visible === false || rules?.is_visible === false) continue;
      const gameMode = rules?.game_mode || table.game_mode || config.mode;
      if (gameMode === 'points') continue;
      const category = gameMode === 'paid_pass' || rules?.paid_pass ? 'pintintin' : 'gane';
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
        <h1 id="dfc39-home-title">Inicio</h1>
        <div class="dfc39-home-cards" aria-label="Tarjetas"></div>
        <div class="dfc39-carousel dfc39-card-carousel" aria-label="Modalidades de dominó"></div>
        <div class="dfc39-dots" aria-label="Elegir modalidad"></div>
      </section>
      <section id="dfc39-lobby" aria-labelledby="dfc39-lobby-title" hidden>
        <h1 id="dfc39-lobby-title">Mesas</h1>
        <div class="dfc39-filters" aria-label="Modalidades de mesa"></div>
        <div class="dfc39-lobby-tools"></div>
        <p class="dfc39-lobby-status" role="status" hidden>No hay mesas disponibles en esta modalidad.</p>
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
    diamonds.innerHTML = '<strong><span class="dfc39-home-label-full">Paquetes de diamantes</span><span class="dfc39-home-label-compact" aria-hidden="true">Diamantes</span></strong><small hidden></small>';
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
    const headerActions = view.querySelector('.dfc39-header-actions');
    const notices = button('', openCoinNotices);
    notices.classList.add('dfc39-notice-bell');
    const bell=document.createElement('span');bell.className='dfc39-notice-bell-icon';bell.textContent='🔔';bell.setAttribute('aria-hidden','true');
    const bellCount=document.createElement('span');bellCount.className='dfc39-notice-bell-count';bellCount.hidden=true;notices.append(bell,bellCount);
    const permissionIntro=button('Permitir avisos',()=>void requestNoticePermission(permissionIntro));
    permissionIntro.setAttribute('data-dfc39-notice-permission','');permissionIntro.classList.add('dfc39-notice-intro');
    renderPermission(permissionIntro);
    if(notificationPermission()!=='default')permissionIntro.hidden=true;
    notices.setAttribute('aria-label', 'Notificaciones de Flash Coin');
    notices.setAttribute('aria-haspopup','dialog');
    mirrorText('#dfcLabGiftCount020', source => {
      const n = Number(source.textContent.trim());
      const count = !source.hidden && source.textContent.trim() === '99+' ? '99+' : (!source.hidden && Number.isSafeInteger(n) && n > 0 ? n : 0);
      const previous=bellCount.textContent;bellCount.textContent=count?String(count):'';bellCount.hidden=!count;
      if(count&&String(count)!==previous){bell.classList.remove('dfc39-notice-ring');void bell.offsetWidth;bell.classList.add('dfc39-notice-ring');}
      notices.setAttribute('aria-label', 'Notificaciones de Flash Coin' + (count ? ' · '+count+' cofres pendientes' : ''));
      if (coinNoticeDialog?.open) void refreshCoinNotices();
    });
    headerActions.append(button('⚡ Cartera', () => openWallet()), notices, permissionIntro);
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
        const card = lobby.querySelector('.dfc39-room-card:not([data-dfc39-filtered])');
        if (card) lobby.scrollBy({left:direction*(card.offsetWidth+(parseFloat(getComputedStyle(lobby).columnGap)||0)),behavior:window.matchMedia('(prefers-reduced-motion: reduce)').matches?'auto':'smooth'});
      }));
    }
    rooms.append(lobby, roomControls);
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
        if (latest !== null) refreshTables.hidden = latest === current;
      } catch (error) {
        console.warn('Consulta de cambios en las mesas:', error);
      } finally {
        checkingLobby = false;
      }
    }
    setInterval(checkForLobbyUpdate,20000);
    document.addEventListener('visibilitychange',checkForLobbyUpdate);
    window.addEventListener('online',checkForLobbyUpdate);
    rooms.querySelector('.dfc39-lobby-tools').append(refreshTables);
    const activeSeat = view.querySelector('.dfc39-seat');
    const seatStatus = document.createElement('span');
    seatStatus.setAttribute('role', 'status');
    const resume = button('Volver a mi mesa', () => clickExisting('dominoResumeTableBtn'), 'dfc39-primary');
    activeSeat.append(seatStatus, resume);
    function syncSeat() {
      const resumeControl = $('dominoResumeTableBtn');
      const legacySeat = lobby.querySelector('.dfc28-resume');
      const pending = Boolean(legacySeat && !resumeControl);
      activeSeat.hidden = !resumeControl && !pending;
      resume.hidden = !resumeControl;
      seatStatus.textContent = pending ? 'Salida de mesa pendiente de finalización.' : 'Tu asiento sigue activo.';
    }
    const slides = [], selectors = [];
    function select(index) {
      active = index;
      selectors.forEach((dot, n) => dot.setAttribute('aria-current', String(n === index)));
    }
    function scrollToSlide(index) {
      const distance = slides[index].getBoundingClientRect().left - rail.getBoundingClientRect().left;
      const smooth = !window.matchMedia('(prefers-reduced-motion: reduce)').matches;
      rail.scrollTo({ left: rail.scrollLeft + distance, behavior: smooth ? 'smooth' : 'auto' });
      select(index);
    }
    modes.forEach(([mode, label, art], index) => {
      const slide = button(label, () => openMode(mode), 'dfc39-slide dfc39-card-size');
      slide.dataset.art = art;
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
      const edge = rail.getBoundingClientRect().left;
      const distances = slides.map(slide => Math.abs(slide.getBoundingClientRect().left - edge));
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
      const cards = [...lobby.querySelectorAll('.dfc012o-table-card, .dfc28-room[data-table-id]')];
      let shown = 0;
      for (const card of cards) {
        const config = typeof dominoLobbyData === 'undefined' ? null : dominoLobbyData?.tables?.find(row => String(row.id) === card.dataset.tableId);
        const type = config && window.dfcZ16InfoFromLobby?.(config.id)?.game_mode;
        const fallback = config && dominoLobbyData.configs?.find(row => String(row.id) === String(config.config_id))?.mode;
        const mode = type || fallback;
        const paid = mode === 'paid_pass' || (!mode && card.classList.contains('gold'));
        const points = mode === 'points' || card.classList.contains('diamond');
        const featured = !points && !card.classList.contains('dfc-tournament-card') && (paid ? 'pintintin' : 'gane') === lobbyMode;
        card.classList.add('dfc39-room-card', 'dfc39-card-size');
        card.dataset.art = paid ? 'table' : 'flashcoin';
        card.toggleAttribute('data-dfc39-filtered', !featured);
        if (!featured) continue;
        shown++;
        if (!card.querySelector('.dfc39-room-art')) {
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
      syncSeat();
      checkRenderedLobby();
      lobbyStatus.hidden = loading || shown > 0 || Boolean($('dominoRetryLobbyBtn'));
      roomControls.hidden = shown < 2;
      filters.querySelectorAll('button').forEach(control => {
        control.setAttribute('aria-pressed', String(control.dataset.mode === lobbyMode));
      });
    }
    new MutationObserver(renderTables).observe(lobby, { childList: true });

    async function browse(mode) {
      if (lobbyMode !== mode) {
        lobby.scrollLeft = 0;
        renderedLobby = null;
        refreshTables.hidden = true;
      }
      lobbyMode = mode;
      $('dfc39-lobby-title').textContent = 'Mesas · ' + modes.find(item => item[0] === mode)[1];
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
        else void checkForLobbyUpdate();
      }
    }
    function catalog(mode) {
      if (window.dfcZ37UI) return window.dfcZ37UI.open(mode);
      document.querySelector('#dfc-z37-shortcuts [data-z37="' + mode + '"]')?.click();
    }
    function openMode(mode) {
      if (mode === 'points' || mode === 'tournament') void catalog(mode);
      else void browse(mode);
    }
    for (const [mode, label, emoji] of [
      ['gane', 'Por gane', '🏆'],
      ['pintintin', 'Pintintín', '💎'],
      ['points', 'Por puntos', '🎯'],
    ]) {
      const tab = button(label, () => openMode(mode));
      const icon = document.createElement('span');
      icon.textContent = emoji;
      icon.setAttribute('aria-hidden', 'true');
      tab.prepend(icon);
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
      [rightRail,'dfc-z9-open','Tarro','🫙','sapphire'],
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
      if (id === 'dfc-z9-open') access.setAttribute('aria-label','Tarro de diamantes');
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
    const known='#dominoBackBtn,#dfc-z37-back,#z37-admin-exit,[data-lab-back005],.dfc-lab-close006,.mf192-back,.mf-admin-return';
    const back=/^(?:[←⬅❮‹↩]\s*)?(?:atrás|retroceder|regresar|volver)(?:\s+(?:a|al)\s+(?:la pantalla anterior|inicio|el inicio|menú|juegos|las mesas|administrador|historial|(?:panel\s+)?bots))?$/i;
    const generatedNames=new WeakMap();
    function mark(control){
      const label=control.getAttribute('aria-label');
      const generated=label&&generatedNames.get(control)===label;
      const names=[generated?null:label,control.getAttribute('title'),control.textContent]
        .map(value=>value?.trim().replace(/\s+/g,' ')||'');
      if(!control.matches(known)&&!names.some(name=>back.test(name))){
        control.removeAttribute('data-dfc39-back');
        if(generated){generatedNames.delete(control);control.removeAttribute('aria-label');}
        return;
      }
      control.setAttribute('data-dfc39-back','');
      if(!label){
        const name=names.find(name=>back.test(name))?.replace(/^[←⬅❮‹↩]\s*/,'')||'Volver';
        generatedNames.set(control,name);
        control.setAttribute('aria-label',name);
      }
    }
    function scan(node){
      if(node.nodeType!==Node.ELEMENT_NODE)return;
      if(node.matches(controls))mark(node);
      node.querySelectorAll(controls).forEach(mark);
    }
    scan(document.body);
    new MutationObserver(records=>{
      for(const change of records){
        const target=(change.target.nodeType===Node.ELEMENT_NODE?change.target:change.target.parentElement)?.closest(controls);
        if(target)mark(target);
        if(change.type==='childList')change.addedNodes.forEach(scan);
      }
    }).observe(document.body,{subtree:true,childList:true,characterData:true,attributes:true,attributeFilter:['title','aria-label','data-lab-back005']});
  }

  const styles = document.createElement('link');
  styles.rel = 'stylesheet';
  styles.href = new URL('z39-visual.css?v=z39-notificaciones-cofres-tranques', entry?.src || location.href).href;
  styles.addEventListener('load', () => {
    const initialize=()=>{mount();unifyBackButtons();};
    if(document.readyState === 'loading')document.addEventListener('DOMContentLoaded', initialize, {once:true});
    else initialize();
  }, { once: true });
  document.head.append(styles);
})();
