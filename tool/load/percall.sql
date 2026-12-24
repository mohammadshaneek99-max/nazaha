-- Time spent inside each function per call, one session, no network: the figure to compare before
-- and after a database change. Needs seed.sql with at least :halls halls; prints milliseconds per call.
\set ON_ERROR_STOP on
set track_functions = 'all';
select count(pg_stat_reset_single_function_counters(p.oid)) as reset from pg_proc p
where pronamespace in ('nazaha'::regnamespace, 'public'::regnamespace) \gset
\o /dev/null
select public.nz_student_state(md5('nzload-token-s-' || i) || md5('nzload-token-s2-' || i), 50 + i % 50, 'locked', true, true)
from generate_series(1, :halls * 100) i, generate_series(1, 4);
select public.nz_session_state(md5('nzload-token-p-' || p) || md5('nzload-token-p2-' || p),
                               md5('nzload-session-' || ((p - 1) / :proctors + 1))::uuid)
from generate_series(1, :halls * :proctors) p, generate_series(1, 20);
select public.nz_ble_seen(md5('nzload-token-p-' || p) || md5('nzload-token-p2-' || p),
                          md5('nzload-session-' || ((p - 1) / :proctors + 1))::uuid,
                          (select jsonb_agg(jsonb_build_object('b', g, 'bat', 80, 'f', 1)) from generate_series(1, 100) g))
from generate_series(1, :halls * :proctors) p, generate_series(1, 5);
select public.nz_student_event(md5('nzload-token-s-' || i) || md5('nzload-token-s2-' || i), 'screen_off',
                               jsonb_build_object('eid', gen_random_uuid()), 60, now())
from generate_series(1, :halls * 100) i;
\o
select pg_sleep(1) \gset
select funcname, calls, round((total_time / calls)::numeric, 4) as total_ms, round((self_time / calls)::numeric, 4) as self_ms
from pg_stat_user_functions where schemaname in ('nazaha', 'public') order by total_time desc limit 12;
