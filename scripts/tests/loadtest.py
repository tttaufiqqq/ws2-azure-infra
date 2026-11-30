"""A small load generator for the public address (standard library only).

    python scripts/tests/loadtest.py https://<fqdn> --paths / /login --concurrency 10 --seconds 60

Sends requests as fast as `concurrency` workers allow for `seconds`, and prints one JSON object:
requests, requests per second, latency percentiles, and a count of responses by status code
(0 = no response at all: a connection error or timeout). Certificate checks are off because the
gateway's certificate is self-issued.

By default every request opens a NEW TLS connection (worst case for the gateway: a TLS handshake costs
it far more than a request). With --keepalive each worker keeps one connection open and reuses it, the
way a browser does. The two modes measure different limits, so the result says which one was used.
"""
import argparse
import http.client
import itertools
import json
import ssl
import urllib.parse
import statistics
import threading
import time
import urllib.error
import urllib.request


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("base")
    ap.add_argument("--paths", nargs="+", default=["/"])
    ap.add_argument("--concurrency", type=int, default=10)
    ap.add_argument("--seconds", type=int, default=30)
    ap.add_argument("--timeout", type=float, default=15.0)
    ap.add_argument("--keepalive", action="store_true", help="reuse one connection per worker (like a browser)")
    a = ap.parse_args()

    ctx = ssl.create_default_context()
    ctx.check_hostname = False
    ctx.verify_mode = ssl.CERT_NONE

    lock = threading.Lock()
    latencies, statuses = [], {}
    first_error = []
    stop_at = time.time() + a.seconds
    cycle = itertools.cycle(a.paths)

    host = urllib.parse.urlparse(a.base)

    def one_request_new_connection(path):
        req = urllib.request.Request(a.base.rstrip("/") + path, headers={"User-Agent": "loadtest/1.0"})
        with urllib.request.urlopen(req, timeout=a.timeout, context=ctx) as r:
            r.read()
            return r.status

    def worker():
        conn = None
        while time.time() < stop_at:
            with lock:
                path = next(cycle)
            t0 = time.perf_counter()
            code = 0
            try:
                if a.keepalive:
                    if conn is None:
                        conn = http.client.HTTPSConnection(host.hostname, host.port or 443, timeout=a.timeout, context=ctx)
                    conn.request("GET", path, headers={"User-Agent": "loadtest/1.0"})
                    r = conn.getresponse()
                    r.read()
                    code = r.status
                else:
                    code = one_request_new_connection(path)
            except urllib.error.HTTPError as e:
                code = e.code
            except Exception as e:
                code = 0
                with lock:
                    if not first_error:
                        first_error.append(f"{type(e).__name__}: {e}")
                if conn is not None:
                    conn.close()
                    conn = None
            dt = time.perf_counter() - t0
            with lock:
                latencies.append(dt)
                statuses[code] = statuses.get(code, 0) + 1

    started = time.time()
    threads = [threading.Thread(target=worker) for _ in range(a.concurrency)]
    [t.start() for t in threads]
    [t.join() for t in threads]
    elapsed = time.time() - started

    latencies.sort()
    n = len(latencies)

    def pct(p):
        return round(latencies[min(n - 1, int(n * p))] * 1000) if n else None

    ok = sum(v for k, v in statuses.items() if 200 <= k < 400)
    print(json.dumps({
        "base": a.base, "mode": "keep-alive (one connection per worker)" if a.keepalive else "new TLS connection per request", "paths": a.paths, "concurrency": a.concurrency, "seconds": round(elapsed, 1),
        "requests": n, "requests_per_second": round(n / elapsed, 1) if elapsed else 0,
        "ok": ok, "error_rate_percent": round(100 * (n - ok) / n, 2) if n else None,
        "latency_ms": {"p50": pct(0.50), "p95": pct(0.95), "p99": pct(0.99), "max": round(max(latencies) * 1000) if n else None,
                       "mean": round(statistics.mean(latencies) * 1000) if n else None},
        "status_codes": {str(k): v for k, v in sorted(statuses.items())},
        "first_error": first_error[0] if first_error else None,
    }, indent=2))


if __name__ == "__main__":
    main()
