-- Push notifications for proctors: an alert rings the proctor's phone with the screen off or the app
-- closed. Until now an alert reached him only as a local notification raised by his own running app.
--
-- A proctor's phone registers its APNs token when it opens a session. When a student's alert opens in a
-- running session, a trigger queues one row per proctor phone of that session. The nz-push Edge Function
-- claims the queue as the service role and sends to Apple. A row waits six seconds first: a proctor's app
-- that is alive polls every three seconds, tells the server it has the alert (nz_push_seen), raises its
-- own notification, and the push is dropped, so the phone rings once.
-- The queue holds no name and no student number, and neither does what is sent to Apple.
-- Rollback: supabase/rollback/054_push.sql

create table nazaha.push_tokens (
  device_id uuid primary key references nazaha.devices(id) on delete cascade,
  account_id uuid not null references nazaha.accounts(id) on delete cascade,
  token text not null unique,
  platform text not null check (platform = 'ios'),
  apns_env text not null check (apns_env in ('production', 'sandbox')),
  lang text not null check (lang in ('ar', 'en')),
  -- Server time of the last list this phone's app showed an alert from.
  seen_at timestamptz,
  updated_at timestamptz not null default now()
);
create index push_tokens_account_idx on nazaha.push_tokens (account_id);
alter table nazaha.push_tokens enable row level security;

create table nazaha.push_outbox (
  id bigint generated always as identity primary key,
  session_id uuid not null references nazaha.sessions(id) on delete cascade,
  student_id uuid not null references nazaha.accounts(id) on delete cascade,
  device_id uuid not null references nazaha.push_tokens(device_id) on delete cascade,
  kind text not null,
  seat text,
  created_at timestamptz not null default clock_timestamp(),
  due_at timestamptz not null,
  attempts integer not null default 0,
  unique (device_id, session_id, student_id)
);
create index push_outbox_due_idx on nazaha.push_outbox (due_at);
create index push_outbox_session_idx on nazaha.push_outbox (session_id);
create index push_outbox_student_idx on nazaha.push_outbox (student_id);
alter table nazaha.push_outbox enable row level security;

-- A silent phone, a phone out of exam mode and a power-off request are judged from the clock, not stored
-- as alerts, so no trigger sees them. The queue judges them itself and remembers here what it already
-- rang for, so a state that lasts rings once.
create table nazaha.push_derived (
  session_id uuid not null references nazaha.sessions(id) on delete cascade,
  student_id uuid not null references nazaha.accounts(id) on delete cascade,
  kind text not null,
  primary key (session_id, student_id)
);
alter table nazaha.push_derived enable row level security;

revoke all on nazaha.push_tokens, nazaha.push_outbox, nazaha.push_derived from public, anon, authenticated;

-- The identifier a push and the app's own notification share, so one replaces the other on the phone.
create function nazaha.push_alert_id(p_session uuid, p_student uuid) returns text
language sql immutable set search_path = '' as $$
  select md5(p_session::text || ':' || p_student::text)
$$;

create function nazaha.tg_push_alert() returns trigger
language plpgsql security definer set search_path = '' as $$
declare s nazaha.sessions;
begin
  select * into s from nazaha.sessions where id = new.session_id;
  -- Only what the live list shows as this alert: a decided violation, a released student and the
  -- states security test mode hides ring nobody. A proctor's own sweep result is in his hand already.
  if s.status <> 'running' or s.ends_at <= now() or new.alert = 'device_detected'
     or nazaha.student_status(new, s) <> new.alert
     or exists (select 1 from nazaha.accounts a where a.id = new.account_id and a.is_demo and a.faculty = 'بوت') then
    return null;
  end if;
  -- Replaced by a new row, not updated: the sender is woken by inserts.
  delete from nazaha.push_outbox where session_id = new.session_id and student_id = new.account_id;
  insert into nazaha.push_outbox(session_id, student_id, device_id, kind, seat, due_at)
  select new.session_id, new.account_id, t.device_id, new.alert, new.seat, clock_timestamp() + interval '6 seconds'
  from nazaha.session_proctors p
  join nazaha.accounts a on a.id = p.account_id and a.active and a.deleted_at is null
  join nazaha.push_tokens t on t.account_id = p.account_id
  join nazaha.devices d on d.id = t.device_id and d.revoked_at is null
  where p.session_id = new.session_id
    and exists (select 1 from nazaha.auth_sessions x
                where x.device_id = t.device_id and x.revoked_at is null and x.expires_at > now());
  return null;
