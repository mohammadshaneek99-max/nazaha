-- Undoes 049_billing.sql: billing returns to its 043 state (definitions as of 040).
-- Invoices issued under 049 keep their rows but lose the number, the period label, the received amount and
-- the reasons, and three-decimal amounts are rounded to two: export nazaha.invoices before running this.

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

select pg_temp.nz_edit('public.nz_owner_overview(text,date,date)',
  $a$        'active_students', coalesce((select nazaha.active_students(i.id, p.period_from, p.period_to)
                       from nazaha.billing_period_at(i.id, nazaha.amman_today()) p), 0),
        'bill_period', (select jsonb_build_object('from', p.period_from, 'to', p.period_to, 'label', p.label)
                       from nazaha.billing_period_at(i.id, nazaha.amman_today()) p),
$a$,
  $b$        'active_students', (select count(distinct ss.account_id) from nazaha.session_students ss
                       join nazaha.sessions s on s.id = ss.session_id join nazaha.accounts a on a.id = ss.account_id
                       where s.institution_id = i.id and not a.is_demo
                         and (s.created_at at time zone 'Asia/Amman')::date between v_from and v_to),
$b$);

drop function if exists public.nz_owner_set_billing(text,uuid,text,text,text,text,text);
drop function if exists public.nz_owner_add_period(text,uuid,text,date,date);
drop function if exists public.nz_owner_delete_period(text,uuid);
drop function if exists public.nz_owner_period_sessions(text,uuid,date,date);
drop function if exists public.nz_owner_set_session_billed(text,uuid,boolean,text);
drop function if exists public.nz_owner_preview_invoice(text,uuid,date,date);
drop function if exists public.nz_owner_confirm_payment(text,uuid,text,date,text,text);
drop function if exists public.nz_owner_unconfirm_payment(text,uuid,text);
drop function if exists public.nz_owner_reject_payment(text,uuid,text);
drop function if exists public.nz_owner_void_invoice(text,uuid,text);

create or replace function nazaha.active_students(p_institution uuid, p_from date, p_to date)
returns integer language sql stable security definer set search_path = '' as $$
  select count(distinct ss.account_id)::int
  from nazaha.session_students ss
  join nazaha.sessions s on s.id = ss.session_id
  join nazaha.accounts a on a.id = ss.account_id
  where s.institution_id = p_institution and not a.is_demo
    and s.created_at >= p_from::timestamp at time zone 'Asia/Amman'
    and s.created_at < (p_to + 1)::timestamp at time zone 'Asia/Amman';
$$;

