-- One Bluetooth relay batch: the proctor's phone heard :heard of the hall's 100 phones.
\set p random(1, :halls * :proctors)
\set h (:p - 1) / :proctors + 1
select public.nz_ble_seen(md5('nzload-token-p-' || :p) || md5('nzload-token-p2-' || :p), md5('nzload-session-' || :h)::uuid,
  (select jsonb_agg(jsonb_build_object('b', g, 'bat', 80, 'f', 1)) from generate_series(1, :heard) g));
