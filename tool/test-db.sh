#!/usr/bin/env bash
# Rebuilds the database from supabase/migrations in a scratch database and runs every check in
# supabase/tests. A migration with a file in supabase/rollback is also rolled back and applied again:
# the rollback must leave every function as it was before the migration.
# Connection: the usual PGHOST, PGPORT, PGUSER and PGPASSWORD. TEST_DB names the scratch database and
# KEEP_DB=1 leaves it behind for tool/panel-e2e.
set -euo pipefail
cd "$(dirname "$0")/.."

db="${TEST_DB:-nazaha_test_$$}"
tmp=$(mktemp -d)
export PGOPTIONS="${PGOPTIONS:-} -c client_min_messages=warning"
run() { psql -X -q -v ON_ERROR_STOP=1 -d "$db" "$@" >/dev/null; }
fail() { echo "FAILED: $1" >&2; exit 1; }
cleanup() {
  rm -rf "$tmp"
  [ -n "${KEEP_DB:-}" ] || dropdb --if-exists "$db"
}
trap cleanup EXIT

functions() {
  psql -X -At -v ON_ERROR_STOP=1 -d "$db" -c "
    select p.oid::regprocedure || ' ' || md5(pg_get_functiondef(p.oid))
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('public', 'nazaha') and p.prokind = 'f' order by 1"
}

createdb -T template0 "$db"

migrations=0 rollbacks=0
for f in supabase/migrations/*.sql; do
  name=$(basename "$f")
  run -v before="${name%%_*}" -f supabase/tests/bootstrap.sql || fail "supabase/tests/bootstrap.sql before $name"
  back="supabase/rollback/$name"
  [ ! -f "$back" ] || functions > "$tmp/before"
  run -f "$f" || fail "$f"
  if [ -f "$back" ]; then
    run -f "$back" || fail "$back"
    functions > "$tmp/after"
    diff "$tmp/before" "$tmp/after" >&2 || fail "$back does not restore the functions listed above"
    run -f "$f" || fail "$f applied again after its rollback"
    rollbacks=$((rollbacks + 1))
  fi
  migrations=$((migrations + 1))
done
echo "migrations: $migrations applied, $rollbacks rolled back and applied again"

tests=0
for f in supabase/tests/*.sql; do
  [ "$f" != supabase/tests/bootstrap.sql ] || continue
  run -f "$f" || fail "$f"
  tests=$((tests + 1))
done
echo "tests: $tests passed"
