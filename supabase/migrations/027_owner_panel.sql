-- 027: لوحة المالك (صاحب النظام) بحساب Microsoft، ودخول لوحة الجامعة بحساب Microsoft للمدراء
-- المالك جلساته منفصلة تماماً عن حسابه كطالب (ما بتطلّعه من التطبيق ولا بتغيّر جهازه).

create table if not exists nazaha.platform_owners (
  email text primary key check (email = lower(email)),
  full_name text,
  created_at timestamptz not null default now()
);
alter table nazaha.platform_owners enable row level security;

create table if not exists nazaha.owner_sessions (
  token_hash bytea primary key,
  email text not null references nazaha.platform_owners(email) on delete cascade,
  platform text,
  created_at timestamptz not null default now(),
  last_seen_at timestamptz,
  expires_at timestamptz not null,
  revoked_at timestamptz
);
alter table nazaha.owner_sessions enable row level security;
create index if not exists owner_sessions_email_idx on nazaha.owner_sessions(email);

insert into nazaha.platform_owners(email, full_name) values ('2620387@std.hu.edu.jo', 'محمد شنيك')
on conflict (email) do nothing;

-- بيستدعيها نظام الدخول بعد ما يتحقق من توقيع Microsoft (service_role بس)
create or replace function public.nz_owner_issue(p_email text, p_platform text default 'web')
returns jsonb language plpgsql security definer set search_path to '' as $$
declare o nazaha.platform_owners; v_token text := nazaha.new_token(); v_ttl interval;
begin
  select * into o from nazaha.platform_owners where email = lower(trim(p_email));
  if not found then raise exception 'NZ_NOT_OWNER' using errcode = '42501'; end if;
  v_ttl := case when p_platform in ('ios','android') then interval '30 days' else interval '12 hours' end;
  insert into nazaha.owner_sessions(token_hash, email, platform, expires_at, last_seen_at)
  values (nazaha.hash_token(v_token), o.email, left(p_platform, 20), now() + v_ttl, now());
  delete from nazaha.owner_sessions where expires_at < now() - interval '7 days';
  return jsonb_build_object('owner_token', v_token, 'owner', jsonb_build_object('email', o.email, 'full_name', o.full_name));
end $$;
revoke all on function public.nz_owner_issue(text, text) from public, anon, authenticated;
grant execute on function public.nz_owner_issue(text, text) to service_role;

create or replace function nazaha.owner_auth(p_token text) returns text
language plpgsql security definer set search_path to '' as $$
declare v_email text;
begin
  update nazaha.owner_sessions set last_seen_at = now()
  where token_hash = nazaha.hash_token(coalesce(p_token, '')) and revoked_at is null and expires_at > now()
  returning email into v_email;
  if v_email is null then raise exception 'NZ_FORBIDDEN' using errcode = '42501'; end if;
  return v_email;
end $$;

