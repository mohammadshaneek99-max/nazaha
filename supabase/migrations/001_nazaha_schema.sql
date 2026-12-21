-- =====================================================================
-- Nazaha: exam integrity platform
-- 001: schema and tables
-- All tables live in the `nazaha` schema, which is not exposed through the API.
-- The only access path is the SECURITY DEFINER public.nz_* functions.
-- =====================================================================

create schema if not exists nazaha;
revoke all on schema nazaha from public, anon, authenticated;

-- ---------- Institutions ----------
create table nazaha.institutions (
  id            uuid primary key default gen_random_uuid(),
  code          text not null unique check (code ~ '^[a-z0-9-]{2,32}$'),
  name          text not null,
  email_domain  text,  -- maps Microsoft sign-ins to the institution
  settings      jsonb not null default '{}'::jsonb,
  created_at    timestamptz not null default now()
);

-- ---------- Accounts ----------
create table nazaha.accounts (
  id                 uuid primary key default gen_random_uuid(),
  institution_id     uuid not null references nazaha.institutions(id) on delete cascade,
  role               text not null check (role in ('student','proctor','admin')),
  university_number  text,
  full_name          text not null,
  faculty            text,
  email              text,
  password_hash      text,                 -- bcrypt
  verify_code_hash   text,  -- first-time activation code issued by the institution
  active             boolean not null default true,
  deleted_at         timestamptz,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  unique (institution_id, university_number)
);
create unique index accounts_email_uq on nazaha.accounts (institution_id, lower(email)) where email is not null;
create index accounts_role_idx on nazaha.accounts (institution_id, role);

-- ---------- Devices (one active device per account) ----------
create table nazaha.devices (
  id           uuid primary key default gen_random_uuid(),
  account_id   uuid not null references nazaha.accounts(id) on delete cascade,
  platform     text not null check (platform in ('android','ios','web','other')),
  model        text,
  app_version  text,
  qr_secret    text not null,  -- 32-byte hex secret for the rotating QR
  created_at   timestamptz not null default now(),
  last_seen_at timestamptz,
  revoked_at   timestamptz,
  revoked_reason text
);
create index devices_account_idx on nazaha.devices (account_id) where revoked_at is null;

-- ---------- Auth sessions ----------
create table nazaha.auth_sessions (
  token_hash   bytea primary key,  -- sha256 of the bearer token; the token itself is never stored
  account_id   uuid not null references nazaha.accounts(id) on delete cascade,
  device_id    uuid references nazaha.devices(id) on delete cascade,
  created_at   timestamptz not null default now(),
  expires_at   timestamptz not null,
  last_used_at timestamptz,
  revoked_at   timestamptz
);
create index auth_sessions_account_idx on nazaha.auth_sessions (account_id);

create table nazaha.login_attempts (
  id        bigserial primary key,
  key       text not null,
  ok        boolean not null,
  at        timestamptz not null default now()
);
create index login_attempts_key_idx on nazaha.login_attempts (key, at desc);

-- ---------- Halls and exams ----------
create table nazaha.halls (
  id              uuid primary key default gen_random_uuid(),
  institution_id  uuid not null references nazaha.institutions(id) on delete cascade,
  name            text not null,
  building        text,
  capacity        int,
  unique (institution_id, name)
);

create table nazaha.exams (
  id              uuid primary key default gen_random_uuid(),
  institution_id  uuid not null references nazaha.institutions(id) on delete cascade,
  course_name     text,
  course_code     text,
  hall_id         uuid references nazaha.halls(id) on delete set null,
  starts_at       timestamptz,
  duration_min    int not null default 60 check (duration_min between 5 and 480),
  proctor_id      uuid references nazaha.accounts(id) on delete set null,
  created_by      uuid references nazaha.accounts(id) on delete set null,
  created_at      timestamptz not null default now()
);
create index exams_inst_time_idx on nazaha.exams (institution_id, starts_at);

