// نزاهة — دخول بحساب الجامعة (Microsoft Entra ID)
// يستقبل id_token من التطبيق، يتحقق من توقيعه مع Microsoft، ثم يصدر جلسة نزاهة.
//
// المتغيرات المطلوبة (Supabase > Edge Functions > Secrets):
//   NZ_MS_CLIENT_ID   معرّف التطبيق المسجّل في Entra ID (إلزامي)
//   NZ_MS_TENANT_ID   معرّف مستأجر الجامعة (إلزامي؛ يُقبل حسابها فقط)
// ولازم يكون institutions.email_domain معبّى (نطاق بريد الجامعة)، غير هيك الدخول مرفوض.
// SUPABASE_URL و SUPABASE_SERVICE_ROLE_KEY متوفران تلقائياً.

import { createRemoteJWKSet, jwtVerify } from "npm:jose@5.9.6";

const JWKS = createRemoteJWKSet(
  new URL("https://login.microsoftonline.com/common/discovery/v2.0/keys"),
);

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

  const clientId = Deno.env.get("NZ_MS_CLIENT_ID");
  const tenantId = Deno.env.get("NZ_MS_TENANT_ID");
  // معرّف مستأجر الجامعة إلزامي: بدونه أي حساب Microsoft بالعالم يقدر يجرّب يدخل
  if (!clientId || !tenantId) return json({ error: "NZ_MS_NOT_CONFIGURED" }, 503);

  let body: { id_token?: string; device?: Record<string, unknown> };
  try {
    body = await req.json();
  } catch {
    return json({ error: "NZ_BAD_INPUT" }, 400);
  }
  if (!body.id_token || typeof body.id_token !== "string" || body.id_token.length > 8192) {
    return json({ error: "NZ_BAD_INPUT" }, 400);
  }

  let email: string;
  try {
    const { payload } = await jwtVerify(body.id_token, JWKS, {
      audience: clientId,
      clockTolerance: 60,
    });
    const tid = String(payload.tid ?? "");
    const iss = String(payload.iss ?? "");
    if (iss !== `https://login.microsoftonline.com/${tid}/v2.0`) throw new Error("issuer");
    if (tid !== tenantId) throw new Error("tenant");
    // preferred_username هو اسم الدخول بحساب الجامعة؛ حقل email ممكن المستخدم يغيّره فما منعتمد عليه
    email = String(payload.preferred_username ?? payload.upn ?? "").trim().toLowerCase();
    if (!email.includes("@")) throw new Error("email");
  } catch (_e) {
    return json({ error: "NZ_MS_TOKEN_INVALID" }, 401);
  }

  const device = body.device && typeof body.device === "object" ? body.device : {};
  const url = Deno.env.get("SUPABASE_URL")!;
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const res = await fetch(`${url}/rest/v1/rpc/nz_login_external`, {
    method: "POST",
    headers: {
      apikey: key,
      Authorization: `Bearer ${key}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({ p_email: email, p_device: device }),
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    const msg = typeof data?.message === "string" && data.message.startsWith("NZ_")
      ? data.message
      : "NZ_LOGIN_FAILED";
    return json({ error: msg }, msg === "NZ_NOT_ENROLLED" ? 404 : 400);
  }
  return json(data);
});
