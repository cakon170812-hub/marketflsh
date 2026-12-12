// SUPABASE EDGE FUNCTION: maiket-bot-provision (Domino Flash Coin 0.01)
// Guarda ESTE contenido en supabase/functions/maiket-bot-provision/index.ts
// Despliega desde Supabase Edge Functions o CLI. NO subir la clave secreta a GitHub.
// Acceso: usuario autenticado + comprobación de rol LIDER en base.
// Este servicio crea cuentas de Auth de forma automática y las asocia al ID de mesa.

import { createClient } from 'npm:@supabase/supabase-js@2';

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Content-Type': 'application/json',
};
const json = (obj: unknown, status = 200) =>
  new Response(JSON.stringify(obj), { status, headers: cors });
const url = Deno.env.get('SUPABASE_URL') || '';
const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || '';
const publishableKey = Deno.env.get('SUPABASE_ANON_KEY') || Deno.env.get('SUPABASE_PUBLISHABLE_KEY') || '';
if (!url || !serviceKey || !publishableKey) {
  console.warn('Faltan variables de Supabase para aprovisionar bots');
}
// No crear un cliente de Auth con una URL o clave vacía durante el arranque.
const admin = (url && serviceKey) ? createClient(url, serviceKey, {
  auth: { persistSession: false, autoRefreshToken: false },
}) : null;
function db() {
  if (!admin) throw new Error('Faltan credenciales del servidor.');
  return admin;
}

function freshPassword(): string {
  const bytes = crypto.getRandomValues(new Uint8Array(24));
  return Array.from(bytes, b => b.toString(16).padStart(2, '0')).join('') + 'aA!7';
}

async function findExisting(email: string) {
  // Solo se revisa la lista ADMINISTRATIVA dentro de esta Edge Function.
  for (let page = 1; page <= 30; page++) {
    const { data, error } = await db().auth.admin.listUsers({ page, perPage: 1000 });
    if (error) throw error;
    const found = data.users.find(u => u.email?.toLowerCase() === email);
    if (found) return found;
    if (data.users.length < 1000) break;
  }
  return null;
}

