-- The owner brings a university on board from the panel, with no SQL.
-- 1. A password university's admin gets a one-time activation code from the owner and sets his own
--    password with it. Before this the owner could add an admin who had no way to sign in.
-- 2. The owner can reset two-step verification for an admin who lost the authenticator app.
-- 3. The owner overview says which admins can sign in and whether a university has an exam open.
-- Existing functions are changed by small edits so this applies whatever 044 did to them; the helper
-- lives in pg_temp and is gone when the session ends. Rollback: supabase/rollback/045_owner_onboarding.sql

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

-- 1. Activation code for an admin. Same code shape and storage as a student's code; three days are
--    enough to pass it on by phone, and a set password is dropped so the code is the only way in.
create function nazaha.issue_admin_code(p_account uuid) returns jsonb
language plpgsql set search_path = '' as $$
declare v_code text := nazaha.new_activation_code(); v_until timestamptz := now() + interval '3 days';
begin
  update nazaha.accounts set verify_code_hash = extensions.crypt(v_code, extensions.gen_salt('bf', 4)),
    verify_code_expires_at = v_until, password_hash = null, updated_at = now()
  where id = p_account;
  update nazaha.auth_sessions set revoked_at = now() where account_id = p_account and revoked_at is null;
  return jsonb_build_object('code', substr(v_code, 1, 5) || '-' || substr(v_code, 6), 'expires_at', v_until);
end $$;
revoke all on function nazaha.issue_admin_code(uuid) from public, anon, authenticated;

do $m$
begin
  -- A new admin of a password university leaves the dialog with a code; one who already has a
  -- password (a proctor made admin) keeps it.
  perform pg_temp.nz_edit('public.nz_owner_add_admin(text,uuid,text,text)',
    $a$declare v_owner text; v_id uuid;$a$,
    $b$declare v_owner text; v_id uuid; v_act jsonb;$b$);
  perform pg_temp.nz_edit('public.nz_owner_add_admin(text,uuid,text,text)',
    $a$  return jsonb_build_object('id', v_id);$a$,
    $b$  if (select login_method from nazaha.institutions where id = p_institution) = 'password'
     and (select password_hash is null from nazaha.accounts where id = v_id) then
    v_act := nazaha.issue_admin_code(v_id);
  end if;
  return jsonb_build_object('id', v_id, 'activation', v_act);$b$);

  -- An admin has no university number, so he activates with his email. The attempt key is lowered:
  -- otherwise each spelling of the same email would get its own eight tries.
  perform pg_temp.nz_edit('public.nz_activate(text,text,text,text,jsonb)',
    $a$':' || trim(coalesce(p_number,''));$a$,
    $b$':' || lower(trim(coalesce(p_number,'')));$b$);
  perform pg_temp.nz_edit('public.nz_activate(text,text,text,text,jsonb)',
    $a$where institution_id = i.id and university_number = trim(p_number)
    and role = 'student' and active and deleted_at is null$a$,
    $b$where institution_id = i.id and active and deleted_at is null
    and ((role = 'student' and university_number = trim(p_number))
      or (role = 'admin' and lower(email) = lower(trim(p_number))))$b$);

  perform pg_temp.nz_edit('public.nz_owner_overview(text,date,date)',
    $a$'role', a.role, 'active', a.active)$a$,
    $b$'role', a.role, 'active', a.active,
                     'two_factor', nazaha.admin_has_2fa(a.id), 'has_password', a.password_hash is not null)$b$);
  perform pg_temp.nz_edit('public.nz_owner_overview(text,date,date)',
    $a$        'last_session_at',$a$,
    $b$        'running_sessions', (select count(*) from nazaha.sessions s where s.institution_id = i.id
                       and (s.status = 'preparing' or (s.status = 'running' and s.ends_at > now()))),
        'last_session_at',$b$);
end $m$;

drop function pg_temp.nz_edit(regprocedure, text, text);

-- A fresh code for an admin who lost the first one or forgot his password.
create function public.nz_owner_admin_code(p_token text, p_account uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_owner text; a nazaha.accounts; v_act jsonb;
begin
  v_owner := nazaha.owner_auth(p_token);
  select * into a from nazaha.accounts
  where id = p_account and role = 'admin' and active and not is_demo and deleted_at is null for update;
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  if (select login_method from nazaha.institutions where id = a.institution_id) <> 'password' then
    raise exception 'NZ_USE_UNIVERSITY_LOGIN' using errcode = '55000';
  end if;
  v_act := nazaha.issue_admin_code(a.id);
  insert into nazaha.events(account_id, type, detail, source)
  values (a.id, 'admin_code_issued', jsonb_build_object('by', v_owner), 'owner');
  return v_act;
end $$;
revoke all on function public.nz_owner_admin_code(text, uuid) from public;
grant execute on function public.nz_owner_admin_code(text, uuid) to anon, authenticated;

-- 2. An admin cannot reset his own two-step verification and a university may have no second admin.
create function public.nz_owner_reset_admin_2fa(p_token text, p_account uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_owner text;
begin
  v_owner := nazaha.owner_auth(p_token);
  if not exists (select 1 from nazaha.accounts
                 where id = p_account and role in ('admin','dean') and not is_demo and deleted_at is null) then
    raise exception 'NZ_NOT_FOUND' using errcode = 'P0002';
  end if;
  delete from nazaha.admin_totp where account_id = p_account;
  update nazaha.auth_sessions set revoked_at = now() where account_id = p_account and revoked_at is null;
  insert into nazaha.events(account_id, type, detail, source)
  values (p_account, '2fa_reset', jsonb_build_object('by', v_owner), 'owner');
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.nz_owner_reset_admin_2fa(text, uuid) from public;
grant execute on function public.nz_owner_reset_admin_2fa(text, uuid) to anon, authenticated;
