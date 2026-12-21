do $t$
declare tok text; r jsonb; inst uuid; adm uuid; ten text := '11111111-2222-3333-4444-555555555555'; at text;
begin
  begin
    tok := public.nz_owner_issue('2620387@STD.hu.edu.jo', 'web')->>'owner_token';
    r := public.nz_owner_overview(tok);
    if not exists (select 1 from jsonb_array_elements(r->'institutions') e where e->>'code' = 'hu') then raise exception 'T1 FAIL'; end if;
    begin perform public.nz_owner_overview('bad'); raise exception 'T2 FAIL'; exception when others then if sqlerrm <> 'NZ_FORBIDDEN' then raise exception 'T2 FAIL %', sqlerrm; end if; end;
    begin perform public.nz_owner_issue('someone@hu.edu.jo'); raise exception 'T3 FAIL'; exception when others then if sqlerrm <> 'NZ_NOT_OWNER' then raise exception 'T3 FAIL %', sqlerrm; end if; end;
    inst := (public.nz_owner_create_institution(tok, 'chk27', 'جامعة فحص', 'chk27.edu.jo', ten, true)->>'id')::uuid;
    begin perform public.nz_owner_create_institution(tok, 'chk27', 'مكرر'); raise exception 'T4 FAIL'; exception when others then if sqlerrm <> 'NZ_CODE_TAKEN' then raise exception 'T4 FAIL %', sqlerrm; end if; end;
    adm := (public.nz_owner_add_admin(tok, inst, 'مدير الفحص', 'Boss@chk27.edu.jo')->>'id')::uuid;
    r := public.nz_panel_login_external('boss@chk27.edu.jo', ten, '{"platform":"web"}');
    if r->'account'->>'role' <> 'admin' then raise exception 'T5 FAIL %', r; end if;
    at := r->>'token';
    -- A new admin must enrol 2FA before seeing anything.
    begin perform public.nz_admin_overview(at); raise exception 'T6 FAIL'; exception when others then if sqlerrm <> 'NZ_2FA_REQUIRED' then raise exception 'T6 FAIL %', sqlerrm; end if; end;
    -- Panel sign-in never admits students or creates accounts.
    begin perform public.nz_panel_login_external('9999@std.chk27.edu.jo', ten); raise exception 'T7 FAIL'; exception when others then if sqlerrm <> 'NZ_NOT_ADMIN' then raise exception 'T7 FAIL %', sqlerrm; end if; end;
    -- An admin token does not open the owner console.
    begin perform public.nz_owner_overview(at); raise exception 'T8 FAIL'; exception when others then if sqlerrm <> 'NZ_FORBIDDEN' then raise exception 'T8 FAIL %', sqlerrm; end if; end;
    perform public.nz_owner_set_admin_active(tok, adm, false);
    begin perform public.nz_panel_login_external('boss@chk27.edu.jo', ten); raise exception 'T9 FAIL'; exception when others then if sqlerrm <> 'NZ_NOT_ADMIN' then raise exception 'T9 FAIL %', sqlerrm; end if; end;
    perform public.nz_owner_logout(tok);
    begin perform public.nz_owner_overview(tok); raise exception 'T10 FAIL'; exception when others then if sqlerrm <> 'NZ_FORBIDDEN' then raise exception 'T10 FAIL %', sqlerrm; end if; end;
    raise exception 'CHECK_OK';
  exception when others then
    if sqlerrm <> 'CHECK_OK' then raise; end if;
  end;
end $t$;
