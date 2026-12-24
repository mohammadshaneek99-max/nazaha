// node --experimental-strip-types --test supabase/functions/nz-microsoft-login/token_checks.test.ts
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  checkReplay, identityFromClaims, MAX_TOKEN_AGE_SECONDS, nonceClaimFor, PERSONAL_TENANT, sha256Hex, signInErrorStatus,
} from "./token_checks.ts";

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

const tid = "5cb6ce2a-2f85-4834-8578-a9a8caac5d6f";
const other = "bbbbbbbb-4444-4444-8444-bbbbbbbbbbbb";
const claims = {
  tid, iss: `https://login.microsoftonline.com/${tid}/v2.0`, oid: "44444444-1111-4111-8111-444444444444",
  preferred_username: " 2620387@STD.hu.edu.jo ", name: "Student", email: "someone@else.example",
};

test("the identity comes from tid, oid and the sign-in name, for any tenant", () => {
  assert.deepEqual(identityFromClaims(claims), { tid, oid: claims.oid, email: "2620387@std.hu.edu.jo", name: "Student" });
  const second = { ...claims, tid: other.toUpperCase(), iss: `https://login.microsoftonline.com/${other}/v2.0`, name: 5 };
  assert.deepEqual(identityFromClaims(second), { tid: other, oid: claims.oid, email: "2620387@std.hu.edu.jo", name: null });
  assert.equal(identityFromClaims({ ...claims, preferred_username: undefined, upn: "a@hu.edu.jo" })?.email, "a@hu.edu.jo");
});

test("a token issued by one tenant cannot name another", () => {
  assert.equal(identityFromClaims({ ...claims, tid: other }), null);
  assert.equal(identityFromClaims({ ...claims, iss: "https://login.microsoftonline.com/organizations/v2.0" }), null);
  assert.equal(identityFromClaims({ ...claims, iss: `https://sts.windows.net/${tid}/` }), null);
  assert.equal(identityFromClaims({ ...claims, iss: undefined }), null);
});

test("personal Microsoft accounts are refused", () => {
  const personal = { ...claims, tid: PERSONAL_TENANT, iss: `https://login.microsoftonline.com/${PERSONAL_TENANT}/v2.0` };
  assert.equal(identityFromClaims(personal), null);
});

test("a token without a usable tenant or sign-in name is refused", () => {
  assert.equal(identityFromClaims({ ...claims, tid: undefined }), null);
  assert.equal(identityFromClaims({ ...claims, tid: "../common" }), null);
  assert.equal(identityFromClaims({ ...claims, oid: "not-an-id" })?.oid, "");
  assert.equal(identityFromClaims({ ...claims, preferred_username: "no-at-sign" }), null);
  assert.equal(identityFromClaims({ ...claims, preferred_username: undefined }), null);
});

test("a refusal by the database is 403, anything else 400", () => {
  for (const code of ["NZ_NOT_ENROLLED", "NZ_UNIVERSITY_NOT_JOINED", "NZ_STAFF_NOT_ADDED"]) assert.equal(signInErrorStatus(code), 403);
  assert.equal(signInErrorStatus("NZ_LOGIN_FAILED"), 400);
});
