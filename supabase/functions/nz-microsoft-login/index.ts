// Microsoft Entra ID sign-in.
// Verifies the id_token signature against Microsoft's keys, then issues a Nazaha session.
//
// Environment:
//   NZ_MS_CLIENT_ID   Entra application (client) id; public, not a secret
// Tenants are registered per institution (institutions.ms_tenant_ids); tokens from any other tenant
// are rejected and the email must match the institution domain. Students auto-enrol when ms_auto_enroll is on.
//   SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY   provided by the platform

import { createRemoteJWKSet, jwtVerify } from "npm:jose@5.9.6";

const JWKS = createRemoteJWKSet(
  new URL("https://login.microsoftonline.com/common/discovery/v2.0/keys"),
);

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "NZ_METHOD" }, 405);

  // The "Nazaha" registration in the HU tenant; overridable through the environment.
  const clientId = Deno.env.get("NZ_MS_CLIENT_ID") ?? "aab2d0aa-31d7-461c-9c29-bc0c19f82602";
  if (!clientId) return json({ error: "NZ_MS_NOT_CONFIGURED" }, 503);

  // mode: "app" (default) or "panel" (web institution/owner console)
  let body: { id_token?: string; device?: Record<string, unknown>; mode?: string };
  try {
    body = await req.json();
  } catch {
    return json({ error: "NZ_BAD_INPUT" }, 400);
  }
  if (!body.id_token || typeof body.id_token !== "string" || body.id_token.length > 8192) {
    return json({ error: "NZ_BAD_INPUT" }, 400);
  }

  let email: string;
  let tid: string;
  let name: string | null;
  let oid: string;
  try {
    const { payload } = await jwtVerify(body.id_token, JWKS, {
      audience: clientId,
      clockTolerance: 60,
    });
    tid = String(payload.tid ?? "").toLowerCase();
    const iss = String(payload.iss ?? "");
    if (!/^[0-9a-f-]{36}$/.test(tid)) throw new Error("tenant");
    // Issuer must match the token's own tenant; the database then checks the tenant is registered.
    if (iss !== `https://login.microsoftonline.com/${tid}/v2.0`) throw new Error("issuer");
    name = typeof payload.name === "string" ? payload.name : null;
    // oid is immutable even if the email changes; owner tokens are bound to it.
    oid = String(payload.oid ?? "").toLowerCase();
    // preferred_username is the sign-in name; the `email` claim is user-editable and not trusted.
    email = String(payload.preferred_username ?? payload.upn ?? "").trim().toLowerCase();
    if (!email.includes("@")) throw new Error("email");
  } catch (_e) {
    return json({ error: "NZ_MS_TOKEN_INVALID" }, 401);
  }

  const device = body.device && typeof body.device === "object" ? body.device : {};
  const platform = typeof device.platform === "string" ? device.platform : "web";
  const url = Deno.env.get("SUPABASE_URL")!;
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const rpc = async (fn: string, args: unknown) => {
    const res = await fetch(`${url}/rest/v1/rpc/${fn}`, {
      method: "POST",
      headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
      body: JSON.stringify(args),
    });
    const data = await res.json().catch(() => ({}));
    const err = res.ok ? null : (typeof data?.message === "string" && data.message.startsWith("NZ_") ? data.message : "NZ_LOGIN_FAILED");
    return { ok: res.ok, data, err };
  };
  // Owner token is independent of any student session.
  const owner = await rpc("nz_owner_issue", { p_email: email, p_platform: platform, p_tenant: tid, p_oid: oid });
  const ownerPart = owner.ok ? owner.data : null;

  if (body.mode === "panel") {
    // Web panel never signs in students (that would sign them out on their phone).
    const admin = await rpc("nz_panel_login_external", { p_email: email, p_tenant: tid, p_device: device });
    if (admin.ok) return json(ownerPart ? { ...admin.data, ...ownerPart } : admin.data);
    if (ownerPart) return json(ownerPart);
    return json({ error: admin.err ?? "NZ_NOT_ADMIN" }, 403);
  }

  const login = await rpc("nz_login_external", { p_email: email, p_device: device, p_tenant: tid, p_name: name });
  if (!login.ok) {
    const msg = login.err!;
    return json({ error: msg }, msg === "NZ_NOT_ENROLLED" || msg === "NZ_MS_TENANT_UNKNOWN" || msg === "NZ_STAFF_NOT_ADDED" ? 403 : 400);
  }
  return json(ownerPart ? { ...login.data, ...ownerPart } : login.data);
});
