-- 017: إعدادات التطبيق من السيرفر، عشان نشغّل/نطفي «الدخول بحساب الجامعة» بدون نسخة جديدة.
-- زر Microsoft بيظهر بالتطبيق بس إذا enabled = true. بنشغّله بعد ما ينضاف عنوان الرجوع
-- (jo.nazaha://auth) بتسجيل التطبيق عند Microsoft ويتجرّب الدخول فعلياً.

create table if not exists nazaha.app_config (
  key text primary key,
  value jsonb not null,
  updated_at timestamptz not null default now()
);
alter table nazaha.app_config enable row level security;
revoke all on nazaha.app_config from public, anon, authenticated;

insert into nazaha.app_config(key, value) values ('microsoft', jsonb_build_object(
  'enabled', false,
  'client_id', '81d9b490-f8c9-46cc-819c-c28fe58a166a',
  'tenant', '5cb6ce2a-2f85-4834-8578-a9a8caac5d6f'))
on conflict (key) do nothing;

create or replace function public.nz_app_config()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('microsoft',
    coalesce((select value from nazaha.app_config where key = 'microsoft'), jsonb_build_object('enabled', false)))
$$;
revoke all on function public.nz_app_config() from public, anon, authenticated;
grant execute on function public.nz_app_config() to anon, authenticated, service_role;
