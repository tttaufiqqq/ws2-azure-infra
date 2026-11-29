# Architecture

This article explains what is deployed and why each piece exists. It describes the environment as built on 27 November 2026. The original, larger plan is kept on pages 2 and 3 of [`architecture/architecture.drawio`](architecture/architecture.drawio); [Roadmap](roadmap.md) records what changed.

## 1. The starting point

The app is a Laravel 12 (PHP 8.3) shelter system with Livewire and Breeze. It handles stray reports, rescues, animal and medical records, bookings, adoptions and payments. In the homelab it ran on k3s with Argo CD, and its data is split across five databases on three engines:

| Connection | Engine | Notes |
|---|---|---|
| `users` | PostgreSQL | |
| `reporting` | MariaDB in the homelab, MySQL on Azure | The app's `mariadb` driver also works against MySQL |
| `booking` | MariaDB | Stored procedures and triggers |
| `shelter` | MySQL | |
| `animals` | MySQL | |

No foreign key or JOIN can cross a connection, so cross-database rules live in application code. That stays true on Azure. The code is in [Animal-Shelter-Workshop](https://github.com/tttaufiqqq/Animal-Shelter-Workshop) and what runs in the cluster is described in [argocd-azure-ws2](https://github.com/tttaufiqqq/argocd-azure-ws2).

## 2. Resources

<img src="architecture/architecture.png" alt="Azure architecture as deployed in Malaysia West: one VNet, one AKS node, Argo CD, PostgreSQL and MySQL Flexible Servers and a MariaDB VM, Key Vault, Container Registry and private Blob Storage" style="border: 1px solid #d0d7de; border-radius: 6px;">
*As deployed.*

| Resource | Module | Notes |
|---|---|---|
| State storage account and container | `bootstrap/` | Local state, applied once. Versioning and 7-day soft delete. |
| VNet `10.20.0.0/16`, subnets, NSG, NAT gateway, private DNS zones | `modules/network` | Service endpoints for Key Vault and Storage on the AKS subnet |
| PostgreSQL Flexible Server 16 | `modules/postgres` | `users`; VNet-integrated, no public endpoint |
| MySQL Flexible Server 8.0.21 | `modules/mysql` | `shelter`, `animals`, `reporting`; `for_each` over database names |
| MariaDB 10.11 VM | `modules/mariadb-vm` | `booking`; Ubuntu 24.04, no public IP |
| Container Registry (Basic) | `modules/acr` | Admin user off; AKS has `AcrPull` |
| Key Vault (RBAC) | `modules/keyvault` | Database passwords, `laravel-app-key` |
| AKS, one `Standard_B2als_v2` node | `modules/aks` | Free tier, Azure CNI Overlay, OIDC issuer, Workload Identity, Key Vault CSI |
| Managed identity + federated credential | `modules/workload-identity` | For service account `shelter/shelter-app` |
| Blob Storage for photos | `modules/storage-images` | Private container `shelter-images`, no account keys |
| Argo CD, its `Application`, the app namespace, a public Service | `envs/platform` | A second Terraform root that reads the cluster. Helm chart 10.20.0, values in `argocd/values.yaml`. The Service is an Azure load balancer locked to your IP |

![All resources in the portal](evidence/Screenshot%202026-11-27%20194507.png)
*The 21 resources of the environment in Resource Manager. Account details are blurred.*

![AKS node scale set](evidence/Screenshot%202026-11-27%20194522.png)
*The node's scale set: `Standard_B2als_v2`, 2 vCPUs and 4 GiB of memory, in the managed resource group `MC_...`. The subscription ID is blurred.*


### Network

| Subnet | Range | Holds |
|---|---|---|
| `snet-aks` | `10.20.0.0/22` | The AKS node |
| `snet-postgres` | `10.20.4.0/27` | PostgreSQL (delegated) |
| `snet-mysql` | `10.20.4.32/27` | MySQL (delegated) |
| `snet-vm` | `10.20.5.0/27` | The MariaDB VM (`10.20.5.4`) |

Pods use a separate overlay range (`10.244.0.0/16`) and services `10.96.0.0/16`. Delegated subnets hand a subnet to a managed service: the server gets a private address inside it and has no public endpoint. Two private DNS zones (`ws2.private.postgres...` and `ws2.private.mysql...`) make the server names resolve to those private addresses inside the VNet.

## 3. Traffic flow

1. A browser on an allowed IP opens `http://ws2-shelter-gi5l.malaysiawest.cloudapp.azure.com`. The name points at an Azure load balancer with a public IP; its firewall rule admits only the listed IPs. The load balancer forwards port 80 to the nginx container in the `shelter` pod (`kubectl port-forward` also works).
2. nginx serves static files and forwards PHP requests to php-fpm over `localhost:9000`. `/up` is the health check; `/media/...` streams photos.
3. Laravel opens its five connections to the three database servers over private addresses: PostgreSQL on 5432, MySQL on 3306 (TLS, verified against the system CA bundle), MariaDB on 3306.
4. Passwords and the app key are read from Key Vault by the CSI driver, which copies them into a Kubernetes Secret that the pod reads as environment variables.
5. Photos are written and read in Blob Storage by the pod, authenticated with Workload Identity. The app streams each image to the browser; the browser never contacts storage.
6. A second pod runs Laravel's scheduler (database status every minute, dashboard statistics every five).

Delivery takes a separate path: you push the image to the registry from WSL, Argo CD pulls the manifests from GitHub, and AKS pulls the image with its own identity.

![Load balancer backend pools](evidence/Screenshot%202026-11-27%20194600.png)
*The backend pools of the cluster's `kubernetes` load balancer: an outbound pool and the `kubernetes` pool, each holding the single node (10.20.0.4).*


## 4. Security

What the design does:

- **No public endpoint on any database.** PostgreSQL and MySQL are VNet-integrated; the MariaDB VM has no public IP and an NSG that admits port 3306 only from the AKS subnet. Admin access to the VM is `az vm run-command`, not SSH.
- **No stored cloud credentials.** The pod becomes a managed identity through Workload Identity: the cluster signs a token for the service account, Entra ID checks it against the federated credential, and the pod receives an Azure token. The same identity reads Key Vault and Blob Storage.
- **Least privilege.** The identity is `Key Vault Secrets User` (read only) on the vault and `Storage Blob Data Contributor` on one container.
- **Photos account:** shared keys disabled, no anonymous access, firewall default Deny with only the AKS subnet and one IP allowed, versioning and soft delete.
- **Key Vault:** RBAC mode, firewall default Deny with the AKS subnet and one IP allowed.
- **TLS to the managed databases.** The app is given a CA bundle path for the MySQL connections.
- **AKS API server** is public but restricted to one IP address.
- **The public address** is plain HTTP. The network security group rule Azure creates allows only the listed IPs (checked: a single allow rule from `admin_ip`), so the seeded accounts are not exposed to the internet. The IP list lives in Terraform, not in the public manifests repo.
- **Public repositories hold no secrets.** The manifests repo contains names and identifiers only.

What it does not do: no network policy or pod security enforcement beyond non-root containers with dropped capabilities, no Azure Policy, no Defender, no WAF, no TLS in front of the app, and no private AKS API. The seeded user accounts use a trivial password.

![Node network rules](evidence/Screenshot%202026-11-27%20194539.png)
*Network settings of the node scale set: the cluster's network security group with the three default inbound rules (allow virtual network, allow load balancer, deny everything else).*

![Key Vault firewall and secrets](evidence/Screenshot%202026-11-27%20202855.png)
*The Key Vault network rules (the admin address and the AKS subnet) and the four secrets, listed from WSL. The address and subscription ID are blurred.*


## 5. Monitoring

None beyond `kubectl logs` and the Azure Portal. Azure Monitor, Managed Prometheus, Managed Grafana and Log Analytics were not enabled.

## 6. Design decisions

| Decision | Reason |
|---|---|
| One VNet instead of hub and spoke | Firewall, Bastion and a runner VM cost more than the credit allows, and the 4 vCPU quota leaves no room for a runner |
| One MySQL server for three databases | Cuts cost. The module uses `for_each`, so each database can become its own server later |
| MariaDB on a VM for `booking` | Azure has no managed MariaDB, and the booking procedures and triggers need it |
| One AKS node, one replica each | The 4 vCPU quota: AKS (2) plus the MariaDB VM (2) |
| `Standard_B2als_v2` for both | The size that is available in Malaysia West; older B-series sizes are not offered there |
| Public AKS API restricted to one IP | A private cluster needs a runner VM inside the network, which the quota does not allow |
| Key Vault CSI + Workload Identity | The pod authenticates with Azure identity; no password or token is stored |
| Argo CD from a separate public repo | GitOps: Git is the source of truth. The repo is public, so it holds no secrets |
| Argo CD and the public Service in Terraform (`envs/platform`) | One `apply` rebuilds the cluster layer, and values that must not be public (your IP) stay out of Git |
| A plain load balancer instead of Front Door | Front Door and WAF cost too much for the credit. The trade-off is no TLS and no WAF, so the address is locked to one IP |
| Argo CD trimmed (no Dex, notifications, ApplicationSet) | The node has about 1.3 GiB of free memory |
| Separate storage account for photos | Different firewall, key and lifecycle needs from the Terraform state account. See [explainer 12](explainers/12-photos-in-blob-storage.md) |
| The app streams photos | Keeps the storage account private and keyless. A public container or signed links would be simpler but weaker |
| MySQL TLS handled in the app | The server keeps `require_secure_transport` on; the app passes a CA path |
| One Dockerfile, two images | nginx and php-fpm are separate processes with separate lifecycles. See [explainer 07](explainers/07-the-docker-image.md) |

## 7. Naming

Pattern: `<type>-<project>-<env>-<region>[-<role>]`, for example `aks-ws2-dev-myw`, `vm-ws2-dev-myw-mariadb`, `rg-ws2-dev-myw-platform`. Resources that need a globally unique name add a four-character random suffix (for example `kv-ws2-dev-myw-gi5l`). The project, environment and region code are set in one place, so a region move only changes the local values.

## Diagram sources

The diagrams are drawn from [`architecture/architecture.drawio`](architecture/architecture.drawio), which has three pages: **as deployed** (the one to keep current), and the original plan with three database servers and with five. Edit it at [app.diagrams.net](https://app.diagrams.net), export the first page as `docs/architecture/architecture.png`, and commit both files.