create or replace function public.nz_owner_set_billing(p_token text, p_institution uuid, p_model text, p_rate numeric, p_flat numeric, p_currency text, p_bank text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_owner text;
begin
  v_owner := nazaha.owner_auth(p_token);
  if coalesce(p_model,'') not in ('per_active','flat') then raise exception 'NZ_BAD_INPUT' using errcode = '22023'; end if;
  update nazaha.institutions set
    bill_model    = p_model,
    bill_rate     = greatest(coalesce(p_rate,0), 0),
    bill_flat     = greatest(coalesce(p_flat,0), 0),
    bill_currency = left(coalesce(nullif(trim(p_currency),''), 'JOD'), 8),
    bill_bank     = nullif(trim(p_bank), '')
  where id = p_institution;
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  insert into nazaha.events(type, detail, source)
  values ('billing_set', jsonb_build_object('institution', p_institution, 'model', p_model, 'by', v_owner), 'owner');
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.nz_owner_issue_invoice(p_token text, p_institution uuid, p_from date, p_to date)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_owner text; i nazaha.institutions; v_basis int; v_amount numeric(12,2); v_id uuid;
begin
  v_owner := nazaha.owner_auth(p_token);
  if p_from is null or p_to is null or p_to < p_from then raise exception 'NZ_BAD_INPUT' using errcode = '22023'; end if;
  select * into i from nazaha.institutions where id = p_institution for update;
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  if exists (select 1 from nazaha.invoices v where v.institution_id = p_institution and v.status <> 'void'
             and v.period_from <= p_to and v.period_to >= p_from) then
    raise exception 'NZ_INVOICE_EXISTS' using errcode = '23505';
  end if;
  v_basis  := nazaha.active_students(p_institution, p_from, p_to);
  v_amount := case when i.bill_model = 'flat' then i.bill_flat else round(v_basis * i.bill_rate, 2) end;
  if v_amount = 0 then raise exception 'NZ_NOTHING_TO_BILL' using errcode = '22023'; end if;
  insert into nazaha.invoices(institution_id, period_from, period_to, model, rate, basis_count, amount, currency, issued_by)
  values (p_institution, p_from, p_to, i.bill_model, i.bill_rate, v_basis, v_amount, i.bill_currency, v_owner)
  returning id into v_id;
  insert into nazaha.events(type, detail, source)
  values ('invoice_issued', jsonb_build_object('invoice', v_id, 'institution', p_institution, 'amount', v_amount, 'by', v_owner), 'owner');
  return jsonb_build_object('id', v_id, 'amount', v_amount, 'basis_count', v_basis, 'currency', i.bill_currency);
end $$;

create or replace function public.nz_owner_confirm_payment(p_token text, p_invoice uuid, p_method text, p_ref text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_owner text;
begin
  v_owner := nazaha.owner_auth(p_token);
  update nazaha.invoices set
    status = 'paid', paid_method = nullif(trim(p_method),''),
    paid_ref = nullif(trim(p_ref),''), confirmed_by = v_owner, paid_at = now()
  where id = p_invoice and status in ('due','submitted');
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  insert into nazaha.events(type, detail, source)
  values ('invoice_paid', jsonb_build_object('invoice', p_invoice, 'by', v_owner), 'owner');
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.nz_owner_void_invoice(p_token text, p_invoice uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_owner text;
begin
  v_owner := nazaha.owner_auth(p_token);
  update nazaha.invoices set status = 'void' where id = p_invoice and status <> 'paid';
  if not found then raise exception 'NZ_CANNOT_VOID' using errcode = '42501'; end if;
  insert into nazaha.events(type, detail, source)
  values ('invoice_void', jsonb_build_object('invoice', p_invoice, 'by', v_owner), 'owner');
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.nz_owner_billing(p_token text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_owner text;
begin
  v_owner := nazaha.owner_auth(p_token);
  return jsonb_build_object(
    'institutions', coalesce((select jsonb_agg(jsonb_build_object(
        'id', i.id, 'name', i.name, 'code', i.code,
        'model', i.bill_model, 'rate', i.bill_rate, 'flat', i.bill_flat,
        'currency', i.bill_currency, 'bank', i.bill_bank,
        'due_total',  (select coalesce(sum(amount),0) from nazaha.invoices v where v.institution_id = i.id and v.status in ('due','submitted')),
        'paid_total', (select coalesce(sum(amount),0) from nazaha.invoices v where v.institution_id = i.id and v.status = 'paid')
      ) order by i.name) from nazaha.institutions i where i.code <> 'demo'), '[]'::jsonb),
    'invoices', coalesce((select jsonb_agg(jsonb_build_object(
        'id', v.id, 'institution', i.name, 'institution_id', i.id,
        'period_from', v.period_from, 'period_to', v.period_to,
        'basis_count', v.basis_count, 'amount', v.amount, 'currency', v.currency,
        'status', v.status, 'issued_at', v.issued_at, 'paid_at', v.paid_at,
        'submit_ref', v.submit_ref, 'submit_note', v.submit_note, 'submitted_at', v.submitted_at
      ) order by v.issued_at desc) from nazaha.invoices v join nazaha.institutions i on i.id = v.institution_id
      where i.code <> 'demo'), '[]'::jsonb)
  );
end $$;

create or replace function public.nz_admin_invoices(p_token text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx; i nazaha.institutions;
begin
  c := nazaha.auth(p_token, array['admin','dean']);
  select * into i from nazaha.institutions where id = c.institution_id;
  return jsonb_build_object(
    'currency', i.bill_currency, 'bank', i.bill_bank,
    'can_pay', c.role = 'admin',
    'due_total', (select coalesce(sum(amount),0) from nazaha.invoices v where v.institution_id = c.institution_id and v.status in ('due','submitted')),
    'invoices', coalesce((select jsonb_agg(jsonb_build_object(
        'id', v.id, 'period_from', v.period_from, 'period_to', v.period_to,
        'basis_count', v.basis_count, 'amount', v.amount, 'currency', v.currency,
        'status', v.status, 'issued_at', v.issued_at, 'paid_at', v.paid_at,
        'submit_ref', v.submit_ref, 'submitted_at', v.submitted_at
      ) order by v.issued_at desc) from nazaha.invoices v
      where v.institution_id = c.institution_id and v.status <> 'void'), '[]'::jsonb)
  );
end $$;

create or replace function public.nz_admin_submit_payment(p_token text, p_invoice uuid, p_ref text, p_note text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c nazaha.ctx;
begin
  c := nazaha.auth(p_token, array['admin']);
  update nazaha.invoices set
    status = 'submitted', submit_ref = nullif(trim(p_ref),''),
    submit_note = nullif(trim(p_note),''), submitted_at = now()
  where id = p_invoice and institution_id = c.institution_id and status = 'due';
  if not found then raise exception 'NZ_NOT_FOUND' using errcode = 'P0002'; end if;
  insert into nazaha.events(account_id, actor_id, type, detail, source)
  values (c.account_id, c.account_id, 'invoice_submitted', jsonb_build_object('invoice', p_invoice, 'ref', nullif(trim(p_ref),'')), 'admin');
  return jsonb_build_object('ok', true);
end $$;

revoke all on function public.nz_owner_set_billing(text,uuid,text,numeric,numeric,text,text) from public;
revoke all on function public.nz_owner_confirm_payment(text,uuid,text,text) from public;
revoke all on function public.nz_owner_void_invoice(text,uuid) from public;
grant execute on function public.nz_owner_set_billing(text,uuid,text,numeric,numeric,text,text) to anon, authenticated;
grant execute on function public.nz_owner_confirm_payment(text,uuid,text,text) to anon, authenticated;
grant execute on function public.nz_owner_void_invoice(text,uuid) to anon, authenticated;
grant execute on function nazaha.active_students(uuid,date,date) to public;

drop trigger if exists unbilled_test_session on nazaha.sessions;
drop trigger if exists unbilled_test_mode on nazaha.institutions;
drop function if exists nazaha.tg_unbilled_test_session();
drop function if exists nazaha.tg_unbilled_test_mode();
drop function if exists nazaha.open_billing_periods(uuid);
drop function if exists nazaha.invoice_quote(uuid,date,date);
drop function if exists nazaha.invoice_json(nazaha.invoices,text);
drop function if exists nazaha.invoice_totals(uuid);
drop function if exists nazaha.billing_period_at(uuid,date);
drop function if exists nazaha.amman_today();
drop function if exists nazaha.billing_event(text,text,jsonb);
drop function if exists nazaha.required_reason(text);
drop function if exists nazaha.parse_money(text,integer);
drop function if exists nazaha.price_text(numeric,text);
drop function if exists nazaha.money_text(numeric,integer);
drop table if exists nazaha.unbilled_sessions;
drop table if exists nazaha.billing_periods;
drop index if exists nazaha.sessions_inst_started_idx;

alter table nazaha.invoices drop constraint if exists invoices_money_check;
drop index if exists nazaha.invoices_live_period_uq;
drop index if exists nazaha.invoices_number_uq;
alter table nazaha.invoices
  drop column if exists number, drop column if exists period_label, drop column if exists received_amount,
  drop column if exists received_on, drop column if exists paid_note, drop column if exists reject_note,
  drop column if exists rejected_by, drop column if exists rejected_at, drop column if exists void_reason,
  drop column if exists voided_by, drop column if exists voided_at;
alter table nazaha.invoices alter column amount type numeric(12,2);

alter table nazaha.institutions drop constraint if exists institutions_bill_price_check;
alter table nazaha.institutions drop constraint if exists institutions_bill_period_check;
alter table nazaha.institutions drop column if exists bill_period;
alter table nazaha.institutions alter column bill_flat type numeric(12,2);
drop function if exists nazaha.currency_decimals(text);
