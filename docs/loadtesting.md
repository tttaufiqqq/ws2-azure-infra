# Load and zero-downtime testing with k6

<!-- docs-nav:start -->
**[← Previous: Testing](testing.md) | [Docs index](README.md) | [Next: Manual steps →](manual-steps.md)**
<!-- docs-nav:end -->

This article describes the load test built on real user journeys, the failure injection that runs alongside it, and the Log Analytics queries that show what the cluster did. **It is written but has not been run against a cluster.** The environment was destroyed before it was written. What was checked and what was not is listed at the end; read that first if you want to rely on any of it.

## 1. What it is for

The tests in [Testing](testing.md) (L1 to L4, R1 to R5) used one kind of request or one failure at a time. This adds two things they could not show:

1. **Journeys.** People reporting a stray animal, caretakers working the rescue queue, and the public booking a visit to adopt, all at once and at a steady rate, because that is what real traffic is.
2. **Failures during load.** Whether a user notices when a pod dies or a deploy happens, measured as requests that failed in that moment, not as "the pod came back".

## 2. Files

| File | What it does |
|---|---|
| `scripts/loadtest/journeys.js` | The k6 script: four scenarios at a steady arrival rate (browse 45%, adopt 30%, report 15%, caretaker 10%) with thresholds. |
| `scripts/loadtest/chaos.ps1` | Injects failures while k6 runs and writes the time of each to `events.tsv`. |
| `scripts/loadtest/analyse.py` | Counts, for each event, the requests k6 made in the minute after it and how many failed, and gives a verdict. |
| `scripts/loadtest/accounts.example.json` | The shape of `accounts.json`, which holds test logins and is not committed. |
| `scripts/loadtest/small.jpg` | A 948-byte image, loaded once by k6 and shared, so uploads do not measure your own bandwidth. |

## 3. The journeys

| Scenario | Steps (routes read from `routes/` in the app) |
|---|---|
| Browse | `/`, `/about`, `/rescue-map` |
| Report | log in, `POST /reports` with a location, an address, a description and one image (the rules are in `ManagesReports::store`) |
| Caretaker | log in, `GET /rescues`, `GET /rescues/count/new`, `GET /rescues/{id}`. Reads only. |
| Adopt | log in, `GET /animal`, `GET /animal/{id}`, `POST /visit-list/add/{id}`, `POST /visit-list/confirm` (date, time, animal, terms) |

Each journey logs in, so the session lives in the database (see the manifests: `SESSION_DRIVER: database`). With two web pods that is required; with files a user would be logged out when the next request reached the other pod.

## 4. Failures injected

`chaos.ps1` runs these in order, with a quiet gap after each:

| Event | What it simulates | Passes when |
|---|---|---|
| R6 `kubectl delete pod` | a crash, with a graceful stop | under 1% of requests fail in the next minute |
| R6b the same with `--grace-period=0 --force` | a hard kill, the worst case for the gateway's health probe | under 1% fail |
| R7 `kubectl rollout restart` | a deploy | **no request fails**. This is the zero-downtime test. |
| R8 `kubectl drain` the only node | maintenance | the PodDisruptionBudget stops the drain at the second pod, and under 1% fail. On one node, being **blocked** is the correct result. |
| R9 delete both pods (`-IncludeBothPods`) | the worst case | an outage by design; it records how long it lasts |

Two limits are built into this cluster and no setting removes them: one node, so a node failure is an outage (R2 measured 285 s), and the gateway needs a few seconds to notice a dead pod, so a hard kill can lose a few requests. The 1% allowance for R6 and R6b says that openly instead of promising zero.

## 5. Not exercised on purpose

| What | Why | Done instead |
|---|---|---|
| Payment | It calls ToyyibPay. Hammering a third party is neither fair nor useful. | The adopt journey stops after the visit is confirmed. A mock payment URL in the test environment would allow the rest. |
| Large uploads | They would measure your uplink. | One 948-byte image, shared. |
| Caretaker writes and the admin's assignment step | The request bodies of `update-status` and `assign-caretaker` were not read. | Reads only. |

## 6. Data the test leaves behind

