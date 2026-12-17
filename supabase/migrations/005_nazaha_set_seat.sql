-- نزاهة — 005: تعديل رقم المقعد بعد المسح
create or replace function public.nz_set_seat(p_token text, p_session_id uuid, p_account_id uuid, p_seat text)
returns void language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; s nazaha.sessions;
begin
  c := nazaha.auth(p_token, array['proctor','admin']);
  s := nazaha.proctor_session(c, p_session_id);
  update nazaha.session_students set seat = nullif(trim(p_seat), '')
  where session_id = s.id and account_id = p_account_id;
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
end $$;
revoke all on function public.nz_set_seat(text, uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.nz_set_seat(text, uuid, uuid, text) to anon, authenticated, service_role;
