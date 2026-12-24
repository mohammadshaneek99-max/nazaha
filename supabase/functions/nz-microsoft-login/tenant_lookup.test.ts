// node --experimental-strip-types --test supabase/functions/nz-microsoft-login/tenant_lookup.test.ts
import { test } from "node:test";
import assert from "node:assert/strict";
import { discoveryUrl, lookupDomain, tenantFromDiscovery } from "./tenant_lookup.ts";

const tenant = "5cb6ce2a-2f85-4834-8578-a9a8caac5d6f";

test("a typed domain is trimmed and lowercased", () => {
  assert.equal(lookupDomain("  HU.edu.jo "), "hu.edu.jo");
  assert.equal(discoveryUrl("hu.edu.jo"), "https://login.microsoftonline.com/hu.edu.jo/v2.0/.well-known/openid-configuration");
});

test("anything that could change the request path or host is refused", () => {
  for (const bad of ["", "hu", "hu.edu.jo/../common", "hu.edu.jo?x=1", "hu.edu.jo#x", "a@hu.edu.jo", "hu .edu.jo",
    "hu.edu.jo:443", "-hu.edu.jo", "hu..edu.jo", "جامعة.jo", "a".repeat(200) + ".jo", null, 5, {}]) {
    assert.equal(lookupDomain(bad), null, String(bad));
  }
});

test("the tenant is read from the issuer", () => {
  assert.equal(tenantFromDiscovery({ issuer: `https://login.microsoftonline.com/${tenant}/v2.0` }), tenant);
});

test("a document without one concrete tenant gives nothing", () => {
  for (const doc of [null, "text", {}, { issuer: 5 },
    { issuer: "https://login.microsoftonline.com/{tenantid}/v2.0" },
    { issuer: `https://login.microsoftonline.com/${tenant}/v2.0/extra` },
    { issuer: `https://evil.example/${tenant}/v2.0` },
    { issuer: `https://sts.windows.net/${tenant}/` }]) {
    assert.equal(tenantFromDiscovery(doc), null, JSON.stringify(doc));
  }
});