async function ensureBot(tableId: number, slot: number) {
  const { data: mapped, error: mappedError } = await db()
    .from('rf_domino_bot_instances_v18')
    .select('user_id')
    .eq('table_id', tableId)
    .eq('slot', slot)
    .maybeSingle();
  if (mappedError) throw mappedError;
  if (mapped?.user_id) return { slot, existing: true };

  // Direccion estable: si una solicitud falla a mitad, el reintento puede recuperarla.
  const email = `mf-bot-t${tableId}-s${slot}@example.com`;
  let user = await findExisting(email);
  let justCreated = false;
  const password = freshPassword(); // 52 caracteres; menor al límite de Auth.
  if (!user) {
    const { data, error } = await db().auth.admin.createUser({
      email,
      password,
      email_confirm: true,
      user_metadata: { first_name: `Robot ${slot}`, last_name: '', mf_bot: true },
      // Marcarlo como automatico AL CREARLO: un reintento no debe confundirlo con humano.
      app_metadata: { mf_bot: true },
    });
    if (error) {
      // Si dos solicitudes simultaneas intentaron el mismo correo, recuperar
      // solamente una cuenta YA marcada como robot, nunca una cuenta humana.
      if (/already|registered|exists|duplicate/i.test(error.message || '')) {
        user = await findExisting(email);
      }
      if (!user) throw error;
    } else {
      user = data.user;
      justCreated = true;
    }
  }
  if (!user) throw new Error('Auth no devolvió la cuenta automática.');
  if (user.app_metadata?.mf_bot !== true) {
    // Solo la cuenta ACABADA de crear puede remediar una marca faltante.
    if (!justCreated) throw new Error('El correo reservado pertenece a una cuenta no verificada como robot.');
    const { data, error } = await db().auth.admin.updateUserById(user.id, {
      app_metadata: { ...(user.app_metadata || {}), mf_bot: true },
    });
    if (error) throw error;
    user = data.user;
  }

  // Si ya existe el perfil, no es necesario iniciar sesion ni cambiar contraseña.
  const { data: profile, error: profileError } = await db().from('rf_profiles')
    .select('id').eq('id', user.id).maybeSingle();
  if (profileError) throw profileError;
  if (!profile) {
    // Cuenta creada en un intento anterior: ponerle una clave aleatoria temporal
    // sin exponerla, para asegurar que pueda completar su perfil.
    if (!justCreated) {
      const { error } = await db().auth.admin.updateUserById(user.id, { password });
      if (error) throw error;
    }
    const sessionClient = createClient(url, publishableKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { error: loginError } = await sessionClient.auth.signInWithPassword({ email, password });
    if (loginError) throw new Error('No se pudo iniciar sesión interna del robot: ' + loginError.message);
    try {
      const { error } = await sessionClient.rpc('rf_ensure_my_profile');
      if (error) throw error;
    } finally {
      await sessionClient.auth.signOut().catch(() => {});
    }
  }
  // Los movimientos del bono y el vínculo del robot ocurren en SQL con control de permisos.
  const { data: bound, error: bindError } = await db().rpc('rf_domino_bot_bind_auto_v19', {
    p_table_id: tableId, p_slot: slot, p_user_id: user.id,
  });
  if (bindError) throw bindError;
  if (!bound?.ok) throw new Error('SQL no confirmó la vinculación del robot.');
  return { slot, public_id: bound.public_id, created: justCreated, existing: !justCreated };
}

Deno.serve(async req => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ error: 'Método no permitido' }, 405);
  if (!url || !serviceKey || !publishableKey) return json({ error: 'Faltan variables seguras del servidor' }, 503);
  try {
    const jwt = req.headers.get('Authorization')?.replace(/^Bearer\s+/i, '') || '';
    if (!jwt) return json({ error: 'Inicia sesión como Administrador Líder' }, 401);
    const { data: auth, error: authError } = await db().auth.getUser(jwt);
    if (authError || !auth.user) return json({ error: 'Sesión inválida' }, 401);
    const { data: profile, error: roleError } = await db().from('rf_profiles')
      .select('role').eq('id', auth.user.id).single();
    if (roleError || profile?.role !== 'leader') return json({ error: 'Acceso exclusivo del Administrador Líder' }, 403);
    const body = await req.json().catch(() => ({}));
    const tableId = Number(body.table_id);
    const count = Number(body.count);
    if (!Number.isSafeInteger(tableId) || tableId < 1 || !Number.isInteger(count) || count < 0 || count > 4)
      return json({ error: 'ID de mesa o cantidad inválida' }, 400);
    const { data: table, error: tableError } = await db().from('rf_domino_tables')
      .select('id').eq('id', tableId).maybeSingle();
    if (tableError || !table) return json({ error: 'No se encontró la mesa' }, 404);
    // Comprobar SQL 0.01, acceso espectador y solicitudes de privacidad antes de crear cuentas.
    const { data: check, error: checkError } = await db().rpc('dfc_bot_provision_check_v111');
    if (checkError || check?.ok !== true || check?.version !== '0.01') {
      // La función SQL puede EXISTIR y fallar por rol/permisos.
      // No afirmar erróneamente que falta instalarla.
      console.error('Aprovisionamiento: fallo de verificación SQL', {
        code: checkError?.code || 'CHECK_FAILED',
        message: checkError?.message || 'La verificación no devolvió ok=true',
        details: checkError?.details || null,
      });
      return json({
        error: 'Supabase no autorizó la verificación de robots. Revisa la función SQL y los registros.',
        code: checkError?.code || 'CHECK_FAILED',
      }, 503);
    }
    const ready: Array<{ slot: number; public_id?: string; created?: boolean; existing?: boolean }> = [];
    for (let slot = 1; slot <= count; slot++) {
      try { ready.push(await ensureBot(tableId, slot)); }
      catch (cause) {
        console.error('Aprovisionamiento robot', { table_id: tableId, slot, cause });
        // Sin emails, contraseñas ni tokens en la respuesta publica.
        return json({
          error: `No se completó Robot ${slot}. La configuración de la mesa NO se aplicó. Revisa Logs de maiket-bot-provision.`,
          slot, completed: ready.length,
          partial: ready.length > 0,
        }, 500);
      }
    }
    return json({ ok: true, version: '0.01', table_id: tableId, requested: count, accounts: ready });
  } catch (e) {
    // No retornamos emails/passwords ni datos internos de cuentas al cliente.
    console.error('maiket-bot-provision', e);
    return json({ error: 'Error inesperado del servidor de robots. Consulta Edge Functions → Logs para identificarlo.' }, 500);
  }
});
