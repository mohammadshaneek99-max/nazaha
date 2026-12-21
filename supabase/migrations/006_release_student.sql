-- 006: proctor decision `release` unlocks a single student.
create or replace function public.nz_decide(
  p_token text, p_session_id uuid, p_account_id uuid, p_decision text, p_note text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; s nazaha.sessions; ss nazaha.session_students; v_status text;
begin
  c := nazaha.auth(p_token, array['proctor','admin']);
  s := nazaha.proctor_session(c, p_session_id);
  select * into ss from nazaha.session_students where session_id = s.id and account_id = p_account_id;
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  v_status := nazaha.student_status(ss, s);

  if p_decision = 'excuse' then
    update nazaha.session_students set alert = null, excused = true,
      state = case when v_status in ('offline','battery_dead') then 'powered_off' else state end
    where session_id = s.id and account_id = p_account_id;
  elsif p_decision = 'reactivate' then
    update nazaha.session_students set alert = null, relock_requested = true,
      state = case when state = 'no_device' then state else 'checked_in' end
    where session_id = s.id and account_id = p_account_id;
  elsif p_decision = 'violation' then
    update nazaha.session_students set violation = true, alert = null
    where session_id = s.id and account_id = p_account_id;
  elsif p_decision = 'approve_power' then
    update nazaha.session_students set state = 'powered_off'
    where session_id = s.id and account_id = p_account_id;
  elsif p_decision = 'deny_power' then
    update nazaha.session_students set state = 'checked_in'
    where session_id = s.id and account_id = p_account_id and state = 'power_requested';
  elsif p_decision = 'release' then
    -- Early release for one student (paper handed in, or a special case).
    update nazaha.session_students set state = 'finished', alert = null, relock_requested = false
    where session_id = s.id and account_id = p_account_id;
  elsif p_decision = 'clear_violation' then
    update nazaha.session_students set violation = false
    where session_id = s.id and account_id = p_account_id;
  else
    raise exception 'NZ_BAD_INPUT' using errcode = '22023';
  end if;

  insert into nazaha.events(session_id, account_id, actor_id, type, detail, source)
  values (s.id, p_account_id, c.account_id, 'decision_' || p_decision,
          jsonb_build_object('note', p_note, 'status_before', v_status), 'proctor');
end $$;
