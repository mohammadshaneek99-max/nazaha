-- Undoes 055_amman_dates.sql: the seven functions go back to the server's date.

do $m$
declare f regprocedure; d text;
begin
  foreach f in array array[
    'public.nz_admin_sessions(text,date,date)', 'public.nz_admin_report(text,date,date)',
    'public.nz_owner_overview(text,date,date)', 'public.nz_medical_note(text,uuid,uuid)',
    'nazaha.do_checkin(nazaha.ctx,nazaha.sessions,uuid,text)', 'public.nz_admin_student_profile(text,uuid)',
    'public.nz_session_state(text,uuid)']::regprocedure[] loop
    d := pg_get_functiondef(f);
    -- The owner's overview already read the billing period by the Amman day; that call is set aside and kept.
    d := replace(d, 'billing_period_at(i.id, nazaha.amman_today())', 'billing_period_at(i.id, nazaha.nz_kept())');
    if position('nazaha.amman_today()' in d) = 0 then raise exception 'ROLLBACK_MISS %', f; end if;
    d := replace(d, 'nazaha.amman_today()', 'current_date');
    execute replace(d, 'billing_period_at(i.id, nazaha.nz_kept())', 'billing_period_at(i.id, nazaha.amman_today())');
  end loop;
end $m$;
