-- =====================================================================
-- نزاهة — نظام نزاهة الامتحانات
-- 001: المخطط والجداول
-- كل الجداول داخل مخطط nazaha غير المكشوف للواجهة البرمجية.
-- الوصول الوحيد يتم عبر دوال public.nz_* (انظر 002).
-- =====================================================================

create schema if not exists nazaha;
revoke all on schema nazaha from public, anon, authenticated;

-- ---------- المؤسسات (الجامعات) ----------
create table nazaha.institutions (
  id            uuid primary key default gen_random_uuid(),
  code          text not null unique check (code ~ '^[a-z0-9-]{2,32}$'),
  name          text not null,
  email_domain  text,                       -- لربط دخول Microsoft بالجامعة
  settings      jsonb not null default '{}'::jsonb,
  created_at    timestamptz not null default now()
);

-- ---------- الحسابات ----------
create table nazaha.accounts (
  id                 uuid primary key default gen_random_uuid(),
  institution_id     uuid not null references nazaha.institutions(id) on delete cascade,
  role               text not null check (role in ('student','proctor','admin')),
  university_number  text,
  full_name          text not null,
  faculty            text,
  email              text,
  password_hash      text,                 -- bcrypt
  verify_code_hash   text,                 -- رمز التفعيل الأول للطالب (مثلاً الرقم الوطني)
  active             boolean not null default true,
  deleted_at         timestamptz,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now(),
  unique (institution_id, university_number)
);
create unique index accounts_email_uq on nazaha.accounts (institution_id, lower(email)) where email is not null;
create index accounts_role_idx on nazaha.accounts (institution_id, role);

-- ---------- الأجهزة (ربط الحساب بجهاز واحد فعال) ----------
create table nazaha.devices (
  id           uuid primary key default gen_random_uuid(),
  account_id   uuid not null references nazaha.accounts(id) on delete cascade,
  platform     text not null check (platform in ('android','ios','web','other')),
  model        text,
  app_version  text,
  qr_secret    text not null,               -- hex, 32 بايت، لتوليد رمز QR المتغير
  created_at   timestamptz not null default now(),
  last_seen_at timestamptz,
  revoked_at   timestamptz,
  revoked_reason text
);
create index devices_account_idx on nazaha.devices (account_id) where revoked_at is null;

-- ---------- جلسات الدخول ----------
create table nazaha.auth_sessions (
  token_hash   bytea primary key,           -- sha256 للرمز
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

-- ---------- القاعات والامتحانات ----------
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
  course_name     text,                     -- اختياري: يمكن تركه فارغاً
  course_code     text,
  hall_id         uuid references nazaha.halls(id) on delete set null,
  starts_at       timestamptz,
  duration_min    int not null default 60 check (duration_min between 5 and 480),
  proctor_id      uuid references nazaha.accounts(id) on delete set null,
  created_by      uuid references nazaha.accounts(id) on delete set null,
  created_at      timestamptz not null default now()
);
create index exams_inst_time_idx on nazaha.exams (institution_id, starts_at);

-- ---------- الاستثناءات الطبية ----------
create table nazaha.medical_exceptions (
  account_id   uuid primary key references nazaha.accounts(id) on delete cascade,
  note         text not null,
  valid_until  date,
  created_by   uuid references nazaha.accounts(id) on delete set null,
  created_at   timestamptz not null default now()
);

-- ---------- جلسات الامتحان ----------
create table nazaha.sessions (
  id              uuid primary key default gen_random_uuid(),
  institution_id  uuid not null references nazaha.institutions(id) on delete cascade,
  exam_id         uuid references nazaha.exams(id) on delete set null,
  opened_by       uuid not null references nazaha.accounts(id),
  course_name     text,
  hall_name       text,
  duration_min    int not null check (duration_min between 5 and 480),
  status          text not null default 'preparing' check (status in ('preparing','running','ended')),
  join_code       text not null,            -- 6 أرقام لانضمام مراقب ثانٍ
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

-- حالة كل طالب في الجلسة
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

-- سجل الأحداث والقرارات
create table nazaha.events (
  id           bigserial primary key,
  session_id   uuid references nazaha.sessions(id) on delete cascade,
  account_id   uuid references nazaha.accounts(id) on delete set null,   -- الطالب المعني
  actor_id     uuid references nazaha.accounts(id) on delete set null,   -- من قام بالفعل
  type         text not null,
  detail       jsonb not null default '{}'::jsonb,
  battery      int,
  source       text not null default 'device' check (source in ('device','ble','proctor','admin','system')),
  at           timestamptz not null default now()
);
create index events_session_idx on nazaha.events (session_id, at desc);
create index events_account_idx on nazaha.events (account_id, at desc);

-- حماية إضافية: تفعيل RLS بلا سياسات (الوصول فقط عبر دوال security definer)
do $$
declare t text;
begin
  for t in select tablename from pg_tables where schemaname = 'nazaha' loop
    execute format('alter table nazaha.%I enable row level security', t);
  end loop;
end $$;
