// Review-only. Request bodies and tokens are never logged.
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const installationProof = /^[0-9A-Za-z_-]{43}$/;
const tokenChars = /^[A-Za-z0-9_:-]+$/;
const jwtPart = /^[A-Za-z0-9_-]+$/;
const MAX_BODY = 8192;

function userJwtClaims(jwt) {
  const parts = jwt.split(".");
  if (parts.length !== 3 || parts.some(part => !jwtPart.test(part))) return null;
  try {
    const claims = JSON.parse(atob(parts[1].replace(/_/g, "/").replace(/-/g, "+")));
    return claims && typeof claims.sub === "string" && uuid.test(claims.sub) &&
      typeof claims.session_id === "string" && uuid.test(claims.session_id) ? claims : null;
  } catch { return null; }
}

async function jsonBounded(request) {
  if (!request.body) throw new Error("empty");
  const reader = request.body.getReader();
  const decoder = new TextDecoder("utf-8", { fatal: true });
  let output = "", size = 0;
  try {
    while (true) {
      const {value, done} = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > MAX_BODY) { await reader.cancel(); throw new Error("size"); }
      output += decoder.decode(value, {stream:true});
    }
    return JSON.parse(output+decoder.decode());
  } finally { reader.releaseLock(); }
}

export function createDeviceHandler({enabled, allowedOrigins, authenticate, bind}) {
  return async (request) => {
    const origin = request.headers.get("origin");
    const headers = {
      "content-type":"application/json;charset=utf-8", "cache-control":"no-store", "vary":"Origin",
      "access-control-allow-methods":"POST, OPTIONS",
      "access-control-allow-headers":"authorization, apikey, content-type, x-client-info",
    };
    const reply = (status, body) => new Response(body ? JSON.stringify(body) : null, {status,headers});
    if (origin && !allowedOrigins.has(origin)) return reply(403, {ok:false});
    if (origin) headers["access-control-allow-origin"] = origin;
    if (request.method === "OPTIONS") return reply(204);
    if (request.method !== "POST") return reply(405, {ok:false});
    if (!enabled) return reply(503, {ok:false});
    const jwt = /^Bearer ([^\s]{1,8192})$/i.exec(request.headers.get("authorization") ?? "")?.[1];
    const claims = jwt ? userJwtClaims(jwt) : null;
    if (!claims) return reply(401, {ok:false});
    if (!/^application\/json(?:\s*;|$)/i.test(request.headers.get("content-type") ?? "")) {
      return reply(415, {ok:false});
    }

    let input;
    try { input = await jsonBounded(request); } catch { return reply(400, {ok:false}); }
    if (!input || typeof input !== "object" || Array.isArray(input)) return reply(400, {ok:false});
    const {action,installation_id,installation_secret,binding_id,generation,registration_token} = input;
    const revoke = action === "unregister";
    const permitted = ["action","installation_id","installation_secret","binding_id","generation"];
    if (!revoke) permitted.push("registration_token");
    if ((!revoke && action !== "register") || Object.keys(input).some(k => !permitted.includes(k)) ||
        typeof installation_id !== "string" || !uuid.test(installation_id) ||
        typeof binding_id !== "string" || !uuid.test(binding_id) ||
        typeof installation_secret !== "string" || !installationProof.test(installation_secret) ||
        !Number.isSafeInteger(generation) || generation < 1 ||
        (!revoke && (typeof registration_token !== "string" || registration_token.length < 24 ||
                     registration_token.length > 4096 || !tokenChars.test(registration_token)))) {
      return reply(400, {ok:false});
    }
    try {
      // Locally decoded claims are only used after the exact JWT is validated
      // by GoTrue and the returned auth identity matches its subject.
      const user = await authenticate(jwt);
      if (user?.id !== claims.sub || user.is_anonymous === true) return reply(401, {ok:false});
      const ok = await bind({
        p_user: user.id,
        p_session: claims.session_id,
        p_installation: installation_id,
        p_proof: installation_secret,
        p_binding: binding_id,
        p_generation: generation,
        p_token: revoke ? null : registration_token,
        p_revoke: revoke,
      });
      return ok === true ? reply(200, {ok:true}) : reply(409, {ok:false});
    } catch { return reply(503, {ok:false}); }
  };
}

const keyFormat = /^(?:(?:flash|prize):[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}|daily:\d{4}-\d{2}-\d{2}|transfer:[1-9]\d{0,18})$/;
/** For trusted sender only; call only after service-only targets preflight. */
export function canonicalFcmData(owner, key) {
  return typeof owner === "string" && uuid.test(owner) &&
    typeof key === "string" && keyFormat.test(key) ? {v:"1",kind:"reward",owner,key} : null;
}
