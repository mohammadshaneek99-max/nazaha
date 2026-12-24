// Sends the queued alert pushes to the proctors' iPhones through Apple (APNs).
// Called by a database webhook on every insert into nazaha.push_outbox and once a minute as a backstop;
// both send the service role key, and nobody else may call it. Setup: README.md in this folder.

import { json, serviceRpc } from "../_shared/service.ts";
import { apnsConfig, apnsRequest, forgetProviderToken, outcome, providerToken, type ApnsConfig, type Outcome, type Push } from "./apns.ts";

// A push waits six seconds for the proctor's own app to show the alert, so one call stays for a while
// to send what comes due, then leaves the rest to the next call.
const BUDGET_MS = 20_000;
const BATCH = 50;

declare const EdgeRuntime: { waitUntil(task: Promise<unknown>): void } | undefined;

async function send(config: ApnsConfig, push: Push): Promise<Outcome> {
  const now = Math.floor(Date.now() / 1000);
  const request = apnsRequest(push, now);
  try {
    const res = await fetch(request.url, {
      method: "POST",
      headers: { ...request.headers, authorization: `bearer ${await providerToken(config, now)}` },
      body: request.body,
    });
    const reason = res.ok ? null : ((await res.json().catch(() => null)) as { reason?: string } | null)?.reason ?? null;
    if (res.status === 403) forgetProviderToken();
    // The only trace of a refused push; it carries neither the token nor the alert.
    if (!res.ok) console.error(`apns answered ${res.status} ${reason ?? ""}`);
    return outcome(res.status, reason);
  } catch {
    console.error("apns unreachable");
    return outcome(0, null);
  }
}

/** Sends what is due now and what comes due within the budget. */
async function drain(config: ApnsConfig): Promise<void> {
  const started = Date.now();
  for (;;) {
    const claim = await serviceRpc("nz_push_claim", { p_limit: BATCH });
    if (!claim.ok) {
      console.error("push queue unreachable");
      return;
    }
    const { rows, next_ms: nextMs } = claim.data as { rows: Push[]; next_ms: number | null };
    if (rows.length > 0) {
      const results = await Promise.all(rows.map((push) => send(config, push)));
      await serviceRpc("nz_push_done", { p_ids: rows.map((push) => push.id), p_results: results });
    }
    if (nextMs === null) return;
    // Never a tight loop: rows another call holds are "due" but not handed out.
    const wait = Math.max(nextMs, 250);
    if (Date.now() - started + wait > BUDGET_MS) return;
    await new Promise((resolve) => setTimeout(resolve, wait));
  }
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "NZ_METHOD" }, 405);
  if (req.headers.get("authorization") !== `Bearer ${Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")}`) {
    return json({ error: "NZ_FORBIDDEN" }, 401);
  }
  const config = apnsConfig((name) => Deno.env.get(name));
  // Nothing is claimed, so the queue drops its rows by age on its own.
  if (!config) return json({ error: "NZ_PUSH_NOT_CONFIGURED" }, 503);

  // Answered at once: the webhook does not wait, and the sending goes on after the reply.
  const work = drain(config);
  if (typeof EdgeRuntime !== "undefined") EdgeRuntime.waitUntil(work);
  else await work;
  return json({ ok: true }, 202);
});
