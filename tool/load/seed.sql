-- Load-test data: one university with :halls halls of 100 students, each hall in a running exam.
-- psql variables: halls, proctors (per hall), history (ended exams already on each student's record).
-- Everything hangs off the institution 'nzload', which teardown.sql removes.
\set ON_ERROR_STOP on

do $guard$
begin
  -- A local socket only: this must never reach a hosted database.
  if inet_server_addr() is not null then raise exception 'load seed refused: not a local socket'; end if;
  if exists (select 1 from nazaha.institutions where code = 'nzload') then
    raise exception 'load data already present: run teardown.sql first';
  end if;
end $guard$;

begin;

insert into nazaha.institutions(id, code, name)
values (md5('nzload-institution')::uuid, 'nzload', 'Load test');

insert into nazaha.accounts(id, institution_id, role, university_number, full_name, faculty)
select md5('nzload-student-' || i)::uuid, md5('nzload-institution')::uuid, 'student', 'L' || i, 'Student ' || i, 'Load'
from generate_series(1, :halls * 100) i;

insert into nazaha.accounts(id, institution_id, role, full_name, email)
select md5('nzload-proctor-' || p)::uuid, md5('nzload-institution')::uuid, 'proctor', 'Proctor ' || p, 'p' || p || '@nzload.test'
from generate_series(1, :halls * :proctors) p;

insert into nazaha.devices(id, account_id, platform, model, app_version, qr_secret)
select md5('nzload-device-' || i)::uuid, md5('nzload-student-' || i)::uuid, 'ios', 'iPhone', '1.0.0', md5('nzload-qr-' || i)
from generate_series(1, :halls * 100) i;

-- Tokens are derived from the row number so the pgbench scripts can rebuild them; they die with teardown.
insert into nazaha.auth_sessions(token_hash, account_id, device_id, expires_at, last_used_at)
select nazaha.hash_token(md5('nzload-token-s-' || i) || md5('nzload-token-s2-' || i)),
       md5('nzload-student-' || i)::uuid, md5('nzload-device-' || i)::uuid, now() + interval '30 days',
       -- Spread over a minute, so the once-a-minute sign-in refresh shows up in a short run at its real rate.
       now() - (i % 60) * interval '1 second'
from generate_series(1, :halls * 100) i;

insert into nazaha.auth_sessions(token_hash, account_id, expires_at, last_used_at)
select nazaha.hash_token(md5('nzload-token-p-' || p) || md5('nzload-token-p2-' || p)),
       md5('nzload-proctor-' || p)::uuid, now() + interval '14 days', now() - (p % 60) * interval '1 second'
from generate_series(1, :halls * :proctors) p;

-- Ended exams: a student's poll has to step over these to find the live one.
insert into nazaha.sessions(id, institution_id, opened_by, course_name, hall_name, duration_min, status,
                            join_code, ble_code, started_at, ends_at, ended_at, created_at)
select md5('nzload-past-' || k || '-' || h)::uuid, md5('nzload-institution')::uuid,
       md5('nzload-proctor-' || ((h - 1) * :proctors + 1))::uuid, 'Course ' || k, 'Hall ' || h, 120, 'ended',
       '000000', 1, now() - k * interval '3 days', now() - k * interval '3 days' + interval '2 hours',
       now() - k * interval '3 days' + interval '2 hours', now() - k * interval '3 days' - interval '20 minutes'
from generate_series(1, :history) k, generate_series(1, :halls) h;

insert into nazaha.session_students(session_id, account_id, device_id, ble_id, state, checked_in_at, locked,
                                    screen_on, last_heartbeat_at, last_battery, last_status)
select md5('nzload-past-' || k || '-' || ((i - 1) / 100 + 1))::uuid, md5('nzload-student-' || i)::uuid,
       md5('nzload-device-' || i)::uuid, (i - 1) % 100 + 1, 'finished', now() - k * interval '3 days' - interval '10 minutes',
       true, false, now() - k * interval '3 days' + interval '2 hours', 60, 'screen_off'
from generate_series(1, :history) k, generate_series(1, :halls * 100) i;

insert into nazaha.sessions(id, institution_id, opened_by, course_name, hall_name, duration_min, status,
                            join_code, ble_code, started_at, ends_at, created_at)
select md5('nzload-session-' || h)::uuid, md5('nzload-institution')::uuid,
       md5('nzload-proctor-' || ((h - 1) * :proctors + 1))::uuid, 'Course', 'Hall ' || h, 180, 'running',
       '9' || lpad(h::text, 5, '0'), 60000 + h, now() - interval '10 minutes', now() + interval '170 minutes',
       now() - interval '30 minutes'
from generate_series(1, :halls) h;

insert into nazaha.session_proctors(session_id, account_id)
select md5('nzload-session-' || ((p - 1) / :proctors + 1))::uuid, md5('nzload-proctor-' || p)::uuid
from generate_series(1, :halls * :proctors) p;

-- Shuffled, as students arrive at the doors of all halls at once.
insert into nazaha.session_students(session_id, account_id, device_id, ble_id, state, checked_in_at, checked_in_by,
                                    locked, screen_on, last_heartbeat_at, last_ble_at, last_battery, last_status)
select md5('nzload-session-' || ((i - 1) / 100 + 1))::uuid, md5('nzload-student-' || i)::uuid,
       md5('nzload-device-' || i)::uuid, (i - 1) % 100 + 1, 'checked_in', now() - interval '20 minutes',
       md5('nzload-proctor-' || (((i - 1) / 100) * :proctors + 1))::uuid, true, true, now(), now(), 50 + i % 50, 'locked'
from generate_series(1, :halls * 100) i
order by md5(i::text);

commit;

analyze nazaha.accounts, nazaha.devices, nazaha.auth_sessions, nazaha.sessions, nazaha.session_proctors,
        nazaha.session_students, nazaha.events;
