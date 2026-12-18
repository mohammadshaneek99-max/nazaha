-- 016: الجامعة ممكن يكون إلها أكثر من مستأجر Microsoft (الهاشمية: مستأجر للطلاب ومستأجر للموظفين)
-- وأكثر من نطاق بريد. منبدّل ms_tenant_id بقائمة ms_tenant_ids، ومنضيف ms_domains (نطاقات إضافية مقبولة).

alter table nazaha.institutions add column if not exists ms_tenant_ids text[] not null default '{}';
alter table nazaha.institutions add column if not exists ms_domains text[] not null default '{}';
drop index if exists nazaha.institutions_ms_tenant_uq;
alter table nazaha.institutions drop column if exists ms_tenant_id;

create or replace function public.nz_login_external(
  p_email text, p_device jsonb default '{}'::jsonb, p_tenant text default null, p_name text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  i nazaha.institutions;
  a nazaha.accounts;
  v_email text := lower(trim(coalesce(p_email, '')));
  v_local text := split_part(v_email, '@', 1);
  v_domain text := split_part(v_email, '@', 2);
  v_num text;
  v_name text := left(nullif(trim(regexp_replace(coalesce(p_name, ''), '\s+', ' ', 'g')), ''), 120);
begin
  if v_email !~ '^[^@\s]{1,64}@[a-z0-9.-]{3,190}$' or coalesce(p_tenant, '') !~ '^[0-9a-fA-F-]{36}$' then
    raise exception 'NZ_NOT_ENROLLED' using errcode = '28000';
  end if;
  select * into i from nazaha.institutions where lower(p_tenant) = any(ms_tenant_ids) limit 1;
  if not found then raise exception 'NZ_MS_TENANT_UNKNOWN' using errcode = '28000'; end if;
  if not (v_domain = any(i.ms_domains)
          or (i.email_domain is not null
              and (v_domain = lower(i.email_domain) or v_domain like '%.' || lower(i.email_domain)))) then
    raise exception 'NZ_NOT_ENROLLED' using errcode = '28000';
  end if;

  select * into a from nazaha.accounts where institution_id = i.id and lower(email) = v_email limit 1;
  if found then
    if a.deleted_at is not null and i.ms_auto_enroll and a.role = 'student' then
      -- الطالب حذف حسابه بنفسه ورجع دخل: بنرجّعه
      update nazaha.accounts set deleted_at = null, active = true, updated_at = now() where id = a.id;
    elsif a.deleted_at is not null or not a.active then
      raise exception 'NZ_NOT_ENROLLED' using errcode = '28000';
    end if;
    return nazaha.issue_login(a.id, p_device);
  end if;

  if not i.ms_auto_enroll then raise exception 'NZ_NOT_ENROLLED' using errcode = '28000'; end if;

  -- بريد الطالب عادةً رقمه الجامعي. إذا الرقم مستورد من قبل بدون بريد، بنربطه بدل ما نكرر الحساب.
  if v_local ~ '^\d{4,12}$' then
    v_num := v_local;
    select * into a from nazaha.accounts where institution_id = i.id and university_number = v_num;
    if found then
      if a.role = 'student' and a.email is null and a.active and a.deleted_at is null then
        update nazaha.accounts set email = v_email, updated_at = now() where id = a.id;
        return nazaha.issue_login(a.id, p_device);
      end if;
      raise exception 'NZ_NOT_ENROLLED' using errcode = '28000';
    end if;
  end if;

  insert into nazaha.accounts(institution_id, role, university_number, full_name, email)
  values (i.id, 'student', v_num, coalesce(v_name, v_local), v_email)
  returning * into a;
  insert into nazaha.events(account_id, actor_id, type, detail, source)
  values (a.id, a.id, 'self_enrolled', jsonb_build_object('via', 'microsoft'), 'system');
  return nazaha.issue_login(a.id, p_device);
end $$;

revoke all on function public.nz_login_external(text, jsonb, text, text) from public, anon, authenticated;
grant execute on function public.nz_login_external(text, jsonb, text, text) to service_role;


-- الهاشمية: مستأجر الطلاب (HuUniveristy.onmicrosoft.com) + مستأجر نطاق hu.edu.jo
update nazaha.institutions set
  ms_tenant_ids = array['5cb6ce2a-2f85-4834-8578-a9a8caac5d6f', 'c9b96a62-cff2-46ec-adf2-ed1f4e3b6ce9'],
  ms_domains = array['huuniveristy.onmicrosoft.com'],
  email_domain = 'hu.edu.jo', ms_auto_enroll = true
where code = 'hu';
