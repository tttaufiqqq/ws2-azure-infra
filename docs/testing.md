# Testing

<!-- docs-nav:start -->
**[← Previous: Cost and teardown](cost-and-teardown.md) | [Docs index](README.md) | [Next: Load and zero-downtime testing →](loadtesting.md)**
<!-- docs-nav:end -->

This article lists every test run against the deployed environment, what each one proves and how it came out. **88 of 89 passed, 1 failed, 0 skipped.** They ran on 30/11/2026 against the real subscription, and the environment was destroyed afterwards (see [Cost and teardown](cost-and-teardown.md)).

> [!NOTE]
> The evidence for each test is the saved output of the command itself, in [`docs/evidence/tests`](evidence/tests/README.md). Personal values (subscription and tenant IDs, the admin IP, e-mail addresses) were redacted automatically when the output was saved. A passing test only means the check I wrote passed; the list of things not tested is at the end.

## 1. How to run them

```powershell
.\scripts\tests\run-tests.ps1                      # everything that can run
.\scripts\tests\run-tests.ps1 -Group edge,gitops    # some groups
.\scripts\tests\run-tests.ps1 -Only E5,E10          # single tests
python scripts/tests/make-report.py                     # rebuild this article from the results
```

The runner needs `az` (signed in), `terraform` and `curl.exe` in Windows, and `kubectl`, `openssl` and `python3` in WSL. The environment must be deployed first ([Deploy](deploy.md)). The `firewall` group runs only after `enable_firewall = true`.

## 2. Results at a glance

![Overview of all test results](evidence/tests/results-overview.png)

| Area | Tests | Passed | Failed | Skipped |
|---|---|---|---|---|
| Static checks | 4 | 4 | 0 | 0 |
| Deployment and idempotency | 4 | 4 | 0 | 0 |
| Network and data | 6 | 6 | 0 | 0 |
| Secrets and identity | 6 | 6 | 0 | 0 |
| Edge: HTTPS and WAF | 10 | 10 | 0 | 0 |
| GitOps | 3 | 3 | 0 | 0 |
| The application | 5 | 5 | 0 | 0 |
| Capacity | 2 | 2 | 0 | 0 |
| Monitoring | 7 | 7 | 0 | 0 |
| Backup and restore | 6 | 6 | 0 | 0 |
| Hardening | 3 | 3 | 0 | 0 |
| CI with OIDC | 4 | 4 | 0 | 0 |
| Egress firewall | 11 | 11 | 0 | 0 |
| Private endpoints | 5 | 5 | 0 | 0 |
| Nightly audit (reconciliation) | 2 | 2 | 0 | 0 |
| Resilience | 5 | 5 | 0 | 0 |
| Load | 4 | 4 | 0 | 0 |
| The application's own test suite | 2 | 1 | 1 | 0 |

## 3. The tests

### 3.1 Static checks

The code is well-formed before anything is deployed.

| ID | What it checks | Result | Note |
|---|---|---|---|
| [S1](evidence/tests/S1.txt) | Terraform code is formatted (all roots and modules) | pass |  |
| [S2](evidence/tests/S2.txt) | Terraform validate passes in all three roots | pass |  |
| [S3](evidence/tests/S3.txt) | GitHub workflow files are valid YAML with the expected jobs | pass |  |
| [S4](evidence/tests/S4.txt) | No secret value appears in the files git tracks (infra repo and manifests repo) | pass |  |

### 3.2 Deployment and idempotency

What Terraform built is what the code describes, and a second plan changes nothing.

| ID | What it checks | Result | Note |
|---|---|---|---|
| [D1](evidence/tests/D1.txt) | envs/dev: a plan right after apply shows no changes (idempotent) | pass |  |
| [D2](evidence/tests/D2.txt) | envs/platform: a plan right after apply shows no changes (idempotent) | pass |  |
| [D3](evidence/tests/D3.txt) | Every resource in the project resource groups reports Succeeded | pass |  |
| [D4](evidence/tests/D4.txt) | The expected kinds of resource exist | pass |  |

### 3.3 Network and data

Databases are private, reachable from the app, and keep their TLS rule and stored logic.

