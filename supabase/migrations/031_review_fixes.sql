-- 031: fixes from the independent review of 2026-12-21
create or replace function nazaha._patch(p_fn regprocedure, p_from text, p_to text) returns void
language plpgsql set search_path to '' as $$
declare d text;
begin
  d := pg_get_functiondef(p_fn);
  if position(p_from in d) = 0 then raise exception 'PATCH_MISS % : %', p_fn, p_from; end if;
  execute replace(d, p_from, p_to);
end $$;

-- (1) Screen-off cannot stay green forever: 5 min of silence turns it amber `asleep_check`.
select nazaha._patch('nazaha.student_status(nazaha.session_students,nazaha.sessions)'::regprocedure,
  $a$  if v_screen_off then return 'asleep'; end if;$a$,
  $b$  if v_screen_off then
    if ss.excused is true or (v_alive is not null and v_alive > now() - interval '5 minutes') then return 'asleep'; end if;
    return 'asleep_check';
  end if;$b$);
-- A screen_on event also updates screen_on, not just last_status.
select nazaha._patch('public.nz_student_event(text,text,jsonb,integer,timestamp with time zone)'::regprocedure,
  $a$    last_status = case when p_type in ('screen_off','screen_on','shutdown') then p_type else last_status end,$a$,
  $b$    last_status = case when p_type in ('screen_off','screen_on','shutdown') then p_type else last_status end,
    screen_on = case when p_type in ('screen_on','screen_opened') then true when p_type = 'screen_off' then false else screen_on end,$b$);

-- (2) `no_device` cannot pull a student out of another running hall or target an ended session; the phone follows its active session.
select nazaha._patch('public.nz_mark_no_device(text,uuid,text,text,text)'::regprocedure,
  $a$  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  select coalesce(max(ble_id), 0) + 1$a$,
  $b$  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  if s.status = 'ended' then raise exception 'NZ_SESSION_ENDED' using errcode = '55000'; end if;
  if exists (select 1 from nazaha.session_students x join nazaha.sessions y on y.id = x.session_id
             where x.account_id = a.id and y.id <> s.id and y.status <> 'ended' and x.state not in ('finished','no_device')) then
    raise exception 'NZ_IN_OTHER_SESSION' using errcode = '55000';
  end if;
  select coalesce(max(ble_id), 0) + 1$b$);
select nazaha._patch('public.nz_student_state(text,integer,text,boolean,boolean)'::regprocedure,
  $a$  order by y.created_at desc limit 1;$a$,
  $b$  order by (x.state not in ('no_device','finished')) desc, y.created_at desc limit 1;$b$);

-- (4) 2FA per panel session, including Microsoft sign-ins.
alter table nazaha.auth_sessions add column if not exists mfa boolean not null default false;
update nazaha.auth_sessions s set mfa = true from nazaha.accounts a
  where a.id = s.account_id and a.role in ('admin','dean') and s.revoked_at is null and s.expires_at > now();
select nazaha._patch('nazaha.auth(text,text[])'::regprocedure,
  $a$declare r nazaha.ctx; v_hash bytea; v_last timestamptz; v_dev_revoked timestamptz;$a$,
  $b$declare r nazaha.ctx; v_hash bytea; v_last timestamptz; v_dev_revoked timestamptz; v_mfa boolean;$b$);
select nazaha._patch('nazaha.auth(text,text[])'::regprocedure,
  $a$s.last_used_at, d.revoked_at
    into r.account_id, r.institution_id, r.role, r.device_id, r.full_name, v_last, v_dev_revoked$a$,
  $b$s.last_used_at, d.revoked_at, s.mfa
    into r.account_id, r.institution_id, r.role, r.device_id, r.full_name, v_last, v_dev_revoked, v_mfa$b$);
select nazaha._patch('nazaha.auth(text,text[])'::regprocedure,
  $a$    raise exception 'NZ_2FA_REQUIRED' using errcode = '42501';
  end if;$a$,
  $b$    raise exception 'NZ_2FA_REQUIRED' using errcode = '42501';
  end if;
  -- Panel functions (not proctor app calls) require a session that passed OTP.
  if p_roles is not null and r.role in ('admin','dean') and not ('proctor' = any(p_roles)) and not coalesce(v_mfa, false) then
    raise exception 'NZ_OTP_REQUIRED' using errcode = '42501';
  end if;$b$);