exception when others then
  -- Recording the alert matters more than ringing for it: the student's event must never fail here.
  return null;
end $$;

create trigger push_alert after update of alert on nazaha.session_students
  for each row when (new.alert is not null and new.alert is distinct from old.alert)
  execute function nazaha.tg_push_alert();

-- Signing out, a new sign-in elsewhere and a revoked phone all end the auth session.
create function nazaha.tg_push_signed_out() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from nazaha.push_tokens t
  where t.device_id = new.device_id
    and not exists (select 1 from nazaha.auth_sessions x
                    where x.device_id = new.device_id and x.revoked_at is null and x.expires_at > now());
  return null;
end $$;

create trigger push_signed_out after update of revoked_at on nazaha.auth_sessions
  for each row when (new.revoked_at is not null and old.revoked_at is null and new.device_id is not null)
  execute function nazaha.tg_push_signed_out();

create function public.nz_push_register(p_token text, p_push_token text, p_platform text, p_env text, p_lang text)
returns void language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx;
begin
  c := nazaha.auth(p_token, array['proctor', 'admin']);
  if c.device_id is null or p_platform is distinct from 'ios'
     or p_env is null or p_env not in ('production', 'sandbox')
     or p_lang is null or p_lang not in ('ar', 'en')
     or p_push_token is null or p_push_token !~ '^[0-9a-f]{64,200}$' then
    raise exception 'NZ_BAD_INPUT' using errcode = '22023';
  end if;
  -- A phone handed to a colleague: its token follows whoever signed in last.
  delete from nazaha.push_tokens where token = p_push_token and device_id <> c.device_id;
  insert into nazaha.push_tokens(device_id, account_id, token, platform, apns_env, lang)
  values (c.device_id, c.account_id, p_push_token, p_platform, p_env, p_lang)
  on conflict (device_id) do update
    set account_id = excluded.account_id, token = excluded.token, apns_env = excluded.apns_env,
        lang = excluded.lang, updated_at = now();
end $$;

create function public.nz_push_unregister(p_token text)
returns void language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx;
begin
  c := nazaha.auth(p_token);
  delete from nazaha.push_tokens where device_id = c.device_id;
end $$;

-- The app shows the alerts of the list it fetched at p_at; pushes for those are not sent to this phone.
create function public.nz_push_seen(p_token text, p_at timestamptz)
returns void language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx;
begin
  c := nazaha.auth(p_token, array['proctor', 'admin']);
  update nazaha.push_tokens set seen_at = least(p_at, now())
  where device_id = c.device_id and p_at is not null;
end $$;

