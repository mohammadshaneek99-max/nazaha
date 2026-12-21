-- 028: owner tokens require a registered tenant and a matching email domain,
-- so a personal account or foreign tenant using the same address cannot obtain one.
drop function if exists public.nz_owner_issue(text, text);
create or replace function public.nz_owner_issue(p_email text, p_platform text, p_tenant text)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare o nazaha.platform_owners; i nazaha.institutions; v_token text := nazaha.new_token(); v_ttl interval;
  v_mail text := lower(trim(coalesce(p_email,''))); v_domain text;
begin
  v_domain := split_part(v_mail, '@', 2);
  select * into o from nazaha.platform_owners where email = v_mail;
  if not found then raise exception 'NZ_NOT_OWNER' using errcode = '42501'; end if;
  select * into i from nazaha.institutions where lower(coalesce(p_tenant,'')) = any(ms_tenant_ids) limit 1;
  if not found or not (v_domain = any(i.ms_domains) or (i.email_domain is not null
       and (v_domain = lower(i.email_domain) or v_domain like '%.' || lower(i.email_domain)))) then
    raise exception 'NZ_NOT_OWNER' using errcode = '42501';
  end if;
  v_ttl := case when p_platform in ('ios','android') then interval '30 days' else interval '12 hours' end;
  insert into nazaha.owner_sessions(token_hash, email, platform, expires_at, last_seen_at)
  values (nazaha.hash_token(v_token), o.email, left(coalesce(p_platform,'web'), 20), now() + v_ttl, now());
  delete from nazaha.owner_sessions where expires_at < now() - interval '7 days';
  return jsonb_build_object('owner_token', v_token, 'owner', jsonb_build_object('email', o.email, 'full_name', o.full_name));
end $$;
revoke all on function public.nz_owner_issue(text, text, text) from public, anon, authenticated;
grant execute on function public.nz_owner_issue(text, text, text) to service_role;
