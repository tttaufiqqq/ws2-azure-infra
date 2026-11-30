# Roadmap and status

This article lists the original build phases and records what happened to each. The plan was written for a full production-style landing zone. The first build (27 November 2026) was on a free-trial subscription (4 vCPU quota, $133 credit), so some phases were done in a smaller form and some were not built.

> [!IMPORTANT]
> After the first build, more of the plan was **written as Terraform and validated (`terraform validate`), but not applied**: the edge, monitoring, backup, firewall, hardening and CI. "Written" below means exactly that. Nothing marked *written* has been run against Azure.

## 1. Status by phase

| Phase | Planned | What was done | Status |
|---|---|---|---|
| 0. Prep | Quota and SKU checks, tools, naming | Quota and SKU checks in five regions; Malaysia West chosen; tools split between PowerShell and WSL | Done |
| 1. Foundation | Remote state, resource groups, GitHub OIDC, plan on pull request | Remote state with versioning and Entra ID auth; one resource group per layer. **Written, not run:** an OIDC identity for GitHub Actions (`bootstrap/ci.tf`), a workflow that checks every root and shows a state-only plan on pull requests, and a manual image-build workflow (`.github/workflows`) | Written, not run |
| 2. Network | Hub and spoke, NSGs, peering, private DNS, Bastion, runner VM | **One VNet** with delegated subnets, NSGs on the VM and gateway subnets, a NAT gateway and private DNS zones. No hub, Bastion or runner (the 4 vCPU quota has no room for one) | Smaller form |
| 3. Shared services | ACR, Key Vault, Log Analytics, storage, Recovery Services Vault, private endpoints | ACR (Basic), Key Vault with a firewall, two storage accounts. **Written, not run:** Log Analytics with Container Insights, a Recovery Services vault. **No private endpoints** (service endpoints and firewalls instead) | Partly, more written |
| 4. Data | PostgreSQL, MySQL, MariaDB VM, schemas, the 343 tests | All three engines running; the five databases migrated and seeded; the app connects to all five. **The 343 tests were not run** | Done, tests not run |
| 5. Compute | Private AKS, node pools, Workload Identity, Key Vault CSI, Argo CD, ported manifests | AKS with **one node and a public API restricted to one IP**, Workload Identity, Key Vault CSI, Argo CD installed with Terraform (`envs/platform`), manifests in their own repo, an image built from a new Dockerfile | Done, smaller form |
| 6. Edge | App Gateway for Containers, Front Door Premium and WAF | Built and tested: a plain load balancer on plain HTTP. **Written, not run:** Application Gateway WAF_v2 with a Key Vault certificate, OWASP 3.2 in Prevention mode and a client IP allow-list (`modules/appgw`). Front Door is refused on free trials | Written, not run |
| 7. Hardening | Firewall egress, monitoring, alerts, Defender, Policy | **Written, not run:** Azure Firewall Basic with an FQDN allow-list and a default route from the node subnet, alerts and a budget, Defender plans, two policy assignments (`modules/firewall`, `monitoring`, `hardening`) | Written, not run |
| 8. Images to Blob | Storage module, Laravel Azure disk, migration from Cloudinary | Done, with a different delivery design: the app streams the photos instead of Front Door serving them | Done |
| 9. Resilience | Reconciliation job, restore drill, destroy and rebuild | **Written, not run:** daily VM backup, `scripts/mariadb-dump.sh`, and the [restore drill](restore-drill.md). A destroy was done; a rebuild was not. **No reconciliation job** | Partly |
| 10. Portfolio | README, diagrams, ADRs, runbooks, evidence | README and docs rewritten, an as-deployed diagram, explainers, [ten ADRs](adr/README.md), and [screenshots](evidence/README.md) | Done |

## 2. Why the plan changed

| Constraint | Effect |
|---|---|
| 4 vCPUs per region on the free trial | AKS (2) plus the MariaDB VM (2) uses all of it, so no runner VM, no second node, no replicas |
| $133 of credit, expiring 2 December 2026 | Firewall, Front Door, Application Gateway, Bastion, Defender and Grafana were left out |
| Older B-series VM sizes not offered in Malaysia West | `Standard_B2als_v2` for both the node and the VM |

## 3. What is left

In rough order of value:

1. **Apply and test what was written.** The edge, firewall, monitoring, backup, hardening and CI have only been validated. Expect fixes: the firewall rules in particular come from documentation and may be missing a name.
2. **Run the app's test suite** against copies of the five databases. The tests were not run, and running them against the live databases would be destructive, so they need their own databases.
3. **The reconciliation job** that checks the cross-database rules the app enforces in code. Not written.
4. **Five database servers** instead of three, by splitting the MySQL module call. Not written.
5. **Private endpoints** for Key Vault, Storage and the registry, and a **private AKS API**. Both need a runner inside the network, which the 4 vCPU quota cannot hold while the cluster and the MariaDB VM are running.
6. **A trusted certificate.** The gateway's certificate is self-issued. A trusted one needs a domain of your own.

## 4. Why this order

- **Data before compute.** Finding a procedure that does not port is cheap early and expensive late.
- **Cheap parts before expensive parts.** The firewall, edge and monitoring bill by the hour, so they come last.
- **Secrets without passwords first.** Workload Identity was set up before the app, so no credential was ever copied into a manifest.