-- لوحة الجامعة بحساب Microsoft: للمدير ومسؤول الكلية الموجودين بس، وما بتسجّل حدا جديد
create or replace function public.nz_panel_login_external(p_email text, p_tenant text, p_device jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare i nazaha.institutions; a nazaha.accounts; v_email text := lower(trim(coalesce(p_email,'')));
begin
  select * into i from nazaha.institutions where lower(coalesce(p_tenant,'')) = any(ms_tenant_ids) limit 1;
  if not found then raise exception 'NZ_MS_TENANT_UNKNOWN' using errcode = '28000'; end if;
  select * into a from nazaha.accounts
  where institution_id = i.id and lower(email) = v_email and role in ('admin','dean') and active and deleted_at is null;
  if not found then raise exception 'NZ_NOT_ADMIN' using errcode = '28000'; end if;
  return nazaha.issue_login(a.id, coalesce(p_device, '{}'::jsonb));
end $$;
revoke all on function public.nz_panel_login_external(text, text, jsonb) from public, anon, authenticated;
grant execute on function public.nz_panel_login_external(text, text, jsonb) to service_role;

-- نظرة عامة: كل الجامعات واستخدامها (للتأجير والفواتير)
create or replace function public.nz_owner_overview(p_token text, p_from date default null, p_to date default null)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare v_email text; v_from date := coalesce(p_from, current_date - 120); v_to date := coalesce(p_to, current_date);
begin
  v_email := nazaha.owner_auth(p_token);
  if v_to < v_from or v_to - v_from > 731 then raise exception 'NZ_BAD_RANGE'; end if;
  return jsonb_build_object('owner', v_email, 'from', v_from, 'to', v_to,
    'institutions', coalesce((select jsonb_agg(j order by (j->>'active_students')::int desc, j->>'name') from (
      select jsonb_build_object(
        'id', i.id, 'code', i.code, 'name', i.name, 'email_domain', i.email_domain, 'created_at', i.created_at,
        'ms_enabled', coalesce(array_length(i.ms_tenant_ids,1),0) > 0, 'auto_enroll', i.ms_auto_enroll,
        'students', (select count(*) from nazaha.accounts a where a.institution_id = i.id and a.role = 'student' and not a.is_demo and a.deleted_at is null),
        'proctors', (select count(*) from nazaha.accounts a where a.institution_id = i.id and a.role = 'proctor' and not a.is_demo and a.deleted_at is null),
        'admins', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'full_name', a.full_name, 'email', a.email, 'role', a.role, 'active', a.active)), '[]'::jsonb)
                   from nazaha.accounts a where a.institution_id = i.id and a.role in ('admin','dean') and not a.is_demo and a.deleted_at is null),
        'sessions', (select count(*) from nazaha.sessions s where s.institution_id = i.id
                       and (s.created_at at time zone 'Asia/Amman')::date between v_from and v_to),
        'active_students', (select count(distinct ss.account_id) from nazaha.session_students ss
                       join nazaha.sessions s on s.id = ss.session_id join nazaha.accounts a on a.id = ss.account_id
                       where s.institution_id = i.id and not a.is_demo
                         and (s.created_at at time zone 'Asia/Amman')::date between v_from and v_to),
        'violations', (select count(*) from nazaha.session_students ss join nazaha.sessions s on s.id = ss.session_id
                       where s.institution_id = i.id and ss.violation
                         and (s.created_at at time zone 'Asia/Amman')::date between v_from and v_to),
        'last_session_at', (select max(s.created_at) from nazaha.sessions s where s.institution_id = i.id)
      ) j from nazaha.institutions i) q), '[]'::jsonb));
end $$;

-- إضافة جامعة جديدة
create or replace function public.nz_owner_create_institution(p_token text, p_code text, p_name text,
  p_email_domain text default null, p_ms_tenant text default null, p_auto_enroll boolean default true)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare v_email text; v_id uuid; v_code text := lower(trim(coalesce(p_code,''))); v_dom text := nullif(lower(trim(coalesce(p_email_domain,''))),'');
  v_tenant text := nullif(lower(trim(coalesce(p_ms_tenant,''))),'');
begin
  v_email := nazaha.owner_auth(p_token);
  if v_code !~ '^[a-z][a-z0-9-]{1,19}$' or length(trim(coalesce(p_name,''))) < 3 then raise exception 'NZ_BAD_INPUT' using errcode = '22023'; end if;
  if v_dom is not null and v_dom !~ '^[a-z0-9-]+(\.[a-z0-9-]+)+$' then raise exception 'NZ_BAD_INPUT' using errcode = '22023'; end if;
  if v_tenant is not null and v_tenant !~ '^[0-9a-f-]{36}$' then raise exception 'NZ_BAD_INPUT' using errcode = '22023'; end if;
  if exists (select 1 from nazaha.institutions where code = v_code) then raise exception 'NZ_CODE_TAKEN' using errcode = '23505'; end if;
  insert into nazaha.institutions(code, name, email_domain, ms_tenant_ids, ms_domains, ms_auto_enroll)
  values (v_code, left(trim(p_name), 120), v_dom, case when v_tenant is null then '{}'::text[] else array[v_tenant] end, '{}'::text[], coalesce(p_auto_enroll, true))
  returning id into v_id;
  insert into nazaha.events(type, detail, source) values ('institution_created', jsonb_build_object('code', v_code, 'by', v_email), 'system');
  return jsonb_build_object('id', v_id);