select nazaha._patch('public.nz_login(text,text,text,jsonb,text)'::regprocedure,
  $a$declare v_inst uuid; a nazaha.accounts;$a$, $b$declare v_inst uuid; a nazaha.accounts; v_res jsonb;$b$);
select nazaha._patch('public.nz_login(text,text,text,jsonb,text)'::regprocedure,
  $a$  perform nazaha.rate_log(v_key, true);
  return nazaha.issue_login(a.id, p_device);$a$,
  $b$  perform nazaha.rate_log(v_key, true);
  v_res := nazaha.issue_login(a.id, p_device);
  if a.role in ('admin','dean') and nazaha.admin_has_2fa(a.id) then
    update nazaha.auth_sessions set mfa = true where token_hash = nazaha.hash_token(v_res->>'token');
  end if;
  return v_res;$b$);
select nazaha._patch('public.nz_admin_2fa_enable(text,text)'::regprocedure,
  $a$  update nazaha.admin_totp set enabled = true where account_id = c.account_id;$a$,
  $b$  update nazaha.admin_totp set enabled = true where account_id = c.account_id;
  update nazaha.auth_sessions set mfa = true where token_hash = nazaha.hash_token(p_token);$b$);
select nazaha._patch('public.nz_demo_admin_login(jsonb)'::regprocedure,
  $a$declare v_inst uuid; v_acc uuid;$a$, $b$declare v_inst uuid; v_acc uuid; v_res jsonb;$b$);
select nazaha._patch('public.nz_demo_admin_login(jsonb)'::regprocedure,
  $a$  return nazaha.issue_login(v_acc, coalesce(p_device, '{}'::jsonb));$a$,
  $b$  v_res := nazaha.issue_login(v_acc, coalesce(p_device, '{}'::jsonb));
  update nazaha.auth_sessions set mfa = true where token_hash = nazaha.hash_token(v_res->>'token');
  return v_res;$b$);

-- After a Microsoft sign-in, a valid OTP upgrades the session itself.
create or replace function public.nz_verify_otp(p_token text, p_code text)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare c nazaha.ctx; v_key text;
begin
  c := nazaha.auth(p_token);
  if c.role not in ('admin','dean') then raise exception 'NZ_FORBIDDEN' using errcode = '42501'; end if;
  v_key := 'otp:' || c.account_id::text;
  perform nazaha.rate_check(v_key);
  if not nazaha.totp_check(c.account_id, p_code) then
    perform nazaha.rate_log(v_key, false); return jsonb_build_object('error', 'NZ_BAD_OTP');
  end if;
  perform nazaha.rate_log(v_key, true);
  update nazaha.auth_sessions set mfa = true where token_hash = nazaha.hash_token(p_token);
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.nz_verify_otp(text,text) from public;
grant execute on function public.nz_verify_otp(text,text) to anon, authenticated;

-- (3) Owners are bound to their immutable Microsoft oid on first sign-in, not just the email.
alter table nazaha.platform_owners add column if not exists ms_oid text;
drop function if exists public.nz_owner_issue(text, text, text);
create or replace function public.nz_owner_issue(p_email text, p_platform text, p_tenant text, p_oid text)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare o nazaha.platform_owners; i nazaha.institutions; v_token text := nazaha.new_token(); v_ttl interval;
  v_mail text := lower(trim(coalesce(p_email,''))); v_domain text; v_oid text := lower(trim(coalesce(p_oid,'')));
begin
  v_domain := split_part(v_mail, '@', 2);
  select * into o from nazaha.platform_owners where email = v_mail for update;
  if not found or v_oid !~ '^[0-9a-f-]{36}$' then raise exception 'NZ_NOT_OWNER' using errcode = '42501'; end if;
  select * into i from nazaha.institutions where lower(coalesce(p_tenant,'')) = any(ms_tenant_ids) limit 1;
  if not found or not (v_domain = any(i.ms_domains) or (i.email_domain is not null
       and (v_domain = lower(i.email_domain) or v_domain like '%.' || lower(i.email_domain)))) then
    raise exception 'NZ_NOT_OWNER' using errcode = '42501';
  end if;
  if o.ms_oid is null then
    update nazaha.platform_owners set ms_oid = v_oid where email = o.email;
  elsif o.ms_oid <> v_oid then
    raise exception 'NZ_NOT_OWNER' using errcode = '42501';
  end if;
  v_ttl := case when p_platform in ('ios','android') then interval '30 days' else interval '12 hours' end;
  insert into nazaha.owner_sessions(token_hash, email, platform, expires_at, last_seen_at)
  values (nazaha.hash_token(v_token), o.email, left(coalesce(p_platform,'web'), 20), now() + v_ttl, now());
  delete from nazaha.owner_sessions where expires_at < now() - interval '7 days';
  return jsonb_build_object('owner_token', v_token, 'owner', jsonb_build_object('email', o.email, 'full_name', o.full_name));