-- Hands out the pushes that are due. A claimed row is leased, not removed: if the sender dies it comes
-- up again after 5, 10, 20... seconds. `next_ms` tells the sender when to ask again.
create function public.nz_push_claim(p_limit integer default 50)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_rows jsonb; v_next numeric;
begin
  -- A late ring is worse than none.
  delete from nazaha.push_outbox where created_at < now() - interval '2 minutes';
  -- A clock-judged state that has passed may ring again if it comes back.
  delete from nazaha.push_derived d
  where not exists (select 1 from nazaha.session_students ss join nazaha.sessions s on s.id = ss.session_id
                    where ss.session_id = d.session_id and ss.account_id = d.student_id
                      and s.status = 'running' and s.ends_at > now() and nazaha.student_status(ss, s) = d.kind);
  -- Judged here because nothing else runs when every proctor's app is asleep: the scheduled call of
  -- nz-push reaches this at least once a minute. Only sessions with a phone to ring are looked at.
  with judged as (
    select ss.session_id, ss.account_id, ss.seat, nazaha.student_status(ss, s) as kind
    from nazaha.session_students ss
    join nazaha.sessions s on s.id = ss.session_id
    where s.status = 'running' and s.ends_at > now()
      and ss.alert is null and not ss.violation and ss.state not in ('finished', 'no_device')
      and exists (select 1 from nazaha.session_proctors p join nazaha.push_tokens t on t.account_id = p.account_id
                  where p.session_id = s.id)
      and not exists (select 1 from nazaha.accounts a where a.id = ss.account_id and a.is_demo and a.faculty = 'بوت')
  ), fresh as (
    insert into nazaha.push_derived(session_id, student_id, kind)
    select j.session_id, j.account_id, j.kind from judged j
    where j.kind in ('offline', 'not_locked', 'power_requested')
    on conflict (session_id, student_id) do update set kind = excluded.kind
      where nazaha.push_derived.kind <> excluded.kind
    returning session_id, student_id, kind
  )
  insert into nazaha.push_outbox(session_id, student_id, device_id, kind, seat, due_at)
  select f.session_id, f.student_id, t.device_id, f.kind, ss.seat, clock_timestamp() + interval '6 seconds'
  from fresh f
  join nazaha.session_students ss on ss.session_id = f.session_id and ss.account_id = f.student_id
  join nazaha.session_proctors p on p.session_id = f.session_id
  join nazaha.accounts a on a.id = p.account_id and a.active and a.deleted_at is null
  join nazaha.push_tokens t on t.account_id = p.account_id
  join nazaha.devices d on d.id = t.device_id and d.revoked_at is null
  where exists (select 1 from nazaha.auth_sessions x
                where x.device_id = t.device_id and x.revoked_at is null and x.expires_at > now())
  on conflict (device_id, session_id, student_id) do nothing;
  -- Settled meanwhile, or the session ended.
  delete from nazaha.push_outbox o
  where not exists (select 1 from nazaha.session_students ss join nazaha.sessions s on s.id = ss.session_id
                    where ss.session_id = o.session_id and ss.account_id = o.student_id
                      and s.status = 'running' and nazaha.student_status(ss, s) = o.kind);
  -- This phone's app has the alert and raised its own notification.
  delete from nazaha.push_outbox o using nazaha.push_tokens t
  where t.device_id = o.device_id and t.seen_at >= o.created_at;

  with due as (
    select o.id from nazaha.push_outbox o
    where o.due_at <= now()
    order by o.due_at
    limit least(greatest(coalesce(p_limit, 50), 1), 200)
    for update skip locked
  ), claimed as (
    update nazaha.push_outbox o
    set attempts = o.attempts + 1, due_at = now() + interval '5 seconds' * power(2, o.attempts)
    from due where o.id = due.id
    returning o.*
  )
  select jsonb_agg(jsonb_build_object(
           'id', c.id, 'token', t.token, 'env', t.apns_env, 'lang', t.lang, 'kind', c.kind, 'seat', c.seat,
           'session', c.session_id, 'exam', coalesce(s.course_name, s.hall_name),
           'alert_id', nazaha.push_alert_id(c.session_id, c.student_id)) order by c.id)
    into v_rows
  from claimed c
  join nazaha.push_tokens t on t.device_id = c.device_id
  join nazaha.sessions s on s.id = c.session_id;

  select extract(epoch from min(due_at) - now()) * 1000 into v_next from nazaha.push_outbox;
  return jsonb_build_object('rows', coalesce(v_rows, '[]'::jsonb), 'next_ms', (case when v_next is not null then greatest(v_next, 0) end)::int);
end $$;

-- What became of each claimed push: `sent` and `drop` remove it, `retry` leaves it to its lease, and
-- `gone` (Apple no longer knows the token) removes the token and with it every push queued for it.
create function public.nz_push_done(p_ids bigint[], p_results text[])
returns void language plpgsql security definer set search_path = '' as $$
begin
  if coalesce(cardinality(p_ids), 0) <> coalesce(cardinality(p_results), 0) then
    raise exception 'NZ_BAD_INPUT' using errcode = '22023';
  end if;
  delete from nazaha.push_tokens t using nazaha.push_outbox o, unnest(p_ids, p_results) r(id, result)
  where o.id = r.id and r.result = 'gone' and t.device_id = o.device_id;
  delete from nazaha.push_outbox o using unnest(p_ids, p_results) r(id, result)
  where o.id = r.id and r.result in ('sent', 'drop');
end $$;

revoke all on function nazaha.push_alert_id(uuid, uuid) from public, anon, authenticated;
revoke all on function nazaha.tg_push_alert() from public, anon, authenticated;
revoke all on function nazaha.tg_push_signed_out() from public, anon, authenticated;
revoke all on function public.nz_push_claim(integer) from public, anon, authenticated;
revoke all on function public.nz_push_done(bigint[], text[]) from public, anon, authenticated;
grant execute on function public.nz_push_claim(integer), public.nz_push_done(bigint[], text[]) to service_role;
