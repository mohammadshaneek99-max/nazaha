-- One heartbeat. Each client walks its own slice of the students in order, as phones do: every
-- student is asked for at a steady interval and no two clients touch the same row.
\set n :n + 1
\set i (:client_id + :n * :clients) % :students + 1
select public.nz_student_state(md5('nzload-token-s-' || :i) || md5('nzload-token-s2-' || :i), 50 + :i % 50, 'locked', true, true);
