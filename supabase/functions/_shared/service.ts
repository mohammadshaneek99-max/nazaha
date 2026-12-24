// What every sign-in function needs around its own checks: CORS, JSON answers, and calls to the
// service-role-only database functions.

export const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

export function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}

export type RpcResult = { ok: boolean; data: unknown; err: string | null };

/** Calls a public.nz_* function as the service role. `err` is the NZ_* code the database raised. */
export async function serviceRpc(fn: string, args: unknown): Promise<RpcResult> {
  const url = Deno.env.get("SUPABASE_URL")!;
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const res = await fetch(`${url}/rest/v1/rpc/${fn}`, {
    method: "POST",
    headers: { apikey: key, Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
    body: JSON.stringify(args),
  });
  const data = await res.json().catch(() => ({}));
  if (res.ok) return { ok: true, data, err: null };
  const message = (data as { message?: unknown })?.message;
  return { ok: false, data, err: typeof message === "string" && message.startsWith("NZ_") ? message : "NZ_LOGIN_FAILED" };
}
