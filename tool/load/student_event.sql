-- A routine device event (screen off) from a random student.
\set i random(1, :students)
select public.nz_student_event(md5('nzload-token-s-' || :i) || md5('nzload-token-s2-' || :i), 'screen_off',
  jsonb_build_object('eid', gen_random_uuid()), 50 + :i % 50, now());
