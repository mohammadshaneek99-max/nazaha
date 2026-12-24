// node --experimental-strip-types --test supabase/functions/nz-microsoft-login/token_checks.test.ts
import { test } from "node:test";
import assert from "node:assert/strict";
import { checkReplay, MAX_TOKEN_AGE_SECONDS, nonceClaimFor, sha256Hex } from "./token_checks.ts";

const now = 1_800_000_000;
const secret = "s".repeat(43);
const fresh = { iat: now - 5 };

test("hash matches a known vector", async () => {
  assert.equal(await sha256Hex("abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
  assert.equal(await nonceClaimFor("abc"), "ungWv48Bz-pBQUDeXa4iI7ADYaOWF3qctBD_YfIAFa0");
});

test("old app builds without a nonce still sign in until the nonce is required", async () => {
  assert.equal(await checkReplay(fresh, undefined, { now, requireNonce: false }), "ok");
  assert.equal(await checkReplay(fresh, undefined, { now, requireNonce: true }), "nonce_missing");
});

test("a token with the right secret is accepted", async () => {
  const claims = { ...fresh, nonce: await nonceClaimFor(secret) };
  assert.equal(await checkReplay(claims, secret, { now, requireNonce: true }), "ok");
});

test("a copied token is refused without its secret", async () => {
  const claims = { ...fresh, nonce: await nonceClaimFor(secret) };
  assert.equal(await checkReplay(claims, undefined, { now, requireNonce: false }), "nonce_mismatch");
  assert.equal(await checkReplay(claims, claims.nonce, { now, requireNonce: false }), "nonce_mismatch");
  assert.equal(await checkReplay(claims, "x".repeat(43), { now, requireNonce: false }), "nonce_mismatch");
});

test("a secret sent with a token that has no nonce is refused", async () => {
  assert.equal(await checkReplay(fresh, secret, { now, requireNonce: false }), "nonce_mismatch");
});

test("short secrets are refused", async () => {
  const claims = { ...fresh, nonce: await nonceClaimFor("short") };
  assert.equal(await checkReplay(claims, "short", { now, requireNonce: false }), "nonce_mismatch");
});

test("old or undated tokens are refused", async () => {
  assert.equal(await checkReplay({ iat: now - MAX_TOKEN_AGE_SECONDS - 1 }, undefined, { now, requireNonce: false }), "stale");
  assert.equal(await checkReplay({ iat: now - MAX_TOKEN_AGE_SECONDS }, undefined, { now, requireNonce: false }), "ok");
  assert.equal(await checkReplay({}, undefined, { now, requireNonce: false }), "stale");
  assert.equal(await checkReplay({ iat: "1" }, undefined, { now, requireNonce: false }), "stale");
});