| ID | What it checks | Result | Note |
|---|---|---|---|
| [N1](evidence/tests/N1.txt) | The app pod resolves the database names to private addresses and reaches their ports | pass |  |
| [N2](evidence/tests/N2.txt) | Database servers and the MariaDB VM have no public access | pass |  |
| [N3](evidence/tests/N3.txt) | The app connects to all five databases | pass |  |
| [N4](evidence/tests/N4.txt) | MySQL refuses a connection without TLS | pass |  |
| [N5](evidence/tests/N5.txt) | Migration and seeding run to completion on all five databases (the one-off job, run now) | pass |  |
| [N6](evidence/tests/N6.txt) | MariaDB kept its stored procedures and triggers after migration | pass |  |

### 3.4 Secrets and identity

No stored credential anywhere: pods, storage and the registry are reached by identity and role.

| ID | What it checks | Result | Note |
|---|---|---|---|
| [K1](evidence/tests/K1.txt) | Key Vault: firewall default-deny, RBAC only, all secrets and the certificate present | pass |  |
| [K2](evidence/tests/K2.txt) | No password or key is written into the pod spec (only references to the synced secret) | pass |  |
| [K3](evidence/tests/K3.txt) | Workload Identity: the pod gets Azure identity variables and a token file, no stored credential | pass |  |
| [K4](evidence/tests/K4.txt) | Storage: shared keys off, no public blobs, TLS 1.2+, firewall default-deny | pass |  |
| [K5](evidence/tests/K5.txt) | Photos: the pod can write, read and delete a blob with its identity; anonymous access is refused | pass |  |
| [K6](evidence/tests/K6.txt) | Registry: admin user off; the cluster pulls with a role, not a password | pass |  |

### 3.5 Edge: HTTPS and WAF

TLS, the redirect, the WAF rules, and that real users are not blocked.

| ID | What it checks | Result | Note |
|---|---|---|---|
| [E1](evidence/tests/E1.txt) | HTTPS: the home page answers 200 through the gateway | pass |  |
| [E2](evidence/tests/E2.txt) | HTTP is redirected to HTTPS (permanent) | pass |  |
| [E3](evidence/tests/E3.txt) | TLS 1.2 is accepted; TLS 1.0 and 1.1 are refused | pass |  |
| [E4](evidence/tests/E4.txt) | The certificate names the gateway address and is self-issued (as documented) | pass |  |
| [E5](evidence/tests/E5.txt) | WAF: normal requests pass, SQL injection and XSS probes are blocked | pass |  |
| [E6](evidence/tests/E6.txt) | Gateway backend health is Healthy | pass |  |
| [E7](evidence/tests/E7.txt) | WAF policy: enabled, Prevention mode, OWASP 3.2, client allow-list rule present | pass |  |
| [E8](evidence/tests/E8.txt) | No mixed content: the HTML references no http:// assets | pass |  |
| [E9](evidence/tests/E9.txt) | Only the allow-listed client IP can reach the site (rule configuration) | pass |  |
| [E10](evidence/tests/E10.txt) | WAF false positive: a browser holding Laravel session cookies is not blocked (cookie values that look like hex) | pass |  |

### 3.6 GitOps

Argo CD deploys the app from the manifests repository and puts it back when it is changed by hand.

| ID | What it checks | Result | Note |
|---|---|---|---|
| [G1](evidence/tests/G1.txt) | Argo CD: the shelter application is Synced and Healthy | pass |  |
| [G2](evidence/tests/G2.txt) | Self-heal: scaling the app to zero by hand is reverted by Argo CD, and the site comes back | pass |  |
| [G3](evidence/tests/G3.txt) | The manifests Argo CD deploys come from the public repo, at the pushed revision | pass |  |

### 3.7 The application

The app answers and serves its photos through the new storage design.

| ID | What it checks | Result | Note |
|---|---|---|---|
| [A1](evidence/tests/A1.txt) | The login page and the landing page answer 200 | pass |  |
| [A2](evidence/tests/A2.txt) | A seeded animal photo is served by the app from private Blob Storage | pass |  |
| [A3](evidence/tests/A3.txt) | Bad media paths are refused (not found, no directory traversal) | pass |  |
| [A4](evidence/tests/A4.txt) | The scheduler pod is running and the app has no restarts | pass |  |
| [A5](evidence/tests/A5.txt) | Sessions keep working over HTTPS: the login page sets a Secure-capable session cookie | pass |  |

### 3.8 Capacity

The single small node has room to run what it is meant to run.

