# Azure Platform: Laravel WS2 Shelter System (Terraform, AKS, Argo CD)

This is a learning project. It moves a working homelab app, a Laravel 12 animal shelter system, onto Azure with Terraform, a private-networked AKS cluster and GitOps through Argo CD. It was built in the Malaysia West region on a free-trial subscription ($133 credit, 4 vCPU quota), so the original, larger plan was cut down. You can deploy it, test it and delete it at any time.

> [!NOTE]
> This is a personal learning implementation. It is not official Microsoft guidance.

> [!IMPORTANT]
> **Status:** the environment was built three times (27 and 30 November 2026) and **destroyed every time** (every Terraform state is empty, and the subscription holds only Azure's own `NetworkWatcherRG`). The third build added private endpoints, a Premium registry and a nightly audit CronJob, and fit gateway + firewall + NAT gateway into the free trial's 3 public IPs. **89 tests were recorded: 88 pass, 1 (T2, the app's browser tests) stalled in the harness** though it passed 7 of 7 when run directly, with the evidence saved ([Testing](docs/testing.md), [`docs/evidence`](docs/evidence/README.md)). The docs describe what was built and how to rebuild it ([Deploy](docs/deploy.md)); the commands for the manual recoveries are in [Manual steps](docs/manual-steps.md).

<img src="docs/architecture/architecture.png" alt="Azure architecture as deployed in Malaysia West: an Application Gateway with a WAF in front of one AKS node running nginx and php-fpm, a firewall on the way out, Argo CD, PostgreSQL and MySQL Flexible Servers and a MariaDB VM in private subnets, Key Vault, Container Registry and private Blob Storage reached with managed identities, Log Analytics, backup and a CI identity" style="border: 1px solid #d0d7de; border-radius: 6px;">
*As deployed and tested on 30 November 2026: HTTPS and a WAF in front, one AKS node, a firewall for outbound traffic, three database engines holding Laravel's five connections, photos in private Blob Storage, monitoring, backup and CI. Source: the first page of [`docs/architecture/architecture.drawio`](docs/architecture/architecture.drawio); its other two pages hold the original, larger plan.*

## Summary

- **Starting point:** the app ran on a homelab (k3s, Argo CD, Vault, Tailscale) with five databases on three engines: PostgreSQL, MySQL and MariaDB.
- **What is built:** the same app on Azure. Every resource is defined in Terraform. Argo CD deploys the app from Git. Pods read secrets from Key Vault and photos from Blob Storage with Workload Identity, so no password or key is stored in the cluster or in Git.
- **Verified:** the app connects to all five databases, the databases were migrated and seeded, photos are written, served and uploaded through the app, and Argo CD reports `Synced` and `Healthy`. Details in [Verified](#5-verified-and-not-verified).
- **Public address:** a free Azure name, `http://ws2-shelter-gi5l.malaysiawest.cloudapp.azure.com`, over plain HTTP. It answers only to the owner's IP address.
- **Not built:** Front Door and WAF, TLS, Azure Firewall, Bastion, a CI runner, private endpoints, monitoring, and backups beyond the database defaults. See [Limitations](#6-limitations).

## 1. The three repositories

| Repository | What it holds |
|---|---|
| **This repo** (`ws2-azure-infra`) | Terraform for the Azure infrastructure, the Dockerfile for the app image, the Argo CD Helm values, and these docs |
| [**Animal-Shelter-Workshop**](https://github.com/tttaufiqqq/Animal-Shelter-Workshop) | The Laravel application itself (source, migrations, tests) |
| [**argocd-azure-ws2**](https://github.com/tttaufiqqq/argocd-azure-ws2) | The Kubernetes manifests that Argo CD deploys: the source of truth for what runs in the cluster |

The original homelab version of the infrastructure is archived in [`ws2-infra-homelab`](https://github.com/tttaufiqqq/ws2-infra-homelab).

How they fit together:

```
Animal-Shelter-Workshop  --(Dockerfile in app-build/, built in WSL)-->  Azure Container Registry
ws2-azure-infra          --(terraform apply)------------------------>  Azure: network, databases, AKS, Key Vault, storage
argocd-azure-ws2         --(Argo CD pulls from Git)------------------>  AKS: the running app
```

The infrastructure repo changes the platform. The app repo changes the code. The manifests repo changes what runs, usually only an image tag.

## 2. What is deployed

| Resource | Module | Notes |
|---|---|---|
| State storage account | `bootstrap/` | Created once with local state; versioned, 7-day soft delete |
| One VNet `10.20.0.0/16`, four subnets, NSG, NAT gateway, private DNS zones | `modules/network` | No public IPs on workloads or databases |
| PostgreSQL Flexible Server 16 | `modules/postgres` | `users`; delegated subnet, no public endpoint |
| MySQL Flexible Server 8.0.21 | `modules/mysql` | `shelter`, `animals`, `reporting`; `for_each` over databases; TLS required |
| MariaDB 10.11 on a VM | `modules/mariadb-vm` | `booking`, with its stored procedures and triggers; no public IP |
| Container Registry (Basic) | `modules/acr` | AKS pulls with its own identity; admin user off |
| Key Vault (RBAC) | `modules/keyvault` | Database passwords and the Laravel app key; firewall: your IP and the AKS subnet |
| AKS, one `Standard_B2als_v2` node | `modules/aks` | Free tier, Azure CNI Overlay, OIDC issuer, Workload Identity, Key Vault CSI driver |
| Managed identity with a federated credential | `modules/workload-identity` | What the app pod becomes; read-only on Key Vault |
| Blob Storage for photos | `modules/storage-images` | Private, no account keys, versioning, firewall: AKS subnet and your IP |
| Argo CD, its `Application`, the app namespace and a public load balancer | `envs/platform` | Installed with Terraform and Helm (chart 10.20.0, values in `argocd/values.yaml`, trimmed to fit one small node). The load balancer is locked to your IP |
| The app image | `app-build/` | One Dockerfile, two images: php-fpm and nginx |

Region `malaysiawest`, region code `myw`, names `<type>-ws2-dev-myw-<role>`. The full explanation is in [Architecture](docs/architecture.md).

## 3. Repository layout

```
bootstrap/        remote state storage (applied once, local state)
modules/          network, postgres, mysql, mariadb-vm, acr, aks, keyvault, workload-identity, storage-images
envs/dev/         the Azure layer: wires the modules together
envs/platform/    the cluster layer: Argo CD, the Application, the public address
app-build/        Dockerfile, nginx and php-fpm config, entrypoint for the app image
argocd/           Helm values for Argo CD
scripts/          small health checks (MariaDB, in-cluster network test)
docs/             architecture, deploy, cost and teardown, log, troubleshooting, explainers/
```

## 4. Deploy

The short version. The full steps, with every command, are in [Deploy, redeploy and destroy](docs/deploy.md).

1. **Windows PowerShell** (`az`, `terraform`): sign in, create the state storage with `bootstrap/`, then `terraform plan` and `apply` in `envs/dev`.
2. **WSL** (`docker`): build and push the app image to the registry.
3. **PowerShell**: `terraform apply` in `envs/platform`. It installs Argo CD, creates the `Application` that points at [`argocd-azure-ws2`](https://github.com/tttaufiqqq/argocd-azure-ws2), and creates the public address. Argo CD then deploys the app.
4. Run the one-off database job from that repo to migrate and seed the five databases.
5. Open `terraform output public_url` from the allowed IP, or use `kubectl port-forward`.

> [!WARNING]
> The environment bills hourly while it runs, at roughly $7 a day (an estimate; see [Cost and teardown](docs/cost-and-teardown.md)). Destroy it when you finish.

## 5. Verified, and not verified

Checked on 27 November 2026 against the running environment:

- All five database connections work from the app pod, including TLS to MySQL (`db:check-connections`: 5/5).
- The databases were migrated and seeded with `db:fresh-all --seed`: 100 animals, 600 bookings, 49 adoptions and their profiles.
- Secrets reach the pod from Key Vault through the CSI driver and Workload Identity.
- Photos: written by the seeder, uploaded through the app's report form, stored in the private container, and served back through the app's `/media` route.
- Argo CD syncs from Git and reports `Synced` and `Healthy`, and Terraform owns its install.
- The public address resolves, serves the app and the photos over HTTP, and the load balancer's firewall rule admits only the owner's IP (checked in the network security group).

**Not verified:**

- The app's automated test suite (343 tests). It needs real copies of all five databases and has not been run against Azure.
- Backup and restore, and any failure or failover behaviour.
- A full `terraform destroy` followed by `apply`.

## 6. Limitations

- **One node, one replica, one region.** No high availability.
- **The public address is plain HTTP and locked to one IP.** There is no TLS or custom domain, so it is not suitable for anything sensitive or for real users. `APP_ENV` is `staging` because the app forces `https://` URLs in production.
- **MariaDB is self-managed** on a VM: no managed MariaDB exists on Azure, and no Azure Backup is configured for it. Both Flexible Servers keep the default 7-day backups.
- **No cross-database integrity from the engine.** Foreign keys cannot cross connections, so the app enforces the rules in code (see the app repo's docs). The reconciliation job in the original plan was not built.
- **MySQL is 8.0.21**, the version Azure offers here, not the 9.x used locally.
- **Seed accounts use a trivial password.** Fine behind a port-forward; do not expose the app publicly with them.
- **No monitoring.** `kubectl logs` only; Azure Monitor, Prometheus and Grafana are not enabled.
- **ToyyibPay (payments) is not configured.** Its key and category are not in Key Vault yet.

## 7. Cost and teardown

- **Estimated** at about $7 a day for the running environment: the AKS node, the MariaDB VM, two Flexible Servers, the NAT gateway and small storage. This is an estimate, not a measurement; Azure's cost data lags by up to a day.
- **The credit expires on 2 December 2026.** Services pause when it runs out.
- To tear down: `terraform destroy` in `envs/dev`, then in `bootstrap/`. The exact commands and checks are in [Cost and teardown](docs/cost-and-teardown.md#4-teardown).

## 8. Differences from the homelab

| Homelab | Azure (as built) | Reason |
|---|---|---|
| Proxmox containers, one database per host | PostgreSQL and MySQL Flexible Servers, MariaDB VM | Managed backups and patching; MariaDB has no managed service |
| k3s + Argo CD | AKS + Argo CD | The manifests mostly carry over |
| Vault Agent Injector | Key Vault CSI driver + Workload Identity | No secrets or tokens stored in pods |
| Tailscale mesh | One VNet, delegated subnets, private DNS | Private networking without an overlay |
| Cloudflare Tunnel | An Azure load balancer with a free `cloudapp.azure.com` name, locked to one IP | Front Door and WAF were too costly for the credit |
| Docker Hub | Azure Container Registry (Basic) | AKS pulls with its identity, no password |
| Terraform state in MinIO | Azure Storage backend with Entra ID auth | State lives next to the infrastructure |
| Cloudinary | Private Blob Storage, served by the app | One less external service; no keys |

## 9. What was cut from the original plan

The first plan was a hub-and-spoke landing zone with Front Door Premium and WAF, App Gateway for Containers, Azure Firewall, Bastion, a CI runner, private endpoints, Defender and Managed Grafana. A free-trial subscription has 4 vCPUs and a small credit, so most of it was not built. It is kept as pages 2 and 3 of [`architecture.drawio`](docs/architecture/architecture.drawio), and [Roadmap](docs/roadmap.md) records what was done and what was not.

## 10. Documentation

| Document | What it covers |
|---|---|
| [Architecture](docs/architecture.md) | The resources, traffic flow, security and design decisions |
| [Deploy, redeploy and destroy](docs/deploy.md) | Every command, in order |
| [Roadmap](docs/roadmap.md) | The original phases and their status |
| [Implementation log](docs/implementation-log.md) | The timeline, and every problem hit with its fix |
| [Troubleshooting](docs/troubleshooting.md) | Symptom-to-fix reference |
| [Cost and teardown](docs/cost-and-teardown.md) | What drives the cost, and how to tear it down |
| [Explainers](docs/explainers/README.md) | Short write-ups of questions that came up while building |

## 11. License

No license file has been added yet. This is coursework for a university workshop.
