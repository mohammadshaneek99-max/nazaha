-- 046: students sign in with a six-digit code sent to their university address.
-- For universities with neither Microsoft nor Google sign-in. Staff keep their password.
-- Rollback: supabase/rollback/046_email_code_login.sql

alter table nazaha.institutions drop constraint institutions_login_method_check;
alter table nazaha.institutions add constraint institutions_login_method_check
  check (login_method in ('microsoft', 'password', 'email_code'));

-- Neither the address nor the code is kept in the clear.
create table nazaha.email_codes (
  id         bigint generated always as identity primary key,
  email_hash text not null check (email_hash ~ '^[0-9a-f]{64}$'),
  code_hash  text not null,
  attempts   int not null default 0,
  expires_at timestamptz not null,
  used_at    timestamptz,
  created_at timestamptz not null default now()
);
create index email_codes_email_idx on nazaha.email_codes (email_hash, expires_at);
create index email_codes_created_idx on nazaha.email_codes (created_at);
alter table nazaha.email_codes enable row level security;
revoke all on nazaha.email_codes from public, anon, authenticated;

create function nazaha.email_hash(p_email text) returns text
language sql immutable set search_path = '' as $$
  select encode(extensions.digest(p_email, 'sha256'), 'hex')
$$;
revoke all on function nazaha.email_hash(text) from public, anon, authenticated;

-- What a correct code would do for this address; a null action means it may not sign in this way.
-- The university is the one that owns the address, found the way nz_login_route finds it, so an
-- address of one university can never open an account in another.
create function nazaha.email_code_plan(p_email text, out institution_id uuid, out account_id uuid, out action text)
language plpgsql stable set search_path = '' as $$
declare
  i nazaha.institutions;
  a nazaha.accounts;
  v_local text := split_part(p_email, '@', 1);
  v_domain text := split_part(p_email, '@', 2);
begin
  select * into i from nazaha.institutions
  where v_domain = any(ms_domains)
     or v_domain = lower(email_domain)
     or right(v_domain, length(email_domain) + 1) = '.' || lower(email_domain)
  order by length(email_domain) desc nulls last
  limit 1;
  if not found or i.login_method <> 'email_code' then return; end if;
  institution_id := i.id;

  select * into a from nazaha.accounts x where x.institution_id = i.id and lower(x.email) = p_email limit 1;
  if found then
    account_id := a.id;
    if a.role <> 'student' then
      return;
    elsif a.deleted_at is not null and i.ms_auto_enroll then
      action := 'reactivate';
    elsif a.deleted_at is null and a.active then
      action := 'login';
    end if;
    return;
  end if;

  -- Same rule as Microsoft sign-in: only an address that is clearly a student's enrols itself.
  if not i.ms_auto_enroll
     or not (v_local ~ '^\d{4,12}$' or v_domain like 'std.%' or v_domain like 'student.%' or v_domain like 'students.%') then
    return;
  end if;
  if v_local ~ '^\d{4,12}$' then
    select * into a from nazaha.accounts x where x.institution_id = i.id and x.university_number = v_local;
    if found then
      account_id := a.id;
      -- A roster row waiting for its owner; anything else under that number is not his to take.
      if a.role = 'student' and a.email is null and a.active and a.deleted_at is null then action := 'link'; end if;
      return;
    end if;
  end if;
  action := 'enrol';
end $$;
revoke all on function nazaha.email_code_plan(text) from public, anon, authenticated;