| ID | What it checks | Result | Note |
|---|---|---|---|
| [X1](evidence/tests/X1.txt) | Capacity: the node can still schedule a pod that asks for 128 Mi of memory | pass |  |
| [X2](evidence/tests/X2.txt) | Capacity: actual memory use leaves headroom (node under 85%) | pass |  |

### 3.9 Monitoring

Logs and metrics actually arrive in Log Analytics.

| ID | What it checks | Result | Note |
|---|---|---|---|
| [M1](evidence/tests/M1.txt) | Log Analytics workspace exists with the daily ingestion cap | pass |  |
| [M2](evidence/tests/M2.txt) | Container Insights: the data collection rule is attached to the cluster and the agents run | pass |  |
| [M3](evidence/tests/M3.txt) | Container logs and pod inventory reach Log Analytics | pass |  |
| [M4](evidence/tests/M4.txt) | Application Gateway access and WAF logs reach Log Analytics | pass |  |
| [M5](evidence/tests/M5.txt) | The WAF log shows the blocked probes from test E5 | pass |  |
| [M6](evidence/tests/M6.txt) | Key Vault audit events reach Log Analytics | pass |  |
| [M7](evidence/tests/M7.txt) | Alerts and budget exist: action group, four alert rules, and a budget with 20/50/80% and forecast notifications | pass |  |

### 3.10 Backup and restore

The MariaDB VM, the only database without a managed backup, can be recovered.

| ID | What it checks | Result | Note |
|---|---|---|---|
| [B1](evidence/tests/B1.txt) | Recovery Services vault: policy exists and the MariaDB VM is protected | pass |  |
| [B2](evidence/tests/B2.txt) | A backup job ran and finished with a recovery point | pass |  |
| [B3](evidence/tests/B3.txt) | Logical dump of MariaDB works and keeps the stored procedures and triggers | pass |  |
| [B4](evidence/tests/B4.txt) | Restore drill: the dump loads into a scratch database with the same row and routine counts | pass |  |
| [B5](evidence/tests/B5.txt) | Restore drill: the Azure Backup recovery point restores to managed disks | pass | data and OS disk restored; the generated VM template could not be validated because another VM would exceed the 4 vCPU quota (expected here) |
| [B6](evidence/tests/B6.txt) | Full restore: the VM boots from a disk restored from the Azure Backup recovery point, with the backed-up data and without what was written after the backup | pass | restored from the recovery point: 6 24 11 (tables routines triggers) as at backup time, and the marker written afterwards is gone |

### 3.11 Hardening

Azure Policy rules are in force.

| ID | What it checks | Result | Note |
|---|---|---|---|
| [H1](evidence/tests/H1.txt) | Azure Policy: allowed-locations and storage-network assignments exist on all three resource groups | pass |  |
| [H2](evidence/tests/H2.txt) | Azure Policy blocks creating a resource outside Malaysia West | pass |  |
| [H3](evidence/tests/H3.txt) | Microsoft Defender for Cloud: the Containers, Key Vault and Servers plans are on (the free trial accepts them) | pass |  |

### 3.12 CI with OIDC

GitHub Actions signs in without a stored secret, with the least privilege that works.

| ID | What it checks | Result | Note |
|---|---|---|---|
| [C1](evidence/tests/C1.txt) | GitHub Actions signs in to Azure with OIDC and pushes an image to the registry (no stored credential) | pass |  |
| [C2](evidence/tests/C2.txt) | The Terraform workflow passes: format, validate (3 roots) and a state-only plan of envs/dev | pass |  |
| [C3](evidence/tests/C3.txt) | The CI identity can read and plan but not change anything: no Contributor or Owner | pass |  |
| [C4](evidence/tests/C4.txt) | The federated credentials trust only this repository (immutable subject: main branch and pull requests) | pass |  |

### 3.13 Egress firewall

Outbound traffic from the cluster is limited to a list of names.

