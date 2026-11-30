# Test evidence

One text file per test (`<ID>.txt`): the title, the verdict, the time, and the full output of what was run, with personal values redacted. `results.tsv` is the machine-readable list. The analysis is in [Testing](../../testing.md).

![Overview of all test results](results-overview.png)

| ID | Result | Test |
|---|---|---|
| [A1](A1.txt) | PASS | The login page and the landing page answer 200 |
| [A2](A2.txt) | PASS | A seeded animal photo is served by the app from private Blob Storage |
| [A3](A3.txt) | PASS | Bad media paths are refused (not found, no directory traversal) |
| [A4](A4.txt) | PASS | The scheduler pod is running and the app has no restarts |
| [A5](A5.txt) | PASS | Sessions keep working over HTTPS: the login page sets a Secure-capable session cookie |
| [B1](B1.txt) | PASS | Recovery Services vault: policy exists and the MariaDB VM is protected |
| [B2](B2.txt) | PASS | A backup job ran and finished with a recovery point |
| [B3](B3.txt) | PASS | Logical dump of MariaDB works and keeps the stored procedures and triggers |
| [B4](B4.txt) | PASS | Restore drill: the dump loads into a scratch database with the same row and routine counts |
| [B5](B5.txt) | PASS | Restore drill: the Azure Backup recovery point restores to managed disks |
| [B6](B6.txt) | PASS | Full restore: the VM boots from a disk restored from the Azure Backup recovery point, with the backed-up data and without what was written after the backup |
| [C1](C1.txt) | PASS | GitHub Actions signs in to Azure with OIDC and pushes an image to the registry (no stored credential) |
| [C2](C2.txt) | PASS | The Terraform workflow passes: format, validate (3 roots) and a state-only plan of envs/dev |
| [C3](C3.txt) | PASS | The CI identity can read and plan but not change anything: no Contributor or Owner |
| [C4](C4.txt) | PASS | The federated credentials trust only this repository (immutable subject: main branch and pull requests) |
| [D1](D1.txt) | PASS | envs/dev: a plan right after apply shows no changes (idempotent) |
| [D2](D2.txt) | PASS | envs/platform: a plan right after apply shows no changes (idempotent) |
| [D3](D3.txt) | PASS | Every resource in the project resource groups reports Succeeded |
| [D4](D4.txt) | PASS | The expected kinds of resource exist |
| [E1](E1.txt) | PASS | HTTPS: the home page answers 200 through the gateway |
| [E2](E2.txt) | PASS | HTTP is redirected to HTTPS (permanent) |
| [E3](E3.txt) | PASS | TLS 1.2 is accepted; TLS 1.0 and 1.1 are refused |
| [E4](E4.txt) | PASS | The certificate names the gateway address and is self-issued (as documented) |
| [E5](E5.txt) | PASS | WAF: normal requests pass, SQL injection and XSS probes are blocked |
| [E6](E6.txt) | PASS | Gateway backend health is Healthy |
| [E7](E7.txt) | PASS | WAF policy: enabled, Prevention mode, OWASP 3.2, client allow-list rule present |
| [E8](E8.txt) | PASS | No mixed content: the HTML references no http:// assets |
| [E9](E9.txt) | PASS | Only the allow-listed client IP can reach the site (rule configuration) |
| [E10](E10.txt) | PASS | WAF false positive: a browser holding Laravel session cookies is not blocked (cookie values that look like hex) |
| [F1](F1.txt) | PASS | The cluster switched to user-defined routing and is healthy |
| [F2](F2.txt) | PASS | The node subnet sends 0.0.0.0/0 to the firewall's private IP |
| [F3a](F3a.txt) | PASS | Allowed destination is reachable from a pod: https://github.com |
| [F3b](F3b.txt) | PASS | Allowed destination is reachable from a pod: https://login.microsoftonline.com |
| [F3c](F3c.txt) | PASS | Allowed destination is reachable from a pod: https://dev.toyyibpay.com |
| [F4a](F4a.txt) | PASS | Destination not on the list is blocked from a pod: https://example.com |
| [F4b](F4b.txt) | PASS | Destination not on the list is blocked from a pod: https://www.bing.com |
| [F4c](F4c.txt) | PASS | Destination not on the list is blocked from a pod: https://api.ipify.org |
| [F5](F5.txt) | PASS | The public site still works through the gateway and the backend is Healthy |
| [F6](F6.txt) | PASS | Image pulls: an image from an allowed registry starts, one from Docker Hub cannot be pulled |
| [F7](F7.txt) | PASS | The firewall log records the denied requests from test F4 |
| [G1](G1.txt) | PASS | Argo CD: the shelter application is Synced and Healthy |
| [G2](G2.txt) | PASS | Self-heal: scaling the app to zero by hand is reverted by Argo CD, and the site comes back |
| [G3](G3.txt) | PASS | The manifests Argo CD deploys come from the public repo, at the pushed revision |
| [H1](H1.txt) | PASS | Azure Policy: allowed-locations and storage-network assignments exist on all three resource groups |
| [H2](H2.txt) | PASS | Azure Policy blocks creating a resource outside Malaysia West |
| [H3](H3.txt) | PASS | Microsoft Defender for Cloud: the Containers, Key Vault and Servers plans are on (the free trial accepts them) |
| [J1](J1.txt) | PASS | The nightly audit job runs on the cluster and finds no orphans in a consistent database |
| [J2](J2.txt) | PASS | The same job FAILS when a cross-database reference is broken (an orphan is planted, then removed) |
| [K1](K1.txt) | PASS | Key Vault: firewall default-deny, RBAC only, all secrets and the certificate present |
| [K2](K2.txt) | PASS | No password or key is written into the pod spec (only references to the synced secret) |
| [K3](K3.txt) | PASS | Workload Identity: the pod gets Azure identity variables and a token file, no stored credential |
| [K4](K4.txt) | PASS | Storage: shared keys off, no public blobs, TLS 1.2+, firewall default-deny |
| [K5](K5.txt) | PASS | Photos: the pod can write, read and delete a blob with its identity; anonymous access is refused |
| [K6](K6.txt) | PASS | Registry: admin user off; the cluster pulls with a role, not a password |
| [L1](L1.txt) | PASS | Load (normal busy period: 10 concurrent users for 45 seconds): errors under 1 %, 95th percentile under 3 s, healthy afterwards |
| [L2](L2.txt) | PASS | Load (heavy: 30 concurrent users for 30 seconds): errors under 1 %, 95th percentile under 5 s, healthy afterwards |
| [L3](L3.txt) | PASS | Load (saturation: 60 concurrent users for 30 seconds, it must queue and not fail): errors under 1 %, 95th percentile under 8 s, healthy afterwards |
| [L4](L4.txt) | PASS | Load (worst case: 30 users, a new TLS connection for every request): errors under 2 %, 95th percentile under 5 s, healthy afterwards |
| [M1](M1.txt) | PASS | Log Analytics workspace exists with the daily ingestion cap |
| [M2](M2.txt) | PASS | Container Insights: the data collection rule is attached to the cluster and the agents run |
| [M3](M3.txt) | PASS | Container logs and pod inventory reach Log Analytics |
| [M4](M4.txt) | PASS | Application Gateway access and WAF logs reach Log Analytics |
| [M5](M5.txt) | PASS | The WAF log shows the blocked probes from test E5 |
| [M6](M6.txt) | PASS | Key Vault audit events reach Log Analytics |
| [M7](M7.txt) | PASS | Alerts and budget exist: action group, four alert rules, and a budget with 20/50/80% and forecast notifications |
| [N1](N1.txt) | PASS | The app pod resolves the database names to private addresses and reaches their ports |
| [N2](N2.txt) | PASS | Database servers and the MariaDB VM have no public access |
| [N3](N3.txt) | PASS | The app connects to all five databases |
| [N4](N4.txt) | PASS | MySQL refuses a connection without TLS |
| [N5](N5.txt) | PASS | Migration and seeding run to completion on all five databases (the one-off job, run now) |
| [N6](N6.txt) | PASS | MariaDB kept its stored procedures and triggers after migration |
| [P1](P1.txt) | PASS | Three private endpoints exist and are approved (Key Vault, Blob Storage, registry) |
| [P2](P2.txt) | PASS | Inside the VNet the three service names resolve to private addresses |
| [P3](P3.txt) | PASS | The private DNS zones exist and are linked to the VNet |
| [P4](P4.txt) | PASS | Key Vault and Storage no longer admit the AKS subnet, yet the app still reads secrets after a restart (so it uses the private path) |
| [P5](P5.txt) | PASS | Registry: Premium, firewall default-deny, and the cluster still pulls from it (forced pull, no cache) |
| [R1](R1.txt) | PASS | Killing the app pod: the site comes back by itself |
| [R2](R2.txt) | PASS | Rebooting the AKS node: the node, the pods, Argo CD and the site all recover by themselves |
| [R3](R3.txt) | PASS | Stopping the managed MySQL server (the shelter, animals and reporting databases): the app degrades without crashing, and recovers when it starts again |
| [R4](R4.txt) | PASS | Stopping the managed PostgreSQL server (the users database): the app degrades without crashing, and recovers when it starts again |
| [R5](R5.txt) | PASS | Restarting the MariaDB VM: MariaDB starts by itself and the data is intact |
| [S1](S1.txt) | PASS | Terraform code is formatted (all roots and modules) |
| [S2](S2.txt) | PASS | Terraform validate passes in all three roots |
| [S3](S3.txt) | PASS | GitHub workflow files are valid YAML with the expected jobs |
| [S4](S4.txt) | PASS | No secret value appears in the files git tracks (infra repo and manifests repo) |
| [T1](T1.txt) | PASS | The app's own test suite, without the browser tests (Unit, Feature, Procedures) passes on throwaway databases |
| [T2](T2.txt) | FAIL | The app's 7 browser tests (headless Chromium) pass on throwaway databases |
| [X1](X1.txt) | PASS | Capacity: the node can still schedule a pod that asks for 128 Mi of memory |
| [X2](X2.txt) | PASS | Capacity: actual memory use leaves headroom (node under 85%) |

## Other files

- [E10-before-fix.txt](E10-before-fix.txt): E10 run before the WAF exclusion existed (shows the 403s that were the bug)
- [site-home-https.png](site-home-https.png): screenshot: the app over HTTPS
- [waf-blocked-sqli.png](waf-blocked-sqli.png): screenshot: the WAF's 403
- [site-login-after-fix.png](site-login-after-fix.png): screenshot: the login page with cookies, after the fix
- [L1-before-fpm-change.txt](L1-before-fpm-change.txt)
- [L2-before-fpm-change.txt](L2-before-fpm-change.txt)
