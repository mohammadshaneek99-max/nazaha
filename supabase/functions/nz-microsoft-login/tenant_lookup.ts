// Finds a university's Microsoft tenant from its mail domain, using Microsoft's public OpenID
// configuration. No imports, so the same file runs under Deno (the function) and Node (the test).

const DOMAIN = /^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$/;
const ISSUER = /^https:\/\/login\.microsoftonline\.com\/([0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12})\/v2\.0$/;

/** The domain as it goes into the URL, or null. Nothing but a plain host name is ever sent on. */
export function lookupDomain(input: unknown): string | null {
  if (typeof input !== "string") return null;
  const domain = input.trim().toLowerCase();
  return domain.length <= 190 && DOMAIN.test(domain) ? domain : null;
}

export function discoveryUrl(domain: string): string {
  return `https://login.microsoftonline.com/${domain}/v2.0/.well-known/openid-configuration`;
}

/** The tenant id in a discovery document, or null when the document names no single tenant. */
export function tenantFromDiscovery(doc: unknown): string | null {
  const issuer = doc && typeof doc === "object" ? (doc as Record<string, unknown>).issuer : null;
  const match = typeof issuer === "string" ? ISSUER.exec(issuer) : null;
  return match ? match[1] : null;
}
