#!/usr/bin/env bash
# Dumps the Nazaha schemas and encrypts the dump. Prints sizes and counts only, never data.
#   DB_URL             Session pooler connection string of the Supabase project
#   BACKUP_PASSPHRASE  at least 16 characters; without it the backup cannot be opened
#   PG_BIN             folder of pg_dump/pg_restore, same major version as the server or newer
# Usage: backup.sh <output-file.dump.gpg>
set -euo pipefail

: "${DB_URL:?DB_URL is not set}"
: "${BACKUP_PASSPHRASE:?BACKUP_PASSPHRASE is not set}"
out="${1:?output file}"
bin="${PG_BIN:-/usr/lib/postgresql/17/bin}"

if [ "${#BACKUP_PASSPHRASE}" -lt 16 ]; then
  echo "BACKUP_PASSPHRASE must be at least 16 characters" >&2
  exit 1
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

"$bin/pg_dump" "$DB_URL" --format=custom --no-owner --schema=nazaha --schema=public --file="$work/db.dump"

# A dump that lists no table data, or misses a core table, is not a backup.
"$bin/pg_restore" --list "$work/db.dump" > "$work/list"
tables="$(grep -c 'TABLE DATA nazaha ' "$work/list" || true)"
for t in accounts institutions sessions session_students events; do
  grep -q "TABLE DATA nazaha $t " "$work/list" || { echo "table $t is missing from the dump" >&2; exit 1; }
done
functions="$(grep -c ' FUNCTION public nz_' "$work/list" || true)"
[ "$functions" -ge 50 ] || { echo "only $functions server functions in the dump" >&2; exit 1; }

gpg --batch --yes --pinentry-mode loopback --passphrase-fd 3 \
    --symmetric --cipher-algo AES256 --output "$out" "$work/db.dump" 3<<<"$BACKUP_PASSPHRASE"

echo "tables with data: $tables"
echo "server functions: $functions"
echo "dump size: $(stat -c %s "$work/db.dump") bytes"
echo "encrypted size: $(stat -c %s "$out") bytes"
echo "sha256: $(sha256sum "$out" | cut -d' ' -f1)"
