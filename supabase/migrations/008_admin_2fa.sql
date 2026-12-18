-- =====================================================================
-- نزاهة — 008: التحقق بخطوتين للمدير (TOTP مثل Google Authenticator)
--  - المدير لازم يفعّل التحقق بخطوتين قبل ما يستخدم أي دالة للمدير أو المراقب.
--  - بعد التفعيل، الدخول يحتاج كلمة المرور + رمز من 6 أرقام يتغير كل 30 ثانية.
--  - الرمز ما بينقبل مرتين (منع إعادة الاستخدام)، والرموز الغلط تُحسب ضمن حد المحاولات.
-- =====================================================================

create table if not exists nazaha.admin_totp (
  account_id  uuid primary key references nazaha.accounts(id) on delete cascade,
  secret      bytea not null,
  enabled     boolean not null default false,
  last_step   bigint not null default 0,
  created_at  timestamptz not null default now()
);
alter table nazaha.admin_totp enable row level security;

-- ---------- أدوات ----------
create or replace function nazaha.base32(b bytea) returns text
language plpgsql immutable set search_path = '' as $$
declare
  alphabet text := 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  bits text := '';
  out text := '';
  i int;
begin
  for i in 0 .. length(b) - 1 loop
    bits := bits || get_byte(b, i)::bit(8)::text;
  end loop;
  while length(bits) % 5 <> 0 loop bits := bits || '0'; end loop;
  for i in 0 .. length(bits) / 5 - 1 loop
    out := out || substr(alphabet, substring(bits from i * 5 + 1 for 5)::bit(5)::int + 1, 1);
  end loop;
  return out;
end $$;

-- RFC 6238: HMAC-SHA1، 6 أرقام، خطوة 30 ثانية
create or replace function nazaha.totp(p_secret bytea, p_step bigint) returns text
language plpgsql immutable set search_path = '' as $$
declare
  h bytea := extensions.hmac(decode(lpad(to_hex(p_step), 16, '0'), 'hex'), p_secret, 'sha1');
  o int := get_byte(h, 19) & 15;
  v bigint;
begin
  v := ((get_byte(h, o) & 127)::bigint << 24) | (get_byte(h, o + 1)::bigint << 16)
     | (get_byte(h, o + 2)::bigint << 8) | get_byte(h, o + 3)::bigint;
  return lpad((v % 1000000)::text, 6, '0');
end $$;

-- يتحقق من الرمز (±30 ثانية) ويمنع استخدام نفس الرمز مرتين
create or replace function nazaha.totp_check(p_account uuid, p_code text, p_require_enabled boolean default true)
returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  t nazaha.admin_totp;
  v_now bigint := floor(extract(epoch from now()) / 30);
  v_code text := regexp_replace(coalesce(p_code, ''), '\s', '', 'g');
  d int;
begin
  select * into t from nazaha.admin_totp where account_id = p_account for update;
  if not found or (p_require_enabled and not t.enabled) or v_code !~ '^\d{6}$' then return false; end if;
  for d in -1 .. 1 loop
    if v_now + d > t.last_step and nazaha.totp(t.secret, v_now + d) = v_code then
      update nazaha.admin_totp set last_step = v_now + d where account_id = p_account;
      return true;
    end if;
  end loop;
  return false;
end $$;

create or replace function nazaha.admin_has_2fa(p_account uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from nazaha.admin_totp where account_id = p_account and enabled)
$$;

-- ---------- التحقق من الجلسة: المدير بلا تحقق بخطوتين ممنوع من دوال الإدارة ----------
create or replace function nazaha.auth(p_token text, p_roles text[] default null)
returns nazaha.ctx
language plpgsql security definer set search_path = '' as $$
declare
  r nazaha.ctx;
  v_hash bytea;
  v_last timestamptz;
  v_dev_revoked timestamptz;
begin
  if p_token is null or length(p_token) <> 64 then
    raise exception 'NZ_AUTH' using errcode = '28000';
  end if;
  v_hash := nazaha.hash_token(p_token);
  select a.id, a.institution_id, a.role, s.device_id, a.full_name, s.last_used_at, d.revoked_at
    into r.account_id, r.institution_id, r.role, r.device_id, r.full_name, v_last, v_dev_revoked
  from nazaha.auth_sessions s
  join nazaha.accounts a on a.id = s.account_id
  left join nazaha.devices d on d.id = s.device_id
  where s.token_hash = v_hash and s.revoked_at is null and s.expires_at > now()
    and a.active and a.deleted_at is null;
  if not found then raise exception 'NZ_AUTH' using errcode = '28000'; end if;
  if v_dev_revoked is not null then raise exception 'NZ_DEVICE_REVOKED' using errcode = '28000'; end if;
  if p_roles is not null and not (r.role = any (p_roles)) then
    raise exception 'NZ_FORBIDDEN' using errcode = '42501';
  end if;
  if p_roles is not null and r.role = 'admin' and not nazaha.admin_has_2fa(r.account_id) then
    raise exception 'NZ_2FA_REQUIRED' using errcode = '42501';
  end if;
  if v_last is null or v_last < now() - interval '1 minute' then
    update nazaha.auth_sessions set last_used_at = now(),
      expires_at = case r.role
        when 'student' then greatest(expires_at, now() + interval '30 days')
        when 'proctor' then greatest(expires_at, now() + interval '14 days')
        else expires_at end
    where token_hash = v_hash;
    if r.device_id is not null then
      update nazaha.devices set last_seen_at = now() where id = r.device_id;
    end if;
  end if;
  return r;
end $$;

