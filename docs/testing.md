# Testing

This article lists every test run against the deployed environment, what each one proves and how it came out. **70 of 70 passed, 0 failed, 0 skipped.** They ran on 30 November 2026 against the real subscription, and the environment was destroyed afterwards (see [Cost and teardown](cost-and-teardown.md)).

> [!NOTE]
> The evidence for each test is the saved output of the command itself, in [`docs/evidence/tests`](evidence/tests/README.md). Personal values (subscription and tenant IDs, the admin IP, e-mail addresses) were redacted automatically when the output was saved. A passing test only means the check I wrote passed; the list of things not tested is at the end.

## How to run them

```powershell
.\scripts\tests\run-tests.ps1                      # everything that can run
.\scripts\tests\run-tests.ps1 -Group edge,gitops    # some groups
.\scripts\tests\run-tests.ps1 -Only E5,E10          # single tests
python scripts/tests/make-report.py                     # rebuild this article from the results
```

The runner needs `az` (signed in), `terraform` and `curl.exe` in Windows, and `kubectl`, `openssl` and `python3` in WSL. The environment must be deployed first ([Deploy](deploy.md)). The `firewall` group runs only after `enable_firewall = true`.

## Results at a glance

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
| Backup and restore | 5 | 5 | 0 | 0 |
| Hardening | 3 | 3 | 0 | 0 |
| CI with OIDC | 4 | 4 | 0 | 0 |
| Egress firewall | 11 | 11 | 0 | 0 |

## The tests

### Static checks

The code is well-formed before anything is deployed.

| ID | What it checks | Result | Note |
|---|---|---|---|
| [S1](evidence/tests/S1.txt) | Terraform code is formatted (all roots and modules) | pass |  |
| [S2](evidence/tests/S2.txt) | Terraform validate passes in all three roots | pass |  |
| [S3](evidence/tests/S3.txt) | GitHub workflow files are valid YAML with the expected jobs | pass |  |
| [S4](evidence/tests/S4.txt) | No secret value appears in the files git tracks (infra repo and manifests repo) | pass |  |

### Deployment and idempotency

What Terraform built is what the code describes, and a second plan changes nothing.

| ID | What it checks | Result | Note |
|---|---|---|---|
| [D1](evidence/tests/D1.txt) | envs/dev: a plan right after apply shows no changes (idempotent) | pass |  |
| [D2](evidence/tests/D2.txt) | envs/platform: a plan right after apply shows no changes (idempotent) | pass |  |
| [D3](evidence/tests/D3.txt) | Every resource in the project resource groups reports Succeeded | pass |  |
| [D4](evidence/tests/D4.txt) | The expected kinds of resource exist | pass |  |

### Network and data

Databases are private, reachable from the app, and keep their TLS rule and stored logic.

| ID | What it checks | Result | Note |
|---|---|---|---|
| [N1](evidence/tests/N1.txt) | The app pod resolves the database names to private addresses and reaches their ports | pass |  |
| [N2](evidence/tests/N2.txt) | Database servers and the MariaDB VM have no public access | pass |  |
| [N3](evidence/tests/N3.txt) | The app connects to all five databases | pass |  |
| [N4](evidence/tests/N4.txt) | MySQL refuses a connection without TLS | pass |  |
| [N5](evidence/tests/N5.txt) | Migration and seeding run to completion on all five databases (the one-off job, run now) | pass |  |
| [N6](evidence/tests/N6.txt) | MariaDB kept its stored procedures and triggers after migration | pass |  |

### Secrets and identity

No stored credential anywhere: pods, storage and the registry are reached by identity and role.