-- Called by the nz-email-code function only: it returns the code in the clear for the mailer.
-- Every limit is checked before the account is looked at, so a refusal says nothing about the address.
-- p_ip is the student's address; request.headers here carries the calling function's own.
create function public.nz_email_code_request(p_email text, p_ip text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_email text := lower(trim(coalesce(p_email, '')));
  v_ip text := coalesce(nullif(left(trim(p_ip), 64), ''), 'unknown');
  v_key text;
  v_code text := nazaha.random_digits(6);
  v_hash text := extensions.crypt(v_code, extensions.gen_salt('bf', 4));
  v_cap int := coalesce((select (value->>'daily_cap')::int from nazaha.app_config where key = 'email_code'), 250);
  n_ip int; n_here int; n_email int; n_day int; v_last timestamptz;
  p record;
begin
  if v_email !~ '^[^@\s]{1,64}@[a-z0-9.-]{3,190}$' then
    raise exception 'NZ_BAD_EMAIL' using errcode = '22023';
  end if;
  v_key := 'ecreq:' || nazaha.email_hash(v_email);
  perform pg_advisory_xact_lock(hashtextextended(v_key, 0));

  select count(*) into n_ip from nazaha.login_attempts
  where at > now() - interval '15 minutes' and ip = v_ip and key like 'ecreq:%';
  select count(*) filter (where ip = v_ip and at > now() - interval '15 minutes'),
         count(*) filter (where at > now() - interval '15 minutes'),
         count(*),
         max(at) filter (where ip = v_ip)
    into n_here, n_email, n_day, v_last
  from nazaha.login_attempts where key = v_key and at > now() - interval '1 day';

  if v_last > now() - interval '60 seconds' then
    raise exception 'NZ_CODE_WAIT' using errcode = '54000';
  end if;
  -- One phone, one address, and one mailbox whoever asks: each has its own ceiling.
  if n_ip >= 60 or n_here >= 3 or n_email >= 6 then
    raise exception 'NZ_RATE' using errcode = '54000';
  end if;
  -- The free mail plan has a daily ceiling; stopping below it keeps the refusal visible to the student.
  if n_day >= 20 or (select count(*) from nazaha.email_codes where created_at > now() - interval '1 day') >= v_cap then
    raise exception 'NZ_MAIL_LIMIT' using errcode = '54000';
  end if;
  insert into nazaha.login_attempts(key, ok, ip) values (v_key, true, v_ip);

  delete from nazaha.email_codes where ctid = any (array(
    select ctid from nazaha.email_codes where created_at < now() - interval '1 day' limit 200));

  p := nazaha.email_code_plan(v_email);
  if p.action is null then return jsonb_build_object('send', false); end if;
  insert into nazaha.email_codes(email_hash, code_hash, expires_at)
  values (nazaha.email_hash(v_email), v_hash, now() + interval '10 minutes');
  return jsonb_build_object('send', true, 'to', v_email, 'code', v_code, 'minutes', 10,
    'university', (select name from nazaha.institutions where id = p.institution_id));
end $$;
revoke all on function public.nz_email_code_request(text, text) from public, anon, authenticated;
grant execute on function public.nz_email_code_request(text, text) to service_role;

-- One answer for an unknown address, a wrong code, a used code and an expired one.
create function public.nz_email_code_verify(p_email text, p_code text, p_device jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_email text := lower(trim(coalesce(p_email, '')));
  v_code text := regexp_replace(coalesce(p_code, ''), '\D', '', 'g');
  v_hash text := nazaha.email_hash(v_email);
  v_key text := 'ecode:' || v_hash;
  v_live bigint[]; v_ok boolean;
  p record;
begin
  perform nazaha.rate_check(v_key);
  select coalesce(array_agg(c.id), '{}'), coalesce(bool_or(c.code_hash = extensions.crypt(v_code, c.code_hash)), false)
    into v_live, v_ok
  from (select id, code_hash from nazaha.email_codes
        where email_hash = v_hash and used_at is null and expires_at > now() and attempts < 5
        for update) c;
  if cardinality(v_live) = 0 then
    -- Costs what a real comparison costs, so the reply time does not tell whether a code was sent.
    perform extensions.crypt(v_code, extensions.gen_salt('bf', 4));
  end if;
  if v_ok then
    -- Asked again: the account or the university's settings may have changed since the code was sent.
    p := nazaha.email_code_plan(v_email);
    v_ok := p.action is not null;
  end if;
  if not v_ok then
    update nazaha.email_codes set attempts = attempts + 1 where id = any(v_live);
    perform nazaha.rate_log(v_key, false);
    return jsonb_build_object('error', 'NZ_BAD_EMAIL_CODE');
  end if;

  if p.action = 'reactivate' then
    update nazaha.accounts set deleted_at = null, active = true, updated_at = now() where id = p.account_id;
  elsif p.action = 'link' then
    update nazaha.accounts set email = v_email, updated_at = now() where id = p.account_id;
  elsif p.action = 'enrol' then
    insert into nazaha.accounts(institution_id, role, university_number, full_name, email)
    values (p.institution_id, 'student', substring(v_email from '^(\d{4,12})@'), split_part(v_email, '@', 1), v_email)
    returning id into p.account_id;
    insert into nazaha.events(account_id, actor_id, type, detail, source)
    values (p.account_id, p.account_id, 'self_enrolled', jsonb_build_object('via', 'email_code'), 'system');
  end if;
  -- A correct code ends every other code sent to the same address.
  update nazaha.email_codes set used_at = now() where id = any(v_live);
  perform nazaha.rate_log(v_key, true);
  return nazaha.issue_login(p.account_id, p_device);
end $$;
revoke all on function public.nz_email_code_verify(text, text, jsonb) from public;
grant execute on function public.nz_email_code_verify(text, text, jsonb) to anon, authenticated, service_role;
