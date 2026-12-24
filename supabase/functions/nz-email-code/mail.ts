// The sign-in code email and the request that sends it.
// No imports, so the same file runs under Deno (the function) and Node (the test).

export type MailConfig = { provider: string; apiKey: string; from: string };
export type Message = { subject: string; text: string; html: string };
export type HttpCall = { url: string; headers: Record<string, string>; body: string };

const SENDER_NAME = "نزاهة Nazaha";

/** Null until the provider, its key and the sender address are all set. */
export function mailConfig(env: (name: string) => string | undefined): MailConfig | null {
  const provider = (env("NZ_MAIL_PROVIDER") ?? "brevo").trim().toLowerCase();
  const apiKey = (env("NZ_MAIL_API_KEY") ?? "").trim();
  const from = (env("NZ_MAIL_FROM") ?? "").trim();
  if (!Object.hasOwn(PROVIDERS, provider) || !apiKey || !/^[^@\s<>]+@[a-z0-9.-]+\.[a-z]{2,}$/i.test(from)) return null;
  return { provider, apiKey, from };
}

/** Arabic first, then English. No links: nothing in the message can be clicked to a fake page. */
export function codeMessage(code: string, minutes: number): Message {
  if (!/^\d{6}$/.test(code)) throw new Error("code");
  const ar = [
    `رمز الدخول إلى تطبيق نزاهة: ${code}`,
    `الرمز صالح ${minutes} دقائق ويُستخدم مرة واحدة. لا تعطه لأحد.`,
    "إذا لم تطلب هذا الرمز فتجاهل الرسالة.",
  ];
  const en = [
    `Your Nazaha sign-in code: ${code}`,
    `It works once and expires in ${minutes} minutes. Do not share it.`,
    "If you did not ask for this code, ignore this message.",
  ];
  const block = (lines: string[], dir: string) =>
    `<div dir="${dir}" style="font:16px/1.7 sans-serif;margin:0 0 20px">${lines.map((l) => `<p style="margin:0">${l}</p>`).join("")}</div>`;
  return {
    subject: `${code} رمز الدخول إلى نزاهة | Nazaha sign-in code`,
    text: [...ar, "", ...en].join("\n"),
    html: `<!doctype html><html><body>${block(ar, "rtl")}${block(en, "ltr")}</body></html>`,
  };
}

const PROVIDERS: Record<string, (c: MailConfig, to: string, m: Message) => HttpCall> = {
  brevo: (c, to, m) => ({
    url: "https://api.brevo.com/v3/smtp/email",
    headers: { "api-key": c.apiKey, "Content-Type": "application/json", Accept: "application/json" },
    body: JSON.stringify({
      sender: { email: c.from, name: SENDER_NAME },
      to: [{ email: to }],
      subject: m.subject,
      textContent: m.text,
      htmlContent: m.html,
    }),
  }),
  resend: (c, to, m) => ({
    url: "https://api.resend.com/emails",
    headers: { Authorization: `Bearer ${c.apiKey}`, "Content-Type": "application/json" },
    body: JSON.stringify({ from: `${SENDER_NAME} <${c.from}>`, to: [to], subject: m.subject, text: m.text, html: m.html }),
  }),
};

/** The one place that knows a mail provider; changing provider is a new entry in PROVIDERS. */
export function mailCall(config: MailConfig, to: string, message: Message): HttpCall {
  return PROVIDERS[config.provider](config, to, message);
}

/** The student's address as the platform reports it, for the per-address limit. */
export function clientIp(header: (name: string) => string | null): string | null {
  const ip = (header("cf-connecting-ip") ?? header("x-forwarded-for")?.split(",")[0] ?? "").trim();
  return /^[0-9a-fA-F:.]{3,45}$/.test(ip) ? ip : null;
}

/** Null when the body is not a single plausible address. */
export function emailFrom(body: unknown): string | null {
  const email = (body as { email?: unknown } | null)?.email;
  if (typeof email !== "string") return null;
  const e = email.trim().toLowerCase();
  return e.length <= 254 && /^[^@\s]{1,64}@[a-z0-9.-]{3,190}$/.test(e) ? e : null;
}

const REFUSALS: Record<string, number> = { NZ_BAD_EMAIL: 400, NZ_CODE_WAIT: 429, NZ_RATE: 429, NZ_MAIL_LIMIT: 429 };

/** What the app is told when the database refuses; anything unexpected is a plain failure. */
export function refusal(message: unknown): { error: string; status: number } {
  const code = typeof message === "string" && Object.hasOwn(REFUSALS, message) ? message : "NZ_LOGIN_FAILED";
  return { error: code, status: REFUSALS[code] ?? 503 };
}