| ID | What it checks | Result | Note |
|---|---|---|---|
| [K1](evidence/tests/K1.txt) | Key Vault: firewall default-deny, RBAC only, all secrets and the certificate present | pass |  |
| [K2](evidence/tests/K2.txt) | No password or key is written into the pod spec (only references to the synced secret) | pass |  |
| [K3](evidence/tests/K3.txt) | Workload Identity: the pod gets Azure identity variables and a token file, no stored credential | pass |  |
| [K4](evidence/tests/K4.txt) | Storage: shared keys off, no public blobs, TLS 1.2+, firewall default-deny | pass |  |
| [K5](evidence/tests/K5.txt) | Photos: the pod can write, read and delete a blob with its identity; anonymous access is refused | pass |  |
| [K6](evidence/tests/K6.txt) | Registry: admin user off; the cluster pulls with a role, not a password | pass |  |

### Edge: HTTPS and WAF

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

### GitOps

Argo CD deploys the app from the manifests repository and puts it back when it is changed by hand.

| ID | What it checks | Result | Note |
|---|---|---|---|
| [G1](evidence/tests/G1.txt) | Argo CD: the shelter application is Synced and Healthy | pass |  |
| [G2](evidence/tests/G2.txt) | Self-heal: scaling the app to zero by hand is reverted by Argo CD, and the site comes back | pass |  |
| [G3](evidence/tests/G3.txt) | The manifests Argo CD deploys come from the public repo, at the pushed revision | pass |  |

### The application

The app answers and serves its photos through the new storage design.

| ID | What it checks | Result | Note |
|---|---|---|---|
| [A1](evidence/tests/A1.txt) | The login page and the landing page answer 200 | pass |  |
| [A2](evidence/tests/A2.txt) | A seeded animal photo is served by the app from private Blob Storage | pass |  |
| [A3](evidence/tests/A3.txt) | Bad media paths are refused (not found, no directory traversal) | pass |  |
| [A4](evidence/tests/A4.txt) | The scheduler pod is running and the app has no restarts | pass |  |
| [A5](evidence/tests/A5.txt) | Sessions keep working over HTTPS: the login page sets a Secure-capable session cookie | pass |  |

### Capacity

The single small node has room to run what it is meant to run.

| ID | What it checks | Result | Note |
|---|---|---|---|
| [X1](evidence/tests/X1.txt) | Capacity: the node can still schedule a pod that asks for 128 Mi of memory | pass |  |
| [X2](evidence/tests/X2.txt) | Capacity: actual memory use leaves headroom (node under 85%) | pass |  |

### Monitoring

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

### Backup and restore

The MariaDB VM, the only database without a managed backup, can be recovered.

| ID | What it checks | Result | Note |
|---|---|---|---|
| [B1](evidence/tests/B1.txt) | Recovery Services vault: policy exists and the MariaDB VM is protected | pass |  |
| [B2](evidence/tests/B2.txt) | A backup job ran and finished with a recovery point | pass |  |
| [B3](evidence/tests/B3.txt) | Logical dump of MariaDB works and keeps the stored procedures and triggers | pass |  |
| [B4](evidence/tests/B4.txt) | Restore drill: the dump loads into a scratch database with the same row and routine counts | pass |  |
| [B5](evidence/tests/B5.txt) | Restore drill: the Azure Backup recovery point restores to managed disks | pass | data and OS disk restored; the generated VM template could not be validated because another VM would exceed the 4 vCPU quota (expected here) |

### Hardening

Azure Policy rules are in force.

| ID | What it checks | Result | Note |
|---|---|---|---|
| [H1](evidence/tests/H1.txt) | Azure Policy: allowed-locations and storage-network assignments exist on all three resource groups | pass |  |
| [H2](evidence/tests/H2.txt) | Azure Policy blocks creating a resource outside Malaysia West | pass |  |
| [H3](evidence/tests/H3.txt) | Microsoft Defender for Cloud: the Containers, Key Vault and Servers plans are on (the free trial accepts them) | pass |  |

### CI with OIDC

GitHub Actions signs in without a stored secret, with the least privilege that works.

