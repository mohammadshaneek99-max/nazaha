-- =====================================================================
-- نزاهة — 007: تشديد الأمان (فحص 18-12-2026)
--  1) جلسات «التحضير» المنسية تنتهي تلقائياً بعد 12 ساعة
--  2) مدة رموز الدخول: طالب 30 يوماً ومراقب 14 يوماً (تتجدد مع الاستخدام)، مدير 12 ساعة ثابتة
--  3) أرقام عشوائية آمنة لرمز الانضمام ورمز البلوتوث
--  4) حد محاولات الرمز اليدوي لكل طالب بدل القاعة كلها
--  5) محاولة دخول لحساب غير مفعّل تُحسب ضمن حد المحاولات
--  6) دخول Microsoft يتطلب نطاق بريد الجامعة
--  7) سحب صلاحيات الدوال الداخلية من الجميع
--  8) حد المحاولات ما كان يشتغل: الخطأ كان يلغي تسجيل المحاولة الفاشلة.
--     صارت الدوال ترجع {"error": "NZ_..."} بدل رمي خطأ، فتنحفظ المحاولة.
-- =====================================================================

-- ---------- 3) أرقام عشوائية آمنة ----------
create or replace function nazaha.random_digits(n int) returns text
language sql volatile set search_path = '' as
$$ select lpad(((('x' || encode(extensions.gen_random_bytes(8), 'hex'))::bit(64)::bigint & 9223372036854775807)
                 % (10::numeric ^ n)::bigint)::text, n, '0') $$;

create or replace function nazaha.random_int(lo int, hi int) returns int
language sql volatile set search_path = '' as
$$ select lo + (abs((('x' || encode(extensions.gen_random_bytes(4), 'hex'))::bit(32)::bigint)) % (hi - lo + 1))::int $$;

-- ---------- 1) إنهاء الجلسات المنتهية والمنسية ----------
create or replace function nazaha.expire_sessions() returns void
language sql security definer set search_path = '' as $$
  update nazaha.sessions set status = 'ended', ended_at = ends_at
  where status = 'running' and ends_at < now();
  update nazaha.sessions set status = 'ended', ended_at = now()
  where status = 'preparing' and created_at < now() - interval '12 hours';
$$;

-- ---------- 2) التحقق من الجلسة + تجديد المدة مع الاستخدام ----------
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
  where s.token_hash = v_hash
    and s.revoked_at is null
    and s.expires_at > now()
    and a.active and a.deleted_at is null;

  if not found then
    raise exception 'NZ_AUTH' using errcode = '28000';
  end if;
  if v_dev_revoked is not null then
    raise exception 'NZ_DEVICE_REVOKED' using errcode = '28000';
  end if;
  if p_roles is not null and not (r.role = any (p_roles)) then
    raise exception 'NZ_FORBIDDEN' using errcode = '42501';
  end if;

  if v_last is null or v_last < now() - interval '1 minute' then
    -- الطالب والمراقب: الرمز يبقى صالحاً ما دام يُستخدم. المدير: مدة ثابتة.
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

create or replace function nazaha.issue_login(p_account_id uuid, p_device jsonb)
returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  a nazaha.accounts;
  inst nazaha.institutions;
  v_platform text := coalesce(nullif(p_device->>'platform',''), 'other');
  v_device nazaha.devices;
  v_token text := nazaha.new_token();
  v_ttl interval;
