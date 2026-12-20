// Review-only. No credentials are hard-coded and no sender is enabled here.
import { createDeviceHandler } from "./handler.mjs";

const endpoint = Deno.env.get("SUPABASE_URL");
const publishable = Deno.env.get("DFC_SUPABASE_PUBLISHABLE_KEY") || Deno.env.get("SUPABASE_ANON_KEY");
const serverKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
const allowedOrigins = new Set((Deno.env.get("DFC_NATIVE_PUSH_ALLOWED_ORIGINS") ?? "")
  .split(",").map(v=>v.trim()).filter(Boolean));
const enabled = Deno.env.get("DFC_NATIVE_PUSH_ENABLED") === "true" &&
  Boolean(endpoint && publishable && serverKey && allowedOrigins.size);
const fetchJson = async (url: string, options: RequestInit) => {
  const response = await fetch(url, {...options,signal:AbortSignal.timeout(5000)});
  if (response.status === 401 || response.status === 403) return null;
  if (!response.ok) throw new Error("unavailable");
  return response.json();
};

Deno.serve(createDeviceHandler({
  enabled,
  allowedOrigins,
  authenticate: (jwt: string) => fetchJson(new URL("/auth/v1/user",endpoint).href, {
    headers: {apikey:publishable!,authorization:"Bearer "+jwt},
  }),
  bind: (payload: object) => fetchJson(new URL("/rest/v1/rpc/dfc_native_push_bind",endpoint).href, {
    method:"POST",
    headers:{apikey:serverKey!,authorization:"Bearer "+serverKey,"content-type":"application/json"},
    body:JSON.stringify(payload),
  }),
}));