-- ---------- الدخول مع رمز التحقق ----------
drop function if exists public.nz_login(text, text, text, jsonb);
create or replace function public.nz_login(
  p_institution text, p_identifier text, p_password text,
  p_device jsonb default '{}'::jsonb, p_otp text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_inst uuid;
  a nazaha.accounts;
  v_key text := lower(coalesce(p_institution,'')) || ':' || lower(trim(coalesce(p_identifier,'')));
begin
  perform nazaha.rate_check(v_key);
  select id into v_inst from nazaha.institutions where code = lower(p_institution);
  if v_inst is null then return jsonb_build_object('error', 'NZ_BAD_LOGIN'); end if;
  select * into a from nazaha.accounts
  where institution_id = v_inst and deleted_at is null
    and (university_number = trim(p_identifier) or lower(email) = lower(trim(p_identifier)))
  limit 1;
  -- الفشل يرجع نتيجة (مش خطأ) حتى تنحفظ المحاولة في سجل حد المحاولات
  if not found or not a.active then
    perform nazaha.rate_log(v_key, false);
    return jsonb_build_object('error', 'NZ_BAD_LOGIN');
  end if;
  if a.password_hash is null then
    perform nazaha.rate_log(v_key, false);
    return jsonb_build_object('error', 'NZ_NEEDS_ACTIVATION');
  end if;
  if a.password_hash <> extensions.crypt(coalesce(p_password,''), a.password_hash) then
    perform nazaha.rate_log(v_key, false);
    return jsonb_build_object('error', 'NZ_BAD_LOGIN');
  end if;
  if a.role = 'admin' and nazaha.admin_has_2fa(a.id) then
    if nullif(trim(coalesce(p_otp, '')), '') is null then
      return jsonb_build_object('error', 'NZ_OTP_REQUIRED');
    end if;
    if not nazaha.totp_check(a.id, p_otp) then
      perform nazaha.rate_log(v_key, false);
      return jsonb_build_object('error', 'NZ_BAD_OTP');
    end if;
  end if;
  perform nazaha.rate_log(v_key, true);
  return nazaha.issue_login(a.id, p_device);
end $$;

-- ---------- إعداد التحقق بخطوتين (للمدير نفسه) ----------
create or replace function public.nz_admin_2fa_status(p_token text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx;
begin
  c := nazaha.auth(p_token);
  if c.role <> 'admin' then raise exception 'NZ_FORBIDDEN' using errcode = '42501'; end if;
  return jsonb_build_object('enabled', nazaha.admin_has_2fa(c.account_id));
end $$;

create or replace function public.nz_admin_2fa_setup(p_token text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; v_secret bytea := extensions.gen_random_bytes(20); a nazaha.accounts; v_label text;
begin
  c := nazaha.auth(p_token);
  if c.role <> 'admin' then raise exception 'NZ_FORBIDDEN' using errcode = '42501'; end if;
  if nazaha.admin_has_2fa(c.account_id) then raise exception 'NZ_2FA_ALREADY' using errcode = '55000'; end if;
  insert into nazaha.admin_totp(account_id, secret, enabled, last_step) values (c.account_id, v_secret, false, 0)
  on conflict (account_id) do update set secret = excluded.secret, enabled = false, last_step = 0, created_at = now();
  select * into a from nazaha.accounts where id = c.account_id;
  v_label := coalesce(a.email, a.university_number, 'admin');
  return jsonb_build_object(
    'secret', nazaha.base32(v_secret),
    'uri', 'otpauth://totp/Nazaha:' || replace(v_label, ' ', '%20') || '?secret=' || nazaha.base32(v_secret)
           || '&issuer=Nazaha&algorithm=SHA1&digits=6&period=30');
end $$;

create or replace function public.nz_admin_2fa_enable(p_token text, p_code text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; v_key text;
begin
  c := nazaha.auth(p_token);
  if c.role <> 'admin' then raise exception 'NZ_FORBIDDEN' using errcode = '42501'; end if;
  v_key := 'otp:' || c.account_id::text;
  perform nazaha.rate_check(v_key);
  if not nazaha.totp_check(c.account_id, p_code, false) then
    perform nazaha.rate_log(v_key, false);
    return jsonb_build_object('error', 'NZ_BAD_OTP');
  end if;
  update nazaha.admin_totp set enabled = true where account_id = c.account_id;
  insert into nazaha.events(account_id, actor_id, type, source) values (c.account_id, c.account_id, '2fa_enabled', 'admin');
  return jsonb_build_object('ok', true);
end $$;

-- مدير ثاني بنفس الجامعة يقدر يصفّر التحقق بخطوتين لمدير ضاع جواله
create or replace function public.nz_admin_2fa_reset(p_token text, p_account_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx;
begin
  c := nazaha.auth(p_token, array['admin']);
  if p_account_id = c.account_id then raise exception 'NZ_SELF_LOCKOUT' using errcode = '55000'; end if;
  if not exists (select 1 from nazaha.accounts where id = p_account_id and institution_id = c.institution_id and role = 'admin') then
    raise exception 'NZ_NOT_FOUND' using errcode = 'P0002';
  end if;
  delete from nazaha.admin_totp where account_id = p_account_id;
  update nazaha.auth_sessions set revoked_at = now() where account_id = p_account_id and revoked_at is null;
  insert into nazaha.events(account_id, actor_id, type, source) values (p_account_id, c.account_id, '2fa_reset', 'admin');
end $$;

-- ---------- الصلاحيات ----------
revoke all on all functions in schema nazaha from public, anon, authenticated;
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname like 'nz\_%'
  loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname = 'nz_login_external' then
      execute format('grant execute on function %s to service_role', f.sig);
    else
      execute format('grant execute on function %s to anon, authenticated, service_role', f.sig);
    end if;
  end loop;
end $$;
