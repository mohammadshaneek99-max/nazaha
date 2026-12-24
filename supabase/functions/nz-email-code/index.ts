// Sign-in by emailed code, step one: asks the database for a code and mails it.
// The reply is the same whether or not the address has an account; the app then calls
// nz_email_code_verify with the code the student typed.

import { clientIp, codeMessage, emailFrom, mailCall, mailConfig, refusal } from "./mail.ts";

declare const EdgeRuntime: { waitUntil(task: Promise<unknown>): void } | undefined;

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "NZ_METHOD" }, 405);

  const config = mailConfig((name) => Deno.env.get(name));
  if (!config) return json({ error: "NZ_MAIL_NOT_CONFIGURED" }, 503);

  const email = emailFrom(await req.json().catch(() => null));
  if (!email) return json({ error: "NZ_BAD_EMAIL" }, 400);

  const url = Deno.env.get("SUPABASE_URL")!;
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const res = await fetch(`${url}/rest/v1/rpc/nz_email_code_request`, {
    method: "POST",
    headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
    body: JSON.stringify({ p_email: email, p_ip: clientIp((name) => req.headers.get(name)) }),
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    const { error, status } = refusal(data?.message);
    return json({ error }, status);
  }

  if (data?.send === true) {
    const call = mailCall(config, data.to, codeMessage(data.code, data.minutes));
    const sending = fetch(call.url, { method: "POST", headers: call.headers, body: call.body })
      .then((r) => {
        // The only trace of a failing mail provider; it carries neither the address nor the code.
        if (!r.ok) console.error(`mail provider ${config.provider} answered ${r.status}`);
      })
      .catch(() => console.error(`mail provider ${config.provider} unreachable`));
    // Sent after the reply, so the reply time does not tell whether a message went out.
    if (typeof EdgeRuntime !== "undefined") EdgeRuntime.waitUntil(sending);
  }
  return json({ ok: true });
});
