# Azure Platform: Laravel WS2 Shelter System (Terraform, AKS, Argo CD)

This is a learning project. It moves a working homelab app, a Laravel 12 animal shelter system, onto Azure with Terraform, an AKS cluster and GitOps through Argo CD. It was built in the Malaysia West region on a free-trial subscription ($133 credit, 4 vCPU quota), so the original, larger plan was cut down. You can deploy it, test it and delete it at any time.

> [!NOTE]
> This is a personal learning implementation. It is not official Microsoft guidance. The environment was built three times (27/11/2026 and 30/11/2026) and **destroyed after each build**: every Terraform state is empty and the subscription holds only Azure's own `NetworkWatcherRG`. The docs describe what was built, tested and measured, and say so where something was written but never run.

<img src="docs/architecture/architecture.png" alt="Azure architecture as deployed in Malaysia West: an Application Gateway with a WAF in front of one AKS node running nginx and php-fpm, a firewall on the way out, Argo CD, PostgreSQL and MySQL Flexible Servers and a MariaDB VM in private subnets, Key Vault, Container Registry and private Blob Storage reached with managed identities and private endpoints, Log Analytics, backup and a CI identity" style="border: 1px solid #d0d7de; border-radius: 6px;">
*As deployed and tested on 30/11/2026. Source: [`docs/architecture/architecture.drawio`](docs/architecture/architecture.drawio); pages 2 and 3 are the original plan.*

## Summary

