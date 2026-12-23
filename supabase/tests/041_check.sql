-- Late, repeated and missing reports. Everything is rolled back.
do $t$
declare i uuid; ad uuid; tp text; ts text; tu text; st uuid; su uuid; d1 uuid; d2 uuid; r jsonb; s1 uuid; s2 uuid; v text; x nazaha.session_students;
begin
  begin
    insert into nazaha.institutions(code, name, login_method) values ('zz41', 'جامعة فحص', 'microsoft') returning id into i;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (i, 'proctor', 'مراقب', 'p@zz41.test') returning id into ad;
    tp := nazaha.issue_login(ad, '{}')->>'token';
    insert into nazaha.accounts(institution_id, role, university_number, full_name) values (i, 'student', '1', 'أ') returning id into st;
    r := nazaha.issue_login(st, '{"platform":"android"}'); ts := r->>'token'; d1 := (r->'device'->>'id')::uuid;
    insert into nazaha.accounts(institution_id, role, university_number, full_name) values (i, 'student', '2', 'ب') returning id into su;
    r := nazaha.issue_login(su, '{"platform":"ios"}'); tu := r->>'token'; d2 := (r->'device'->>'id')::uuid;
    s1 := (public.nz_session_open(tp, null, 'م1', 'ق1', 60)->>'id')::uuid;
    s2 := (public.nz_session_open(tp, null, 'م2', 'ق2', 60)->>'id')::uuid;

    -- Wrong hall before the start: released there, scanned here, no alert left behind.
    perform nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select q from nazaha.sessions q where id = s2), d1, null);
    perform public.nz_student_event(ts, 'screen_opened');
    perform public.nz_decide(tp, s2, st, 'release');
    if (select alert from nazaha.session_students where session_id = s2 and account_id = st) is not null then raise exception 'wrong hall alert'; end if;
    perform nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select q from nazaha.sessions q where id = s1), d1, null);
    perform nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select q from nazaha.sessions q where id = s1), d2, null);
    -- Unlocked while waiting: gone when the exam starts.
    perform public.nz_student_event(tu, 'screen_opened');
    if (select alert from nazaha.session_students where session_id = s1 and account_id = su) is distinct from 'screen_opened' then raise exception 'waiting alert'; end if;
    perform public.nz_session_start(tp, s1);
    if (select alert from nazaha.session_students where session_id = s1 and account_id = su) is not null then raise exception 'alert survived the start'; end if;
    update nazaha.sessions set started_at = now() - interval '40 minutes' where id = s1;
    update nazaha.session_students set checked_in_at = now() - interval '45 minutes' where session_id = s1;

    -- Three days old: stored apart, no alert.
    perform public.nz_student_event(ts, 'exit_attempt', '{}', 80, now() - interval '3 days');
    if (select alert from nazaha.session_students where session_id = s1 and account_id = st) is not null
       or (select session_id from nazaha.events where account_id = st and type = 'exit_attempt') is not null then raise exception 'stale event'; end if;

    -- Approved switch-off, then two announcements of one start-up.
    perform public.nz_decide(tp, s1, st, 'approve_power');
    perform public.nz_student_event(ts, 'boot_locked');
    perform public.nz_student_event(ts, 'boot_locked');
    if (select alert from nazaha.session_students where session_id = s1 and account_id = st) is not null then raise exception 'boot echo'; end if;
    -- Without an approval the first one still counts.
    perform public.nz_student_event(tu, 'boot_locked');
    if (select alert from nazaha.session_students where session_id = s1 and account_id = su) is distinct from 'unexpected_shutdown' then raise exception 'boot'; end if;
    perform public.nz_decide(tp, s1, su, 'excuse');

    -- Checking on a silent phone settles it.
    update nazaha.session_students set last_heartbeat_at = now() - interval '9 minutes', last_status = 'screen_off', state = 'checked_in' where session_id = s1 and account_id = st;
    select nazaha.student_status(q, y) into v from nazaha.session_students q, nazaha.sessions y where q.session_id = s1 and y.id = s1 and account_id = st;
    if v <> 'asleep_check' then raise exception 'silent: %', v; end if;
    perform public.nz_decide(tp, s1, st, 'checked');
    select nazaha.student_status(q, y) into v from nazaha.session_students q, nazaha.sessions y where q.session_id = s1 and y.id = s1 and account_id = st;
    if v <> 'asleep' then raise exception 'checked: %', v; end if;
    if (select excused from nazaha.session_students where session_id = s1 and account_id = st) then raise exception 'checked is not an excuse'; end if;

    -- Coming back leaves one line; the next heartbeat adds none.
    perform public.nz_student_state(ts, 80, 'screen_off', true, false);
    perform public.nz_student_state(ts, 80, 'screen_off', true, false);
    if (select count(*) from nazaha.events where session_id = s1 and account_id = st and type = 'monitor_gap' and (detail->>'seconds')::int between 530 and 550) <> 1 then raise exception 'gap'; end if;

    -- Sent out with an open alert: undecided on the record.
    perform public.nz_student_event(ts, 'screen_opened');
    perform public.nz_decide(tp, s1, st, 'release');
    if (select alert from nazaha.session_students where session_id = s1 and account_id = st) is distinct from 'screen_opened' then raise exception 'release hid an alert'; end if;

    -- Silent to the end, then an unlock from exam time arrives late.
    update nazaha.session_students set last_heartbeat_at = now() - interval '20 minutes', state = 'checked_in' where session_id = s1 and account_id = su;
    perform public.nz_session_end(tp, s1);
    if (select count(*) from nazaha.events where session_id = s1 and type = 'monitor_gap' and (detail->>'to_end')::boolean and account_id = su) <> 1
       or exists (select 1 from nazaha.events where session_id = s1 and type = 'monitor_gap' and (detail->>'to_end')::boolean and account_id = st) then raise exception 'silent to the end'; end if;
    perform public.nz_student_event(tu, 'screen_opened', '{}', 50, now() - interval '10 minutes');
    if (select alert from nazaha.session_students where session_id = s1 and account_id = su) is distinct from 'screen_opened' then raise exception 'late unlock'; end if;
    -- The proctor can still decide.
    perform public.nz_decide(tp, s1, su, 'excuse');
    if (select alert from nazaha.session_students where session_id = s1 and account_id = su) is not null then raise exception 'decide after end'; end if;

    -- Over the limit the phone is told to try again.
    insert into nazaha.events(account_id, type) select su, 'screen_on' from generate_series(1, 240);
    begin perform public.nz_student_event(tu, 'screen_on'); raise exception 'limit';
    exception when others then if sqlstate <> 'PT429' then raise; end if; end;

    if not exists (select 1 from jsonb_array_elements(public.nz_app_config()->'universities') e where e->>'code' = 'zz41' and e->>'login' = 'microsoft') then raise exception 'config'; end if;
    raise exception 'CHECK_OK';
  exception when others then if sqlerrm <> 'CHECK_OK' then raise; end if; end;
end $t$;
select 'ok';
