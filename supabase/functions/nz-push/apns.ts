// What a push to Apple is made of: the provider token, the request and the reading of Apple's answer.
// No imports and no network, so Node can test it; Web Crypto is a global in Deno and in Node alike.

export type ApnsConfig = { key: string; keyId: string; teamId: string };

/** One claimed row of nazaha.push_outbox, as public.nz_push_claim returns it. */
export type Push = {
  id: number;
  token: string;
  env: string;
  lang: string;
  kind: string;
  seat: string | null;
  session: string;
  exam: string | null;
  alert_id: string;
};

export type Outcome = "sent" | "gone" | "retry" | "drop";

export const TOPIC = "jo.nazaha";
// Copied by the app into Library/Sounds, where iOS looks for a notification's sound.
export const SOUND = "doctor_chime.wav";
// Apple stops trying after this long: a late ring is worse than none.
export const EXPIRES_AFTER_S = 120;
// Apple refuses a token older than an hour and a new one more often than every 20 minutes.
const TOKEN_LIFE_S = 40 * 60;

export function apnsConfig(env: (name: string) => string | undefined): ApnsConfig | null {
  const key = env("NZ_APNS_KEY")?.trim();
  const keyId = env("NZ_APNS_KEY_ID")?.trim();
  const teamId = env("NZ_APNS_TEAM_ID")?.trim();
  return key && keyId && teamId ? { key, keyId, teamId } : null;
}

export function apnsHost(env: string): string {
  return env === "sandbox" ? "api.sandbox.push.apple.com" : "api.push.apple.com";
}

function base64Url(bytes: Uint8Array): string {
  let binary = "";
  for (const b of bytes) binary += String.fromCharCode(b);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

/** The PKCS#8 bytes inside a .p8 file; a secret store may have turned its line breaks into "\n". */
export function pemBody(pem: string): Uint8Array {
  const text = pem.replace(/\\n/g, "\n").replace(/-----[A-Z ]+-----/g, "").replace(/\s+/g, "");
  return Uint8Array.from(atob(text), (c) => c.charCodeAt(0));
}

let cached: { token: string; keyId: string; issuedAt: number } | null = null;

/** The ES256 provider token Apple asks for, reused until it is 40 minutes old. */
export async function providerToken(config: ApnsConfig, nowSeconds: number): Promise<string> {
  if (cached && cached.keyId === config.keyId && nowSeconds - cached.issuedAt < TOKEN_LIFE_S && nowSeconds >= cached.issuedAt) {
    return cached.token;
  }
  const encode = (value: unknown) => base64Url(new TextEncoder().encode(JSON.stringify(value)));
  const unsigned = `${encode({ alg: "ES256", kid: config.keyId })}.${encode({ iss: config.teamId, iat: nowSeconds })}`;
  const key = await crypto.subtle.importKey(
    "pkcs8", pemBody(config.key), { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  // Web Crypto signs in the r||s form a JWT carries.
  const signature = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(unsigned));
  cached = { token: `${unsigned}.${base64Url(new Uint8Array(signature))}`, keyId: config.keyId, issuedAt: nowSeconds };
  return cached.token;
}

const titles: Record<string, Record<string, string>> = {
  ar: {
    exit_attempt: "طالب طلع من نزاهة",
    screen_opened: "طالب فتح جواله",
    not_locked: "جوال طالب ليس بوضع الامتحان",
    unexpected_shutdown: "طالب أطفأ جواله بدون إذن",
    unlocked_boot: "طالب أعاد تشغيل جواله خارج وضع الامتحان",
    offline: "انقطع الاتصال بجوال طالب",
    power_requested: "طالب يطلب إطفاء جواله",
    other: "تنبيه جديد في القاعة",
  },
  en: {
    exit_attempt: "A student left Nazaha",
    screen_opened: "A student unlocked the phone",
    not_locked: "A student's phone is not in exam mode",
    unexpected_shutdown: "A student turned the phone off without permission",
    unlocked_boot: "A student restarted the phone outside exam mode",
    offline: "A student's phone stopped reporting",
    power_requested: "A student asks to turn the phone off",
    other: "New alert in the hall",
  },
};

/** What happened and where. Never who: the text passes through Apple. */
export function alertText(push: Pick<Push, "kind" | "lang" | "seat" | "exam">): { title: string; body: string } {
  const english = push.lang === "en";
  const words = titles[english ? "en" : "ar"];
  const seat = push.seat?.trim();
  const parts = [seat ? (english ? `Seat ${seat}` : `المقعد ${seat}`) : "", push.exam?.trim() ?? ""].filter((p) => p !== "");
  return {
    title: words[push.kind] ?? words.other,
    body: parts.length > 0 ? parts.join(" · ") : english ? "Open Nazaha to see who." : "افتح نزاهة لتعرف من.",
  };
}

export function apnsRequest(push: Push, nowSeconds: number): { url: string; headers: Record<string, string>; body: string } {
  return {
    url: `https://${apnsHost(push.env)}/3/device/${push.token}`,
    headers: {
      "apns-topic": TOPIC,
      "apns-push-type": "alert",
      "apns-priority": "10",
      "apns-expiration": String(nowSeconds + EXPIRES_AFTER_S),
      // The app gives its own notification for this alert the same identifier, so one replaces the other.
      "apns-collapse-id": push.alert_id,
      "content-type": "application/json",
    },
    body: JSON.stringify({
      aps: {
        alert: alertText(push),
        sound: SOUND,
        "interruption-level": "time-sensitive",
        "thread-id": push.session,
      },
      session: push.session,
    }),
  };
}

/** What to tell the queue. `status` 0 is a request that never reached Apple. */
export function outcome(status: number, reason: string | null): Outcome {
  if (status === 200) return "sent";
  if (status === 410 || reason === "BadDeviceToken" || reason === "DeviceTokenNotForTopic" || reason === "Unregistered") return "gone";
  // 403 is our provider token; the next attempt signs a fresh one.
  if (status === 0 || status === 403 || status === 429 || status >= 500) return "retry";
  return "drop";
}

/** After a 403 the cached provider token must not be offered again. */
export function forgetProviderToken(): void {
  cached = null;
}
