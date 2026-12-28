
/*
=========================================================
 DOMINÓ FLASH COIN
 ARCHIVO: sw.js
 VERSIÓN: 0.12Z.30
 SISTEMA: SERVICE WORKER

 OBJETIVOS:
 - Evitar servir archivos antiguos desde Cache Storage.
 - No bloquear actualizaciones de GitHub.
 - No interferir con Supabase.
 - No interrumpir partidas activas.
 - Mantener separado el actualizador nativo Android.

 IMPORTANTE:
 Este archivo NO instala actualizaciones APK ni OTA.
 Esa función corresponde a native-bridge.js.
=========================================================
*/

'use strict';

const DFC_SW_REVISION = '0.12Z.41-r31-fluidez-general';
const DFC_OFFLINE_CACHE='dfc-offline-practice-z40-4';
const DFC_OFFLINE_URL=new URL('offline.html',self.registration.scope).href;
const DFC_OFFLINE_ART=new URL('images2/mesa-azul-marino-dorada.webp',self.registration.scope).href;

// Solicita los recursos de interfaz actualizados aunque el HTML mantenga su versión.
const DFC_WEB_REVALIDATE = new Set(['script.js', 'chain-fix.js', 'tournament-identity.js', 'table-pots.js', 'z37-ui.js', 'z37-admin.js', 'z39-visual.js', 'z39-visual.css', 'cup-vip.js', 'domino-table-styles.css', 'domino-table-styles.js', 'domino-table-chat.js'].map(path=>new URL(path,self.registration.scope).pathname));
self.addEventListener('fetch', event=>{
  const request=event.request;
  const url=new URL(request.url);
  if(request.method==='GET'&&url.origin===self.location.origin&&DFC_WEB_REVALIDATE.has(url.pathname)){
    event.respondWith(fetch(request,{cache:'reload'}));return;
  }
  // Never cache Supabase, account data, authenticated APIs or OTA manifests.
  const scope=new URL(self.registration.scope),home=new URL('index.html',scope);
  if(request.method!=='GET'||url.origin!==scope.origin)return;
  if(request.mode==='navigate'&&url.pathname===new URL(DFC_OFFLINE_URL).pathname){event.respondWith(Response.redirect(home.href));return;}
  if(url.href===DFC_OFFLINE_ART){
    event.respondWith((async()=>{try{return await fetch(request);}catch(error){const cached=await caches.match(DFC_OFFLINE_ART,{cacheName:DFC_OFFLINE_CACHE});if(cached)return cached;throw error;}})());
  }
});

const DFC_OLD_CACHE_PREFIXES = [
  'dfc-',
  'domino-flash-coin-',
  'domino_flash_coin-'
];

/*
=========================================================
 1. INSTALACIÓN
=========================================================
*/

self.addEventListener('install', (event) => {

  console.info(
    '[DOMINÓ FLASH COIN SW] Instalando:',
    DFC_SW_REVISION
  );

  event.waitUntil((async()=>{await caches.delete(DFC_OFFLINE_CACHE);
    await self.skipWaiting();
  })());

});

/*
=========================================================
 2. ACTIVACIÓN
=========================================================
*/

self.addEventListener('activate', (event) => {

  event.waitUntil((async () => {

    try {

      const cacheNames = await caches.keys();

      const oldCaches = cacheNames.filter((name) => {

        return name!==DFC_OFFLINE_CACHE && DFC_OLD_CACHE_PREFIXES.some(
          (prefix) => name.startsWith(prefix)
        );

      });

      await Promise.all(
        oldCaches.map(async (name) => {

          try {

            await caches.delete(name);

            console.info(
              '[DOMINÓ FLASH COIN SW] Caché anterior eliminada:',
              name
            );

          } catch (error) {

            console.warn(
              '[DOMINÓ FLASH COIN SW] Error limpiando caché:',
              String(error?.message || error)
            );

          }

        })
      );

    } catch (error) {

      console.warn(
        '[DOMINÓ FLASH COIN SW] No se pudo revisar Cache Storage:',
        String(error?.message || error)
      );

    }

    await self.clients.claim();

    console.info(
      '[DOMINÓ FLASH COIN SW] Activo:',
      DFC_SW_REVISION
    );

  })());

});

/*
=========================================================
 3. PETICIONES DE RED
=========================================================

 Solo los scripts de interfaz usan una petición directa a la red.
 El HTML, Supabase y los paquetes Android mantienen su flujo habitual.

=========================================================
*/

/*
=========================================================
 4. SEGURIDAD DE LAS PARTIDAS
=========================================================

 Este Service Worker no:
 - Modifica mesas.
 - Modifica turnos.
 - Ejecuta movimientos.
 - Descuenta diamantes.
 - Cambia saldos Flash Coin.
 - Cierra sesiones.
 - Reinicia partidas.
 - Fuerza una recarga de páginas abiertas.

=========================================================
*/

