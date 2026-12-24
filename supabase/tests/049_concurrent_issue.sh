#!/usr/bin/env bash
# Eight connections issue the invoice of one period at the same moment: exactly one may succeed.
# Unlike the .sql checks this needs committed rows, so it creates its own university and removes it on exit.
# Run it on a test database only:  049_concurrent_issue.sh "$DATABASE_URL"
set -euo pipefail
DB="${1:?usage: 049_concurrent_issue.sh <database url of a test database>}"
q() { psql "$DB" -X -q -At -v ON_ERROR_STOP=1 "$@"; }

cleanup() {
  q >/dev/null <<'SQL'
delete from nazaha.events e using nazaha.institutions i where i.code = 'zz49c' and e.detail->>'institution' = i.id::text;
delete from nazaha.institutions where code = 'zz49c';
delete from nazaha.owner_sessions where email = 'o@zz49c.test';
delete from nazaha.platform_owners where email = 'o@zz49c.test';
SQL
}
trap cleanup EXIT
cleanup

read -r INST TOKEN FROM TO < <(q -F ' ' <<'SQL'
with i as (insert into nazaha.institutions(code, name, login_method, bill_model, bill_rate, bill_period)
           values ('zz49c', 'Concurrent issue check', 'password', 'per_active', 0.5, 'month') returning id),
     p as (insert into nazaha.accounts(institution_id, role, full_name, email) select id, 'proctor', 'Proctor', 'p@zz49c.test' from i returning id),
     a as (insert into nazaha.accounts(institution_id, role, university_number, full_name) select id, 'student', '4901', 'Student' from i returning id),
     s as (insert into nazaha.sessions(institution_id, opened_by, duration_min, status, join_code, ble_code, started_at, ended_at)
           select i.id, p.id, 60, 'ended', 'ZZ49C0', 49049, t.at, t.at + interval '1 hour'
           from i, p, (select (date_trunc('month', nazaha.amman_today() - interval '1 month') + interval '9 hours') at time zone 'Asia/Amman' as at) t
           returning id),
     x as (insert into nazaha.session_students(session_id, account_id, ble_id) select s.id, a.id, 1 from s, a),
     o as (insert into nazaha.platform_owners(email) values ('o@zz49c.test')),
     k as (select nazaha.new_token() as token),
     w as (insert into nazaha.owner_sessions(token_hash, email, expires_at)
           select nazaha.hash_token(token), 'o@zz49c.test', now() + interval '10 minutes' from k)
select i.id, k.token, date_trunc('month', nazaha.amman_today() - interval '1 month')::date,
       (date_trunc('month', nazaha.amman_today()) - interval '1 day')::date
from i, k;
SQL
)

OUT="$(mktemp -d)"
for n in 1 2 3 4 5 6 7 8; do
  ( psql "$DB" -X -q -At -c "set role anon" \
      -c "select public.nz_owner_issue_invoice('$TOKEN', '$INST', '$FROM', '$TO')->>'number'" >"$OUT/$n" 2>&1 || true ) &
done
wait

issued=$(grep -l '^INV-' "$OUT"/* | wc -l)
refused=$(grep -l 'NZ_INVOICE_EXISTS' "$OUT"/* | wc -l)
rows=$(q -c "select count(*) from nazaha.invoices where institution_id = '$INST'")
rm -rf "$OUT"
echo "issued=$issued refused=$refused invoices=$rows"
[ "$issued" = 1 ] && [ "$refused" = 7 ] && [ "$rows" = 1 ] && echo ok