| ID | What it checks | Result | Note |
|---|---|---|---|
| [C1](evidence/tests/C1.txt) | GitHub Actions signs in to Azure with OIDC and pushes an image to the registry (no stored credential) | pass |  |
| [C2](evidence/tests/C2.txt) | The Terraform workflow passes: format, validate (3 roots) and a state-only plan of envs/dev | pass |  |
| [C3](evidence/tests/C3.txt) | The CI identity can read and plan but not change anything: no Contributor or Owner | pass |  |
| [C4](evidence/tests/C4.txt) | The federated credentials trust only this repository (immutable subject: main branch and pull requests) | pass |  |

### Egress firewall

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

## What testing found

Everything below was found by running the tests against the real environment, not by reading the code. Each one was fixed and the test that exposed it now passes, except where stated.

| # | Found by | Problem | Fix |
|---|---|---|---|
| 1 | `terraform plan` (before the first apply) | Four modules decided whether to create a resource by checking if the Log Analytics workspace ID was `null`. That ID does not exist until apply, so Terraform refused to plan. `terraform validate` cannot see this kind of error. | Plain `true/false` switches that are known at plan time. |
| 2 | D1 | A plan right after apply was not empty: Azure adds a `Microsoft.Storage` service endpoint to the PostgreSQL subnet by itself, and the code did not declare it. | Declared in `modules/network`. |
| 3 | The migration job, then X1 | The node's memory was **98% reserved** (not used: reserved), so a pod asking for 128 Mi could not be scheduled. Container Insights alone reserves about 860 Mi of the 2.78 Gi, and Argo CD asked for four times what it uses. | Argo CD requests lowered to near measured use (limits unchanged): 89% reserved, X1 passes. Container Insights stays; see the trade-off below. |
| 4 | Running the CI workflows (C1, C2) | Azure refused GitHub's token (`AADSTS700213`). This repository signs tokens with an **immutable subject** that includes the owner and repository IDs, so the federated credential for the name-based subject matched nothing. | The subject prefix is now a variable, set to the immutable form (which also stops a renamed or re-created repository from impersonating this one). |
| 5 | A browser screenshot, then the WAF log (E10) | **WAF false positive.** OWASP rule 942450 ("SQL hex encoding") fires on Laravel's session and XSRF cookies, which are long random strings. A browser that already has a session cookie was answered with 403. Every `curl` test (E1 to E9) passed because curl sends no cookie. | A narrow exclusion: that one rule, for those two cookies only. The same rule still applies to query strings and forms. |
| 6 | Applying the firewall | `PublicIPCountLimitReached`: a free-trial subscription allows **3 public IPs per region**. The gateway, the cluster and the NAT gateway already use them, and Azure Firewall Basic needs two more. A fresh deploy with the firewall on would have failed. | The firewall uses the Standard SKU (one IP). In the tested environment the NAT gateway was removed to make room; a fresh deploy with the firewall first should fit all three addresses (not run). The SKU is a variable. |
| 6b | Switching the running cluster to the firewall | The same limit again: moving a running cluster to user-defined routing needs a *temporary* fourth public IP. | The cluster is created with user-defined routing from the start (here: replaced). The firewall is a decision for the first deploy. |
| 6c | The first cluster behind the firewall | The nodes could not join: `K8SAPIServerConnFail`. The API server only accepts its **authorized IP ranges**, and behind the firewall the nodes arrive from the firewall's public IP, which was not on the list. | The firewall's public IP is added to the authorized ranges by the code. |
| 6d | Installing Argo CD behind the firewall | `ImagePullBackOff` on Redis: the chart pulls it from `ecr-public.aws.com`, a name that was not on the allow-list. This is what the firewall log and test F7 are for. | Added to the allow-list, with the CDN host Amazon serves layers from. |
| 6e | The final run of D1 | After Defender was enabled, a plan was no longer empty: Azure sets the Key Vault plan's sub-plan (`PerKeyVault`) itself, and the code left it empty, so Terraform wanted to replace it every time. | The value Azure sets is declared. |
| 6f | The teardown | After `terraform destroy` removed all 91 resources, one resource group was still in the subscription: `AzureBackupRG_malaysiawest_1`. Azure Backup creates it for instant-restore snapshots, so Terraform does not know it, and the restore test (B5) had left an open shared-access grant on the snapshot that made Azure refuse to delete it. | Ended the access through the REST API (`endGetAccess`), then deleted the restore point, the collection and the group. Documented as [Manual steps 5.4](manual-steps.md#54-after-a-restore-test-remove-what-azure-backup-left-behind) and a step in the teardown. |
| 7 | Review, before applying | The "require a tag" policy denies any untagged resource, and some resources Terraform creates (a backup policy) cannot be tagged. | Policy removed. |
| 8 | B5 | The Azure Backup restore finishes with a warning: Azure cannot validate the VM template because another VM would exceed the 4 vCPU quota. The data and the OS disk are restored. | Documented. A full VM restore needs quota that this subscription does not have. |
| 9 | G2 | With one replica, the site is briefly unavailable while the pod restarts. Measured: Argo CD restored the replica in about 10 seconds, and the public site was back at 200 about 8 seconds after the pod was ready, with one 502 in between. | Accepted for a learning environment. More replicas would need more memory than the node has. |

### Bugs in the tests themselves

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

### Trade-off: Container Insights on a single small node

Container Insights works (M2 and M3 pass), and it is the part of the platform that costs the most memory: about 860 Mi reserved out of 2.78 Gi, on a node that also runs Argo CD, the app and the system pods. On this node the choice is between container-level logs and room for a second app replica or a larger job. The code keeps it on, with the Argo CD requests trimmed to make room, and `enable_container_insights` is a single switch.

### Screenshots

![The app over HTTPS through the gateway (headless Edge, certificate warning ignored).](evidence/tests/site-home-https.png)
*The app over HTTPS through the gateway (headless Edge, certificate warning ignored).*

![The same browser sending a SQL-injection probe: the gateway answers 403 before the app sees it. Before the cookie exclusion in finding 5, this same page was what a browser holding a session cookie got for `/login`.](evidence/tests/waf-blocked-sqli.png)
*The same browser sending a SQL-injection probe: the gateway answers 403 before the app sees it. Before the cookie exclusion in finding 5, this same page was what a browser holding a session cookie got for `/login`.*

![The login page in a browser session that already holds Laravel's cookies. This request was blocked before the exclusion in finding 5.](evidence/tests/site-login-after-fix.png)
*The login page in a browser session that already holds Laravel's cookies. This request was blocked before the exclusion in finding 5.*

## What was not tested

| Not tested | Why |
|---|---|
| That an alert or budget e-mail is delivered (M7 checks that the rules exist and are enabled) | The action group used a placeholder address on a reserved example domain, so no real person is mailed. |
| What Defender for Cloud reports | H3 checks that the plans are on. Its findings and recommendations were not reviewed. |
| That a client outside the allow-list is blocked (E9 checks the rule, not the block) | A second source address is needed; the test machine has one. |
| A full (refreshed) Terraform plan in CI | The Key Vault and Storage firewalls admit only one IP, so a GitHub runner cannot read them. The CI plan is state-only (`-refresh=false`). A self-hosted runner in the VNet would be needed, and the 4 vCPU quota has no room for one. |
| A restore of the whole VM from Azure Backup | Blocked by the vCPU quota (finding 8). The data, the OS disk and a logical dump restore were tested. |
| Failure and failover: a database server or the node going down | Not attempted. |
| Load and performance | Not attempted. |
| The application's own test suite (343 tests) | Needs its own scratch copies of the five databases; running it against the live ones would destroy their data. |
| Private endpoints, private AKS, five database servers, the reconciliation job | Not built. See the [roadmap](roadmap.md). |
| A certificate browsers trust | The certificate is self-issued ([ADR 0007](adr/0007-application-gateway-waf_v2-for-https.md)); test E4 checks that it is what the docs say it is. |
