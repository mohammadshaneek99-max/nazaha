#!/usr/bin/env bash
# Applies the migrations production has not seen yet, in order, each in its own transaction, and stops
# at the first failure (a failed migration leaves nothing behind). What was applied is recorded in
# nazaha.applied_migrations, so running it again is safe.
# Usage: DATABASE_URL=... supabase/tool/apply.sh [first-number]   (default first number: 040)
set -euo pipefail
cd "$(dirname "$0")/../.."
: "${DATABASE_URL:?DATABASE_URL is not set}"
first="${1:-040}"
run() { psql "$DATABASE_URL" -X -q -v ON_ERROR_STOP=1 "$@"; }

run -c "create table if not exists nazaha.applied_migrations (
          name text primary key, applied_at timestamptz not null default now());
        alter table nazaha.applied_migrations enable row level security;
        revoke all on nazaha.applied_migrations from public, anon, authenticated;"

applied=0
for f in supabase/migrations/*.sql; do
  name=$(basename "$f" .sql)
  [[ "${name%%_*}" < "$first" ]] && continue
  if [ "$(run -At -c "select 1 from nazaha.applied_migrations where name = '$name'")" = "1" ]; then
    echo "skip  $name"; continue
  fi
  echo "apply $name"
  { cat "$f"; echo "insert into nazaha.applied_migrations(name) values ('$name');"; } | run -1 -f -
  applied=$((applied + 1))
done
echo "applied $applied migration(s)"
run -At -c "select 'functions: ' || count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname in ('public', 'nazaha') and p.prokind = 'f'"
