-- New-phone flag and one-time activation codes. Everything is rolled back.
do $t$
declare
  i uuid; i2 uuid; ta text; tp text; tb text; r jsonb; st jsonb; v_sess uuid; v_code text; v_code2 text;
  ts text; dev uuid; dev2 uuid; acc uuid; acc2 uuid; v text; q text;
begin
  begin
    insert into nazaha.institutions(code, name, login_method) values ('zz38', 'جامعة فحص', 'password') returning id into i;
    insert into nazaha.institutions(code, name, login_method) values ('zz39', 'جامعة ثانية', 'password') returning id into i2;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (i, 'admin', 'مدير', 'a@zz38.test') returning id into acc;
    ta := nazaha.issue_login(acc, '{}')->>'token';
    insert into nazaha.admin_totp(account_id, secret, enabled) values (acc, '\x00', true);
    update nazaha.auth_sessions set mfa = true where account_id = acc;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (i, 'proctor', 'مراقب', 'p@zz38.test') returning id into acc;
    tp := nazaha.issue_login(acc, '{}')->>'token';
    insert into nazaha.accounts(institution_id, role, full_name, email) values (i2, 'proctor', 'غريب', 'p@zz39.test') returning id into acc;
    tb := nazaha.issue_login(acc, '{}')->>'token';

    -- C1: a code in the imported file is ignored
    r := public.nz_admin_import_students(ta, '[{"number":"1","name":"أ","verify_code":"9991112223"},{"number":"2","name":"ب"},{"number":"3","name":"ج"}]');
    if (r->>'new')::int <> 3 then raise exception 'C1 FAIL %', r; end if;
    if public.nz_activate('zz38', '1', '9991112223', 'Password1', '{}')->>'error' is distinct from 'NZ_BAD_ACTIVATION' then raise exception 'C1b FAIL'; end if;
    -- C2: batch issue, unique codes, second call empty
    r := public.nz_admin_issue_codes(ta);
    if jsonb_array_length(r->'codes') <> 3 then raise exception 'C2 FAIL %', r; end if;
    if (select count(distinct x->>'code') from jsonb_array_elements(r->'codes') x where x->>'code' ~ '^[2-9A-HJ-NP-Z]{5}-[2-9A-HJ-NP-Z]{5}$') <> 3 then raise exception 'C2b FAIL %', r; end if;
    if jsonb_array_length(public.nz_admin_issue_codes(ta)->'codes') <> 0 then raise exception 'C2c FAIL'; end if;
    v_code := r->'codes'->0->>'code'; v_code2 := r->'codes'->1->>'code';
    -- C3: typed in lower case without the dash; works once only
    r := public.nz_activate('zz38', '1', lower(replace(v_code, '-', ' ')), 'Password1', '{"platform":"android"}');
    ts := r->>'token'; dev := (r->'device'->>'id')::uuid; acc := (r->'account'->>'id')::uuid;
    if ts is null then raise exception 'C3 FAIL %', r; end if;
    if public.nz_activate('zz38', '1', v_code, 'Password2', '{}')->>'error' is null then raise exception 'C3b FAIL reused'; end if;
    -- C4: expired code
    update nazaha.accounts set verify_code_expires_at = now() - interval '1 minute' where institution_id = i and university_number = '2';
    if public.nz_activate('zz38', '2', v_code2, 'Password1', '{}')->>'error' is null then raise exception 'C4 FAIL expired'; end if;
    -- C5: only this university's admin
    foreach q in array array[tp, ts, 'bad'] loop
      begin perform public.nz_admin_issue_codes(q); raise exception 'C5 FAIL';
      exception when others then if sqlerrm not in ('NZ_FORBIDDEN','NZ_AUTH') then raise exception 'C5 FAIL %', sqlerrm; end if; end;
    end loop;
    insert into nazaha.accounts(institution_id, role, university_number, full_name) values (i2, 'student', '1', 'غيره') returning id into acc2;
    begin perform public.nz_admin_issue_codes(ta, acc2); raise exception 'C5b FAIL';
    exception when others then if sqlerrm <> 'NZ_NOT_FOUND' then raise exception 'C5b FAIL %', sqlerrm; end if; end;
    -- C6: Microsoft universities have no codes
    update nazaha.institutions set login_method = 'microsoft' where id = i;
    begin perform public.nz_admin_issue_codes(ta); raise exception 'C6 FAIL';
    exception when others then if sqlerrm <> 'NZ_USE_UNIVERSITY_LOGIN' then raise exception 'C6 FAIL %', sqlerrm; end if; end;
    begin perform public.nz_activate('zz38', '2', v_code2, 'Password1', '{}'); raise exception 'C6b FAIL';
    exception when others then if sqlerrm <> 'NZ_USE_UNIVERSITY_LOGIN' then raise exception 'C6b FAIL %', sqlerrm; end if; end;
    update nazaha.institutions set login_method = 'password' where id = i;

    -- N1: the first phone is not "new"; a second one shortly after is
    r := public.nz_session_open(tp, null, 'فحص', 'قاعة', 60);
    v_sess := coalesce((r->>'id')::uuid, (r->>'session_id')::uuid, (r->'session'->>'id')::uuid);
    r := nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select s from nazaha.sessions s where id = v_sess), dev, '5');
    if (r->>'new_phone')::boolean then raise exception 'N1 FAIL %', r; end if;
    update nazaha.devices set created_at = now() - interval '30 days' where id = dev;
    insert into nazaha.devices select (jsonb_populate_record(d, jsonb_build_object('id', gen_random_uuid(), 'created_at', now()))).*
      from nazaha.devices d where id = dev returning id into dev2;
    r := nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select s from nazaha.sessions s where id = v_sess), dev2, null);
    if not (r->>'new_phone')::boolean then raise exception 'N1b FAIL %', r; end if;
    st := public.nz_session_state(tp, v_sess);
    if not (st->'students'->0->>'new_phone')::boolean then raise exception 'N2 FAIL %', st->'students'->0; end if;
    if not (public.nz_admin_session_detail(ta, v_sess)->'students'->0->>'new_phone')::boolean then raise exception 'N2b FAIL'; end if;
    -- N3: students and other universities' proctors cannot look a name up
    foreach q in array array[ts, tb, 'bad'] loop
      begin perform public.nz_find_student(q, v_sess, '3'); raise exception 'N3 FAIL';
      exception when others then if sqlerrm = 'N3 FAIL' or sqlerrm not like 'NZ_%' then raise exception 'N3 FAIL %', sqlerrm; end if; end;
    end loop;
    -- N4: no phone, and not for suspended accounts
    if public.nz_find_student(tp, v_sess, ' 3 ')->>'full_name' <> 'ج' then raise exception 'N4 FAIL'; end if;
    perform public.nz_mark_no_device(tp, v_sess, '3', null, 'x');
    update nazaha.accounts set active = false where institution_id = i and university_number = '2';
    begin perform public.nz_mark_no_device(tp, v_sess, '2', null, 'x'); raise exception 'N4b FAIL';
    exception when others then if sqlerrm <> 'NZ_NOT_FOUND' then raise exception 'N4b FAIL %', sqlerrm; end if; end;
    -- C7: no new code in the middle of an exam; afterwards it signs the student out
    begin perform public.nz_admin_issue_codes(ta, acc); raise exception 'C7 FAIL';
    exception when others then if sqlerrm <> 'NZ_IN_EXAM' then raise exception 'C7 FAIL %', sqlerrm; end if; end;
    update nazaha.sessions set status = 'ended' where id = v_sess;
    r := public.nz_admin_issue_codes(ta, acc);
    if jsonb_array_length(r->'codes') <> 1 then raise exception 'C7b FAIL'; end if;
    begin perform nazaha.auth(ts, array['student']); raise exception 'C7c FAIL';
    exception when others then if sqlerrm <> 'NZ_AUTH' then raise exception 'C7c FAIL %', sqlerrm; end if; end;
    -- C8: a deleted student who is still on the list gets a new row (053), the old one stays deleted; a suspended one stays suspended
    update nazaha.accounts set active = false, deleted_at = now() where institution_id = i and university_number = '3';
    perform public.nz_admin_import_students(ta, '[{"number":"3","name":"ج"},{"number":"2","name":"ب"}]');
    if (select string_agg(active::text, ',' order by university_number) from nazaha.accounts where institution_id = i and university_number in ('2','3') and deleted_at is null) <> 'false,true'
       or (select count(*) from nazaha.accounts where institution_id = i and university_number = '3' and deleted_at is not null and not active) <> 1 then raise exception 'C8 FAIL'; end if;
    -- A1: picker lists real universities only
    if not (public.nz_app_config()->'universities' @> '[{"code":"zz38"}]') or public.nz_app_config()->'universities' @> '[{"code":"demo"}]' then raise exception 'A1 FAIL'; end if;
    raise exception 'CHECK_OK';
  exception when others then
    if sqlerrm <> 'CHECK_OK' then raise; end if;
  end;
end $t$;
