// Replay checks for a Microsoft id_token whose signature is already verified.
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
