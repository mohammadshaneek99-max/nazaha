-- 055: "today" is the Amman day whatever the server's or the session's time zone is. The server's
-- clock cannot be moved, so the night window is reproduced from the other side: under a zone whose
-- date differs from Amman's right now, the old code would be a day off exactly as the UTC server is
-- at 01:00 in Amman. One of the two far zones always differs. Everything is rolled back.
do $t$
declare
  i uuid; ad uuid; pr uuid; ta text; tp text; ow text; s uuid; s_edge uuid; a uuid; b uuid; da uuid; db uuid; r jsonb; z text;
  v_today date := nazaha.amman_today(); v_skewed int := 0; f regprocedure;
begin
  begin
    foreach f in array array[
      'public.nz_admin_sessions(text,date,date)', 'public.nz_admin_report(text,date,date)',
      'public.nz_owner_overview(text,date,date)', 'public.nz_medical_note(text,uuid,uuid)',
      'nazaha.do_checkin(nazaha.ctx,nazaha.sessions,uuid,text)', 'public.nz_admin_student_profile(text,uuid)',
      'public.nz_session_state(text,uuid)']::regprocedure[] loop
      if pg_get_functiondef(f) ~* 'current_date' then raise exception '% still reads the server date', f; end if;
      if (select not coalesce('search_path=""' = any(proconfig), false) from pg_proc where oid = f) then raise exception '% lost its settings', f; end if;
    end loop;
    if exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
               where n.nspname in ('nazaha', 'public') and p.prosrc ~* 'current_date|now\(\)::date') then
      raise exception 'another function reads the server date';
    end if;

    insert into nazaha.institutions(code, name, login_method) values ('zz55', 'جامعة فحص', 'password') returning id into i;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (i, 'admin', 'مدير', 'a@zz55.test') returning id into ad;
    insert into nazaha.admin_totp(account_id, secret, enabled) values (ad, '\x00', true);
    ta := nazaha.issue_login(ad, '{}')->>'token';
    update nazaha.auth_sessions set mfa = true where account_id = ad;
    insert into nazaha.accounts(institution_id, role, full_name, email) values (i, 'proctor', 'مراقب', 'p@zz55.test') returning id into pr;
    tp := nazaha.issue_login(pr, '{}')->>'token';
    insert into nazaha.platform_owners(email) values ('o@zz55.test');
    ow := encode(extensions.gen_random_bytes(24), 'hex');
    insert into nazaha.owner_sessions(token_hash, email, expires_at) values (nazaha.hash_token(ow), 'o@zz55.test', now() + interval '1 hour');
    insert into nazaha.accounts(institution_id, role, university_number, full_name) values (i, 'student', '5501', 'ملاحظته لليوم') returning id into a;
    insert into nazaha.accounts(institution_id, role, university_number, full_name) values (i, 'student', '5502', 'ملاحظته انتهت أمس') returning id into b;
    insert into nazaha.medical_exceptions(account_id, note, valid_until) values (a, 'سارية', v_today), (b, 'منتهية', v_today - 1);

    da := (nazaha.issue_login(a, '{"platform":"ios"}')->'device'->>'id')::uuid;
    db := (nazaha.issue_login(b, '{"platform":"ios"}')->'device'->>'id')::uuid;

    -- One exam now, one on the first day of the default 30-day range.
    s := (public.nz_session_open(tp, null, 'مادة اليوم', 'قاعة', 60)->>'id')::uuid;
    s_edge := (public.nz_session_open(tp, null, 'مادة قبل شهر', 'قاعة', 60)->>'id')::uuid;
    update nazaha.sessions set status = 'ended', ended_at = created_at,
      created_at = ((v_today - 30)::timestamp + interval '12 hours') at time zone 'Asia/Amman' where id = s_edge;

    foreach z in array array['UTC', 'Asia/Amman', 'Etc/GMT+12', 'Etc/GMT-14'] loop
      perform set_config('timezone', z, true);
      if current_date <> v_today then v_skewed := v_skewed + 1; end if;

      r := public.nz_admin_sessions(ta, null, null);
      if (select count(*) from jsonb_array_elements(r) e where (e->>'id')::uuid in (s, s_edge)) <> 2 then
        raise exception '%: default sessions range misses a day', z;
      end if;
      r := public.nz_admin_report(ta, null, null);
      if (r->>'from')::date <> v_today - 30 or (r->>'to')::date <> v_today then raise exception '%: report range %..%', z, r->>'from', r->>'to'; end if;
      r := public.nz_owner_overview(ow);
      if (r->>'from')::date <> v_today - 120 or (r->>'to')::date <> v_today then raise exception '%: overview range %..%', z, r->>'from', r->>'to'; end if;
      if (select (e->>'sessions')::int from jsonb_array_elements(r->'institutions') e where (e->>'id')::uuid = i) <> 2 then
        raise exception '%: overview misses a session', z;
      end if;
      -- An explicit range is used as given.
      if jsonb_array_length(public.nz_admin_sessions(ta, v_today - 30, v_today - 30)) <> 1 then raise exception '%: explicit range changed', z; end if;

      -- The proctor is told about the note that still holds today and not about the one that ended yesterday.
      r := nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select q from nazaha.sessions q where id = s), da, null);
      if r->>'medical_note' is distinct from 'سارية' then raise exception '%: check-in hides a valid note', z; end if;
      r := nazaha.do_checkin(nazaha.auth(tp, array['proctor']), (select q from nazaha.sessions q where id = s), db, null);
      if r->>'medical_note' is not null then raise exception '%: check-in shows an ended note', z; end if;
      if public.nz_medical_note(tp, s, a)->>'note' is distinct from 'سارية' then raise exception '%: valid note hidden', z; end if;
      if public.nz_medical_note(tp, s, b)->>'note' is not null then raise exception '%: ended note shown', z; end if;
      r := public.nz_session_state(tp, s);
      if (select array_agg((e->>'has_medical')::boolean order by e->>'university_number') from jsonb_array_elements(r->'students') e)
         <> array[true, false] then raise exception '%: hall list medical flags', z; end if;
      if not (public.nz_admin_student_profile(ta, a)->'medical'->>'current')::boolean
         or (public.nz_admin_student_profile(ta, b)->'medical'->>'current')::boolean then
        raise exception '%: profile medical flags', z;
      end if;
    end loop;
    if v_skewed = 0 then raise exception 'no zone reproduced the night window'; end if;

    raise exception 'CHECK_OK';
  exception when others then if sqlerrm <> 'CHECK_OK' then raise; end if; end;
end $t$;
select 'ok';