| ID | What it checks | Result | Note |
|---|---|---|---|
| [F1](evidence/tests/F1.txt) | The cluster switched to user-defined routing and is healthy | pass |  |
| [F2](evidence/tests/F2.txt) | The node subnet sends 0.0.0.0/0 to the firewall's private IP | pass |  |
| [F3a](evidence/tests/F3a.txt) | Allowed destination is reachable from a pod: https://github.com | pass |  |
| [F3b](evidence/tests/F3b.txt) | Allowed destination is reachable from a pod: https://login.microsoftonline.com | pass |  |
| [F3c](evidence/tests/F3c.txt) | Allowed destination is reachable from a pod: https://dev.toyyibpay.com | pass |  |
| [F4a](evidence/tests/F4a.txt) | Destination not on the list is blocked from a pod: https://example.com | pass |  |
| [F4b](evidence/tests/F4b.txt) | Destination not on the list is blocked from a pod: https://www.bing.com | pass |  |
| [F4c](evidence/tests/F4c.txt) | Destination not on the list is blocked from a pod: https://api.ipify.org | pass |  |
| [F5](evidence/tests/F5.txt) | The public site still works through the gateway and the backend is Healthy | pass |  |
| [F6](evidence/tests/F6.txt) | Image pulls: an image from an allowed registry starts, one from Docker Hub cannot be pulled | pass |  |
| [F7](evidence/tests/F7.txt) | The firewall log records the denied requests from test F4 | pass |  |

### 3.14 Private endpoints

Key Vault, Storage and the registry are reached over private addresses, and only that path is left open to the cluster.

| ID | What it checks | Result | Note |
|---|---|---|---|
| [P1](evidence/tests/P1.txt) | Three private endpoints exist and are approved (Key Vault, Blob Storage, registry) | pass |  |
| [P2](evidence/tests/P2.txt) | Inside the VNet the three service names resolve to private addresses | pass |  |
| [P3](evidence/tests/P3.txt) | The private DNS zones exist and are linked to the VNet | pass |  |
| [P4](evidence/tests/P4.txt) | Key Vault and Storage no longer admit the AKS subnet, yet the app still reads secrets after a restart (so it uses the private path) | pass |  |
| [P5](evidence/tests/P5.txt) | Registry: Premium, firewall default-deny, and the cluster still pulls from it (forced pull, no cache) | pass |  |

### 3.15 Nightly audit (reconciliation)

The check for broken references between the five databases runs on the cluster, and fails when one is found.

| ID | What it checks | Result | Note |
|---|---|---|---|
| [J1](evidence/tests/J1.txt) | The nightly audit job runs on the cluster and finds no orphans in a consistent database | pass |  |
| [J2](evidence/tests/J2.txt) | The same job FAILS when a cross-database reference is broken (an orphan is planted, then removed) | pass |  |

### 3.16 Resilience

What happens when a pod, the node, a database server or the MariaDB VM goes down, and how long recovery takes.

| ID | What it checks | Result | Note |
|---|---|---|---|
| [R1](evidence/tests/R1.txt) | Killing the app pod: the site comes back by itself | pass | recovered in 16 s |
| [R2](evidence/tests/R2.txt) | Rebooting the AKS node: the node, the pods, Argo CD and the site all recover by themselves | pass | node, pods, Argo CD and the site recovered by themselves, 285 s after the reboot started |
| [R3](evidence/tests/R3.txt) | Stopping the managed MySQL server (the shelter, animals and reporting databases): the app degrades without crashing, and recovers when it starts again | pass | degraded to 2/5 with the site still answering and no pod restarts, then fully recovered; stop-to-recovered 298 s |
| [R4](evidence/tests/R4.txt) | Stopping the managed PostgreSQL server (the users database): the app degrades without crashing, and recovers when it starts again | pass | degraded to 4/5 with the site still answering and no pod restarts, then fully recovered; stop-to-recovered 279 s |
| [R5](evidence/tests/R5.txt) | Restarting the MariaDB VM: MariaDB starts by itself and the data is intact | pass | MariaDB started by itself; tables and routines unchanged (6 and 24); restart-to-recovered 44 s |

### 3.17 Load

Behaviour through the gateway and WAF under concurrent requests.

