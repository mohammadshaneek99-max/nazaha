"""Turns one run's pgbench logs and counters into the figures the capacity report uses."""
import glob
import json
import sys

SCRIPTS = ["nz_student_state", "nz_student_event", "nz_session_state", "nz_ble_seen"]


def percentile(sorted_values, q):
    if not sorted_values:
        return 0.0
    return sorted_values[min(len(sorted_values) - 1, int(q * len(sorted_values)))]


def read_counters(path):
    values = {}
    with open(path) as f:
        for line in f:
            key, _, value = line.strip().partition("=")
            values[key] = [int(x) for x in value.split(",")]
    return values


def main():
    out, students, seconds, poll, rate, target, clk_tck = sys.argv[1:8]
    seconds, clk_tck = int(seconds), int(clk_tck)

    latency = {i: [] for i in range(len(SCRIPTS))}
    lag = []
    for path in glob.glob(f"{out}/pgbench_log.*"):
        with open(path) as f:
            for line in f:
                parts = line.split()
                if parts[2] == "skipped":
                    continue
                latency[int(parts[3])].append(int(parts[2]) / 1000)
                if len(parts) > 6:
                    lag.append(int(parts[6]) / 1000)

    before, after = read_counters(f"{out}/before.txt"), read_counters(f"{out}/after.txt")
    with open(f"{out}/monitor.txt") as f:
        samples = [[int(x) for x in line.split()] for line in f if len(line.split()) == 2]
    ticks = [s[1] for s in samples if s[1] > 0]

    done = sum(len(v) for v in latency.values())
    result = {
        "students": int(students), "poll_s": float(poll), "rate": rate, "target_per_s": float(target),
        "seconds": seconds, "calls_per_s": round(done / seconds, 1),
        "db_cpu_cores": round((ticks[-1] - ticks[0]) / clk_tck / max(1, len(ticks) - 1), 2) if len(ticks) > 1 else None,
        "lock_wait_samples": sum(1 for s in samples if s[0] > 0), "samples": len(samples),
        "deadlocks": after["deadlocks"][0] - before["deadlocks"][0],
        "wal_mb_per_hour": round((after["wal_bytes"][0] - before["wal_bytes"][0]) / seconds * 3600 / 1e6),
        "functions": {}, "tables": {},
    }
    if lag:
        lag.sort()
        result["schedule_lag_ms_p95"] = round(percentile(lag, 0.95), 2)
    for i, name in enumerate(SCRIPTS):
        v = sorted(latency[i])
        result["functions"][name] = {
            "calls": len(v), "p50_ms": round(percentile(v, 0.50), 2),
            "p95_ms": round(percentile(v, 0.95), 2), "p99_ms": round(percentile(v, 0.99), 2),
        }
    for key in after:
        if not key.startswith("table."):
            continue
        ins, upd, hot, dead, size = (a - b for a, b in zip(after[key], before[key]))
        result["tables"][key[6:]] = {
            "inserts": ins, "updates": upd, "hot_pct": round(100 * hot / upd, 1) if upd else None,
            "dead_now": after[key][3], "growth_mb_per_hour": round(size / seconds * 3600 / 1e6, 1),
        }
    print(json.dumps(result, indent=1))


if __name__ == "__main__":
    main()