begin
  select * into a from nazaha.accounts where id = p_account_id;
  select * into inst from nazaha.institutions where id = a.institution_id;
  if v_platform not in ('android','ios','web','other') then v_platform := 'other'; end if;

  if a.role = 'student' then
    if exists (
      select 1 from nazaha.session_students ss
      join nazaha.sessions s on s.id = ss.session_id
      where ss.account_id = a.id and s.status = 'running' and s.ends_at > now()
    ) then
      raise exception 'NZ_IN_EXAM' using errcode = '55000';
    end if;
    update nazaha.devices set revoked_at = now(), revoked_reason = 'new_login'
      where account_id = a.id and revoked_at is null;
    update nazaha.auth_sessions set revoked_at = now()
      where account_id = a.id and revoked_at is null;
    v_ttl := interval '30 days';
  elsif a.role = 'proctor' then
    v_ttl := interval '14 days';
  else
    v_ttl := interval '12 hours';
  end if;

  insert into nazaha.devices(account_id, platform, model, app_version, qr_secret, last_seen_at)
  values (a.id, v_platform, left(p_device->>'model', 120), left(p_device->>'app_version', 40),
          encode(extensions.gen_random_bytes(32), 'hex'), now())
  returning * into v_device;

  insert into nazaha.auth_sessions(token_hash, account_id, device_id, expires_at)
  values (nazaha.hash_token(v_token), a.id, v_device.id, now() + v_ttl);

  insert into nazaha.events(account_id, actor_id, type, detail, source)
  values (a.id, a.id, 'login', jsonb_build_object('platform', v_platform, 'model', v_device.model), 'system');

  return jsonb_build_object(
    'token', v_token,
    'account', jsonb_build_object(
      'id', a.id, 'role', a.role, 'full_name', a.full_name,
      'university_number', a.university_number, 'faculty', a.faculty, 'email', a.email),
    'institution', jsonb_build_object('id', inst.id, 'code', inst.code, 'name', inst.name),
    'device', jsonb_build_object('id', v_device.id, 'qr_secret', v_device.qr_secret)
  );
end $$;

-- الرموز الموجودة: نطبّق المدد الجديدة فوراً
update nazaha.auth_sessions s set expires_at = least(s.expires_at,
    greatest(now(), coalesce(s.last_used_at, s.created_at)) + case a.role
      when 'student' then interval '30 days' when 'proctor' then interval '14 days' else interval '12 hours' end)
from nazaha.accounts a where a.id = s.account_id and s.revoked_at is null;

-- ---------- 5) الدخول ----------
create or replace function public.nz_login(
  p_institution text, p_identifier text, p_password text, p_device jsonb default '{}'::jsonb)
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
  perform nazaha.rate_log(v_key, true);
  return nazaha.issue_login(a.id, p_device);
end $$;