| ID | What it checks | Result | Note |
|---|---|---|---|
| [L1](evidence/tests/L1.txt) | Load (normal busy period: 10 concurrent users for 45 seconds): errors under 1 %, 95th percentile under 3 s, healthy afterwards | pass | 1500 requests, 33.2/s, p50 324 ms, p95 631 ms, errors 0 % (keep-alive (one connection per worker)) |
| [L2](evidence/tests/L2.txt) | Load (heavy: 30 concurrent users for 30 seconds): errors under 1 %, 95th percentile under 5 s, healthy afterwards | pass | 983 requests, 31.9/s, p50 925 ms, p95 1504 ms, errors 0 % (keep-alive (one connection per worker)) |
| [L3](evidence/tests/L3.txt) | Load (saturation: 60 concurrent users for 30 seconds, it must queue and not fail): errors under 1 %, 95th percentile under 8 s, healthy afterwards | pass | 991 requests, 31.1/s, p50 1865 ms, p95 2685 ms, errors 0 % (keep-alive (one connection per worker)) |
| [L4](evidence/tests/L4.txt) | Load (worst case: 30 users, a new TLS connection for every request): errors under 2 %, 95th percentile under 5 s, healthy afterwards | pass | 963 requests, 23.1/s, p50 936 ms, p95 1476 ms, errors 0.21 % (new TLS connection per request) |

### 3.18 The application's own test suite

The app's 343 tests, run against throwaway PostgreSQL, MySQL and MariaDB containers.

| ID | What it checks | Result | Note |
|---|---|---|---|
| [T1](evidence/tests/T1.txt) | The app's own test suite, without the browser tests (Unit, Feature, Procedures) passes on throwaway databases | pass | 377 tests passed |
| [T2](evidence/tests/T2.txt) | The app's 7 browser tests (headless Chromium) pass on throwaway databases | **FAIL** |  |

## 4. What testing found

Everything below was found by running the tests against the real environment, not by reading the code. Each one was fixed and the test that exposed it now passes, except where stated.

