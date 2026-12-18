-- 022: الحساب التجريبي بس: «إضافة بوت» بيضيف طلاب وهميين (لحد 40 بالجلسة) عشان العرض.
-- البوتات ما بتنحسب من حد الحسابات التجريبية اليومي.
CREATE OR REPLACE FUNCTION public.nz_demo_add_bots(p_token text, p_session_id uuid, p_count integer DEFAULT 1)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  c nazaha.ctx; s nazaha.sessions; v_have int; v_add int; v_acc uuid; v_num text; v_ble int; i int;
  v_first text[] := array['أحمد','محمد','عمر','خالد','يوسف','زيد','حمزة','ليث','سيف','كرم','سارة','لين','رهف','دانا','تالا','جنى','ميس','رند','هبة','نور'];
  v_last text[] := array['العبادي','الزعبي','الخطيب','المومني','الشرمان','العمري','الحياري','الطراونة','المجالي','النعيمات','الرواشدة','الخلايلة','بني هاني','العجلوني','الكيلاني'];
begin
  c := nazaha.auth(p_token, array['proctor']);
  s := nazaha.proctor_session(c, p_session_id);
  if not exists (select 1 from nazaha.accounts a join nazaha.institutions n on n.id = a.institution_id
                 where a.id = c.account_id and a.is_demo and n.code = 'demo') then
    raise exception 'NZ_FORBIDDEN' using errcode = '42501';
  end if;
  if s.status = 'ended' then raise exception 'NZ_SESSION_ENDED' using errcode = '55000'; end if;
  select count(*) into v_have from nazaha.session_students ss join nazaha.accounts a on a.id = ss.account_id
  where ss.session_id = s.id and a.faculty = 'بوت';
  v_add := least(greatest(coalesce(p_count, 1), 1), 40 - v_have);
  if v_add <= 0 then raise exception 'NZ_BOT_LIMIT' using errcode = '54000'; end if;
  for i in 1..v_add loop
    loop
      v_num := '8' || nazaha.random_digits(6);
      exit when not exists (select 1 from nazaha.accounts where institution_id = s.institution_id and university_number = v_num);
    end loop;
    insert into nazaha.accounts(institution_id, role, university_number, full_name, faculty, is_demo)
    values (s.institution_id, 'student', v_num,
            v_first[nazaha.random_int(1, array_length(v_first, 1))] || ' ' || v_last[nazaha.random_int(1, array_length(v_last, 1))],
            'بوت', true)
    returning id into v_acc;
    select coalesce(max(ble_id), 0) + 1 into v_ble from nazaha.session_students where session_id = s.id;
    insert into nazaha.session_students(session_id, account_id, seat, ble_id, checked_in_by,
                                        locked, screen_on, last_status, last_heartbeat_at, last_battery, sweep_result)
    values (s.id, v_acc, chr(65 + ((v_have + i - 1) / 8)) || (1 + ((v_have + i - 1) % 8))::text, v_ble, c.account_id,
            true, false, 'screen_off', now(), nazaha.random_int(35, 98), 'clear');
  end loop;
  insert into nazaha.events(session_id, actor_id, type, detail, source)
  values (s.id, c.account_id, 'demo_bots_added', jsonb_build_object('count', v_add), 'proctor');
  return jsonb_build_object('added', v_add, 'bots', v_have + v_add);
end $function$
;

revoke all on function public.nz_demo_add_bots(text, uuid, integer) from public, anon, authenticated;
grant execute on function public.nz_demo_add_bots(text, uuid, integer) to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.nz_demo_login(p_role text, p_device jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_inst uuid; v_acc uuid; v_n text; v_num text;
begin
  select id into v_inst from nazaha.institutions where code = 'demo';
  if v_inst is null or p_role is null or p_role not in ('student', 'proctor') then
    return jsonb_build_object('error', 'NZ_BAD_LOGIN');
  end if;
  begin
    delete from nazaha.accounts where is_demo and created_at < now() - interval '2 days';
  exception when others then null;
  end;
  if (select count(*) from nazaha.accounts where is_demo and faculty is distinct from 'بوت' and created_at > now() - interval '1 day') >= 300 then
    return jsonb_build_object('error', 'NZ_RATE');
  end if;
  v_n := nazaha.random_digits(4);
  if p_role = 'student' then
    loop
      v_num := '9' || nazaha.random_digits(6);
      exit when not exists (select 1 from nazaha.accounts where institution_id = v_inst and university_number = v_num);
    end loop;
  end if;
  insert into nazaha.accounts(institution_id, role, university_number, full_name, faculty, is_demo)
  values (v_inst, p_role, v_num,
          case when p_role = 'student' then 'طالب تجريبي ' else 'دكتور تجريبي ' end || v_n, 'تجربة', true)
  returning id into v_acc;
  return nazaha.issue_login(v_acc, p_device);
end $function$
;
