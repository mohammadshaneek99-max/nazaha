// Checks on the claims of a Google id_token whose signature is already verified.
// No imports, so the same file runs under Deno (the function) and Node (the test).

export const GOOGLE_ISSUERS = ["https://accounts.google.com", "accounts.google.com"];

const CLIENT_ID = /^[0-9]+-[a-z0-9]+\.apps\.googleusercontent\.com$/;
const DOMAIN = /^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$/;
const EMAIL = /^[^@\s]{1,64}@[a-z0-9.-]{3,190}$/;

/** The OAuth client ids of the app and the panel, from a comma or space separated setting. */
export function clientIds(setting: string | undefined): string[] {
  return (setting ?? "").split(/[\s,]+/).filter((id) => CLIENT_ID.test(id));
}

export type GoogleRefusal =
  | "issuer"
  | "audience"
  | "expired"
  | "personal_account"
  | "domain"
  | "email_unverified"
  | "email";

export type GoogleIdentity = { email: string; domain: string; name: string | null };

export type GoogleVerdict = { ok: true; identity: GoogleIdentity } | { ok: false; refusal: GoogleRefusal };

const refuse = (refusal: GoogleRefusal): GoogleVerdict => ({ ok: false, refusal });

/**
 * The token must be Google's, issued to one of our clients, and belong to a Workspace organisation.
 * `hd` is the organisation's domain; a personal gmail.com account has none, and only the claim can be
 * trusted for this, never the `hd` hint the client put in its request.
 */
export function checkGoogleClaims(
  claims: Record<string, unknown>,
  opts: { audiences: string[]; now: number },
): GoogleVerdict {
  if (typeof claims.iss !== "string" || !GOOGLE_ISSUERS.includes(claims.iss)) return refuse("issuer");
  if (typeof claims.aud !== "string" || !opts.audiences.includes(claims.aud)) return refuse("audience");
  // Google sets azp to the client that asked; a token minted for somebody else's app must not pass.
  if (claims.azp !== undefined && (typeof claims.azp !== "string" || !opts.audiences.includes(claims.azp))) {
    return refuse("audience");
  }
  if (typeof claims.exp !== "number" || claims.exp <= opts.now) return refuse("expired");

  if (typeof claims.hd !== "string" || claims.hd === "") return refuse("personal_account");
  const domain = claims.hd.trim().toLowerCase();
  if (domain.length > 190 || !DOMAIN.test(domain)) return refuse("domain");

  // Google sends a boolean; some of its own examples show the string.
  if (claims.email_verified !== true && claims.email_verified !== "true") return refuse("email_unverified");
  const email = typeof claims.email === "string" ? claims.email.trim().toLowerCase() : "";
  if (!EMAIL.test(email)) return refuse("email");

  const name = typeof claims.name === "string" && claims.name.trim() ? claims.name.trim() : null;
  return { ok: true, identity: { email, domain, name } };
}