| # | Found by | Problem | Fix |
|---|---|---|---|
| 1 | `terraform plan` (before the first apply) | Four modules decided whether to create a resource by checking if the Log Analytics workspace ID was `null`. That ID does not exist until apply, so Terraform refused to plan. `terraform validate` cannot see this kind of error. | Plain `true/false` switches that are known at plan time. |
| 2 | D1 | A plan right after apply was not empty: Azure adds a `Microsoft.Storage` service endpoint to the PostgreSQL subnet by itself, and the code did not declare it. | Declared in `modules/network`. |
| 3 | The migration job, then X1 | The node's memory was **98% reserved** (not used: reserved), so a pod asking for 128 Mi could not be scheduled. Container Insights alone reserves about 860 Mi of the 2.78 Gi, and Argo CD asked for four times what it uses. | Argo CD requests lowered to near measured use (limits unchanged): 89% reserved, X1 passes. Container Insights stays; see the trade-off below. |
| 4 | Running the CI workflows (C1, C2) | Azure refused GitHub's token (`AADSTS700213`). This repository signs tokens with an **immutable subject** that includes the owner and repository IDs, so the federated credential for the name-based subject matched nothing. | The subject prefix is now a variable, set to the immutable form (which also stops a renamed or re-created repository from impersonating this one). |
| 5 | A browser screenshot, then the WAF log (E10) | **WAF false positive.** OWASP rule 942450 ("SQL hex encoding") fires on Laravel's session and XSRF cookies, which are long random strings. A browser that already has a session cookie was answered with 403. Every `curl` test (E1 to E9) passed because curl sends no cookie. | A narrow exclusion: that one rule, for those two cookies only. The same rule still applies to query strings and forms. |
| 6 | Applying the firewall | `PublicIPCountLimitReached`: a free-trial subscription allows **3 public IPs per region**. The gateway, the cluster and the NAT gateway already use them, and Azure Firewall Basic needs two more. A fresh deploy with the firewall on would have failed. | The firewall uses the Standard SKU (one IP). In the second build the NAT gateway was removed to make room; the third build created the firewall with the cluster from the start and kept all three addresses (105 resources, no errors). The SKU is a variable. |
| 6b | Switching the running cluster to the firewall | The same limit again: moving a running cluster to user-defined routing needs a *temporary* fourth public IP. | The cluster is created with user-defined routing from the start (here: replaced). The firewall is a decision for the first deploy. |
| 6c | The first cluster behind the firewall | The nodes could not join: `K8SAPIServerConnFail`. The API server only accepts its **authorized IP ranges**, and behind the firewall the nodes arrive from the firewall's public IP, which was not on the list. | The firewall's public IP is added to the authorized ranges by the code. |
| 6d | Installing Argo CD behind the firewall | `ImagePullBackOff` on Redis: the chart pulls it from `ecr-public.aws.com`, a name that was not on the allow-list. This is what the firewall log and test F7 are for. | Added to the allow-list, with the CDN host Amazon serves layers from. |
| 6e | The final run of D1 | After Defender was enabled, a plan was no longer empty: Azure sets the Key Vault plan's sub-plan (`PerKeyVault`) itself, and the code left it empty, so Terraform wanted to replace it every time. | The value Azure sets is declared. |
| 6f | The teardown | After `terraform destroy` removed all 91 resources, one resource group was still in the subscription: `AzureBackupRG_malaysiawest_1`. Azure Backup creates it for instant-restore snapshots, so Terraform does not know it, and the restore test (B5) had left an open shared-access grant on the snapshot that made Azure refuse to delete it. | Ended the access through the REST API (`endGetAccess`), then deleted the restore point, the collection and the group. Documented as [Manual steps 5.4](manual-steps.md#54-after-a-restore-test-remove-what-azure-backup-left-behind) and a step in the teardown. |
| 7 | Review, before applying | The "require a tag" policy denies any untagged resource, and some resources Terraform creates (a backup policy) cannot be tagged. | Policy removed. |
| 8 | B5 | The Azure Backup restore finishes with a warning: Azure cannot validate the VM template because another VM would exceed the 4 vCPU quota. The data and the OS disk are restored. | Documented. A full VM restore needs quota that this subscription does not have. |
| 9 | G2 | With one replica, the site is briefly unavailable while the pod restarts. Measured: Argo CD restored the replica in about 10 seconds, and the public site was back at 200 about 8 seconds after the pod was ready, with one 502 in between. | Accepted for a learning environment. More replicas would need more memory than the node has. |
| 10 | T1: the app's own test suite | An existing app test, `DeleteGuardsTest` ("refuses to delete an account when a referencing database cannot be checked"), failed on clean throwaway databases. The app code was right (it fails closed). The test's outage helper changed the config of a connection that was already open, so the query never saw the outage. | One line in the helper (`DB::purge`). Verified: all six tests in the file pass. |
| 11 | My new audit tests | `db:audit-orphans --json` printed its human-readable message after the JSON when orphans existed, so the output was not valid JSON. | JSON mode prints only JSON; the exit code carries the verdict. |
| 12 | Writing the reconciliation job | The app's nightly orphan audit only ran inside `db:backup`, which needs `mysqldump` and `pg_dump`. Neither is in the production image, so on Kubernetes the audit never ran. | `db:audit-orphans` as its own command and a nightly CronJob ([ADR 0012](adr/0012-nightly-audit-as-a-cronjob.md)). J1 and J2 test it on the cluster, including that it **fails** on an orphan planted on purpose. |
| 13 | Planning the third build | The claim that gateway + firewall + NAT gateway fit the free trial's 3 public IPs was untested. | Built that way from the first apply: 105 resources, no errors, exactly 3 public IPs. |
| 14 | L1 to L4 | Throughput stops at about 33 pages a second, and under load a few requests got no answer. It was **not** the PHP pool: 8 and 16 workers made no measurable difference (my first change to 16 was reverted for that reason). The ceiling is the node's CPU (91% at saturation). The rare timeouts came from my load tool opening a new TLS connection for every request, which the gateway handles at only about 10 handshakes a second per compute unit. | The standard load tests reuse connections like a browser: 0 errors at 10, 30 and 60 users, and overload shows as queueing, not failure. The new-connection worst case is its own test (L4). |
| 15 | B6 | A deallocated VM still counts against the vCPU quota in this subscription (checked for ten minutes), so a second VM could not be created for the restore test. | The restore test swaps the failed VM's OS disk for the disk restored from the recovery point instead. |
| 16 | Reviewing my own tests | Two tests could pass without measuring anything: a load test compared a missing error rate (`$null -lt 2` is true in PowerShell), and an earlier restore test matched the word "Completed" inside "CompletedWithWarnings". | A run with no measurement now fails. Both were caught before the results were relied on. |

### 4.1 Bugs in the tests themselves

Many of the early failures were mistakes in the tests, not in the infrastructure. They are listed because a test that fails for the wrong reason, or passes for the wrong reason, is worse than no test:

- A PowerShell `-match` is case-insensitive, so "literal secrets: 0" matched a search for `LITERAL SECRET`.
- `terraform -chdir=$Dev` was passed literally, so a storage account name came back empty.
- `nc` inside a `while read` loop swallowed the loop's own input; a script saved with Windows line endings failed on `\r`.
- `az.cmd` breaks on parentheses and quotes in an inline script; the scripts are now sent as files.
- A recovery-point query asked for a field the API does not return.
- A restore test reported a pass on the word "Completed" when the job's state was `CompletedWithWarnings`. It now checks the data transfer and the restored disk explicitly.
- Azure's own API spells a field `negationConditon`.
- `$pid` is a reserved variable, and `clean` is a reserved word.
- A check for "no Contributor role" matched "Storage Blob Data Contributor".
- Git Bash rewrote the argument `/` into `C:/Program Files/Git/`, so a load tool "failed" every request in microseconds.
- A `$Matches` value was overwritten by a later `-match` in the same condition, leaving a blank number in a note.
- An empty string passed as a command-line argument made Python's argument parser reject the whole call.
- An inline SQL script with nested quotes arrived at MariaDB as `"`.

### 4.2 Trade-off: Container Insights on a single small node

Container Insights works (M2 and M3 pass), and it is the part of the platform that costs the most memory: about 860 Mi reserved out of 2.78 Gi, on a node that also runs Argo CD, the app and the system pods. On this node the choice is between container-level logs and room for a second app replica or a larger job. The code keeps it on, with the Argo CD requests trimmed to make room, and `enable_container_insights` is a single switch.

### 4.3 Screenshots

![The app over HTTPS through the gateway (headless Edge, certificate warning ignored).](evidence/tests/site-home-https.png)
*The app over HTTPS through the gateway (headless Edge, certificate warning ignored).*

![The same browser sending a SQL-injection probe: the gateway answers 403 before the app sees it. Before the cookie exclusion in finding 5, this same page was what a browser holding a session cookie got for `/login`.](evidence/tests/waf-blocked-sqli.png)
*The same browser sending a SQL-injection probe: the gateway answers 403 before the app sees it. Before the cookie exclusion in finding 5, this same page was what a browser holding a session cookie got for `/login`.*

![The login page in a browser session that already holds Laravel's cookies. This request was blocked before the exclusion in finding 5.](evidence/tests/site-login-after-fix.png)
*The login page in a browser session that already holds Laravel's cookies. This request was blocked before the exclusion in finding 5.*

## 5. What was not tested

| Not tested | Why |
|---|---|
| A private AKS API server | It needs a runner inside the network, and the 4 vCPU quota (a deallocated VM counts too) has no room for one. The API server is public, restricted to the admin's IP and the firewall's. |
| A full (refreshed) Terraform plan in CI | The Key Vault and Storage firewalls admit one IP, so a GitHub runner cannot read them. The CI plan is state-only (`-refresh=false`). A self-hosted runner in the VNet would fix it, and has the same quota problem. |
| CI in the third build | GitHub Actions and its OIDC identity were tested in the second build (C1 to C4). In the third, the registry's firewall admits only the admin's IP, which a GitHub-hosted runner cannot pass, so the image workflow was not re-run. |
| That a client outside the allow-list is blocked (E9 checks the rule, not the block) | A second source address is needed; the test machine has one. |
| That an alert or budget e-mail is delivered (M7 checks that the rules exist and are enabled) | The action group used a placeholder address on a reserved example domain, so no real person is mailed. |
| What Defender for Cloud reports | H3 checks that the plans are on. Its findings and recommendations were not reviewed. |
| More than one replica, or any high availability | One node and one pod: CPU is the limit, and the quota allows no second node. Recovery after a failure was tested (R1 to R5); redundancy was not. |
| A certificate that browsers trust | The certificate is self-issued ([ADR 0007](adr/0007-application-gateway-waf_v2-for-https.md)); E4 checks that it is what the docs say it is. A trusted one needs a domain of your own. |
| The app's nightly `db:backup` in the scheduler pod | It fails every night at 02:00 UTC (no dump tools in the image). It is documented in `scheduler.yaml` and replaced here by the audit CronJob; turning it off is an app change. |

<!-- docs-nav:start -->
**[← Previous: Cost and teardown](cost-and-teardown.md) | [Docs index](README.md) | [Next: Load and zero-downtime testing →](loadtesting.md)**
<!-- docs-nav:end -->