- **Goal:** move a Laravel app with five databases on three engines (PostgreSQL, MySQL, MariaDB) from a homelab to Azure, and learn Terraform, AKS, Workload Identity, GitOps with Argo CD, a WAF, an egress firewall, private endpoints, monitoring, backup and CI with OIDC on the way.
- **Approach:** Terraform builds the platform (VNet, Application Gateway WAF, firewall, two Flexible Servers, a MariaDB VM, Key Vault, registry, Blob Storage, one AKS node). Argo CD deploys the app from a separate Git repository. Pods read secrets from Key Vault and photos from Blob Storage with Workload Identity, so no password or key is stored in the cluster or in Git.
- **Tested:** 89 tests against the real subscription, with the saved output of each. 88 pass; one (the app's browser tests inside the test harness) stalled, though they passed 7 of 7 when run directly. See [Testing](docs/testing.md).
- **Run time:** meant to run for hours, then be destroyed. It costs roughly $50 a day while running with everything on (an estimate).

## Status

| Part | State |
|---|---|
| Architecture diagram and documentation | Done |
| Terraform (`bootstrap`, `envs/dev`, `envs/platform`) | Applied three times (27/11/2026, then twice on 30/11/2026) and destroyed after each. The third build created 105 resources in `envs/dev` and 4 in `envs/platform` with no errors |
| The app on Azure | Running on AKS from Argo CD. 5 of 5 database connections work, the databases were migrated and seeded, photos are written and served from Blob Storage |
| HTTPS, WAF, egress firewall, private endpoints | Built and tested ([ADR 0007](docs/adr/0007-application-gateway-waf_v2-for-https.md), [0008](docs/adr/0008-azure-firewall-standard-for-egress.md), [0011](docs/adr/0011-private-endpoints-for-key-vault-storage-and-registry.md)) |
| Monitoring, backup, policy, Defender | Built and tested, including a full restore of the MariaDB VM from a recovery point |
| CI with GitHub OIDC | Built and tested in the second build. Not re-run in the third (the registry firewall blocks GitHub's runners) |
| Failure and load tests | Run: a killed pod, a rebooted node, stopped database servers, a restarted VM, and a load ceiling of about 33 pages a second |
| k6 journeys, failure injection, two web replicas | Written, **not yet run**. See [Load and zero-downtime testing](docs/loadtesting.md) |
| The environment itself | Destroyed. Rebuilding takes about 1.5 to 2 hours (an estimate) |

## 1. Learning goals

- Build an AKS platform with Terraform in layers (state, Azure, cluster) with remote state in Azure Storage and Entra ID authentication.
- Keep secrets out of the cluster: Workload Identity and the Key Vault CSI driver, no stored credentials.
- Deploy with GitOps: Argo CD in its own namespace pulling from a public manifests repository.
- Put HTTPS and a WAF in front, a firewall on the way out, and private endpoints for the data services.
- Run three database engines together, including a self-managed MariaDB VM with Azure Backup.
- Turn every claim into a test, keep the evidence, and then destroy everything and prove nothing is left.

## 2. What this deploys

Deployed on 30/11/2026 (third build):

| Resource | Module | Notes |
|---|---|---|
| State storage account | `bootstrap/` | Created once with local state; versioned, 7-day soft delete. GitHub OIDC identity for CI |
| One VNet `10.20.0.0/16`, subnets, NSGs, NAT gateway, private DNS zones | `modules/network` | No public IPs on workloads or databases |
| Application Gateway WAF_v2 | `modules/appgw` | HTTPS with a self-issued certificate, OWASP 3.2 in Prevention mode, an IP allow-list |
| Azure Firewall Standard | `modules/firewall` | Every outbound connection from the nodes goes through it, with an allow-list of names |
| PostgreSQL Flexible Server 16 | `modules/postgres` | `users`; delegated subnet, no public endpoint |
| MySQL Flexible Server 8.0.21 | `modules/mysql` | `shelter`, `animals`, `reporting`; TLS required |
| MariaDB 10.11 on a VM | `modules/mariadb-vm` | `booking`, with its stored procedures and triggers; no public IP |
| Container Registry (Premium) | `modules/acr` | AKS pulls with its own identity; admin user off; Premium for a private endpoint and a firewall |
| Key Vault (RBAC), Blob Storage for photos | `modules/keyvault`, `modules/storage-images` | Private endpoints; firewalls admit only the admin's IP |
| Private endpoints and private DNS zones | `modules/private-endpoints` | Key Vault, Blob Storage and the registry, in `snet-pe` |
| AKS, one `Standard_B2als_v2` node | `modules/aks` | Free tier, Azure CNI Overlay, Workload Identity, Key Vault CSI driver, Container Insights |
| Managed identity with a federated credential | `modules/workload-identity` | What the app pod becomes; read-only on Key Vault |
| Log Analytics, alerts, budget | `modules/monitoring` | Container Insights, gateway and firewall logs, Key Vault audit, a 1 GB daily cap |
| Recovery Services vault | `modules/backup` | Daily backup of the MariaDB VM, 7 days |
| Policy and Defender | `modules/hardening` | Allowed locations and storage rules; Defender plans on |
| Argo CD, its `Application`, the app namespace and the internal load balancer | `envs/platform` | Installed with Terraform and Helm (values in `argocd/values.yaml`, trimmed to fit one small node) |
| The app image | `app-build/` | One Dockerfile, two images: php-fpm and nginx |

Region `malaysiawest`, region code `myw`, names `<type>-ws2-dev-myw-<role>`. The full explanation is in [Architecture](docs/architecture.md).

### The three repositories

| Repository | What it holds |
|---|---|
| **This repo** (`ws2-azure-infra`) | Terraform for the Azure infrastructure, the Dockerfile for the app image, the Argo CD Helm values, the tests, and these docs |
| [**Animal-Shelter-Workshop**](https://github.com/tttaufiqqq/Animal-Shelter-Workshop) | The Laravel application itself (source, migrations, tests) |
| [**argocd-azure-ws2**](https://github.com/tttaufiqqq/argocd-azure-ws2) | The Kubernetes manifests that Argo CD deploys: the source of truth for what runs in the cluster |

The original homelab version of the infrastructure is archived in [`ws2-infra-homelab`](https://github.com/tttaufiqqq/ws2-infra-homelab).

```
Animal-Shelter-Workshop  --(Dockerfile in app-build/, built in WSL)-->  Azure Container Registry
ws2-azure-infra          --(terraform apply)------------------------>  Azure: network, databases, AKS, Key Vault, storage
argocd-azure-ws2         --(Argo CD pulls from Git)------------------>  AKS: the running app
```

The infrastructure repo changes the platform. The app repo changes the code. The manifests repo changes what runs, usually only an image tag.

### Repository layout

```
bootstrap/        remote state storage and the CI identity (applied once, local state)
modules/          network, appgw, firewall, postgres, mysql, mariadb-vm, acr, aks, keyvault, private-endpoints,
                  workload-identity, storage-images, monitoring, backup, hardening
envs/dev/         the Azure layer: wires the modules together
envs/platform/    the cluster layer: Argo CD, the Application, the internal load balancer
app-build/        Dockerfile, nginx and php-fpm config, entrypoint for the app image
argocd/           Helm values for Argo CD
scripts/          tests/ (the test runner and report), loadtest/ (k6), app-tests/, cleanup and health scripts
.github/          the plan and image workflows
docs/             the articles, adr/, explainers/, evidence/, architecture/
```

### Limitations

- **One node, one region.** One web pod was tested. The manifests now ask for two with a rolling update, but that has not run on a cluster. A node failure is an outage (about 5 minutes to recover when tested).
- **The certificate is self-issued** and the site is locked to one IP, so it is not suitable for real users. `APP_ENV` is `staging` because the app forces `https://` URLs in production mode.
- **MariaDB is self-managed** on a VM, because no managed MariaDB exists on Azure. It has Azure Backup (daily, 7 days) and a restore was tested.
- **No cross-database integrity from the engine.** Foreign keys cannot cross connections, so the app enforces the rules in code. A nightly CronJob (`db:audit-orphans`) checks the references and fails on a broken one.
- **MySQL is 8.0.21**, the version Azure offers here, not the 9.x used locally.
- **Seed accounts use a trivial password.** Do not expose the app publicly with them.
- **Monitoring is Log Analytics and Container Insights only.** There is no Prometheus or Grafana.
- **Payments (ToyyibPay) use a sandbox key** and are not load-tested.
- **The free-trial limits** (3 public IPs, 4 vCPUs, no Front Door) shaped several choices; see the ADRs.

### Cost

- **About $50 a day** while everything runs (an estimate, not a measurement): the AKS node, the MariaDB VM, two Flexible Servers, the Application Gateway, a Standard Azure Firewall, the NAT gateway, a Premium registry and small storage. The first build, without the later layers, was about $7 a day.
- **The credit expires on 02/12/2026.** Services pause when it runs out.
- Teardown order and checks are in [Cost and teardown](docs/cost-and-teardown.md#4-teardown); the commands for the cases where it goes wrong are in [Manual steps](docs/manual-steps.md).

## 3. Prerequisites

- An Azure subscription (a free trial has $133.55 of credit here; check the 4 vCPU quota and region before choosing a size)
- [Terraform](https://developer.hashicorp.com/terraform/install) 1.x with `azurerm` 4.x
- Azure CLI, and `curl.exe`, in Windows PowerShell
- `kubectl`, `helm` and `docker` in WSL (the project's split: see [Deploy](docs/deploy.md#1-which-shell-runs-what))
- Git and the GitHub CLI
- The [Animal-Shelter-Workshop](https://github.com/tttaufiqqq/Animal-Shelter-Workshop) repository for the app code and its tests, and [argocd-azure-ws2](https://github.com/tttaufiqqq/argocd-azure-ws2) for the manifests
- Rights to create a managed identity and role assignments in the subscription

## 4. Build order

1. Quota and SKU checks, then `bootstrap/` (state storage and the CI identity)
2. `envs/dev`: network, gateway and firewall, databases, registry, Key Vault, storage, private endpoints, AKS, monitoring, backup, policy
3. Build and push the app image from WSL
4. `envs/platform`: Argo CD and the `Application` pointing at the manifests repository
5. The one-off database job migrates and seeds the five databases
6. Tests: `scripts/tests/run-tests.ps1`
7. Teardown: platform, then `envs/dev`, then `bootstrap/`, then the Azure Backup resource group

The commands for each step are in [Deploy, redeploy and destroy](docs/deploy.md).

> [!WARNING]
> The gateway, firewall, databases, VM and registry bill hourly even with no traffic. Destroy the environment when you finish. See [Cost and teardown](docs/cost-and-teardown.md).

## 5. Design decisions at a glance

| Choice | Reason |
|---|---|
| One region, one VNet, small sizes | A free trial allows 4 vCPUs in the region ([ADR 0002](docs/adr/0002-one-region-one-vnet-small-sizes.md)) |
| Terraform with remote state in Azure Storage, Entra ID auth | State lives next to the infrastructure, with no keys ([ADR 0001](docs/adr/0001-terraform-with-remote-state-in-azure-storage.md)) |
| Workload Identity and the Key Vault CSI driver | No stored credentials ([ADR 0003](docs/adr/0003-no-stored-credentials-workload-identity-and-key-vault-csi.md)) |
| Keep MySQL TLS and change the app | Turning TLS off would weaken the service ([ADR 0004](docs/adr/0004-keep-mysql-tls-and-change-the-app.md)) |
| Photos in private Blob Storage, served by the app | One less external service, no keys ([ADR 0005](docs/adr/0005-photos-in-private-blob-storage-served-by-the-app.md)) |
| Argo CD from a separate public repository, installed by Terraform | The source of truth for what runs is Git ([ADR 0006](docs/adr/0006-argo-cd-from-a-separate-public-repository-installed-by-terraform.md)) |
| Application Gateway WAF_v2 for HTTPS | Front Door is refused on a free trial ([ADR 0007](docs/adr/0007-application-gateway-waf_v2-for-https.md)) |
| Azure Firewall Standard for egress | Basic needs two public IPs, and the limit is three ([ADR 0008](docs/adr/0008-azure-firewall-standard-for-egress.md)) |
| Managed engines back themselves up; the VM needs Azure Backup | No managed MariaDB exists ([ADR 0009](docs/adr/0009-backups-managed-engines-back-themselves-up-the-vm-needs-azure-backup.md)) |
| CI with OIDC and a read-only identity | A pull request can plan, never change ([ADR 0010](docs/adr/0010-ci-with-oidc-and-a-read-only-identity.md)) |
| Private endpoints and a Premium registry | The services stop being reachable on a public address ([ADR 0011](docs/adr/0011-private-endpoints-for-key-vault-storage-and-registry.md)) |
| The nightly reconciliation as a CronJob | The audit only ran inside a command the image cannot run ([ADR 0012](docs/adr/0012-nightly-audit-as-a-cronjob.md)) |

The reasoning behind each is in [Architecture](docs/architecture.md#6-design-decisions). What changed from the homelab:

| Homelab | Azure (as built) | Reason |
|---|---|---|
| Proxmox containers, one database per host | PostgreSQL and MySQL Flexible Servers, MariaDB VM | Managed backups and patching; MariaDB has no managed service |
| k3s + Argo CD | AKS + Argo CD | The manifests mostly carry over |
| Vault Agent Injector | Key Vault CSI driver + Workload Identity | No secrets or tokens stored in pods |
| Tailscale mesh | One VNet, delegated subnets, private endpoints, private DNS | Private networking without an overlay |
| Cloudflare Tunnel | Application Gateway WAF with a free `cloudapp.azure.com` name, locked to one IP | Front Door is refused on a free trial |
| Docker Hub | Azure Container Registry | AKS pulls with its identity, no password |
| Terraform state in MinIO | Azure Storage backend with Entra ID auth | State lives next to the infrastructure |
| Cloudinary | Private Blob Storage, served by the app | One less external service; no keys |

**What was cut from the original plan:** a hub-and-spoke landing zone with Front Door Premium and WAF, App Gateway for Containers, Bastion, a CI runner, a private AKS API and Managed Grafana. A free-trial subscription has 4 vCPUs and a small credit. The plan is kept as pages 2 and 3 of [`architecture.drawio`](docs/architecture/architecture.drawio), and [Roadmap and status](docs/roadmap.md) records what was done and what was not.

## 6. Results so far

All measured on 30/11/2026 against the real subscription, one run each, with the saved output in [`docs/evidence/tests`](docs/evidence/tests/README.md). Details and caveats are in [Testing](docs/testing.md).

| Check | Result |
|---|---|
| Tests recorded | 89: 88 pass, 1 stalled (T2, the app's browser tests in the harness; 7 of 7 pass when run directly) |
| Third build | `envs/dev` 105 resources and `envs/platform` 4, no errors. Gateway + firewall + NAT gateway fit the free trial's 3 public IPs because the cluster was built behind the firewall from the start |
| The app's own test suite | 377 tests pass against throwaway PostgreSQL, MySQL and MariaDB containers |
| Private endpoints | Three approved. With the AKS subnet removed from the firewalls, the app still read secrets, wrote and read a blob, and pulled a fresh image |
| Nightly audit | Passes on a consistent database and fails on a planted orphan |
| Node reboot | Node, pods, Argo CD and the site recovered by themselves in 285 s |
| MySQL and PostgreSQL stopped | The site stayed up (2/5 and 4/5 databases). Full recovery in 298 s and 279 s, with no pod restarts |
| MariaDB VM restarted | MariaDB started by itself, data intact, in 44 s |
| Full restore | A VM booted from a restored recovery point has the backed-up data and not what was written after it |
| Load | About 33 pages a second, bound by the node's CPU (not PHP workers). Zero errors up to 60 users with connection reuse |
| Teardown | `envs/platform` (4), `envs/dev` (105) and `bootstrap` (10) destroyed, then the Azure Backup resource group. Only `NetworkWatcherRG` is left |

Not verified: a private AKS API, a full Terraform plan in CI, alert e-mail delivery, what Defender reports, redundancy, and the k6 journeys. The full list, with reasons, is in [Testing](docs/testing.md#5-what-was-not-tested).

## 7. What I learned

- **`terraform validate` passing means little.** `count` and `for_each` that depend on values unknown until apply only fail at plan time. A real read-only plan caught four modules built that way.
- **Check the subscription's limits before designing.** A free trial refuses Front Door, allows 3 public IPs per region, and a deallocated VM still counts against the vCPU quota. Each one changed a design.
- **A test can pass without measuring anything.** `$null -lt 2` is true in PowerShell, and a string match on "Completed" matched "CompletedWithWarnings". Both were caught by reading what the test actually ran.
- **A real browser finds what `curl` cannot.** Every `curl` test passed while a browser got a 403 from the WAF on Laravel's session cookie.
- **Measure before blaming.** Throughput stopped at 33 pages a second. The PHP pool looked guilty, but 8 and 16 workers made no difference; the node's CPU was the limit.
- **A restore test is the only proof of a backup.** The first restore test failed for reasons that had nothing to do with the backup, and the fixed one found that the first recovery point held an empty database.
- **Node memory is reserved by requests, not used.** The cluster was 98% reserved while using little; lowering Argo CD's requests made room.
- **A service can leave resources Terraform does not know about.** Azure Backup keeps its snapshots in a resource group of its own, and a restore leaves an open access grant that blocks deleting it.
- **Say what was not run.** The restore drill, the k6 journeys and the two-replica manifests are labelled by what was verified, not by what was written.

## 8. Related resources

- [Docs index](docs/README.md): the articles in the order to read them
- [Animal-Shelter-Workshop](https://github.com/tttaufiqqq/Animal-Shelter-Workshop): the application this infrastructure hosts
- [argocd-azure-ws2](https://github.com/tttaufiqqq/argocd-azure-ws2): the manifests Argo CD deploys
- [Azure Kubernetes Service documentation](https://learn.microsoft.com/en-us/azure/aks/)
- [Application Gateway WAF documentation](https://learn.microsoft.com/en-us/azure/web-application-firewall/ag/ag-overview)
- [Azure Backup for VMs documentation](https://learn.microsoft.com/en-us/azure/backup/backup-azure-vms-introduction)
- No license file has been added yet. This is coursework for a university workshop.