end $$;
revoke all on function public.nz_owner_issue(text, text, text, text) from public, anon, authenticated;
grant execute on function public.nz_owner_issue(text, text, text, text) to service_role;

-- (5) A tenant id belongs to one institution; panel sign-in checks the email domain.
select nazaha._patch('public.nz_owner_create_institution(text,text,text,text,text,boolean)'::regprocedure,
  $a$  if exists (select 1 from nazaha.institutions where code = v_code) then raise exception 'NZ_CODE_TAKEN' using errcode = '23505'; end if;$a$,
  $b$  if exists (select 1 from nazaha.institutions where code = v_code) then raise exception 'NZ_CODE_TAKEN' using errcode = '23505'; end if;
  if v_tenant is not null and exists (select 1 from nazaha.institutions where v_tenant = any(ms_tenant_ids)) then
    raise exception 'NZ_TENANT_TAKEN' using errcode = '23505';
  end if;$b$);
select nazaha._patch('public.nz_panel_login_external(text,text,jsonb)'::regprocedure,
  $a$  if not found then raise exception 'NZ_MS_TENANT_UNKNOWN' using errcode = '28000'; end if;$a$,
  $b$  if not found then raise exception 'NZ_MS_TENANT_UNKNOWN' using errcode = '28000'; end if;
  if not (split_part(v_email,'@',2) = any(i.ms_domains) or (i.email_domain is not null
       and (split_part(v_email,'@',2) = lower(i.email_domain) or split_part(v_email,'@',2) like '%.' || lower(i.email_domain)))) then
    raise exception 'NZ_NOT_ADMIN' using errcode = '28000';
  end if;$b$);

-- (9) Link by student number only for student-domain emails.
select nazaha._patch('public.nz_login_external(text,jsonb,text,text)'::regprocedure,
  $a$  if v_local ~ '^\d{4,12}$' then
    v_num := v_local;$a$,
  $b$  if v_local ~ '^\d{4,12}$' and (v_domain like 'std.%' or v_domain like 'student.%' or v_domain like 'students.%') then
    v_num := v_local;$b$);

-- (P1) Medical notes are no longer broadcast with every poll: a flag only, text on a logged request.
select nazaha._patch('public.nz_session_state(text,uuid)'::regprocedure,
  $a$        'medical_note', (select note from nazaha.medical_exceptions m
                         where m.account_id = a.id and (m.valid_until is null or m.valid_until >= current_date))$a$,
  $b$        'has_medical', exists (select 1 from nazaha.medical_exceptions m
                         where m.account_id = a.id and (m.valid_until is null or m.valid_until >= current_date))$b$);
create or replace function public.nz_medical_note(p_token text, p_session_id uuid, p_account_id uuid)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare c nazaha.ctx; s nazaha.sessions; v_note text;
begin
  c := nazaha.auth(p_token, array['proctor','admin']);
  s := nazaha.proctor_session(c, p_session_id);
  if not exists (select 1 from nazaha.session_students where session_id = s.id and account_id = p_account_id) then
    raise exception 'NZ_NOT_FOUND' using errcode = 'P0002';
  end if;
  select note into v_note from nazaha.medical_exceptions m
  where m.account_id = p_account_id and (m.valid_until is null or m.valid_until >= current_date);
  if v_note is not null then
    insert into nazaha.events(session_id, account_id, actor_id, type, source) values (s.id, p_account_id, c.account_id, 'medical_viewed', 'proctor');
  end if;
  return jsonb_build_object('note', v_note);
end $$;
revoke all on function public.nz_medical_note(text,uuid,uuid) from public;
grant execute on function public.nz_medical_note(text,uuid,uuid) to anon, authenticated;

drop function nazaha._patch(regprocedure, text, text);