Reports contain `K6 LOAD TEST ROAD` and `created by k6, safe to purge`; visit lists belong to the test accounts. **No purge command exists yet.** One has to be written in the app, with a dry run by default, a refusal outside the test environment, and deletes in an order that creates no orphans across the five databases. Afterwards run `php artisan db:audit-orphans`: it should pass, and if it fails the test found a real problem.

## 7. Running it

```powershell
# 1. Create the test accounts (a reporter, a caretaker, an adopter) and copy
#    scripts\loadtest\accounts.example.json to accounts.json with their logins.
#    Enough adoptable animals must exist for the adopt journey to find some.
# 2. Terminal 1 (about 12 minutes, from the machine on the WAF allow-list)
k6 run -e BASE_URL=https://ws2-shelter-<suffix>.malaysiawest.cloudapp.azure.com `
       -e ACCOUNTS=scripts/loadtest/accounts.json -e RATE=10 -e DURATION=12m `
       --out json=scripts/loadtest/run.json scripts/loadtest/journeys.js
# 3. Terminal 2, started right after
.\scripts\loadtest\chaos.ps1
# 4. When both have finished
python scripts\loadtest\analyse.py scripts\loadtest\run.json scripts\loadtest\events.tsv
```

## 8. Viewing it in Log Analytics

k6 has no output to Log Analytics. The cluster's side is already there; line it up with the k6 timeline by time. These use the tables the existing monitoring tests (M3, M4) read. **They have not been run.**

Gateway requests, latency and server errors every 10 seconds (the failure windows show as spikes):

```kusto
AzureDiagnostics
| where ResourceType == "APPLICATIONGATEWAYS" and Category == "ApplicationGatewayAccessLog"
| summarize requests = count(), p95_ms = percentile(timeTaken_d * 1000, 95), errors_5xx = countif(httpStatus_d >= 500)
    by bin(TimeGenerated, 10s)
| order by TimeGenerated asc
```

What the WAF blocked during the run (should be empty for the k6 traffic):

```kusto
AzureDiagnostics
| where Category == "ApplicationGatewayFirewallLog" and action_s == "Blocked"
| summarize blocked = count() by ruleId_s, bin(TimeGenerated, 1m)
```

Pods starting and stopping (the events from `chaos.ps1`):

```kusto
KubePodInventory
| where Namespace == "shelter" and Name startswith "shelter-"
| summarize states = make_set(PodStatus), restarts = max(ContainerRestartCount) by Name, bin(TimeGenerated, 30s)
| order by TimeGenerated asc
```

Node CPU, the real ceiling (about 33 pages a second in the tested build):

```kusto
Perf
| where ObjectName == "K8SNode" and CounterName == "cpuUsageNanoCores"
| summarize avg_cores = avg(CounterValue) / 1e9 by bin(TimeGenerated, 30s)
```

Show them in one workbook with the k6 failure windows noted beside them, and put a screenshot in the evidence folder: that is the visual evidence the monitoring tests lack.

## 9. What was checked and what was not

| Checked | How |
|---|---|
| `journeys.js` parses, loads its image and accounts file, and defines four scenarios at the expected rates | `k6 inspect` (k6 v2.1.0) |
| `chaos.ps1` has no syntax errors | PowerShell parser |
| `analyse.py` reads real k6 JSON output and counts failures in a time window correctly | a 20 s k6 run against a local server in which half the requests were made to fail: it reported 50% in the window, as built |

| **Not checked** | |
|---|---|
| Any step against the app | The routes and rules were read from the code. The login redirect check, the CSRF token pattern, the report fields and the visit-list fields have never been sent to a running app. Expect the first run to need fixes. |
| The `kubectl` commands in `chaos.ps1` | No cluster. |
| The manifests it depends on (2 replicas, rolling update, database sessions, the PodDisruptionBudget) | Not applied anywhere; see `apps/shelter/` in the manifests repository. |
| The Log Analytics queries | Not run. Field names such as `httpStatus_d` and `timeTaken_d` come from the gateway log schema, not from a result. |
| Seeding and purging test data | Neither exists yet. |

<!-- docs-nav:start -->
**[← Previous: Testing](testing.md) | [Docs index](README.md) | [Next: Manual steps →](manual-steps.md)**
<!-- docs-nav:end -->
