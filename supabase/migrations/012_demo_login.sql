-- =====================================================================
-- نزاهة — 012: دخول تجريبي بكبسة وحدة (للتجربة والعرض فقط)
-- بيشتغل فقط على الجامعة التجريبية (demo)، وما بيشتغل على حساب المدير.
-- نسخة الجامعة الحقيقية (NZ_INSTITUTION=hu) ما بتعرض أزرار التجربة أصلاً.
-- =====================================================================

create or replace function public.nz_demo_login(p_role text, p_device jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_inst uuid; v_acc uuid; v_key text := 'demo:' || coalesce(p_role, '');
begin
  perform nazaha.rate_check(v_key);
  select id into v_inst from nazaha.institutions where code = 'demo';
  if v_inst is null or p_role not in ('student', 'proctor') then
    return jsonb_build_object('error', 'NZ_BAD_LOGIN');
  end if;
  select id into v_acc from nazaha.accounts
  where institution_id = v_inst and role = p_role and active and deleted_at is null
    and password_hash is not null
  order by case when university_number = '2021453' then 0 else 1 end, created_at
  limit 1;
  if v_acc is null then return jsonb_build_object('error', 'NZ_BAD_LOGIN'); end if;
  return nazaha.issue_login(v_acc, p_device);
end $$;

revoke all on function public.nz_demo_login(text, jsonb) from public, anon, authenticated;
grant execute on function public.nz_demo_login(text, jsonb) to anon, authenticated, service_role;
