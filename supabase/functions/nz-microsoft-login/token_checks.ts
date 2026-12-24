// Checks on a Microsoft id_token whose signature and audience are already verified.
// No imports, so the same file runs under Deno (the function) and Node (the test).

export const MAX_TOKEN_AGE_SECONDS = 600;

export async function sha256Hex(text: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, "0")).join("");
}

function base64Url(bytes: Uint8Array): string {
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

/** What the client puts in the authorize request for the secret it keeps: base64url(SHA-256(secret)). */
export async function nonceClaimFor(secret: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(secret));
  return base64Url(new Uint8Array(digest));
}

export type ReplayVerdict = "ok" | "stale" | "nonce_missing" | "nonce_mismatch";

/**
 * The token must be fresh, and when it carries a nonce the caller must hold the secret behind it.
 * A token copied from a log or a proxy shows the nonce claim but not the secret.
 */
export async function checkReplay(
  claims: { iat?: unknown; nonce?: unknown },
  sentNonce: unknown,
  opts: { now: number; requireNonce: boolean },
): Promise<ReplayVerdict> {
  const iat = typeof claims.iat === "number" ? claims.iat : NaN;
  if (!Number.isFinite(iat) || opts.now - iat > MAX_TOKEN_AGE_SECONDS) return "stale";

  const claim = typeof claims.nonce === "string" && claims.nonce ? claims.nonce : null;
  const secret = typeof sentNonce === "string" && sentNonce ? sentNonce : null;
  if (!claim && !secret) return opts.requireNonce ? "nonce_missing" : "ok";
  if (!claim || !secret) return "nonce_mismatch";
  if (secret.length < 32 || secret.length > 200) return "nonce_mismatch";
  return (await nonceClaimFor(secret)) === claim ? "ok" : "nonce_mismatch";
}

/** Microsoft's tenant for personal accounts. Anyone can create one, so it is never a university. */
export const PERSONAL_TENANT = "9188040d-6c67-4c5b-b112-36a304b66dad";

const UUID = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/;

export type MicrosoftIdentity = { tid: string; oid: string; email: string; name: string | null };

/**
 * Who the token is about, or null when it cannot be trusted for sign-in.
 * The signing keys are shared by every tenant, so the issuer must be the token's own tenant:
 * otherwise any tenant could mint a token that names another university in `tid`.
 */
export function identityFromClaims(claims: Record<string, unknown>): MicrosoftIdentity | null {
  const tid = String(claims.tid ?? "").toLowerCase();
  if (!UUID.test(tid) || tid === PERSONAL_TENANT) return null;
  if (claims.iss !== `https://login.microsoftonline.com/${tid}/v2.0`) return null;
  // Owner sessions are bound to oid, which survives an email change; the database refuses an owner without one.
  const oid = String(claims.oid ?? "").toLowerCase();
  // preferred_username is the sign-in name; the `email` claim is user-editable and not trusted.
  const email = String(claims.preferred_username ?? claims.upn ?? "").trim().toLowerCase();
  if (!/^[^@\s]+@[a-z0-9.-]+$/.test(email)) return null;
  return { tid, oid: UUID.test(oid) ? oid : "", email, name: typeof claims.name === "string" ? claims.name : null };
}

const REFUSED = ["NZ_NOT_ENROLLED", "NZ_UNIVERSITY_NOT_JOINED", "NZ_STAFF_NOT_ADDED"];

/** 403 when the database knowingly refused the account, 400 for anything else it raised. */
export function signInErrorStatus(code: string): number {
  return REFUSED.includes(code) ? 403 : 400;
}
