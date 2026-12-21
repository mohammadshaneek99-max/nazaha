-- =====================================================================
-- 002: internal functions (auth, tokens, student status)
-- =====================================================================

create type nazaha.ctx as (
  account_id     uuid,
  institution_id uuid,
  role           text,
  device_id      uuid,
  full_name      text
);

-- ---------- Token helpers ----------
create or replace function nazaha.new_token() returns text
language sql volatile set search_path = '' as
$$ select encode(extensions.gen_random_bytes(32), 'hex') $$;

create or replace function nazaha.hash_token(p text) returns bytea
language sql immutable set search_path = '' as
$$ select extensions.digest(p, 'sha256') $$;

create or replace function nazaha.random_digits(n int) returns text
language sql volatile set search_path = '' as
$$ select lpad((floor(random() * (10 ^ n)))::bigint::text, n, '0') $$;

-- ---------- Session validation ----------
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
    update nazaha.auth_sessions set last_used_at = now() where token_hash = v_hash;
    if r.device_id is not null then
      update nazaha.devices set last_seen_at = now() where id = r.device_id;
    end if;
  end if;
  return r;
end $$;

-- ---------- Rate limiting ----------
create or replace function nazaha.rate_check(p_key text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if (select count(*) from nazaha.login_attempts
      where key = p_key and not ok and at > now() - interval '15 minutes') >= 8 then
    raise exception 'NZ_RATE' using errcode = '54000';
  end if;
end $$;

create or replace function nazaha.rate_log(p_key text, p_ok boolean) returns void
language sql security definer set search_path = '' as $$
  insert into nazaha.login_attempts(key, ok) values (p_key, p_ok);
$$;

-- ---------- Device registration and token issue ----------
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
    -- A student in a running exam cannot switch devices.
    if exists (
      select 1 from nazaha.session_students ss
      join nazaha.sessions s on s.id = ss.session_id
      where ss.account_id = a.id and s.status = 'running' and s.ends_at > now()
    ) then
      raise exception 'NZ_IN_EXAM' using errcode = '55000';
    end if;
    -- One active device per student.
    update nazaha.devices set revoked_at = now(), revoked_reason = 'new_login'
      where account_id = a.id and revoked_at is null;
    update nazaha.auth_sessions set revoked_at = now()
      where account_id = a.id and revoked_at is null;
    v_ttl := interval '180 days';
  else
    v_ttl := interval '30 days';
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

-- ---------- Rotating QR verification ----------
-- Format: NZ1.<device_id>.<step>.<sig16>
-- step = floor(epoch / 15); sig = first 16 hex chars of HMAC-SHA256(secret, device_id || '.' || step)
create or replace function nazaha.qr_device(p_qr text) returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare
  parts text[];
  v_dev uuid;
  v_step bigint;
  v_now bigint := floor(extract(epoch from now()) / 15);
  v_secret text;
  v_expected text;
begin
  parts := string_to_array(coalesce(p_qr, ''), '.');
  if array_length(parts, 1) is distinct from 4 or parts[1] <> 'NZ1' then return null; end if;
  begin
    v_dev := parts[2]::uuid;
    v_step := parts[3]::bigint;
  exception when others then return null;
  end;
  if abs(v_step - v_now) > 3 then return null; end if;  -- ±45 s tolerance for clock drift
  select qr_secret into v_secret from nazaha.devices where id = v_dev and revoked_at is null;
  if v_secret is null then return null; end if;
  v_expected := left(encode(extensions.hmac(
      convert_to(v_dev::text || '.' || v_step::text, 'UTF8'),
      decode(v_secret, 'hex'), 'sha256'), 'hex'), 16);
  if v_expected <> lower(parts[4]) then return null; end if;
  return v_dev;
end $$;

-- Manual fallback code: 6 digits, rotates every 60 s.
create or replace function nazaha.manual_code(p_device uuid, p_step bigint) returns text
language sql stable security definer set search_path = '' as $$
  select lpad(((('x' || left(encode(extensions.hmac(
            convert_to(p_device::text || '.m.' || p_step::text, 'UTF8'),
            decode(d.qr_secret, 'hex'), 'sha256'), 'hex'), 8))::bit(32)::bigint) % 1000000)::text, 6, '0')
  from nazaha.devices d where d.id = p_device and d.revoked_at is null
$$;

-- ---------- Expire finished sessions ----------
create or replace function nazaha.expire_sessions() returns void
language sql security definer set search_path = '' as $$
  update nazaha.sessions set status = 'ended', ended_at = ends_at
  where status = 'running' and ends_at < now();
$$;

-- ---------- Status shown to the proctor ----------
-- red:   violation, exit_attempt, not_locked, offline, unlocked_boot, device_detected, unexpected_shutdown
-- amber: power_requested
-- grey:  no_device, powered_off, battery_dead, finished
-- green: locked, asleep, ready
create or replace function nazaha.student_status(ss nazaha.session_students, s nazaha.sessions)
returns text
language plpgsql stable set search_path = '' as $$
declare
  v_alive timestamptz := greatest(ss.last_heartbeat_at, ss.last_ble_at);
begin
  if ss.violation then return 'violation'; end if;
  if ss.state = 'no_device' then return 'no_device'; end if;
  if s.status = 'ended' or ss.state = 'finished' then return 'finished'; end if;
  if ss.alert is not null then return ss.alert; end if;
  if ss.state = 'power_requested' then return 'power_requested'; end if;
  if ss.state = 'powered_off' then return 'powered_off'; end if;
  if s.status = 'preparing' then return 'ready'; end if;
  -- running
  if v_alive is null or v_alive < now() - interval '30 seconds' then
    if ss.last_status = 'screen_off' then return 'asleep'; end if;
    if coalesce(ss.last_battery, 100) <= 3 then return 'battery_dead'; end if;
    return 'offline';
  end if;
  if not ss.locked and now() - s.started_at > interval '45 seconds' then
    return 'not_locked';
  end if;
  return 'locked';
end $$;

create or replace function nazaha.status_rank(p text) returns int
language sql immutable set search_path = '' as $$
  select case
    when p in ('violation','exit_attempt','not_locked','offline','unlocked_boot','device_detected','unexpected_shutdown') then 0
    when p = 'power_requested' then 1
    when p in ('no_device','powered_off','battery_dead') then 2
    else 3 end
$$;

-- ---------- Proctor access to a session ----------
create or replace function nazaha.proctor_session(c nazaha.ctx, p_session_id uuid)
returns nazaha.sessions
language plpgsql security definer set search_path = '' as $$
declare s nazaha.sessions;
begin
  select * into s from nazaha.sessions where id = p_session_id and institution_id = c.institution_id;
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  if c.role <> 'admin' and not exists (
    select 1 from nazaha.session_proctors where session_id = s.id and account_id = c.account_id
  ) then
    raise exception 'NZ_FORBIDDEN' using errcode = '42501';
  end if;
  return s;
end $$;

-- ---------- Institution bootstrap (operator use only, not exposed) ----------
create or replace function nazaha.bootstrap_institution(
  p_code text, p_name text, p_domain text,
  p_admin_number text, p_admin_email text, p_admin_name text, p_admin_password text)
returns uuid
language plpgsql security definer set search_path = '' as $$
declare v_inst uuid;
begin
  insert into nazaha.institutions(code, name, email_domain)
  values (p_code, p_name, p_domain)
  on conflict (code) do update set name = excluded.name, email_domain = excluded.email_domain
  returning id into v_inst;

  insert into nazaha.accounts(institution_id, role, university_number, full_name, email, password_hash)
  values (v_inst, 'admin', p_admin_number, p_admin_name, p_admin_email,
          extensions.crypt(p_admin_password, extensions.gen_salt('bf', 10)))
  on conflict (institution_id, university_number) do update
    set password_hash = excluded.password_hash, full_name = excluded.full_name, role = 'admin', active = true;
  return v_inst;
end $$;

revoke all on all functions in schema nazaha from public, anon, authenticated;
