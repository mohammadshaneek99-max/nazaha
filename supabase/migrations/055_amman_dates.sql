-- "Today" is the day in Amman, not the day on the server. The server's clock is UTC, so from midnight
-- to 03:00 in Amman these seven functions still worked on yesterday: a medical note that ended
-- yesterday was shown for one more night, and the default date ranges stopped a day short.
-- Outside that window nothing changes. Small edits, written as edits so they apply whatever else the
-- functions hold; the helper lives in pg_temp. Rollback: supabase/rollback/055_amman_dates.sql

create function pg_temp.nz_edit(p_fn regprocedure, p_from text, p_to text) returns void
language plpgsql as $f$
declare d text := pg_get_functiondef(p_fn);
begin
  if position(p_from in d) = 0 then raise exception 'EDIT_MISS % : %', p_fn, left(p_from, 60); end if;
  if position(p_from in d) <> length(d) - position(reverse(p_from) in reverse(d)) - length(p_from) + 2 then
    raise exception 'EDIT_AMBIGUOUS % : %', p_fn, left(p_from, 60);
  end if;
  execute replace(d, p_from, p_to);
end $f$;

do $m$
declare f regprocedure;
begin
  -- The default range of the sessions list, the report and the owner's overview.
  foreach f in array array['public.nz_admin_sessions(text,date,date)', 'public.nz_admin_report(text,date,date)']::regprocedure[] loop
    perform pg_temp.nz_edit(f,
      $a$coalesce(p_from, current_date - 30); v_to date := coalesce(p_to, current_date);$a$,
      $b$coalesce(p_from, nazaha.amman_today() - 30); v_to date := coalesce(p_to, nazaha.amman_today());$b$);
  end loop;
  perform pg_temp.nz_edit('public.nz_owner_overview(text,date,date)',
    $a$coalesce(p_from, current_date - 120); v_to date := coalesce(p_to, current_date);$a$,
    $b$coalesce(p_from, nazaha.amman_today() - 120); v_to date := coalesce(p_to, nazaha.amman_today());$b$);

  -- A medical note is valid through its last day in Amman.
  perform pg_temp.nz_edit('public.nz_medical_note(text,uuid,uuid)',
    $a$m.valid_until >= current_date);$a$, $b$m.valid_until >= nazaha.amman_today());$b$);
  perform pg_temp.nz_edit('nazaha.do_checkin(nazaha.ctx,nazaha.sessions,uuid,text)',
    $a$valid_until >= current_date);$a$, $b$valid_until >= nazaha.amman_today());$b$);
  perform pg_temp.nz_edit('public.nz_admin_student_profile(text,uuid)',
    $a$m.valid_until >= current_date)$a$, $b$m.valid_until >= nazaha.amman_today())$b$);
  perform pg_temp.nz_edit('public.nz_session_state(text,uuid)',
    $a$m.valid_until >= current_date))$a$, $b$m.valid_until >= nazaha.amman_today()))$b$);
end $m$;

drop function pg_temp.nz_edit(regprocedure, text, text);
