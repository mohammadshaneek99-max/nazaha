-- One refresh of a proctor's hall list.
\set m :m + 1
\set p (:client_id + :m * :clients) % (:halls * :proctors) + 1
\set h (:p - 1) / :proctors + 1
select public.nz_session_state(md5('nzload-token-p-' || :p) || md5('nzload-token-p2-' || :p), md5('nzload-session-' || :h)::uuid);
