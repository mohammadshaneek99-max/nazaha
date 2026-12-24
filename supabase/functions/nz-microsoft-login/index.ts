// Microsoft Entra ID sign-in: verifies the id_token and issues a Nazaha session.
// The database checks that the tenant is registered and the email is on the institution's domain.

import { createRemoteJWKSet, jwtVerify } from "npm:jose@5.9.6";
import { checkReplay, sha256Hex } from "./token_checks.ts";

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

  // Public id of the "Nazaha" app registration in the HU tenant.
  const clientId = Deno.env.get("NZ_MS_CLIENT_ID") ?? "aab2d0aa-31d7-461c-9c29-bc0c19f82602";
  // jose skips the audience check when it is empty.
  if (!clientId) return json({ error: "NZ_MS_NOT_CONFIGURED" }, 503);

  let body: { id_token?: string; nonce?: string; device?: Record<string, unknown>; mode?: "app" | "panel" };
  try {
    body = await req.json();
  } catch {
    return json({ error: "NZ_BAD_INPUT" }, 400);
  }
  if (!body?.id_token || typeof body.id_token !== "string" || body.id_token.length > 8192) {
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
    // The keys endpoint is shared by all tenants, so the issuer must match the token's own tenant.
    if (iss !== `https://login.microsoftonline.com/${tid}/v2.0`) throw new Error("issuer");
    name = typeof payload.name === "string" ? payload.name : null;
    // Owner tokens are bound to oid, which survives an email change.
    oid = String(payload.oid ?? "").toLowerCase();
    // preferred_username is the sign-in name; the `email` claim is user-editable and not trusted.
    email = String(payload.preferred_username ?? payload.upn ?? "").trim().toLowerCase();
    if (!email.includes("@")) throw new Error("email");
    // Old app builds send no nonce; NZ_MS_REQUIRE_NONCE=true once none of them are in use.
    const verdict = await checkReplay(payload, body.nonce, {
      now: Math.floor(Date.now() / 1000),
      requireNonce: Deno.env.get("NZ_MS_REQUIRE_NONCE") === "true",
    });
    if (verdict !== "ok") throw new Error(verdict);
  } catch {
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
  // Each token signs in once. Needs migration 042; without it sign-in is refused, not waved through.
  const once = await rpc("nz_ms_token_once", { p_hash: await sha256Hex(body.id_token) });
  if (!once.ok) return json({ error: "NZ_LOGIN_FAILED" }, 503);
  if (once.data !== true) return json({ error: "NZ_MS_TOKEN_INVALID" }, 401);

  const owner = await rpc("nz_owner_issue", { p_email: email, p_platform: platform, p_tenant: tid, p_oid: oid });
  const ownerPart = owner.ok ? owner.data : null;

  if (body.mode === "panel") {
    // Never falls through to the student sign-in, which would sign the student out on the phone.
    const admin = await rpc("nz_panel_login_external", { p_email: email, p_tenant: tid, p_device: device });
    if (admin.ok) return json(ownerPart ? { ...admin.data, ...ownerPart } : admin.data);
    if (ownerPart) return json(ownerPart);
    return json({ error: admin.err ?? "NZ_NOT_ADMIN" }, 403);
  }

  const login = await rpc("nz_login_external", { p_email: email, p_device: device, p_tenant: tid, p_name: name });
  if (!login.ok) {
    const denied = ["NZ_NOT_ENROLLED", "NZ_MS_TENANT_UNKNOWN", "NZ_STAFF_NOT_ADDED"].includes(login.err!);
    return json({ error: login.err }, denied ? 403 : 400);
  }
  return json(ownerPart ? { ...login.data, ...ownerPart } : login.data);
});
