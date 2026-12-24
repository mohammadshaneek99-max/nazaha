-- 056: a record points to the deleted record before it under the same number, inside one university
-- and inside what the caller may open. Everything is rolled back.
do $t$
declare
  i uuid; i2 uuid; ad uuid; ad2 uuid; dn uuid; dn2 uuid; ta text; ta2 text; td text; td2 text;
  first uuid; second uuid; live uuid; alone uuid; other uuid; r jsonb;
begin
  begin
    insert into nazaha.institutions(code, name, login_method) values ('zz56', 'جامعة فحص', 'password') returning id into i;
    insert into nazaha.institutions(code, name, login_method) values ('zz56b', 'جامعة ثانية', 'password') returning id into i2;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (i, 'admin', 'مدير', 'a@zz56.test') returning id into ad;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (i2, 'admin', 'مدير ثاني', 'a@zz56b.test') returning id into ad2;
    insert into nazaha.accounts(institution_id, role, full_name, email, faculty) values (i, 'dean', 'عميد الهندسة', 'd@zz56.test', 'هندسة') returning id into dn;
    insert into nazaha.accounts(institution_id, role, full_name, email, faculty) values (i, 'dean', 'عميد العلوم', 'd2@zz56.test', 'علوم') returning id into dn2;
    insert into nazaha.admin_totp(account_id, secret, enabled) select x, '\x00', true from unnest(array[ad, ad2, dn, dn2]) x;
    ta := nazaha.issue_login(ad, '{}')->>'token'; ta2 := nazaha.issue_login(ad2, '{}')->>'token';
    td := nazaha.issue_login(dn, '{}')->>'token'; td2 := nazaha.issue_login(dn2, '{}')->>'token';
    update nazaha.auth_sessions set mfa = true where account_id in (ad, ad2, dn, dn2);

    -- One number, three records: deleted, deleted again after a change of faculty, and the live one.
    insert into nazaha.accounts(institution_id, role, university_number, full_name, faculty, active, created_at, deleted_at)
      values (i, 'student', '5601', 'طالب', 'علوم', false, now() - interval '3 days', now() - interval '2 days') returning id into first;
    insert into nazaha.accounts(institution_id, role, university_number, full_name, faculty, active, created_at, deleted_at)
      values (i, 'student', '5601', 'طالب', 'هندسة', false, now() - interval '2 days', now() - interval '1 day') returning id into second;
    insert into nazaha.accounts(institution_id, role, university_number, full_name, faculty)
      values (i, 'student', '5601', 'طالب', 'هندسة') returning id into live;
    insert into nazaha.accounts(institution_id, role, university_number, full_name, faculty)
      values (i, 'student', '5602', 'طالب بلا سجل سابق', 'هندسة') returning id into alone;
    -- The same number at another university: its live record has nothing before it there.
    insert into nazaha.accounts(institution_id, role, university_number, full_name)
      values (i2, 'student', '5601', 'طالب جامعة ثانية') returning id into other;

    r := public.nz_admin_find_students(ta)->'rows';
    if (select jsonb_object_agg(e->>'id', e->'previous_record') from jsonb_array_elements(r) e)
       <> jsonb_build_object(first, null, second, first, live, second, alone, null) then
      raise exception 'list: %', r;
    end if;
    if public.nz_admin_student_profile(ta, live)->'account'->>'previous_record' is distinct from second::text then raise exception 'profile of the live record'; end if;
    if public.nz_admin_student_profile(ta, second)->'account'->>'previous_record' is distinct from first::text then raise exception 'profile of the deleted record'; end if;
    if public.nz_admin_student_profile(ta, first)->'account'->>'previous_record' is not null then raise exception 'the first record has none'; end if;
    if public.nz_admin_student_profile(ta, alone)->'account'->>'previous_record' is not null then raise exception 'unrelated student'; end if;
    -- What the marker opens is a profile the caller can read.
    if public.nz_admin_student_profile(ta, second)->'account'->>'deleted_at' is null then raise exception 'previous record does not open'; end if;

    -- A dean is pointed inside his faculty only: the oldest record was in another one.
    if public.nz_admin_student_profile(td, live)->'account'->>'previous_record' is distinct from second::text then raise exception 'dean, same faculty'; end if;
    if public.nz_admin_student_profile(td, second)->'account'->>'previous_record' is not null then raise exception 'dean pointed outside his faculty'; end if;
    if public.nz_admin_student_profile(td2, first)->'account'->>'previous_record' is not null then raise exception 'other dean'; end if;

    -- Another university never sees these records.
    r := public.nz_admin_find_students(ta2)->'rows';
    if jsonb_array_length(r) <> 1 or r->0->>'id' <> other::text or r->0->>'previous_record' is not null then raise exception 'other university: %', r; end if;
    if public.nz_admin_student_profile(ta2, other)->'account'->>'previous_record' is not null then raise exception 'other university profile'; end if;

    if has_function_privilege('anon', 'nazaha.previous_record(nazaha.accounts)', 'execute')
       or has_function_privilege('authenticated', 'nazaha.previous_record(nazaha.accounts)', 'execute') then
      raise exception 'previous_record open to clients';
    end if;

    raise exception 'CHECK_OK';
  exception when others then if sqlerrm <> 'CHECK_OK' then raise; end if; end;
end $t$;
select 'ok';
