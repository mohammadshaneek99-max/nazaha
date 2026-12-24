// Microsoft Entra ID sign-in for every joined university: verifies the id_token and issues a Nazaha session.
// The database finds the university from the token's tenant and checks the address is on its domain.

import { createRemoteJWKSet, jwtVerify } from "npm:jose@5.9.6";
import { checkReplay, identityFromClaims, type MicrosoftIdentity, sha256Hex, signInErrorStatus } from "./token_checks.ts";
import { discoveryUrl, lookupDomain, tenantFromDiscovery } from "./tenant_lookup.ts";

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

async function rpc(fn: string, args: unknown) {
  const url = Deno.env.get("SUPABASE_URL")!;
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const res = await fetch(`${url}/rest/v1/rpc/${fn}`, {
    method: "POST",
    headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
    body: JSON.stringify(args),
  });
  const data = await res.json().catch(() => ({}));
  const err = res.ok ? null : (typeof data?.message === "string" && data.message.startsWith("NZ_") ? data.message : "NZ_LOGIN_FAILED");
  return { ok: res.ok, data, err };
}

// For the owner's "add a university" form. The owner session is checked first, so the function
// is not an open relay to Microsoft; the database also refuses shared domains such as edu.jo.
async function tenantLookup(ownerToken: unknown, typedDomain: unknown) {
  const domain = lookupDomain(typedDomain);
  if (typeof ownerToken !== "string" || !ownerToken || ownerToken.length > 200) return json({ error: "NZ_FORBIDDEN" }, 403);
  const check = await rpc("nz_owner_check_domain", { p_token: ownerToken, p_domain: domain ?? "" });
  if (!check.ok) return check.err === "NZ_FORBIDDEN" ? json({ error: "NZ_FORBIDDEN" }, 403) : json({ error: "NZ_MS_LOOKUP_FAILED" }, 502);
  if (!domain || check.data?.valid !== true) return json({ error: "NZ_BAD_INPUT" }, 400);

  let res: Response;
  try {
    res = await fetch(discoveryUrl(domain), { redirect: "error", signal: AbortSignal.timeout(8000) });
  } catch {
    return json({ error: "NZ_MS_LOOKUP_FAILED" }, 502);
  }
  // Microsoft answers 400 for a domain that is not on Microsoft 365.
  if (res.status === 400 || res.status === 404) return json({ error: "NZ_MS_DOMAIN_NOT_FOUND" }, 404);
  const tenant = res.ok ? tenantFromDiscovery(await res.json().catch(() => null)) : null;
  if (!tenant) return json({ error: "NZ_MS_LOOKUP_FAILED" }, 502);
  return json({ domain, tenant_id: tenant, taken_by: check.data.taken_by ?? null, listed: check.data.listed ?? null });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "NZ_METHOD" }, 405);

  // Public id of the multi-tenant "Nazaha" app registration.
  const clientId = Deno.env.get("NZ_MS_CLIENT_ID") ?? "aab2d0aa-31d7-461c-9c29-bc0c19f82602";
  // jose skips the audience check when it is empty.
  if (!clientId) return json({ error: "NZ_MS_NOT_CONFIGURED" }, 503);

  let body: {
    id_token?: string; nonce?: string; device?: Record<string, unknown>; mode?: "app" | "panel" | "tenant_lookup";
    owner_token?: string; domain?: string;
  };
  try {
    body = await req.json();
  } catch {
    return json({ error: "NZ_BAD_INPUT" }, 400);
  }
  if (body?.mode === "tenant_lookup") return await tenantLookup(body.owner_token, body.domain);
  if (!body?.id_token || typeof body.id_token !== "string" || body.id_token.length > 8192) {
    return json({ error: "NZ_BAD_INPUT" }, 400);
  }

  let who: MicrosoftIdentity;
  try {
    const { payload } = await jwtVerify(body.id_token, JWKS, {
      audience: clientId,
      clockTolerance: 60,
    });
    const identity = identityFromClaims(payload);
    if (!identity) throw new Error("identity");
    who = identity;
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
  // Each token signs in once. Needs migration 042; without it sign-in is refused, not waved through.
  const once = await rpc("nz_ms_token_once", { p_hash: await sha256Hex(body.id_token) });
  if (!once.ok) return json({ error: "NZ_LOGIN_FAILED" }, 503);
  if (once.data !== true) return json({ error: "NZ_MS_TOKEN_INVALID" }, 401);

  const owner = await rpc("nz_owner_issue", { p_email: who.email, p_platform: platform, p_tenant: who.tid, p_oid: who.oid });
  const ownerPart = owner.ok ? owner.data : null;

  if (body.mode === "panel") {
    // Never falls through to the student sign-in, which would sign the student out on the phone.
    const admin = await rpc("nz_panel_login_external", { p_email: who.email, p_tenant: who.tid, p_device: device });
    if (admin.ok) return json(ownerPart ? { ...admin.data, ...ownerPart } : admin.data);
    if (ownerPart) return json(ownerPart);
    return json({ error: admin.err ?? "NZ_NOT_ADMIN" }, 403);
  }

  const login = await rpc("nz_login_external", { p_email: who.email, p_device: device, p_tenant: who.tid, p_name: who.name });
  if (!login.ok) return json({ error: login.err }, signInErrorStatus(login.err!));
  return json(ownerPart ? { ...login.data, ...ownerPart } : login.data);
});
