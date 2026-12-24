-- Counters read before and after a run; analyze.py reports the difference.
select 'wal_bytes=' || (pg_current_wal_lsn() - '0/0')::bigint;
select 'deadlocks=' || deadlocks from pg_stat_database where datname = current_database();
select format('table.%s=%s,%s,%s,%s,%s', relname, n_tup_ins, n_tup_upd, n_tup_hot_upd, n_dead_tup,
              pg_total_relation_size(relid))
from pg_stat_user_tables
where schemaname = 'nazaha' and relname in ('session_students', 'sessions', 'auth_sessions', 'devices', 'events')
order by relname;
