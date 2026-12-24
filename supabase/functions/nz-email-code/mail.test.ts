// node --experimental-strip-types --test supabase/functions/nz-email-code/mail.test.ts
import { test } from "node:test";
import assert from "node:assert/strict";
import { clientIp, codeMessage, emailFrom, mailCall, mailConfig, refusal } from "./mail.ts";

const env = (values: Record<string, string>) => (name: string) => values[name];
const headers = (values: Record<string, string>) => (name: string) => values[name] ?? null;
const full = { NZ_MAIL_API_KEY: "k", NZ_MAIL_FROM: "no-reply@nazaha.unimate.my" };

test("the message carries the code, the app name and both languages", () => {
  const m = codeMessage("048213", 10);
  for (const part of [m.subject, m.text, m.html]) {
    assert.ok(part.includes("048213"));
    assert.ok(part.includes("نزاهة"));
    assert.ok(part.includes("Nazaha"));
  }
  assert.ok(m.text.includes("10 دقائق"));
  assert.ok(m.text.includes("10 minutes"));
  assert.ok(m.text.indexOf("نزاهة") < m.text.indexOf("Your Nazaha"));
});

test("the message has no link of any kind", () => {
  const m = codeMessage("123456", 10);
  for (const part of [m.subject, m.text, m.html]) {
    assert.doesNotMatch(part, /https?:|www\.|href|<a[\s>]|<img|<script/i);
  }
});

test("only six digits are ever mailed", () => {
  for (const bad of ["12345", "1234567", "12345a", "", "<b>123456</b>", "١٢٣٤٥٦"]) {
    assert.throws(() => codeMessage(bad, 10));
  }
});

test("nothing is sent until the key and the sender are set", () => {
  assert.equal(mailConfig(env({})), null);
  assert.equal(mailConfig(env({ NZ_MAIL_API_KEY: "k" })), null);
  assert.equal(mailConfig(env({ NZ_MAIL_FROM: full.NZ_MAIL_FROM })), null);
  assert.equal(mailConfig(env({ ...full, NZ_MAIL_FROM: "Nazaha <a@b.co>" })), null);
  assert.equal(mailConfig(env({ ...full, NZ_MAIL_PROVIDER: "pigeon" })), null);
  assert.equal(mailConfig(env({ ...full, NZ_MAIL_PROVIDER: "constructor" })), null);
  assert.deepEqual(mailConfig(env(full)), { provider: "brevo", apiKey: "k", from: full.NZ_MAIL_FROM });
  assert.equal(mailConfig(env({ ...full, NZ_MAIL_PROVIDER: " Resend " }))?.provider, "resend");
});

test("Brevo request", () => {
  const call = mailCall(mailConfig(env(full))!, "20210001@uni.edu.jo", codeMessage("123456", 10));
  assert.equal(call.url, "https://api.brevo.com/v3/smtp/email");
  assert.equal(call.headers["api-key"], "k");
  const body = JSON.parse(call.body);
  assert.deepEqual(body.to, [{ email: "20210001@uni.edu.jo" }]);
  assert.equal(body.sender.email, full.NZ_MAIL_FROM);
  assert.ok(body.textContent.includes("123456") && body.htmlContent.includes("123456") && body.subject.includes("123456"));
});

test("Resend request", () => {
  const call = mailCall(mailConfig(env({ ...full, NZ_MAIL_PROVIDER: "resend" }))!, "a@uni.edu.sa", codeMessage("654321", 10));
  assert.equal(call.url, "https://api.resend.com/emails");
  assert.equal(call.headers.Authorization, "Bearer k");
  const body = JSON.parse(call.body);
  assert.deepEqual(body.to, ["a@uni.edu.sa"]);
  assert.ok(body.from.endsWith(`<${full.NZ_MAIL_FROM}>`));
  assert.ok(body.text.includes("654321") && body.html.includes("654321"));
});

test("the key never appears in the request body", () => {
  for (const provider of ["brevo", "resend"]) {
    const config = mailConfig(env({ ...full, NZ_MAIL_API_KEY: "secret-key-value", NZ_MAIL_PROVIDER: provider }))!;
    assert.ok(!mailCall(config, "a@uni.edu.sa", codeMessage("654321", 10)).body.includes("secret-key-value"));
  }
});

test("the student's address comes from the platform headers", () => {
  assert.equal(clientIp(headers({ "cf-connecting-ip": "203.0.113.7", "x-forwarded-for": "198.51.100.1" })), "203.0.113.7");
  assert.equal(clientIp(headers({ "x-forwarded-for": " 198.51.100.1 , 10.0.0.1" })), "198.51.100.1");
  assert.equal(clientIp(headers({ "x-forwarded-for": "2001:db8::1" })), "2001:db8::1");
  assert.equal(clientIp(headers({})), null);
  assert.equal(clientIp(headers({ "x-forwarded-for": "'; drop table x --" })), null);
});

test("the body must hold one plausible address", () => {
  assert.equal(emailFrom({ email: " 20210001@Uni.EDU.jo " }), "20210001@uni.edu.jo");
  for (const bad of [null, "a@b.co", {}, { email: 5 }, { email: "a b@uni.edu" }, { email: "no-at.uni.edu" },
    { email: "a@b" }, { email: "a@uni.edu,b@uni.edu" }, { email: `${"a".repeat(65)}@uni.edu` }, { email: ["a@uni.edu"] }]) {
    assert.equal(emailFrom(bad), null);
  }
});

test("database refusals reach the app by name; anything else is a plain failure", () => {
  assert.deepEqual(refusal("NZ_CODE_WAIT"), { error: "NZ_CODE_WAIT", status: 429 });
  assert.deepEqual(refusal("NZ_RATE"), { error: "NZ_RATE", status: 429 });
  assert.deepEqual(refusal("NZ_MAIL_LIMIT"), { error: "NZ_MAIL_LIMIT", status: 429 });
  assert.deepEqual(refusal("NZ_BAD_EMAIL"), { error: "NZ_BAD_EMAIL", status: 400 });
  for (const other of ["permission denied for function", "NZ_NOT_ENROLLED", "toString", undefined, 7]) {
    assert.deepEqual(refusal(other), { error: "NZ_LOGIN_FAILED", status: 503 });
  }
});
