-- Sign-in by emailed code (046). Everything is rolled back.
do $t$
declare
  r jsonb; v jsonb; c1 text; c2 text; n int; failed boolean; msg text;
  ia uuid; ib uuid; acc uuid; before_hu text; before_demo text;
begin
  begin
    select login_method into before_hu from nazaha.institutions where code = 'hu';
    select login_method into before_demo from nazaha.institutions where code = 'demo';
    if before_hu is distinct from 'microsoft' or before_demo is distinct from 'password' then
      raise exception 'HU or the demo university changed: % %', before_hu, before_demo;
    end if;

    -- A: enrols students by itself. B: roster only. P: passwords. M: Microsoft, on a sub-domain of A.
    insert into nazaha.institutions(code, name, email_domain, login_method, ms_auto_enroll)
      values ('zz46a', 'جامعة أ', 'zz46a.test', 'email_code', true) returning id into ia;
    insert into nazaha.institutions(code, name, email_domain, login_method, ms_auto_enroll)
      values ('zz46b', 'جامعة ب', 'zz46b.test', 'email_code', false) returning id into ib;
    insert into nazaha.institutions(code, name, email_domain, login_method, ms_auto_enroll)
      values ('zz46p', 'جامعة ج', 'zz46p.test', 'password', true),
             ('zz46m', 'جامعة د', 'zz46m.test', 'microsoft', true);
    failed := false;
    begin update nazaha.institutions set login_method = 'sms' where id = ia; exception when check_violation then failed := true; end;
    if not failed then raise exception 'unknown method accepted'; end if;

    -- 1. Who may call what.
    if has_function_privilege('anon', 'public.nz_email_code_request(text,text)', 'execute')
       or has_function_privilege('authenticated', 'public.nz_email_code_request(text,text)', 'execute') then
      raise exception 'clients can ask for the plain code';
    end if;
    if not has_function_privilege('service_role', 'public.nz_email_code_request(text,text)', 'execute') then raise exception 'server cannot request'; end if;
    if not has_function_privilege('anon', 'public.nz_email_code_verify(text,text,jsonb)', 'execute') then raise exception 'app cannot verify'; end if;
    if has_function_privilege('anon', 'nazaha.email_code_plan(text)', 'execute') then raise exception 'plan open'; end if;
    if has_table_privilege('anon', 'nazaha.email_codes', 'select') or has_table_privilege('authenticated', 'nazaha.email_codes', 'select') then raise exception 'table open'; end if;
    if (select count(*) from pg_proc p where p.proname in ('nz_email_code_request', 'nz_email_code_verify')
          and p.prosecdef and p.proconfig @> array['search_path=""']) <> 2 then raise exception 'definer or search_path missing'; end if;

    -- 2. A new student of A asks, gets a six-digit code, and is in.
    perform set_config('request.headers', '{"cf-connecting-ip":"203.0.113.1"}', true);
    r := public.nz_email_code_request(' 20210001@ZZ46A.test ', '203.0.113.1');
    c1 := r->>'code';
    if (r->>'send')::boolean is not true or c1 !~ '^\d{6}$' or r->>'to' <> '20210001@zz46a.test'
       or (r->>'minutes')::int <> 10 then raise exception 'request: %', r; end if;
    if exists (select 1 from nazaha.email_codes where code_hash = c1 or code_hash like '%' || c1 || '%' or email_hash like '%@%') then raise exception 'code or address stored in the clear'; end if;
    if exists (select 1 from nazaha.login_attempts where key like '%zz46a%') then raise exception 'address kept in the attempts log'; end if;
    if (select expires_at - created_at from nazaha.email_codes) <> interval '10 minutes' then raise exception 'expiry is not ten minutes'; end if;

    v := public.nz_email_code_verify('20210001@zz46a.test', case when c1 = '000000' then '000001' else '000000' end);
    if v->>'error' is distinct from 'NZ_BAD_EMAIL_CODE' then raise exception 'wrong code: %', v; end if;
    if exists (select 1 from nazaha.accounts where institution_id = ia) then raise exception 'account made by a wrong code'; end if;
    v := public.nz_email_code_verify('20210001@ZZ46A.test', ' ' || c1 || ' ', '{"platform":"ios"}');
    if v->>'token' is null or v->'account'->>'role' <> 'student' or v->'account'->>'university_number' <> '20210001'
       or v->'account'->>'email' <> '20210001@zz46a.test' or v->'institution'->>'code' <> 'zz46a' then raise exception 'sign-in: %', v; end if;
    acc := (v->'account'->>'id')::uuid;
    -- Exactly the shape issue_login returns.
    if (select array_agg(k order by k) from jsonb_object_keys(v) k)
       is distinct from (select array_agg(k order by k) from jsonb_object_keys(nazaha.issue_login(acc, '{}')) k) then
      raise exception 'result differs from issue_login';
    end if;
    if not exists (select 1 from nazaha.events where account_id = acc and type = 'self_enrolled' and detail->>'via' = 'email_code') then raise exception 'enrolment not on record'; end if;
    if (select count(*) from nazaha.accounts where institution_id = ia) <> 1 then raise exception 'more than one account'; end if;

    -- 3. Single use.
    if public.nz_email_code_verify('20210001@zz46a.test', c1)->>'error' is distinct from 'NZ_BAD_EMAIL_CODE' then raise exception 'code worked twice'; end if;

    -- 4. Ten minutes.
    update nazaha.login_attempts set at = at - interval '2 minutes' where key like 'ecreq:%';
    c1 := public.nz_email_code_request('20210001@zz46a.test', '203.0.113.1')->>'code';
    update nazaha.email_codes set expires_at = now() - interval '1 second' where used_at is null;
    if public.nz_email_code_verify('20210001@zz46a.test', c1)->>'error' is distinct from 'NZ_BAD_EMAIL_CODE' then raise exception 'expired code accepted'; end if;

    -- 5. Five wrong tries end the code, even for the right digits afterwards.
    r := public.nz_email_code_request('20210002@zz46a.test', '203.0.113.2');
    c1 := r->>'code';
    for n in 1..5 loop
      perform public.nz_email_code_verify('20210002@zz46a.test', case when c1 = '111111' then '222222' else '111111' end);
    end loop;
    if (select attempts from nazaha.email_codes where used_at is null and expires_at > now()) <> 5 then raise exception 'attempts not counted'; end if;
    if public.nz_email_code_verify('20210002@zz46a.test', c1)->>'error' is distinct from 'NZ_BAD_EMAIL_CODE' then raise exception 'code alive after five wrong tries'; end if;
    if exists (select 1 from nazaha.accounts where institution_id = ia and university_number = '20210002') then raise exception 'account made after five wrong tries'; end if;
    -- Eight failures from one address in fifteen minutes stop further guessing altogether.
    perform public.nz_email_code_verify('20210002@zz46a.test', '333333');
    perform public.nz_email_code_verify('20210002@zz46a.test', '333333');
    failed := false;
    begin perform public.nz_email_code_verify('20210002@zz46a.test', '333333'); exception when sqlstate '54000' then failed := true; end;
    if not failed then raise exception 'guessing not rate limited'; end if;

    -- 6. Two codes can be alive together; the correct one ends both.
    c1 := public.nz_email_code_request('20210003@zz46a.test', '203.0.113.3')->>'code';
    update nazaha.login_attempts set at = at - interval '2 minutes' where key like 'ecreq:%';
    c2 := public.nz_email_code_request('20210003@zz46a.test', '203.0.113.3')->>'code';
    if public.nz_email_code_verify('20210003@zz46a.test', c1)->>'token' is null then raise exception 'earlier code refused'; end if;
    if c2 <> c1 and public.nz_email_code_verify('20210003@zz46a.test', c2)->>'error' is distinct from 'NZ_BAD_EMAIL_CODE' then raise exception 'sibling code survived'; end if;

    -- 7. Requests: a minute between two, three per phone, six per mailbox, sixty per address.
    delete from nazaha.login_attempts where key like 'ecreq:%';
    perform public.nz_email_code_request('20210004@zz46a.test', '203.0.113.4');
    failed := false;
    begin perform public.nz_email_code_request('20210004@zz46a.test', '203.0.113.4');
    exception when sqlstate '54000' then get stacked diagnostics msg = message_text; failed := msg = 'NZ_CODE_WAIT'; end;
    if not failed then raise exception 'no wait between two requests'; end if;
    for n in 1..2 loop
      update nazaha.login_attempts set at = at - interval '61 seconds' where key like 'ecreq:%';
      perform public.nz_email_code_request('20210004@zz46a.test', '203.0.113.4');
    end loop;
    update nazaha.login_attempts set at = at - interval '61 seconds' where key like 'ecreq:%';
    failed := false;
    begin perform public.nz_email_code_request('20210004@zz46a.test', '203.0.113.4');
    exception when sqlstate '54000' then get stacked diagnostics msg = message_text; failed := msg = 'NZ_RATE'; end;
    if not failed then raise exception 'fourth request from one phone allowed'; end if;
    -- The student himself, on another connection, is not locked out by that.
    for n in 5..7 loop perform public.nz_email_code_request('20210004@zz46a.test', '203.0.113.' || n); end loop;
    failed := false;
    begin perform public.nz_email_code_request('20210004@zz46a.test', '203.0.113.8');
    exception when sqlstate '54000' then get stacked diagnostics msg = message_text; failed := msg = 'NZ_RATE'; end;
    if not failed then raise exception 'seventh message to one mailbox allowed'; end if;
    update nazaha.login_attempts set at = at - interval '16 minutes' where key like 'ecreq:%';
    if (public.nz_email_code_request('20210004@zz46a.test', '203.0.113.4')->>'send')::boolean is not true then raise exception 'limit did not lift'; end if;

    delete from nazaha.login_attempts where key like 'ecreq:%';
    for n in 1..60 loop perform public.nz_email_code_request('3000' || lpad(n::text, 4, '0') || '@zz46a.test', '203.0.113.9'); end loop;
    failed := false;
    begin perform public.nz_email_code_request('30009999@zz46a.test', '203.0.113.9');
    exception when sqlstate '54000' then get stacked diagnostics msg = message_text; failed := msg = 'NZ_RATE'; end;
    if not failed then raise exception 'one address may ask without end'; end if;
    if (public.nz_email_code_request('30009999@zz46a.test', '203.0.113.10')->>'send')::boolean is not true then raise exception 'other address blocked'; end if;
    -- With no address known, every caller shares one allowance instead of having none.
    perform public.nz_email_code_request('30009998@zz46a.test', null);
    if not exists (select 1 from nazaha.login_attempts where key like 'ecreq:%' and ip = 'unknown') then raise exception 'request without address not counted'; end if;

    -- Twenty a day per mailbox, and the day's total for the free mail plan.
    delete from nazaha.login_attempts where key like 'ecreq:%';
    for n in 1..20 loop
      perform public.nz_email_code_request('20210005@zz46a.test', '203.0.113.11');
      update nazaha.login_attempts set at = at - interval '20 minutes' where key like 'ecreq:%';
    end loop;
    failed := false;
    begin perform public.nz_email_code_request('20210005@zz46a.test', '203.0.113.11');
    exception when sqlstate '54000' then get stacked diagnostics msg = message_text; failed := msg = 'NZ_MAIL_LIMIT'; end;
    if not failed then raise exception 'no daily limit per mailbox'; end if;
    insert into nazaha.app_config(key, value)
      values ('email_code', jsonb_build_object('daily_cap', (select count(*) from nazaha.email_codes)))
      on conflict (key) do update set value = excluded.value;
    failed := false;
    begin perform public.nz_email_code_request('20210006@zz46a.test', '203.0.113.12');
    exception when sqlstate '54000' then get stacked diagnostics msg = message_text; failed := msg = 'NZ_MAIL_LIMIT'; end;
    if not failed then raise exception 'no daily total'; end if;
    delete from nazaha.app_config where key = 'email_code';
    failed := false;
    begin perform public.nz_email_code_request('not-an-address', '203.0.113.12'); exception when sqlstate '22023' then failed := true; end;
    if not failed then raise exception 'bad address accepted'; end if;

    -- 8. B does not enrol by itself: an address with no account gets no code, and nothing else differs.
    delete from nazaha.login_attempts where key like 'ecreq:%';
    insert into nazaha.accounts(institution_id, role, university_number, full_name, email)
      values (ib, 'student', '777', 'طالب ب', 'known@zz46b.test');
    r := public.nz_email_code_request('known@zz46b.test', '203.0.113.20');
    v := public.nz_email_code_request('nobody@zz46b.test', '203.0.113.20');
    if (r->>'send')::boolean is not true or v <> '{"send": false}'::jsonb then raise exception 'roster rule: % %', r, v; end if;
    if (select count(*) from nazaha.login_attempts where key like 'ecreq:%' and ok and ip = '203.0.113.20') <> 2 then raise exception 'the two requests were logged differently'; end if;
    failed := false;
    begin perform public.nz_email_code_request('nobody@zz46b.test', '203.0.113.20');
    exception when sqlstate '54000' then get stacked diagnostics msg = message_text; failed := msg = 'NZ_CODE_WAIT'; end;
    if not failed then raise exception 'an unknown address is limited differently'; end if;
    if public.nz_email_code_verify('nobody@zz46b.test', r->>'code') <> public.nz_email_code_verify('known@zz46b.test', '000000')
       and r->>'code' <> '000000' then raise exception 'verify tells a known address from an unknown one'; end if;
    if exists (select 1 from nazaha.accounts where institution_id = ib and email = 'nobody@zz46b.test') then raise exception 'B enrolled a stranger'; end if;
    if public.nz_email_code_verify('known@zz46b.test', r->>'code')->'account'->>'university_number' <> '777' then raise exception 'known student of B refused'; end if;

    -- 9. Students only; a disabled or removed account stays out; in A a student who deleted the account enrols as a new one (053).
    insert into nazaha.accounts(institution_id, role, full_name, email) values (ia, 'proctor', 'مراقب', 'staff@zz46a.test'), (ia, 'admin', 'مدير', '40000001@zz46a.test');
    insert into nazaha.accounts(institution_id, role, university_number, full_name, email, active) values (ia, 'student', '40000002', 'موقوف', '40000002@zz46a.test', false);
    insert into nazaha.accounts(institution_id, role, university_number, full_name, active, deleted_at) values
      (ia, 'student', '40000003', 'راجع', false, now()), (ib, 'student', '778', 'محذوف', false, now());
    if public.nz_email_code_request('staff@zz46a.test', '203.0.113.21') <> '{"send": false}'::jsonb
       or public.nz_email_code_request('40000001@zz46a.test', '203.0.113.21') <> '{"send": false}'::jsonb then raise exception 'staff got a code'; end if;
    if public.nz_email_code_request('40000002@zz46a.test', '203.0.113.21') <> '{"send": false}'::jsonb then raise exception 'disabled student got a code'; end if;
    if public.nz_email_code_request('gone@zz46b.test', '203.0.113.21') <> '{"send": false}'::jsonb then raise exception 'removed student of B got a code'; end if;
    if public.nz_email_code_request('dr.ali@zz46a.test', '203.0.113.21') <> '{"send": false}'::jsonb then raise exception 'a staff-looking address enrolled itself'; end if;
    c1 := public.nz_email_code_request('40000003@zz46a.test', '203.0.113.21')->>'code';
    v := public.nz_email_code_verify('40000003@zz46a.test', c1);
    if v->>'token' is null
       or (select count(*) from nazaha.accounts where institution_id = ia and university_number = '40000003' and deleted_at is not null and email is null) <> 1
       or (select count(*) from nazaha.accounts where institution_id = ia and email = '40000003@zz46a.test' and deleted_at is null and active) <> 1 then raise exception 'returning student: %', v; end if;

    -- A roster row without an address is claimed by its number; a number held by staff is not.
    insert into nazaha.accounts(institution_id, role, university_number, full_name) values (ia, 'student', '40000004', 'من الكشف') returning id into acc;
    insert into nazaha.accounts(institution_id, role, university_number, full_name) values (ia, 'proctor', '40000005', 'موظف برقم');
    c1 := public.nz_email_code_request('40000004@zz46a.test', '203.0.113.22')->>'code';
    v := public.nz_email_code_verify('40000004@zz46a.test', c1);
    if (v->'account'->>'id')::uuid is distinct from acc or v->'account'->>'full_name' <> 'من الكشف' then raise exception 'roster row not linked: %', v; end if;
    if public.nz_email_code_request('40000005@zz46a.test', '203.0.113.22') <> '{"send": false}'::jsonb then raise exception 'staff number taken over'; end if;

    -- 10. Between universities.
    if public.nz_email_code_request('20210001@zz46p.test', '203.0.113.23') <> '{"send": false}'::jsonb then raise exception 'password university sent a code'; end if;
    if public.nz_email_code_request('20210001@hu.edu.jo', '203.0.113.23') <> '{"send": false}'::jsonb
       or public.nz_email_code_request('20210001@std.hu.edu.jo', '203.0.113.23') <> '{"send": false}'::jsonb then raise exception 'HU sent a code'; end if;
    if public.nz_email_code_request('20210001@nazaha.demo', '203.0.113.23') <> '{"send": false}'::jsonb then raise exception 'demo sent a code'; end if;
    if public.nz_email_code_request('20210001@elsewhere-zz.example', '203.0.113.23') <> '{"send": false}'::jsonb then raise exception 'unknown domain sent a code'; end if;
    -- M signs in with Microsoft, so its people get no code.
    if public.nz_email_code_request('20219998@zz46m.test', '203.0.113.23') <> '{"send": false}'::jsonb then raise exception 'Microsoft university sent a code'; end if;
    if (public.nz_email_code_request('20210007@std.zz46a.test', '203.0.113.23')->>'send')::boolean is not true then raise exception 'own sub-domain refused'; end if;
    if public.nz_email_code_request('20219999@xzz46a.test', '203.0.113.23') <> '{"send": false}'::jsonb then raise exception 'look-alike domain accepted'; end if;
    -- A code belongs to one address: not to a classmate, not to the same name elsewhere.
    c1 := public.nz_email_code_request('20210008@zz46a.test', '203.0.113.24')->>'code';
    if public.nz_email_code_verify('20210009@zz46a.test', c1)->>'error' is distinct from 'NZ_BAD_EMAIL_CODE'
       or public.nz_email_code_verify('20210008@zz46b.test', c1)->>'error' is distinct from 'NZ_BAD_EMAIL_CODE'
       or public.nz_email_code_verify('known@zz46b.test', c1)->>'error' is distinct from 'NZ_BAD_EMAIL_CODE' then
      raise exception 'code worked for another address';
    end if;
    if exists (select 1 from nazaha.accounts where email in ('20210009@zz46a.test', '20210008@zz46b.test')) then raise exception 'account made across universities'; end if;
    -- The university switched this off after the code went out.
    update nazaha.institutions set login_method = 'password' where id = ia;
    if public.nz_email_code_verify('20210008@zz46a.test', c1)->>'error' is distinct from 'NZ_BAD_EMAIL_CODE' then raise exception 'code worked after the method was switched off'; end if;
    update nazaha.institutions set login_method = 'email_code' where id = ia;
    if public.nz_email_code_verify('20210008@zz46a.test', c1)->'institution'->>'id' is distinct from ia::text then raise exception 'student landed in another university'; end if;

    -- 11. The sign-in route tells the app which step to show; old codes are cleared.
    perform set_config('request.headers', '', true);
    if public.nz_login_route('x@zz46a.test')->>'method' <> 'email_code' then raise exception 'route does not announce the method'; end if;
    update nazaha.email_codes set created_at = now() - interval '2 days';
    perform public.nz_email_code_request('20210010@zz46a.test', '203.0.113.25');
    if (select count(*) from nazaha.email_codes) <> 1 then raise exception 'old codes kept'; end if;

    if (select login_method from nazaha.institutions where code = 'hu') is distinct from before_hu
       or (select login_method from nazaha.institutions where code = 'demo') is distinct from before_demo then raise exception 'HU or demo touched'; end if;

    raise exception 'ROLLBACK_OK';
  exception when others then
    if sqlerrm <> 'ROLLBACK_OK' then raise; end if;
  end;
  raise notice '046 ok';
end $t$;
