// node --experimental-strip-types --test supabase/functions/nz-push/apns.test.ts
import assert from "node:assert/strict";
import { test } from "node:test";
import {
  alertText, apnsConfig, apnsHost, apnsRequest, forgetProviderToken, outcome, pemBody, providerToken, type Push,
} from "./apns.ts";

const push: Push = {
  id: 7,
  token: "ab".repeat(32),
  env: "production",
  lang: "ar",
  kind: "exit_attempt",
  seat: "A1",
  session: "0b6f6a34-52f8-4b61-9d0f-2f6f0c8f3a11",
  exam: "فيزياء 101",
  alert_id: "5d41402abc4b2a76b9719d911017c592",
};

/** A key made for this run only, in the PEM form Apple's .p8 file has. */
async function throwawayKey(): Promise<{ pem: string; publicKey: CryptoKey }> {
  const pair = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"]);
  const der = Buffer.from(await crypto.subtle.exportKey("pkcs8", pair.privateKey)).toString("base64");
  const lines = der.match(/.{1,64}/g)!.join("\n");
  return { pem: `-----BEGIN PRIVATE KEY-----\n${lines}\n-----END PRIVATE KEY-----`, publicKey: pair.publicKey };
}

const decode = (part: string) => JSON.parse(Buffer.from(part, "base64url").toString("utf8"));

test("the function is off until all three Apple settings exist", () => {
  const env = (values: Record<string, string>) => (name: string) => values[name];
  assert.equal(apnsConfig(env({})), null);
  assert.equal(apnsConfig(env({ NZ_APNS_KEY: "k", NZ_APNS_KEY_ID: "ABC" })), null);
  assert.deepEqual(apnsConfig(env({ NZ_APNS_KEY: " k ", NZ_APNS_KEY_ID: "ABC", NZ_APNS_TEAM_ID: "TEAM" })),
    { key: "k", keyId: "ABC", teamId: "TEAM" });
});

test("the provider token is an ES256 JWT Apple can verify, and is reused while fresh", async () => {
  forgetProviderToken();
  const { pem, publicKey } = await throwawayKey();
  const config = { key: pem, keyId: "KEY1234567", teamId: "TEAM123456" };
  const token = await providerToken(config, 1_800_000_000);
  const [header, claims, signature] = token.split(".");
  assert.deepEqual(decode(header), { alg: "ES256", kid: "KEY1234567" });
  assert.deepEqual(decode(claims), { iss: "TEAM123456", iat: 1_800_000_000 });
  assert.equal(Buffer.from(signature, "base64url").length, 64);
  assert.equal(await crypto.subtle.verify({ name: "ECDSA", hash: "SHA-256" }, publicKey,
    Buffer.from(signature, "base64url"), Buffer.from(`${header}.${claims}`)), true);

  assert.equal(await providerToken(config, 1_800_000_000 + 39 * 60), token);
  assert.notEqual(await providerToken(config, 1_800_000_000 + 41 * 60), token);
  forgetProviderToken();
});

test("a key stored with escaped line breaks is read the same", async () => {
  const { pem } = await throwawayKey();
  assert.deepEqual(pemBody(pem.replace(/\n/g, "\\n")), pemBody(pem));
});

test("the host follows the token's environment", () => {
  assert.equal(apnsHost("sandbox"), "api.sandbox.push.apple.com");
  assert.equal(apnsHost("production"), "api.push.apple.com");
});

test("the request rings as a time-sensitive alert that replaces its repeat and expires in two minutes", () => {
  const request = apnsRequest(push, 1_800_000_000);
  assert.equal(request.url, `https://api.push.apple.com/3/device/${push.token}`);
  assert.equal(request.headers["apns-topic"], "jo.nazaha");
  assert.equal(request.headers["apns-push-type"], "alert");
  assert.equal(request.headers["apns-priority"], "10");
  assert.equal(request.headers["apns-collapse-id"], push.alert_id);
  assert.equal(request.headers["apns-expiration"], String(1_800_000_120));
  assert.deepEqual(JSON.parse(request.body), {
    aps: {
      alert: { title: "طالب طلع من نزاهة", body: "المقعد A1 · فيزياء 101" },
      sound: "doctor_chime.wav",
      "interruption-level": "time-sensitive",
      "thread-id": push.session,
    },
    session: push.session,
  });
  assert.ok(Buffer.byteLength(request.body) < 4096);
});

test("the text follows the proctor's language and never needs a seat or an exam name", () => {
  assert.deepEqual(alertText({ kind: "screen_opened", lang: "en", seat: "B4", exam: "Physics 101" }),
    { title: "A student unlocked the phone", body: "Seat B4 · Physics 101" });
  assert.deepEqual(alertText({ kind: "not_locked", lang: "ar", seat: null, exam: "فيزياء" }),
    { title: "جوال طالب ليس بوضع الامتحان", body: "فيزياء" });
  assert.deepEqual(alertText({ kind: "something_new", lang: "en", seat: " ", exam: null }),
    { title: "New alert in the hall", body: "Open Nazaha to see who." });
  assert.equal(alertText({ kind: "something_new", lang: "ar", seat: null, exam: null }).body, "افتح نزاهة لتعرف من.");
});

test("Apple's answer decides what the queue does with the push", () => {
  assert.equal(outcome(200, null), "sent");
  assert.equal(outcome(410, "Unregistered"), "gone");
  assert.equal(outcome(400, "BadDeviceToken"), "gone");
  assert.equal(outcome(400, "DeviceTokenNotForTopic"), "gone");
  assert.equal(outcome(403, "ExpiredProviderToken"), "retry");
  assert.equal(outcome(429, "TooManyRequests"), "retry");
  assert.equal(outcome(503, null), "retry");
  assert.equal(outcome(0, null), "retry");
  assert.equal(outcome(400, "PayloadTooLarge"), "drop");
});
