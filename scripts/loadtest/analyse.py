"""Counts what k6 saw around each failure that chaos.ps1 injected.

    python scripts/loadtest/analyse.py run.json events.tsv [--window 60]

run.json is `k6 run --out json=run.json`. For each event the script reports requests,
failed requests (a non-2xx/3xx status, or no response) and the slowest request in the window
that starts at the event and lasts --window seconds, next to the baseline (the 60 s before
the first event). Verdicts: a pod-level event passes when failures stay under 1% of requests in
its window; a rolling restart (R7) passes only with zero failed requests.

STATUS: written, not yet run against real k6 output (its JSON format is documented, not yet seen).
"""
import json
import sys
from datetime import datetime, timezone


def parse_time(s):
    return datetime.fromisoformat(s.replace("Z", "+00:00")).astimezone(timezone.utc)


def load_requests(path):
    reqs = []
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line.startswith("{"):
                continue
            o = json.loads(line)
            if o.get("type") != "Point":
                continue
            d = o["data"]
            if o.get("metric") == "http_req_failed":
                reqs.append({"t": parse_time(d["time"]), "failed": d["value"] == 1, "ms": None})
            elif o.get("metric") == "http_req_duration":
                reqs.append({"t": parse_time(d["time"]), "failed": None, "ms": d["value"]})
    return reqs


def window(reqs, start, seconds):
    end = start.timestamp() + seconds
    sel = [r for r in reqs if start.timestamp() <= r["t"].timestamp() < end]
    failed = [r for r in sel if r["failed"] is not None]
    slow = [r["ms"] for r in sel if r["ms"] is not None]
    return len(failed), sum(1 for r in failed if r["failed"]), (max(slow) if slow else 0)


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    run, ev = sys.argv[1], sys.argv[2]
    win = int(sys.argv[sys.argv.index("--window") + 1]) if "--window" in sys.argv else 60
    reqs = load_requests(run)
    events = []
    with open(ev, encoding="utf-8") as f:
        next(f)
        for line in f:
            t, name, detail = (line.rstrip("\n").split("\t") + ["", ""])[:3]
            events.append((parse_time(t), name, detail))
    if not reqs or not events:
        sys.exit("no requests or no events: nothing to analyse (this is a failed test, not a pass)")
    first = events[0][0]
    n, bad, slow = window(reqs, datetime.fromtimestamp(first.timestamp() - 60, timezone.utc), 60)
    print(f"baseline (60 s before the first event): {n} requests, {bad} failed, slowest {slow:.0f} ms\n")
    print(f"{'event':24} {'requests':>9} {'failed':>7} {'rate':>7} {'slowest':>9}  verdict")
    worst = 0
    for t, name, detail in events:
        if name in ("done",) or name.endswith("_recovered") or name.endswith("_done") or name.endswith("_uncordon"):
            continue
        n, bad, slow = window(reqs, t, win)
        rate = bad / n if n else 1.0
        if name == "R7_rollout_restart":
            verdict = "PASS" if (n > 0 and bad == 0) else "FAIL (a deploy must lose no request)"
        elif name == "R9_kill_both":
            verdict = f"outage by design; {bad} failed"
        elif name == "R8_drain":
            verdict = "PASS" if (n > 0 and rate < 0.01) else "FAIL"
        else:
            verdict = "PASS" if (n > 0 and rate < 0.01) else "FAIL"
        worst = max(worst, 0 if verdict.startswith(("PASS", "outage")) else 1)
        print(f"{name:24} {n:9d} {bad:7d} {rate:7.2%} {slow:8.0f}ms  {verdict}")
    sys.exit(worst)


if __name__ == "__main__":
    main()
