#!/usr/bin/env bash
# Replays the exam-time call mix against a local database and prints what it cost.
#
#   DSN="host=/tmp/pg port=5499 user=postgres dbname=w15" STUDENTS=1000 tool/load/run.sh
#
# STUDENTS   concurrent students, in halls of 100 (default 500)
# SECONDS_   length of the measured run (default 30)
# POLL       seconds between a student phone's heartbeats (default 4, the app today)
# PROCTORS   proctor phones per hall (default 2); each refreshes every 3 s and relays Bluetooth every 6 s
# HEARD      phones in each Bluetooth batch (default 100, the worst case)
# EVENTS     device events per student per hour (default 12)
# HISTORY    ended exams on each student's record (default 6)
# CLIENTS    database connections (default 8)
# RATE       "real" replays the real rates; "max" pushes as fast as the database answers
# OUT        folder for logs (default: a new temporary folder)
#
# The data is removed on exit, also when the run fails.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
: "${DSN:?set DSN to a local database}"
students="${STUDENTS:-500}"; seconds="${SECONDS_:-30}"; poll="${POLL:-4}"; proctors="${PROCTORS:-2}"
heard="${HEARD:-100}"; events="${EVENTS:-12}"; history="${HISTORY:-6}"; clients="${CLIENTS:-8}"; rate="${RATE:-real}"
out="${OUT:-$(mktemp -d)}"
halls=$((students / 100))
[ "$halls" -ge 1 ] || { echo "STUDENTS must be at least 100" >&2; exit 2; }
students=$((halls * 100))
mkdir -p "$out"

sql() { psql "$DSN" -X -q -At -v ON_ERROR_STOP=1 "$@"; }
cleanup() { sql -f "$here/teardown.sql" >/dev/null; }
trap cleanup EXIT

sql -v halls="$halls" -v proctors="$proctors" -v history="$history" -f "$here/seed.sql" >/dev/null

# Calls per second of each kind, then pgbench weights in the same proportions.
read -r w_state w_event w_pstate w_ble total <<<"$(awk -v s="$students" -v p="$((halls * proctors))" -v poll="$poll" -v ev="$events" 'BEGIN {
  a = s / poll; b = s * ev / 3600; c = p / 3; d = p / 6;
  printf "%d %d %d %d %.1f", a * 100 + 0.5, b * 100 + 0.5, c * 100 + 0.5, d * 100 + 0.5, a + b + c + d }')"

bench() { # seconds, extra pgbench options...
  local t="$1"; shift
  # Clients run as the role and with the time limit PostgREST gives them in production.
  PGOPTIONS="-c role=anon -c statement_timeout=3s" nice -n 10 pgbench "$DSN" -n -c "$clients" -j 2 -T "$t" \
    -D students="$students" -D halls="$halls" -D proctors="$proctors" -D heard="$heard" -D clients="$clients" \
    -D n=0 -D m=0 \
    -f "$here/student_state.sql@$w_state" -f "$here/student_event.sql@$w_event" \
    -f "$here/proctor_state.sql@$w_pstate" -f "$here/proctor_ble.sql@$w_ble" "$@"
}

bench 3 >/dev/null
sql -f "$here/stats.sql" >"$out/before.txt"

# Once a second: sessions waiting on a lock, and CPU ticks used so far by this database's backends.
(
  while :; do
    pids="$(sql -c "select string_agg(pid::text, ' ') || '|' || count(*) filter (where wait_event_type = 'Lock')
                    from pg_stat_activity where datname = current_database() and pid <> pg_backend_pid()" || true)"
    ticks=0
    for pid in ${pids%%|*}; do
      [ -r "/proc/$pid/stat" ] && ticks=$((ticks + $(awk '{print $14 + $15}' "/proc/$pid/stat" 2>/dev/null || echo 0)))
    done
    echo "${pids##*|} $ticks"
    sleep 1
  done
) >"$out/monitor.txt" 2>/dev/null &
monitor=$!

if [ "$rate" = real ]; then limit=(-R "$total"); else limit=(); fi
(cd "$out" && rm -f pgbench_log.* && bench "$seconds" -l "${limit[@]}" >pgbench.txt 2>&1) || { cat "$out/pgbench.txt" >&2; kill "$monitor"; exit 1; }
kill "$monitor" 2>/dev/null || true
wait "$monitor" 2>/dev/null || true
sleep 1
sql -f "$here/stats.sql" >"$out/after.txt"

python3 "$here/analyze.py" "$out" "$students" "$seconds" "$poll" "$rate" "$total" "$(getconf CLK_TCK)"
