# Roadmap and status

<!-- docs-nav:start -->
**[← Previous: Deploy, redeploy and destroy](deploy.md) | [Docs index](README.md) | [Next: Implementation log →](implementation-log.md)**
<!-- docs-nav:end -->

This article lists the original build phases and records what happened to each. The plan was written for a full production-style landing zone. The first build (27/11/2026) was on a free-trial subscription (4 vCPU quota, $133 credit), so some phases were done in a smaller form and some were not built.

> [!NOTE]
> The layers added after the first build (edge, monitoring, backup, firewall, hardening, CI) were deployed and tested on 30/11/2026. The tests, what they found and what was not tested are in [Testing](testing.md).

## 1. Status by phase

| Phase | Planned | What was done | Status |
|---|---|---|---|
| 0. Prep | Quota and SKU checks, tools, naming | Quota and SKU checks in five regions; Malaysia West chosen; tools split between PowerShell and WSL | Done |
| 1. Foundation | Remote state, resource groups, GitHub OIDC, plan on pull request | Remote state with versioning and Entra ID auth; one resource group per layer. **Built and tested:** an OIDC identity for GitHub Actions (`bootstrap/ci.tf`), a workflow that checks every root and shows a state-only plan on pull requests, and a manual image-build workflow (`.github/workflows`) | Done |
| 2. Network | Hub and spoke, NSGs, peering, private DNS, Bastion, runner VM | **One VNet** with delegated subnets, NSGs on the VM and gateway subnets, a NAT gateway and private DNS zones. No hub, Bastion or runner (the 4 vCPU quota has no room for one) | Smaller form |
| 3. Shared services | ACR, Key Vault, Log Analytics, storage, Recovery Services Vault, private endpoints | ACR (Basic), Key Vault with a firewall, two storage accounts. **Built and tested:** Log Analytics with Container Insights, a Recovery Services vault, private endpoints for Key Vault, Blob Storage and the registry (Premium). Private endpoints for Key Vault, Blob Storage and the registry (Premium), tested (P1 to P5) | Partly |
| 4. Data | PostgreSQL, MySQL, MariaDB VM, schemas, the 343 tests | All three engines running; the five databases migrated and seeded; the app connects to all five. **The 343 tests were not run** | Done, tests not run |
| 5. Compute | Private AKS, node pools, Workload Identity, Key Vault CSI, Argo CD, ported manifests | AKS with **one node and a public API restricted to one IP**, Workload Identity, Key Vault CSI, Argo CD installed with Terraform (`envs/platform`), manifests in their own repo, an image built from a new Dockerfile | Done, smaller form |
| 6. Edge | App Gateway for Containers, Front Door Premium and WAF | Built and tested: a plain load balancer on plain HTTP. **Built and tested:** Application Gateway WAF_v2 with a Key Vault certificate, OWASP 3.2 in Prevention mode, a client IP allow-list and a narrow cookie exclusion found by testing (`modules/appgw`). Front Door is refused on free trials | Done |
| 7. Hardening | Firewall egress, monitoring, alerts, Defender, Policy | **Built and tested:** Azure Firewall (Standard: Basic needs a second public IP, which the free trial's limit of 3 does not allow) with an FQDN allow-list and a default route from the node subnet, alerts and a budget, Defender plans, two policy assignments (`modules/firewall`, `monitoring`, `hardening`) | Done |
| 8. Images to Blob | Storage module, Laravel Azure disk, migration from Cloudinary | Done, with a different delivery design: the app streams the photos instead of Front Door serving them | Done |
| 9. Resilience | Reconciliation job, restore drill, destroy and rebuild | **Built and tested:** daily VM backup, `scripts/mariadb-dump.sh`, and the [restore drill](restore-drill.md). A destroy and a rebuild were both done. The dump and its restore, and an Azure Backup restore to disks, were tested; a whole-VM restore is blocked by the vCPU quota. **No reconciliation job** | Partly |
| 10. Portfolio | README, diagrams, ADRs, runbooks, evidence | README and docs rewritten, an as-deployed diagram, explainers, [ten ADRs](adr/README.md), and [screenshots](evidence/README.md) | Done |

## 2. Why the plan changed

| Constraint | Effect |
|---|---|
| 4 vCPUs per region on the free trial | AKS (2) plus the MariaDB VM (2) uses all of it, so no runner VM, no second node, no replicas |
| $133 of credit, expiring 02/12/2026 | Firewall, Front Door, Application Gateway, Bastion, Defender and Grafana were left out |
| Older B-series VM sizes not offered in Malaysia West | `Standard_B2als_v2` for both the node and the VM |

## 3. What is left

Everything the plan asked for is built and tested except what the subscription cannot hold. In rough order of value:

1. **A trusted certificate.** The gateway's certificate is self-issued. A trusted one needs a domain of your own.
2. **A private AKS API and a full (refreshed) Terraform plan in CI.** Both need a runner inside the network. The 4 vCPU quota has no room for one, and a deallocated VM still counts against it.
3. **More capacity and a second replica.** The single 2 vCPU node is the limit (about 33 pages a second, CPU-bound), and the quota allows no second node. Recovery from failures was tested; redundancy was not.
4. **Alert e-mails to a real address**, and a review of what Defender for Cloud reports.
5. **Turn off the app's nightly `db:backup`** in the scheduler pod, which fails every night because the image has no dump tools. It is an app change; the audit CronJob already does the part that mattered.

## 4. Why this order

- **Data before compute.** Finding a procedure that does not port is cheap early and expensive late.
- **Cheap parts before expensive parts.** The firewall, edge and monitoring bill by the hour, so they come last.
- **Secrets without passwords first.** Workload Identity was set up before the app, so no credential was ever copied into a manifest.

<!-- docs-nav:start -->
**[← Previous: Deploy, redeploy and destroy](deploy.md) | [Docs index](README.md) | [Next: Implementation log →](implementation-log.md)**
<!-- docs-nav:end -->
