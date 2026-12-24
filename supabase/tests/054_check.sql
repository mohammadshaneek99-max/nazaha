-- Push notifications (054): who gets a push for an alert and who does not, what the queue hands to the
-- sender, and that a token leaves with its sign-in. Everything is rolled back.

create function pg_temp.refusal(p_sql text) returns text language plpgsql as $f$
begin
  execute p_sql;
  return 'NO_ERROR';
exception when others then return sqlerrm;
end $f$;

do $t$
declare
  ia uuid; ib uuid; p1 uuid; p2 uuid; p3 uuid; px uuid; s1 uuid; s2 uuid; s3 uuid; bot uuid;
  t1 text; t2 text; t3 text; tx text; ts1 text; ts2 text; ts3 text; d1 uuid; d2 uuid;
  run uuid; prep uuid; r jsonb; n int; x text;
  k1 text := repeat('a', 64); k2 text := repeat('b', 64); k3 text := repeat('c', 64); kx text := repeat('d', 64);
begin
  begin
    insert into nazaha.institutions(code, name) values ('zz54a', 'جامعة أ') returning id into ia;
    insert into nazaha.institutions(code, name) values ('zz54b', 'جامعة ب') returning id into ib;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (ia, 'proctor', 'مراقب أول', 'p1@zz54a.test') returning id into p1;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (ia, 'proctor', 'مراقب ثاني', 'p2@zz54a.test') returning id into p2;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (ia, 'proctor', 'مراقب قاعة أخرى', 'p3@zz54a.test') returning id into p3;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (ib, 'proctor', 'مراقب جامعة أخرى', 'px@zz54b.test') returning id into px;
    insert into nazaha.accounts(institution_id, role, full_name, university_number) values (ia, 'student', 'سليم الطالب', '5400001') returning id into s1;
    insert into nazaha.accounts(institution_id, role, full_name, university_number) values (ia, 'student', 'طالب ثاني', '5400002') returning id into s2;
    insert into nazaha.accounts(institution_id, role, full_name, university_number) values (ia, 'student', 'طالب ثالث', '5400003') returning id into s3;
    insert into nazaha.accounts(institution_id, role, full_name, university_number, faculty, is_demo) values (ia, 'student', 'بوت', '8400001', 'بوت', true) returning id into bot;
    r := nazaha.issue_login(p1, '{"platform":"ios"}'); t1 := r->>'token'; d1 := (r->'device'->>'id')::uuid;
    r := nazaha.issue_login(p2, '{"platform":"ios"}'); t2 := r->>'token'; d2 := (r->'device'->>'id')::uuid;
    t3 := nazaha.issue_login(p3, '{"platform":"ios"}')->>'token';
    tx := nazaha.issue_login(px, '{"platform":"ios"}')->>'token';
    ts1 := nazaha.issue_login(s1, '{"platform":"ios"}')->>'token';
    ts2 := nazaha.issue_login(s2, '{"platform":"ios"}')->>'token';
    ts3 := nazaha.issue_login(s3, '{"platform":"ios"}')->>'token';

    insert into nazaha.sessions(institution_id, opened_by, course_name, duration_min, status, join_code, ble_code, started_at, ends_at)
      values (ia, p1, 'فيزياء 101', 60, 'running', 'ZZ54RUN', 5401, now() - interval '10 minutes', now() + interval '50 minutes') returning id into run;
    insert into nazaha.sessions(institution_id, opened_by, duration_min, status, join_code, ble_code)
      values (ia, p1, 60, 'preparing', 'ZZ54PRE', 5402) returning id into prep;
    insert into nazaha.session_proctors(session_id, account_id) values (run, p1), (run, p2), (prep, p1);
    insert into nazaha.session_students(session_id, account_id, ble_id, seat, locked, last_heartbeat_at, checked_in_at)
      values (run, s1, 1, 'A1', true, now(), now() - interval '9 minutes'),
             (run, s2, 2, 'A2', true, now(), now() - interval '9 minutes'),
             (run, bot, 3, 'A3', true, now(), now() - interval '9 minutes'),
             (prep, s3, 1, 'B1', true, now(), now() - interval '9 minutes');

    -- 1. The queue is the server's: no client reaches the tables, the claim or the result.
    if has_function_privilege('anon', 'public.nz_push_claim(integer)', 'execute')
       or has_function_privilege('authenticated', 'public.nz_push_claim(integer)', 'execute')
       or has_function_privilege('anon', 'public.nz_push_done(bigint[],text[])', 'execute')
       or has_function_privilege('authenticated', 'public.nz_push_done(bigint[],text[])', 'execute')
       or not has_function_privilege('service_role', 'public.nz_push_claim(integer)', 'execute')
       or not has_function_privilege('service_role', 'public.nz_push_done(bigint[],text[])', 'execute') then
      raise exception 'claim or done has the wrong grants';
    end if;
    if has_table_privilege('anon', 'nazaha.push_tokens', 'select') or has_table_privilege('authenticated', 'nazaha.push_outbox', 'select')
       or (select count(*) from pg_class where oid in ('nazaha.push_tokens'::regclass, 'nazaha.push_outbox'::regclass) and relrowsecurity) <> 2 then
      raise exception 'push tables open';
    end if;
    if (select count(*) from pg_proc p where p.proname in ('nz_push_register', 'nz_push_unregister', 'nz_push_seen', 'nz_push_claim',
          'nz_push_done', 'tg_push_alert', 'tg_push_signed_out') and p.prosecdef and p.proconfig @> array['search_path=""']) <> 7 then
      raise exception 'definer or search_path missing';
    end if;

    -- 2. Registration: for the signed-in proctor's own phone, well-formed, and the token follows the last sign-in.
    x := pg_temp.refusal(format('select public.nz_push_register(%L, %L, ''ios'', ''production'', ''ar'')', ts1, k1));
    if x <> 'NZ_FORBIDDEN' then raise exception 'a student registered: %', x; end if;
    x := pg_temp.refusal(format('select public.nz_push_register(%L, %L, ''ios'', ''production'', ''ar'')', repeat('z', 64), k1));
    if x <> 'NZ_AUTH' then raise exception 'no sign-in registered: %', x; end if;
    foreach x in array array[
      format('select public.nz_push_register(%L, ''not-a-token'', ''ios'', ''production'', ''ar'')', t1),
      format('select public.nz_push_register(%L, %L, ''android'', ''production'', ''ar'')', t1, k1),
      format('select public.nz_push_register(%L, %L, ''ios'', ''staging'', ''ar'')', t1, k1),
      format('select public.nz_push_register(%L, %L, ''ios'', ''production'', ''fr'')', t1, k1),
      format('select public.nz_push_register(%L, null, ''ios'', ''production'', null)', t1)] loop
      if pg_temp.refusal(x) <> 'NZ_BAD_INPUT' then raise exception 'accepted: %', x; end if;
    end loop;
    perform public.nz_push_register(t1, k2, 'ios', 'production', 'ar');
    perform public.nz_push_register(t2, k2, 'ios', 'sandbox', 'en');
    if (select count(*) from nazaha.push_tokens) <> 1 or not exists (select 1 from nazaha.push_tokens where device_id = d2 and account_id = p2) then
      raise exception 'the token did not move to the last phone that registered it';
    end if;
    perform public.nz_push_register(t1, k1, 'ios', 'production', 'ar');
    perform public.nz_push_register(t1, k1, 'ios', 'production', 'ar');
    perform public.nz_push_register(t3, k3, 'ios', 'production', 'ar');
    perform public.nz_push_register(tx, kx, 'ios', 'production', 'ar');
    if (select count(*) from nazaha.push_tokens where token in (k1, k2, k3, kx)) <> 4 then raise exception 'tokens not stored'; end if;

    -- 3. An alert in a running session: one row per phone of that session's proctors, nobody else.
    perform public.nz_student_event(ts1, 'exit_attempt', '{}');
    if (select count(*) from nazaha.push_outbox) <> 2
       or (select count(*) from nazaha.push_outbox where session_id = run and student_id = s1 and kind = 'exit_attempt' and seat = 'A1'
             and device_id in (d1, d2) and due_at > now() + interval '4 seconds') <> 2 then
      raise exception 'expected one push for each of the two proctors of the session';
    end if;
    -- The same alert again is not a new alert; a different one replaces the row instead of adding one.
    perform public.nz_student_event(ts1, 'exit_attempt', '{}');
    update nazaha.push_outbox set attempts = 3;
    update nazaha.session_students set alert = 'unlocked_boot' where session_id = run and account_id = s1;
    if (select count(*) from nazaha.push_outbox where kind = 'unlocked_boot' and attempts = 0) <> 2 or (select count(*) from nazaha.push_outbox) <> 2 then
      raise exception 'a changed alert must replace the queued push';
    end if;

    -- 4. Nobody is rung for: a session that has not started, a demo bot, a proctor's own sweep result,
    --    an alert on a recorded violation, or a session whose time is up.
    delete from nazaha.push_outbox;
    perform public.nz_student_event(ts3, 'exit_attempt', '{}');
    if not exists (select 1 from nazaha.session_students where session_id = prep and alert = 'exit_attempt') then raise exception 'setup: no alert before the start'; end if;
    update nazaha.session_students set alert = 'exit_attempt' where session_id = run and account_id = bot;
    perform public.nz_sweep(t1, run, s2, 'detected');
    update nazaha.session_students set alert = null where session_id = run and account_id = s2;
    update nazaha.session_students set violation = true where session_id = run and account_id = s2;
    update nazaha.session_students set alert = 'screen_opened' where session_id = run and account_id = s2;
    update nazaha.session_students set violation = false, alert = null where session_id = run and account_id = s2;
    update nazaha.sessions set ends_at = now() - interval '1 second' where id = run;
    update nazaha.session_students set alert = 'screen_opened' where session_id = run and account_id = s2;
    if exists (select 1 from nazaha.push_outbox) then
      raise exception 'a push was queued that should not be: %', (select jsonb_agg(to_jsonb(o)) from nazaha.push_outbox o);
    end if;
    update nazaha.sessions set ends_at = now() + interval '50 minutes' where id = run;
    update nazaha.session_students set alert = null where session_id = run and account_id = s2;

    -- Security test mode hides silence, not a stored alert: the list shows it, so it rings.
    update nazaha.institutions set settings = '{"security_test": true}' where id = ia;
    perform public.nz_student_event(ts2, 'screen_opened', '{}');
    if (select count(*) from nazaha.push_outbox where student_id = s2 and kind = 'screen_opened') <> 2 then raise exception 'test mode swallowed a listed alert'; end if;
    update nazaha.institutions set settings = '{}' where id = ia;

    -- A proctor whose sign-in was revoked, or who was removed from the hall, is not rung.
    delete from nazaha.push_outbox;
    update nazaha.session_students set alert = null where session_id = run and account_id = s2;
    update nazaha.accounts set active = false where id = p2;
    perform public.nz_student_event(ts2, 'screen_opened', '{}');
    if (select array_agg(device_id) from nazaha.push_outbox) is distinct from array[d1] then raise exception 'a disabled proctor was queued'; end if;
    update nazaha.accounts set active = true where id = p2;

    -- 5. Claiming: nothing before the six seconds, then each row once, leased for a retry.
    update nazaha.session_students set alert = null where session_id = run and account_id in (s1, s2);
    delete from nazaha.push_outbox;
    perform public.nz_student_event(ts1, 'exit_attempt', '{}');
    r := public.nz_push_claim();
    if jsonb_array_length(r->'rows') <> 0 or not (r->>'next_ms')::int > 0 then raise exception 'claimed too early: %', r; end if;
    update nazaha.push_outbox set due_at = now() - interval '1 second';
    r := public.nz_push_claim();
    if jsonb_array_length(r->'rows') <> 2 or not (r->>'next_ms')::int between 4000 and 5000 then raise exception 'claim: %', r; end if;
    if (select count(*) from jsonb_array_elements(r->'rows') e
        where e->>'kind' = 'exit_attempt' and e->>'seat' = 'A1' and e->>'session' = run::text and e->>'exam' = 'فيزياء 101'
          and e->>'alert_id' = md5(run::text || ':' || s1::text) and e->>'token' in (k1, k2)
          and e->>'env' in ('production', 'sandbox') and e->>'lang' in ('ar', 'en')) <> 2 then
      raise exception 'claimed rows are wrong: %', r;
    end if;
    -- What leaves for Apple names no student.
    if r::text like '%سليم%' or r::text like '%5400001%' or r::text like '%' || s1::text || '%' then raise exception 'the push identifies the student'; end if;
    if jsonb_array_length(public.nz_push_claim()->'rows') <> 0 then raise exception 'a leased row was handed out twice'; end if;

    -- Results: sent goes, retry stays and comes back later with a longer lease, gone takes the token.
    x := pg_temp.refusal('select public.nz_push_done(array[1,2]::bigint[], array[''sent''])');
    if x <> 'NZ_BAD_INPUT' then raise exception 'uneven results accepted: %', x; end if;
    perform public.nz_push_done(
      array[(select id from nazaha.push_outbox where device_id = d1), (select id from nazaha.push_outbox where device_id = d2)],
      array['sent', 'retry']);
    if (select array_agg(device_id) from nazaha.push_outbox) is distinct from array[d2] then raise exception 'done: sent or retry mishandled'; end if;
    update nazaha.push_outbox set due_at = now() - interval '1 second';
    r := public.nz_push_claim();
    if jsonb_array_length(r->'rows') <> 1 or (select attempts from nazaha.push_outbox) <> 2
       or (select due_at from nazaha.push_outbox) <> now() + interval '10 seconds' then raise exception 'retry lease: %', r; end if;
    perform public.nz_push_done(array[(r->'rows'->0->>'id')::bigint], array['gone']);
    if exists (select 1 from nazaha.push_outbox) or exists (select 1 from nazaha.push_tokens where device_id = d2)
       or not exists (select 1 from nazaha.push_tokens where device_id = d1) then raise exception 'gone must remove that token only'; end if;
    perform public.nz_push_register(t2, k2, 'ios', 'sandbox', 'en');

    -- 6. Dropped unsent: the app already showed it, the proctor settled it, or it is two minutes old.
    update nazaha.session_students set alert = null where session_id = run and account_id = s1;
    perform public.nz_student_event(ts1, 'screen_opened', '{}');
    update nazaha.push_outbox set created_at = now() - interval '5 seconds', due_at = now() - interval '1 second';
    perform public.nz_push_seen(t1, now() + interval '1 hour');
    if (select seen_at from nazaha.push_tokens where device_id = d1) <> now() then raise exception 'seen_at must not run ahead of the server'; end if;
    r := public.nz_push_claim();
    if jsonb_array_length(r->'rows') <> 1 or r->'rows'->0->>'token' <> k2 or exists (select 1 from nazaha.push_outbox where device_id = d1) then
      raise exception 'a phone that showed the alert was still pushed: %', r;
    end if;
    update nazaha.push_outbox set due_at = now() - interval '1 second';
    perform public.nz_decide(t1, run, s1, 'excuse');
    r := public.nz_push_claim();
    if jsonb_array_length(r->'rows') <> 0 or exists (select 1 from nazaha.push_outbox) or r->'next_ms' <> 'null' then raise exception 'a settled alert was pushed: %', r; end if;
    update nazaha.push_tokens set seen_at = null;
    perform public.nz_student_event(ts1, 'exit_attempt', '{}');
    update nazaha.push_outbox set created_at = now() - interval '121 seconds', due_at = now() - interval '1 second';
    r := public.nz_push_claim();
    if jsonb_array_length(r->'rows') <> 0 or exists (select 1 from nazaha.push_outbox) then raise exception 'a stale push was sent: %', r; end if;

    -- 6b. A phone that went silent is no stored alert: the queue judges it itself, rings once while it
    --     lasts, again if it comes back, and never under security test mode, where the list hides it.
    update nazaha.institutions set settings = settings - 'security_test' where id = ia;
    update nazaha.session_students set alert = null where session_id = run;
    delete from nazaha.push_outbox;
    update nazaha.session_students set last_heartbeat_at = now() - interval '2 minutes', last_ble_at = null, screen_on = true, last_status = null
      where session_id = run and account_id = s2;
    perform public.nz_push_claim();
    if not exists (select 1 from nazaha.push_outbox where student_id = s2 and kind = 'offline')
       or exists (select 1 from nazaha.push_outbox where student_id <> s2) then
      raise exception 'a silent phone was not queued: %', (select jsonb_agg(to_jsonb(o)) from nazaha.push_outbox o);
    end if;
    delete from nazaha.push_outbox;
    perform public.nz_push_claim();
    if exists (select 1 from nazaha.push_outbox) then raise exception 'a lasting state rang twice'; end if;
    update nazaha.session_students set last_heartbeat_at = now() where session_id = run and account_id = s2;
    perform public.nz_push_claim();
    if exists (select 1 from nazaha.push_derived) then raise exception 'a passed state was remembered'; end if;
    update nazaha.session_students set last_heartbeat_at = now() - interval '2 minutes' where session_id = run and account_id = s2;
    perform public.nz_push_claim();
    if not exists (select 1 from nazaha.push_outbox where student_id = s2 and kind = 'offline') then raise exception 'a returning state did not ring'; end if;
    delete from nazaha.push_outbox; delete from nazaha.push_derived;
    update nazaha.institutions set settings = settings || '{"security_test": true}' where id = ia;
    perform public.nz_push_claim();
    if exists (select 1 from nazaha.push_outbox) then raise exception 'security test mode rang for a silent phone'; end if;
    update nazaha.institutions set settings = settings - 'security_test' where id = ia;
    update nazaha.session_students set last_heartbeat_at = now() where session_id = run and account_id = s2;
    perform public.nz_push_claim();

    -- 7. The token leaves with the sign-in: unregistering, signing out, deleting the account.
    update nazaha.session_students set alert = null where session_id = run and account_id = s1;
    perform public.nz_student_event(ts1, 'exit_attempt', '{}');
    perform public.nz_push_unregister(t3);
    if exists (select 1 from nazaha.push_tokens where token = k3) then raise exception 'unregister left the token'; end if;
    perform public.nz_logout(t1);
    if exists (select 1 from nazaha.push_tokens where device_id = d1) or exists (select 1 from nazaha.push_outbox where device_id = d1) then
      raise exception 'sign-out left the token or its queued push';
    end if;
    perform nazaha.erase_identity(p2);
    if exists (select 1 from nazaha.push_tokens where account_id = p2) or exists (select 1 from nazaha.push_outbox) then raise exception 'account deletion left the token'; end if;
    -- Scoping: the other university's proctor and the other hall's proctor never had a row.
    if (select count(*) from nazaha.push_tokens) <> 1 or not exists (select 1 from nazaha.push_tokens where token = kx) then raise exception 'unexpected tokens left'; end if;

    raise exception 'ROLLBACK_OK';
  exception when others then
    if sqlerrm <> 'ROLLBACK_OK' then raise; end if;
  end;
  raise notice '054 ok';
end $t$;
