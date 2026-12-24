// node --experimental-strip-types --test supabase/functions/nz-google-login/google_claims.test.ts
import { test } from "node:test";
import assert from "node:assert/strict";
import { checkGoogleClaims, clientIds } from "./google_claims.ts";
import { checkReplay, nonceClaimFor } from "../nz-microsoft-login/token_checks.ts";

const now = 1_800_000_000;
const ios = "1234567890-abcdefghij0123456789.apps.googleusercontent.com";
const android = "1234567890-zyxwvutsrq9876543210.apps.googleusercontent.com";
const opts = { audiences: [ios, android], now };
const good = {
  iss: "https://accounts.google.com",
  aud: ios,
  azp: ios,
  exp: now + 3000,
  iat: now - 5,
  hd: "uni.edu.sa",
  email: "441234567@std.uni.edu.sa",
  email_verified: true,
  name: "  Student Name ",
};

const refusal = (claims: Record<string, unknown>) => {
  const v = checkGoogleClaims(claims, opts);
  return v.ok ? "ok" : v.refusal;
};

test("client ids are read from a comma or space separated setting", () => {
  assert.deepEqual(clientIds(`${ios}, ${android}`), [ios, android]);
  assert.deepEqual(clientIds(`${ios}\n${android}`), [ios, android]);
  assert.deepEqual(clientIds(`${ios},not-a-client-id,`), [ios]);
  assert.deepEqual(clientIds(undefined), []);
  assert.deepEqual(clientIds(""), []);
});

test("a Workspace account of one of our clients is accepted", () => {
  const v = checkGoogleClaims(good, opts);
  assert.deepEqual(v, {
    ok: true,
    identity: { email: "441234567@std.uni.edu.sa", domain: "uni.edu.sa", name: "Student Name" },
  });
  assert.equal(refusal({ ...good, iss: "accounts.google.com", aud: android, azp: android }), "ok");
});

test("address and domain are lowercased, a missing name is null", () => {
  const v = checkGoogleClaims({ ...good, hd: "Uni.EDU.sa", email: " A.B@Uni.edu.SA ", name: undefined }, opts);
  assert.deepEqual(v, { ok: true, identity: { email: "a.b@uni.edu.sa", domain: "uni.edu.sa", name: null } });
});

test("another issuer is refused", () => {
  assert.equal(refusal({ ...good, iss: "https://accounts.google.com.evil.example" }), "issuer");
  assert.equal(refusal({ ...good, iss: "https://login.microsoftonline.com/x/v2.0" }), "issuer");
  assert.equal(refusal({ ...good, iss: undefined }), "issuer");
});

test("a token issued to another app is refused", () => {
  const other = "999-other.apps.googleusercontent.com";
  assert.equal(refusal({ ...good, aud: other }), "audience");
  assert.equal(refusal({ ...good, aud: [ios] }), "audience");
  assert.equal(refusal({ ...good, aud: undefined }), "audience");
  assert.equal(refusal({ ...good, azp: other }), "audience");
  assert.equal(checkGoogleClaims(good, { audiences: [], now }).ok, false);
});

test("an expired or undated token is refused", () => {
  assert.equal(refusal({ ...good, exp: now }), "expired");
  assert.equal(refusal({ ...good, exp: undefined }), "expired");
  assert.equal(refusal({ ...good, exp: String(now + 100) }), "expired");
});

test("a personal Google account has no hd and is refused", () => {
  assert.equal(refusal({ ...good, hd: undefined, email: "someone@gmail.com" }), "personal_account");
  assert.equal(refusal({ ...good, hd: "" }), "personal_account");
  assert.equal(refusal({ ...good, hd: 5 }), "personal_account");
});

test("an hd that is not a domain is refused", () => {
  assert.equal(refusal({ ...good, hd: "*" }), "domain");
  assert.equal(refusal({ ...good, hd: "localhost" }), "domain");
  assert.equal(refusal({ ...good, hd: "uni.edu.sa' or 1=1" }), "domain");
});

test("an unverified address is refused", () => {
  assert.equal(refusal({ ...good, email_verified: false }), "email_unverified");
  assert.equal(refusal({ ...good, email_verified: undefined }), "email_unverified");
  assert.equal(refusal({ ...good, email_verified: "false" }), "email_unverified");
  assert.equal(refusal({ ...good, email_verified: "true" }), "ok");
});

test("a missing or malformed address is refused", () => {
  assert.equal(refusal({ ...good, email: undefined }), "email");
  assert.equal(refusal({ ...good, email: "no-at-sign" }), "email");
  assert.equal(refusal({ ...good, email: "a b@uni.edu.sa" }), "email");
});

test("Google sign-in always needs the nonce secret, and a copied token fails without it", async () => {
  const secret = "s".repeat(43);
  const claims = { iat: now - 5, nonce: await nonceClaimFor(secret) };
  const strict = { now, requireNonce: true };
  assert.equal(await checkReplay(claims, secret, strict), "ok");
  assert.equal(await checkReplay(claims, undefined, strict), "nonce_mismatch");
  assert.equal(await checkReplay(claims, "x".repeat(43), strict), "nonce_mismatch");
  assert.equal(await checkReplay({ iat: now - 5 }, undefined, strict), "nonce_missing");
  assert.equal(await checkReplay({ iat: now - 5 }, secret, strict), "nonce_mismatch");
  assert.equal(await checkReplay({ ...claims, iat: now - 601 }, secret, strict), "stale");
});
