-- Removes everything seed.sql and the load scripts created, then hands the space back.
\set ON_ERROR_STOP on

begin;
-- Events keep a row when their account goes (set null), so they are removed by hand first.
delete from nazaha.events
where account_id in (select id from nazaha.accounts where institution_id = md5('nzload-institution')::uuid)
   or session_id in (select id from nazaha.sessions where institution_id = md5('nzload-institution')::uuid);
delete from nazaha.institutions where id = md5('nzload-institution')::uuid;
commit;

vacuum analyze nazaha.accounts, nazaha.devices, nazaha.auth_sessions, nazaha.sessions, nazaha.session_proctors,
               nazaha.session_students, nazaha.events;
