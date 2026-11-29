
 // DOMINÓ FLASH COIN — Supabase Edge Function: dfc-promote-android-web
 // Compatible con HTML Premium 0.12Z.28: action preview | publish
 // No modifica saldos, partidas ni HTML.
 // Despacha un flujo de GitHub previamente revisado.

 const OWNER = 'cakon170812-hub';
 const REPO = 'marketflsh';
 const WORKFLOW = 'dfc-android-approved.yml';
 const GH_API = `https://api.github.com/repos/${OWNER}/${REPO}`;
 const VALID_VERSION = /^0\.12Z\.(\d{1,4})$/;
 const VALID_SHA = /^[a-f0-9]{40}$/;

 const cors = {
   'Access-Control-Allow-Origin': '*',
   'Access-Control-Allow-Headers':
     'authorization, x-client-info, apikey, content-type',
   'Access-Control-Allow-Methods': 'POST, OPTIONS',
 };

 const json = (
   status: number,
   data: Record<string, unknown>
 ) => new Response(JSON.stringify(data), {
   status,
   headers: {
     ...cors,
     'Content-Type': 'application/json; charset=utf-8',
     'Cache-Control': 'no-store',
   },
 });

 function requireEnv(name: string): string {
   const value = Deno.env.get(name);
   if (!value) {
     throw new Error(`Falta variable de entorno ${name}`);
   }
   return value;
 }

 async function github(
   path: string,
   token: string,
   init: RequestInit = {}
 ): Promise<Response> {
   return await fetch(`${GH_API}${path}`, {
     ...init,
     headers: {
       Accept: 'application/vnd.github+json',
       Authorization: `Bearer ${token}`,
       'X-GitHub-Api-Version': '2022-11-28',
       ...(init.headers || {}),
     },
     signal: AbortSignal.timeout(15000),
   });
 }

 async function readJson(r: Response): Promise<any> {
   if (!r.ok) {
     throw new Error(`GitHub HTTP ${r.status}`);
   }
   return await r.json();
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

 async function getHead(token: string) {
   const r = await github('/commits/main', token);
   const commit = await readJson(r);
   const sha = String(commit.sha || '');

   if (!VALID_SHA.test(sha)) {
     throw new Error('SHA de GitHub inválido');
   }

   return {
     sha,
     short: sha.slice(0, 8),
     subject: String(
       commit.commit?.message || ''
     ).split('\n')[0].slice(0, 180),
   };
 }

 async function getPublished(
   token: string
 ): Promise<string> {
   const r = await github(
     '/contents/android-approved/manifest.json?ref=main',
     token
   );

   const info = await readJson(r);

   if (
     info.encoding !== 'base64' ||
     typeof info.content !== 'string'
   ) {
     throw new Error('Manifiesto no disponible');
   }

   const decoded = atob(
     info.content.replace(/\s/g, '')
   );

   const data = JSON.parse(decoded);

   if (!VALID_VERSION.test(data.version || '')) {
     throw new Error('Versión publicada inválida');
   }

   return String(data.version);
 }

 async function rawAtSha(
   token: string,
   sha: string,
   path: string
 ): Promise<string> {
   // GitHub Contents API omite contenido
   // en archivos superiores a 1 MB.
   const r = await fetch(
     `https://raw.githubusercontent.com/${
       OWNER
     }/${REPO}/${sha}/${path}`,
     {
       headers: {
         Authorization: `Bearer ${token}`,
       },
       signal: AbortSignal.timeout(20000),
     }
   );

   if (!r.ok) {
     throw new Error(
       `No se pudo leer ${path} en GitHub (HTTP ${r.status})`
     );
   }

   return await r.text();
 }

 async function verifyGitHubPayload(
   token: string,
   sha: string,
   version: string
 ) {
   const html = await rawAtSha(
     token,
     sha,
     'index.html'
   );

   // Z36 es un paquete OTA con interfaz base Z32; no cambia el binario APK.
   const htmlExpected = version === '0.12Z.36' ? '0.12Z.32' : version;
   const versionMarker = new RegExp(
     `<meta\\s+content=["']${
       htmlExpected.replaceAll('.', '\\.')
     }["']\\s+name=["']application-version["']`
   );

   if (!versionMarker.test(html)) {
     throw Object.assign(
       new Error(
         `GitHub main no contiene HTML base aprobado (${htmlExpected}) para ${version}`
       ),
       { status: 409 }
     );
   }

   if (!html.includes('native-bridge.js')) {
     throw Object.assign(
       new Error('HTML no enlaza el puente Android'),
       { status: 409 }
     );
   }

   const bridge = await rawAtSha(
     token,
     sha,
     'native-bridge.js'
   );

   if (
     !bridge.includes('CapacitorUpdater') ||
     !bridge.includes('dfcOTAUserButton')
   ) {
     throw Object.assign(
       new Error('Puente Android sin actualizador'),
       { status: 409 }
     );
   }
 }

 Deno.serve(async (req) => {
   if (req.method === 'OPTIONS') {
     return new Response(null, {
       status: 204,
       headers: cors,
     });
   }

   if (req.method !== 'POST') {
     return json(405, {
       ok: false,
       error: 'Método no permitido',
     });
   }

   try {
     await authorizeLeader(req);

     const body = await req.json().catch(
       () => ({})
     );

     const action = String(
       body?.action || ''
     );

     if (
       action !== 'preview' &&
       action !== 'publish'
     ) {
       return json(400, {
         ok: false,
         error: 'Acción inválida',
       });
     }

     // ==================================================
     // CORRECCIÓN DE CONEXIÓN SUPABASE / GITHUB
     //
     // ANTES:
     // requireEnv('GITHUB_DISPATCH_TOKEN')
     //
     // AHORA:
     // Usa el secreto existente en Supabase.
     // ==================================================

     const token = requireEnv(
       'DFC_GITHUB_ACTIONS_TOKEN'
     );

     const head = await getHead(token);

     // Revisar versión web: no publica ni actualiza.
     if (action === 'preview') {
       return json(200, {
         ok: true,
         ...head,
       });
     }

     const version = String(
       body?.version || ''
     ).trim();

     const sha = String(
       body?.sha || ''
     ).trim();

     const m = VALID_VERSION.exec(version);

     if (!m) {
       return json(400, {
         ok: false,
         error: 'Versión inválida',
       });
     }

     if (
       !VALID_SHA.test(sha) ||
       sha !== head.sha
     ) {
       return json(409, {
         ok: false,
         error:
           'La revisión de GitHub cambió. Pulsa Revisar versión web nuevamente.',
       });
     }

     const published = await getPublished(token);
     const old = VALID_VERSION.exec(published);

     if (
       !old ||
       Number(m[1]) <= Number(old[1])
     ) {
       return json(409, {
         ok: false,
         error:
           `La versión debe ser posterior a ${published}`,
       });
     }

     await verifyGitHubPayload(
       token,
       sha,
       version
     );

     // GitHub 204 indica aceptación de la solicitud.
     // No significa que ya esté publicada.
     const r = await github(
       `/actions/workflows/${WORKFLOW}/dispatches`,
       token,
       {
         method: 'POST',
         headers: {
           'Content-Type': 'application/json',
         },
         body: JSON.stringify({
           ref: 'main',
           inputs: {
             version,
             sha,
           },
         }),
       }
     );

     if (r.status !== 204) {
       throw new Error(
         `GitHub rechazó el despacho (HTTP ${r.status})`
       );
     }

     return json(200, {
       ok: true,
       status: 'en_proceso',
       version,
       sha,
       message:
         'Solicitud aceptada por GitHub. Pendiente de compilación y publicación del manifiesto.',
       actions_url:
         `https://github.com/${OWNER}/${REPO}/actions/workflows/${WORKFLOW}`,
     });

   } catch (e) {
     const err = e as Error & {
       status?: number
     };

     const status =
       err.status &&
       [400, 401, 403, 405, 409].includes(
         err.status
       )
         ? err.status
         : 500;

     console.error(
       '[dfc-promote-android-web]',
       status,
       err.message
     );

     return json(status, {
       ok: false,
       error:
         status === 500
           ? 'Error del servidor. Revisa Edge Function Logs y configuración de Secrets.'
           : err.message,
     });
   }
 });