create or replace function public.nz_activate(
  p_institution text, p_number text, p_verify_code text, p_new_password text,
  p_device jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_inst uuid;
  a nazaha.accounts;
  v_key text := 'act:' || lower(coalesce(p_institution,'')) || ':' || trim(coalesce(p_number,''));
begin
  perform nazaha.rate_check(v_key);
  if length(coalesce(p_new_password,'')) < 8 then
    raise exception 'NZ_WEAK_PASSWORD' using errcode = '22023';
  end if;
  select id into v_inst from nazaha.institutions where code = lower(p_institution);
  select * into a from nazaha.accounts
  where institution_id = v_inst and university_number = trim(p_number)
    and role = 'student' and active and deleted_at is null;
  if not found or a.verify_code_hash is null
     or a.verify_code_hash <> extensions.crypt(trim(coalesce(p_verify_code,'')), a.verify_code_hash) then
    perform nazaha.rate_log(v_key, false);
    return jsonb_build_object('error', 'NZ_BAD_ACTIVATION');
  end if;
  if a.password_hash is not null then
    raise exception 'NZ_ALREADY_ACTIVE' using errcode = '23505';
  end if;
  update nazaha.accounts
    set password_hash = extensions.crypt(p_new_password, extensions.gen_salt('bf', 10)), updated_at = now()
    where id = a.id;
  perform nazaha.rate_log(v_key, true);
  return nazaha.issue_login(a.id, p_device);
end $$;

drop function if exists public.nz_change_password(text, text, text);
-- تغيير كلمة المرور: كلمة المرور القديمة الخاطئة تُحسب ضمن حد المحاولات
create or replace function public.nz_change_password(p_token text, p_old text, p_new text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; v_hash text; v_key text;
begin
  c := nazaha.auth(p_token);
  v_key := 'pw:' || c.account_id::text;
  perform nazaha.rate_check(v_key);
  if length(coalesce(p_new,'')) < 8 then raise exception 'NZ_WEAK_PASSWORD' using errcode = '22023'; end if;
  select password_hash into v_hash from nazaha.accounts where id = c.account_id;
  if v_hash is null or v_hash <> extensions.crypt(coalesce(p_old,''), v_hash) then
    perform nazaha.rate_log(v_key, false);
    return jsonb_build_object('error', 'NZ_BAD_LOGIN');
  end if;
  update nazaha.accounts set password_hash = extensions.crypt(p_new, extensions.gen_salt('bf', 10)),
    updated_at = now() where id = c.account_id;
  return jsonb_build_object('ok', true);
end $$;

-- ---------- 6) دخول Microsoft: نطاق بريد الجامعة إلزامي ----------
create or replace function public.nz_login_external(
  p_email text, p_device jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  a nazaha.accounts;
  v_domain text := lower(split_part(coalesce(p_email,''), '@', 2));
begin
  select acc.* into a from nazaha.accounts acc
  join nazaha.institutions i on i.id = acc.institution_id
  where lower(acc.email) = lower(trim(p_email))
    and acc.active and acc.deleted_at is null
    and i.email_domain is not null and lower(i.email_domain) = v_domain
  limit 1;
  if not found then raise exception 'NZ_NOT_ENROLLED' using errcode = '28000'; end if;
  return nazaha.issue_login(a.id, p_device);
end $$;

-- ---------- 1 + 3) فتح جلسة ----------
create or replace function public.nz_session_open(
  p_token text, p_exam_id uuid default null, p_course text default null,
  p_hall text default null, p_duration_min int default 60)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  c nazaha.ctx;
  e nazaha.exams;
  v_hall text := nullif(trim(p_hall), '');
  v_course text := nullif(trim(p_course), '');
  v_dur int := coalesce(p_duration_min, 60);
  v_id uuid;
  v_join text;
  v_ble int;
  i int := 0;
begin
  c := nazaha.auth(p_token, array['proctor','admin']);
  perform nazaha.expire_sessions();

  if p_exam_id is not null then
    select * into e from nazaha.exams where id = p_exam_id and institution_id = c.institution_id;
    if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
    select id into v_id from nazaha.sessions where exam_id = e.id and status <> 'ended' limit 1;
    if v_id is not null then
      insert into nazaha.session_proctors(session_id, account_id) values (v_id, c.account_id)
        on conflict do nothing;
      return jsonb_build_object('id', v_id, 'joined', true);
    end if;
    v_course := coalesce(v_course, e.course_name);
    v_hall := coalesce(v_hall, (select name from nazaha.halls where id = e.hall_id));
    v_dur := coalesce(p_duration_min, e.duration_min);
  end if;
  if v_dur not between 5 and 480 then raise exception 'NZ_BAD_DURATION' using errcode = '22023'; end if;

  loop
    i := i + 1;
    v_join := nazaha.random_digits(6);
    v_ble := nazaha.random_int(1, 65535);
    exit when not exists (select 1 from nazaha.sessions where status <> 'ended'
                          and (join_code = v_join or ble_code = v_ble));
    if i > 50 then raise exception 'NZ_TRY_AGAIN'; end if;
  end loop;

  insert into nazaha.sessions(institution_id, exam_id, opened_by, course_name, hall_name, duration_min, join_code, ble_code)
  values (c.institution_id, e.id, c.account_id, v_course, v_hall, v_dur, v_join, v_ble)
  returning id into v_id;
  insert into nazaha.session_proctors(session_id, account_id) values (v_id, c.account_id);
  insert into nazaha.events(session_id, actor_id, type, detail, source)
  values (v_id, c.account_id, 'session_opened', jsonb_build_object('course', v_course, 'hall', v_hall), 'proctor');
  return jsonb_build_object('id', v_id, 'joined', false);
end $$;

-- ---------- 1) التسجيل: الجلسات المنسية لا تمنع الطالب ----------
create or replace function nazaha.do_checkin(c nazaha.ctx, s nazaha.sessions, p_device uuid, p_seat text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  a nazaha.accounts;
  ss nazaha.session_students;
  v_ble int;
  v_med text;
  v_other text;
begin
  perform nazaha.expire_sessions();

  select acc.* into a from nazaha.accounts acc
  join nazaha.devices d on d.account_id = acc.id
  where d.id = p_device and d.revoked_at is null;
  if not found or a.institution_id <> s.institution_id or a.role <> 'student' or not a.active then
    raise exception 'NZ_BAD_QR' using errcode = '22023';
  end if;

  select coalesce(y.course_name, y.hall_name, 'جلسة أخرى') into v_other
  from nazaha.session_students x join nazaha.sessions y on y.id = x.session_id
  where x.account_id = a.id and y.id <> s.id and y.status <> 'ended' limit 1;
  if v_other is not null then
    raise exception 'NZ_IN_OTHER_SESSION' using errcode = '55000', detail = v_other;
  end if;

  select coalesce(max(ble_id), 0) + 1 into v_ble from nazaha.session_students where session_id = s.id;

  insert into nazaha.session_students(session_id, account_id, device_id, seat, ble_id, checked_in_by)
  values (s.id, a.id, p_device, nullif(trim(p_seat),''), v_ble, c.account_id)
  on conflict (session_id, account_id) do update
    set device_id = excluded.device_id,
        seat = coalesce(excluded.seat, nazaha.session_students.seat),
        checked_in_by = excluded.checked_in_by,
        relock_requested = true,
        alert = null,
        state = case when nazaha.session_students.state in ('no_device','powered_off') then 'checked_in'
                     else nazaha.session_students.state end
  returning * into ss;

  select note into v_med from nazaha.medical_exceptions
  where account_id = a.id and (valid_until is null or valid_until >= current_date);

  insert into nazaha.events(session_id, account_id, actor_id, type, detail, source)
  values (s.id, a.id, c.account_id, 'checked_in', jsonb_build_object('seat', ss.seat), 'proctor');

  return jsonb_build_object(
    'account_id', a.id, 'full_name', a.full_name, 'university_number', a.university_number,
    'faculty', a.faculty, 'seat', ss.seat, 'medical_note', v_med,
    'checked_count', (select count(*) from nazaha.session_students where session_id = s.id));
end $$;

-- ---------- 4) الرمز اليدوي: حد المحاولات لكل طالب ----------
create or replace function public.nz_checkin_manual(
  p_token text, p_session_id uuid, p_number text, p_code text, p_seat text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  c nazaha.ctx; s nazaha.sessions; v_dev uuid;
  v_step bigint := floor(extract(epoch from now()) / 60);
  v_key text := 'manual:' || p_session_id::text || ':' || trim(coalesce(p_number,''));
begin
  c := nazaha.auth(p_token, array['proctor','admin']);
  perform nazaha.rate_check(v_key);
  s := nazaha.proctor_session(c, p_session_id);
  if s.status = 'ended' then raise exception 'NZ_SESSION_ENDED' using errcode = '55000'; end if;
  select d.id into v_dev from nazaha.devices d join nazaha.accounts a on a.id = d.account_id
  where a.institution_id = s.institution_id and a.university_number = trim(p_number)
    and d.revoked_at is null order by d.created_at desc limit 1;
  if v_dev is null or trim(coalesce(p_code,'')) not in (
       nazaha.manual_code(v_dev, v_step), nazaha.manual_code(v_dev, v_step - 1), nazaha.manual_code(v_dev, v_step + 1)) then
    perform nazaha.rate_log(v_key, false);
    return jsonb_build_object('error', 'NZ_BAD_CODE');
  end if;
  return nazaha.do_checkin(c, s, v_dev, p_seat);
end $$;

-- تنظيف سجل محاولات الدخول القديمة (أكثر من 30 يوماً)
delete from nazaha.login_attempts where at < now() - interval '30 days';

-- ---------- 7) الصلاحيات ----------
revoke all on all functions in schema nazaha from public, anon, authenticated;

do $$
declare f record;
begin
  for f in
    select p.oid::regprocedure as sig, p.proname
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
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