end $$;

-- إضافة مدير لجامعة (بيدخل لوحة الجامعة بحساب Microsoft بنفس الإيميل، وبعدين بيفعّل التحقق بخطوتين)
create or replace function public.nz_owner_add_admin(p_token text, p_institution uuid, p_full_name text, p_email text)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare v_owner text; v_id uuid; v_mail text := lower(trim(coalesce(p_email,'')));
begin
  v_owner := nazaha.owner_auth(p_token);
  if not exists (select 1 from nazaha.institutions where id = p_institution) then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  if v_mail !~ '^[^@\s]{1,64}@[a-z0-9.-]{3,190}$' or length(trim(coalesce(p_full_name,''))) < 3 then raise exception 'NZ_BAD_INPUT' using errcode = '22023'; end if;
  select id into v_id from nazaha.accounts where institution_id = p_institution and lower(email) = v_mail;
  if v_id is not null then
    if exists (select 1 from nazaha.session_students where account_id = v_id) then raise exception 'NZ_EMAIL_TAKEN' using errcode = '23505'; end if;
    update nazaha.accounts set role = 'admin', full_name = left(trim(p_full_name),120), active = true, deleted_at = null, updated_at = now() where id = v_id;
    update nazaha.auth_sessions set revoked_at = now() where account_id = v_id and revoked_at is null;
  else
    insert into nazaha.accounts(institution_id, role, full_name, email) values (p_institution, 'admin', left(trim(p_full_name),120), v_mail)
    returning id into v_id;
  end if;
  insert into nazaha.events(account_id, type, detail, source) values (v_id, 'admin_added_by_owner', jsonb_build_object('by', v_owner), 'system');
  return jsonb_build_object('id', v_id);
end $$;

create or replace function public.nz_owner_set_admin_active(p_token text, p_account uuid, p_active boolean)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare v_owner text;
begin
  v_owner := nazaha.owner_auth(p_token);
  update nazaha.accounts set active = coalesce(p_active, false), updated_at = now() where id = p_account and role in ('admin','dean');
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  if not coalesce(p_active, false) then update nazaha.auth_sessions set revoked_at = now() where account_id = p_account and revoked_at is null; end if;
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.nz_owner_logout(p_token text) returns jsonb
language plpgsql security definer set search_path to '' as $$
begin
  update nazaha.owner_sessions set revoked_at = now() where token_hash = nazaha.hash_token(coalesce(p_token,''));
  return jsonb_build_object('ok', true);
end $$;

revoke all on function public.nz_owner_overview(text,date,date) from public;
revoke all on function public.nz_owner_create_institution(text,text,text,text,text,boolean) from public;
revoke all on function public.nz_owner_add_admin(text,uuid,text,text) from public;
revoke all on function public.nz_owner_set_admin_active(text,uuid,boolean) from public;
revoke all on function public.nz_owner_logout(text) from public;
grant execute on function public.nz_owner_overview(text,date,date) to anon, authenticated;
grant execute on function public.nz_owner_create_institution(text,text,text,text,text,boolean) to anon, authenticated;
grant execute on function public.nz_owner_add_admin(text,uuid,text,text) to anon, authenticated;
grant execute on function public.nz_owner_set_admin_active(text,uuid,boolean) to anon, authenticated;
grant execute on function public.nz_owner_logout(text) to anon, authenticated;