/*
=========================================================
 5. CONTROL DE VERSIONES
=========================================================

 Versión de mantenimiento: 0.12Z.30

 La versión Android instalada se comprueba desde
 native-bridge.js mediante CapacitorUpdater.current().

 El manifiesto publicado determina si existe una
 nueva actualización autorizada.

 Este Service Worker no altera ese mecanismo.

=========================================================
*/

console.info(
  '[DOMINÓ FLASH COIN] Service Worker preparado:',
  DFC_SW_REVISION
);

/*
=========================================================
 FIN DEL ARCHIVO sw.js
 DOMINÓ FLASH COIN 0.12Z.30
=========================================================
*/

// Las notificaciones de recompensa son informativas: no acreditan en el SW.
const DFC_NOTICE_ICON = new URL('icons/icon-192.png',self.registration.scope).href;
const DFC_NOTICE_ART = Object.freeze({
 flash:'images2/z39/paquete-flash-coin-c.webp',
 prize:'images2/z39/paquete-diamantes-d.webp',
 daily:'images2/z39/paquete-diamantes-d.webp',
 copa:'icons/notice-copa.png',
 countdown:'icons/notice-orbita.png'
});
function dfcNoticeStyle(key){
 const type=String(key).split(':')[0],art=DFC_NOTICE_ART[type];
 return {icon:DFC_NOTICE_ICON,...(art?{image:new URL(art,self.registration.scope).href}:{})};
}
function dfcRewardRoute(data) {
  const key=String(data?.key||''), owner=String(data?.owner||'');
  if(!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(owner))return null;
  if(!/^(flash|prize|copa|countdown):[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(key)&&!/^daily:\d{4}-\d{2}-\d{2}$/.test(key)&&!/^transfer:\d+$/.test(key))return null;
  return {key,owner};
}
self.addEventListener('push',event=>{
  let payload;
  try{payload=event.data?.json();}catch(_){return;}
  const route=dfcRewardRoute(payload);
  if(!route)return;
  if(route.key.startsWith('countdown:')){
    const c=payload.countdown;
    const start=Date.parse(c?.starts_at),expires=Date.parse(c?.expires_at);
    if(!Number.isFinite(start)||!Number.isFinite(expires)||Date.now()>=expires)return;
    const minutes=Math.max(0,Math.ceil((start-Date.now())/60000));
    const name=String(c.name||'Torneo').slice(0,160);
    const body=minutes===0?'El torneo comienza ahora.':minutes===1?'Falta 1 minuto para iniciar.':'Faltan '+minutes+' minutos para iniciar.';
    event.waitUntil(self.registration.showNotification('🏆 '+name,{...dfcNoticeStyle(route.key),body:body+' Toca para ver el torneo.',tag:'dfc-reward:'+route.owner+':'+route.key,data:route,renotify:false}));
    return;
  }
  // Evitar mostrar valores no verificados en la pantalla bloqueada.
  const title=route.key.startsWith('transfer:')?'Flash Coin recibido':route.key.startsWith('copa:')?'Puntos de Copa del torneo':(route.key.startsWith('prize:')||route.key.startsWith('daily:'))?'Tienes un cofre de diamantes':route.key.startsWith('flash:')?'Tienes un cofre Flash Coin':'Tienes una recompensa';
  event.waitUntil(self.registration.showNotification('DOMINÓ FLASH COIN',{
    ...dfcNoticeStyle(route.key),body:title+'. Toca para ver el importe.',tag:'dfc-reward:'+route.owner+':'+route.key,
    data:route,renotify:false
  }));
});
self.addEventListener('notificationclick',event=>{
  const route=dfcRewardRoute(event.notification.data);
  if(!route)return;
  // El clic no equivale a canjear. El servidor validará cuando el usuario confirme.
  // Mantener el aviso hasta acreditar, si el sistema operativo lo permite.
  event.waitUntil((async()=>{
    const scope=new URL(self.registration.scope);
    const target=new URL('index.html',scope);
    target.searchParams.set('dfc_reward',route.key);
    target.searchParams.set('dfc_owner',route.owner);
    const windows=await self.clients.matchAll({type:'window',includeUncontrolled:true});
    const client=windows.find(c=>{const url=new URL(c.url);return url.origin===scope.origin&&(url.pathname===scope.pathname||url.pathname===target.pathname);});
    if(client){
      client.postMessage({type:'DFC_OPEN_REWARD',...route});
      await client.focus();
    }else await self.clients.openWindow(target.href);
  })());
});
