-- Undoes 045_owner_onboarding.sql: admins of password universities get no activation code again,
-- activation is students-only, and the owner's code and two-step reset functions are gone.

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
begin
  perform pg_temp.nz_edit('public.nz_owner_add_admin(text,uuid,text,text)',
    $a$  if (select login_method from nazaha.institutions where id = p_institution) = 'password'
     and (select password_hash is null from nazaha.accounts where id = v_id) then
    v_act := nazaha.issue_admin_code(v_id);
  end if;
  return jsonb_build_object('id', v_id, 'activation', v_act);$a$,
    $b$  return jsonb_build_object('id', v_id);$b$);
  perform pg_temp.nz_edit('public.nz_owner_add_admin(text,uuid,text,text)',
    $a$declare v_owner text; v_id uuid; v_act jsonb;$a$,
    $b$declare v_owner text; v_id uuid;$b$);

  perform pg_temp.nz_edit('public.nz_activate(text,text,text,text,jsonb)',
    $a$':' || lower(trim(coalesce(p_number,'')));$a$,
    $b$':' || trim(coalesce(p_number,''));$b$);
  perform pg_temp.nz_edit('public.nz_activate(text,text,text,text,jsonb)',
    $a$where institution_id = i.id and active and deleted_at is null
    and ((role = 'student' and university_number = trim(p_number))
      or (role = 'admin' and lower(email) = lower(trim(p_number))))$a$,
    $b$where institution_id = i.id and university_number = trim(p_number)
    and role = 'student' and active and deleted_at is null$b$);

  perform pg_temp.nz_edit('public.nz_owner_overview(text,date,date)',
    $a$'role', a.role, 'active', a.active,
                     'two_factor', nazaha.admin_has_2fa(a.id), 'has_password', a.password_hash is not null)$a$,
    $b$'role', a.role, 'active', a.active)$b$);
  perform pg_temp.nz_edit('public.nz_owner_overview(text,date,date)',
    $a$        'running_sessions', (select count(*) from nazaha.sessions s where s.institution_id = i.id
                       and (s.status = 'preparing' or (s.status = 'running' and s.ends_at > now()))),
        'last_session_at',$a$,
    $b$        'last_session_at',$b$);
end $m$;

drop function pg_temp.nz_edit(regprocedure, text, text);

drop function public.nz_owner_reset_admin_2fa(text, uuid);
drop function public.nz_owner_admin_code(text, uuid);
drop function nazaha.issue_admin_code(uuid);