-- ---------- Medical exemptions ----------
create table nazaha.medical_exceptions (
  account_id   uuid primary key references nazaha.accounts(id) on delete cascade,
  note         text not null,
  valid_until  date,
  created_by   uuid references nazaha.accounts(id) on delete set null,
  created_at   timestamptz not null default now()
);

-- ---------- Exam sessions ----------
create table nazaha.sessions (
  id              uuid primary key default gen_random_uuid(),
  institution_id  uuid not null references nazaha.institutions(id) on delete cascade,
  exam_id         uuid references nazaha.exams(id) on delete set null,
  opened_by       uuid not null references nazaha.accounts(id),
  course_name     text,
  hall_name       text,
  duration_min    int not null check (duration_min between 5 and 480),
  status          text not null default 'preparing' check (status in ('preparing','running','ended')),
  join_code       text not null,  -- 6 digits, lets a second proctor join
  ble_code        int  not null check (ble_code between 1 and 65535),
  started_at      timestamptz,
  ends_at         timestamptz,
  ended_at        timestamptz,
  created_at      timestamptz not null default now()
);
create index sessions_inst_status_idx on nazaha.sessions (institution_id, status);
create unique index sessions_active_ble_uq on nazaha.sessions (ble_code) where status <> 'ended';
create unique index sessions_active_join_uq on nazaha.sessions (join_code) where status <> 'ended';

create table nazaha.session_proctors (
  session_id  uuid not null references nazaha.sessions(id) on delete cascade,
  account_id  uuid not null references nazaha.accounts(id) on delete cascade,
  joined_at   timestamptz not null default now(),
  primary key (session_id, account_id)
);

-- Per-student state within a session.
create table nazaha.session_students (
  session_id        uuid not null references nazaha.sessions(id) on delete cascade,
  account_id        uuid not null references nazaha.accounts(id) on delete cascade,
  device_id         uuid references nazaha.devices(id) on delete set null,
  seat              text,
  ble_id            int not null,
  state             text not null default 'checked_in' check (state in
                      ('checked_in','no_device','power_requested','powered_off','finished')),
  alert             text check (alert in
                      ('exit_attempt','not_locked','offline','unlocked_boot','device_detected','unexpected_shutdown')),
  alert_at          timestamptz,
  violation         boolean not null default false,
  excused           boolean not null default false,
  relock_requested  boolean not null default false,
  sweep_result      text check (sweep_result in ('clear','detected','skipped')),
  sweep_at          timestamptz,
  checked_in_at     timestamptz not null default now(),
  checked_in_by     uuid references nazaha.accounts(id),
  locked            boolean not null default false,
  screen_on         boolean,
  last_heartbeat_at timestamptz,
  last_ble_at       timestamptz,
  last_battery      int,
  last_status       text,
  primary key (session_id, account_id),
  unique (session_id, ble_id)
);
create index session_students_account_idx on nazaha.session_students (account_id);

-- Append-only audit trail of events and proctor decisions.
create table nazaha.events (
  id           bigserial primary key,
  session_id   uuid references nazaha.sessions(id) on delete cascade,
  account_id   uuid references nazaha.accounts(id) on delete set null,  -- subject student
  actor_id     uuid references nazaha.accounts(id) on delete set null,  -- who performed the action
  type         text not null,
  detail       jsonb not null default '{}'::jsonb,
  battery      int,
  source       text not null default 'device' check (source in ('device','ble','proctor','admin','system')),
  at           timestamptz not null default now()
);
create index events_session_idx on nazaha.events (session_id, at desc);
create index events_account_idx on nazaha.events (account_id, at desc);

-- Defence in depth: RLS on with no policies, so direct table access is denied.
do $$
declare t text;
begin
  for t in select tablename from pg_tables where schemaname = 'nazaha' loop
    execute format('alter table nazaha.%I enable row level security', t);
  end loop;
end $$;
