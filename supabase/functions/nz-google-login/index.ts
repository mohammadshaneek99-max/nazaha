// Google Workspace sign-in: verifies the id_token and issues a Nazaha session.
// The database checks that the Workspace domain is a joined university's and the address is on its domains.

import { createRemoteJWKSet, jwtVerify } from "npm:jose@5.9.6";
import { checkReplay, sha256Hex } from "../nz-microsoft-login/token_checks.ts";
import { cors, json, serviceRpc } from "../_shared/service.ts";
import { checkGoogleClaims, clientIds, GOOGLE_ISSUERS, type GoogleIdentity } from "./google_claims.ts";

const JWKS = createRemoteJWKSet(new URL("https://www.googleapis.com/oauth2/v3/certs"));

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "NZ_METHOD" }, 405);

  // The iOS, Android and panel clients each have their own id; jose skips the audience check when the list is empty.
  const audiences = clientIds(Deno.env.get("NZ_GOOGLE_CLIENT_IDS"));
  if (audiences.length === 0) return json({ error: "NZ_GOOGLE_NOT_CONFIGURED" }, 503);

  let body: { id_token?: string; nonce?: string; device?: Record<string, unknown>; mode?: "app" | "panel" };
  try {
    body = await req.json();
  } catch {
    return json({ error: "NZ_BAD_INPUT" }, 400);
  }
  if (!body?.id_token || typeof body.id_token !== "string" || body.id_token.length > 8192) {
    return json({ error: "NZ_BAD_INPUT" }, 400);
  }

  let who: GoogleIdentity;
  try {
    const { payload } = await jwtVerify(body.id_token, JWKS, {
      issuer: GOOGLE_ISSUERS,
      audience: audiences,
      algorithms: ["RS256"],
      clockTolerance: 60,
    });
    const now = Math.floor(Date.now() / 1000);
    const verdict = checkGoogleClaims(payload, { audiences, now });
    if (!verdict.ok) {
      if (verdict.refusal === "personal_account") return json({ error: "NZ_GOOGLE_PERSONAL_ACCOUNT" }, 403);
      throw new Error(verdict.refusal);
    }
    const replay = await checkReplay(payload, body.nonce, { now, requireNonce: true });
    if (replay !== "ok") throw new Error(replay);
    who = verdict.identity;
  } catch {
    return json({ error: "NZ_GOOGLE_TOKEN_INVALID" }, 401);
  }

  // Each token signs in once; if the check cannot run, sign-in is refused, not waved through.
  const once = await serviceRpc("nz_id_token_once", { p_hash: await sha256Hex(body.id_token) });
  if (!once.ok) return json({ error: "NZ_LOGIN_FAILED" }, 503);
  if (once.data !== true) return json({ error: "NZ_GOOGLE_TOKEN_INVALID" }, 401);

  const device = body.device && typeof body.device === "object" ? body.device : {};
  const login = body.mode === "panel"
    // Never falls through to the student sign-in, which would sign the student out on the phone.
    ? await serviceRpc("nz_panel_login_google", { p_email: who.email, p_domain: who.domain, p_device: device })
    : await serviceRpc("nz_login_google", { p_email: who.email, p_domain: who.domain, p_device: device, p_name: who.name });
  if (!login.ok) {
    const denied = ["NZ_NOT_ENROLLED", "NZ_UNIVERSITY_NOT_JOINED", "NZ_STAFF_NOT_ADDED", "NZ_NOT_ADMIN"].includes(login.err!);
    return json({ error: login.err }, denied ? 403 : 400);
  }
  return json(login.data);
});
