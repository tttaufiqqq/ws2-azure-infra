# Architecture

<!-- docs-nav:start -->
**[← Docs index](README.md) | [Next: Docker images →](docker.md)**
<!-- docs-nav:end -->

This article explains what is deployed and why each piece exists. It describes the environment as built, tested and destroyed on 30/11/2026. The first build on 27/11 was smaller: a plain HTTP load balancer, no firewall, monitoring or backup ([Implementation log](implementation-log.md#6-the-second-build-the-added-layers-deployed-and-tested-30112026)). The original, larger plan is kept on pages 2 and 3 of [`architecture/architecture.drawio`](architecture/architecture.drawio); [Roadmap](roadmap.md) records what changed.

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

<img src="architecture/architecture.png" alt="Azure architecture as deployed in Malaysia West: an Application Gateway with a WAF in front of one AKS node, a firewall for outbound traffic, Argo CD, PostgreSQL and MySQL Flexible Servers and a MariaDB VM, Key Vault, Container Registry, private Blob Storage, Log Analytics, backup and a CI identity" style="border: 1px solid #d0d7de; border-radius: 6px;">
*As deployed and tested. The numbered circles are explained in the box on the right of the diagram.*

| Resource | Module | Notes |
|---|---|---|
| State storage account and container | `bootstrap/` | Local state, applied once. Versioning and 7-day soft delete. |
| VNet `10.20.0.0/16`, subnets, NSGs, NAT gateway, private DNS zones | `modules/network` | Service endpoints for Key Vault and Storage on the AKS subnet (unused when private endpoints are on). The gateway, the firewall and the NAT gateway are the 3 public IPs a free trial allows |
| PostgreSQL Flexible Server 16 | `modules/postgres` | `users`; VNet-integrated, no public endpoint |
| MySQL Flexible Server 8.0.21 | `modules/mysql` | `shelter`, `animals`, `reporting`; `for_each` over database names |
| MariaDB 10.11 VM | `modules/mariadb-vm` | `booking`; Ubuntu 24.04, no public IP |
| Container Registry (Premium) | `modules/acr` | Admin user off; AKS has `AcrPull`. Premium is needed for a private endpoint and a firewall (Basic otherwise) |
| Key Vault (RBAC) | `modules/keyvault` | Database passwords, `laravel-app-key` |
| AKS, one `Standard_B2als_v2` node | `modules/aks` | Free tier, Azure CNI Overlay, OIDC issuer, Workload Identity, Key Vault CSI |
| Managed identity + federated credential | `modules/workload-identity` | For service account `shelter/shelter-app` |
| Blob Storage for photos | `modules/storage-images` | Private container `shelter-images`, no account keys |
| Argo CD, its `Application`, the app namespace, an internal Service | `envs/platform` | A second Terraform root that reads the cluster. Helm chart 10.20.0, values in `argocd/values.yaml`. The Service is an internal load balancer with the fixed IP `10.20.0.100`, which the gateway sends traffic to |
| Application Gateway WAF_v2, its WAF policy, public IP and certificate | `modules/appgw` | The public entry point: HTTPS, OWASP 3.2 in Prevention mode, a client IP allow-list, and a narrow cookie exclusion found by testing. The certificate is issued by Key Vault itself (self-issued, so browsers warn) |
| Azure Firewall (Standard), policy, route table | `modules/firewall` | Every outbound connection from the nodes leaves through it and is allowed only if its name is listed |
| Log Analytics, Container Insights rule, alerts, budget | `modules/monitoring` | Logs from the cluster, the gateway, the firewall and Key Vault; four alert rules and a budget (mailing one address) |
| Recovery Services vault, daily VM backup | `modules/backup` | Protects the MariaDB VM, 7 days |
| Private endpoints and private DNS zones for Key Vault, Blob Storage and the registry | `modules/private-endpoints` | In `snet-pe`; the services' own firewalls then admit only the admin's IP ([ADR 0011](adr/0011-private-endpoints-for-key-vault-storage-and-registry.md)) |
| Defender for Cloud plans, Azure Policy | `modules/hardening` | Defender for Containers, Key Vault and Servers; policy for allowed locations and storage network rules |
| Managed identity and federated credentials for GitHub Actions | `bootstrap/ci.tf` | Reader on the subscription, write access to the state, `AcrPush` on the registry; it cannot create or change anything |

![All resources in the portal](evidence/20-all-resources-in-the-portal.png)
*The first build: its 21 resources in Resource Manager. Account details are blurred. The final environment had 46 (see [the final-state record](evidence/final-state-2026-11-30.txt)).*

![AKS node scale set](evidence/21-aks-node-scale-set.png)
*The node's scale set: `Standard_B2als_v2`, 2 vCPUs and 4 GiB of memory, in the managed resource group `MC_...`. The subscription ID is blurred.*


### Network

| Subnet | Range | Holds |
|---|---|---|
| `snet-aks` | `10.20.0.0/22` | The AKS node, and the internal load balancer `10.20.0.100` |
| `snet-postgres` | `10.20.4.0/27` | PostgreSQL (delegated) |
| `snet-mysql` | `10.20.4.32/27` | MySQL (delegated) |
| `snet-vm` | `10.20.5.0/27` | The MariaDB VM (`10.20.5.4`) |
| `snet-appgw` | `10.20.6.0/24` | The Application Gateway (a subnet of its own; the NSG must allow `GatewayManager` on 65200 to 65535) |
| `AzureFirewallSubnet` | `10.20.7.0/26` | Azure Firewall (the name is required by Azure) |
| `snet-pe` | `10.20.5.32/27` | Private endpoints: Key Vault `.36`, registry `.37`, Blob Storage `.39` |

Pods use a separate overlay range (`10.244.0.0/16`) and services `10.96.0.0/16`. Delegated subnets hand a subnet to a managed service: the server gets a private address inside it and has no public endpoint. Two private DNS zones (`ws2.private.postgres...` and `ws2.private.mysql...`) make the server names resolve to those private addresses inside the VNet.

## 3. Traffic flow

1. A browser opens `https://ws2-shelter-<suffix>.malaysiawest.cloudapp.azure.com`. The name points at the Application Gateway's public IP. The gateway ends TLS (1.2 or newer, with a certificate it reads from Key Vault), the WAF inspects the request, and only the allowed client IPs get through. Port 80 is redirected to 443. The gateway forwards the request over plain HTTP to the internal load balancer `10.20.0.100`, which sends it to the nginx container in the `shelter` pod (`kubectl port-forward` also works).
2. nginx serves static files and forwards PHP requests to php-fpm over `localhost:9000`. `/up` is the health check; `/media/...` streams photos.
3. Laravel opens its five connections to the three database servers over private addresses: PostgreSQL on 5432, MySQL on 3306 (TLS, verified against the system CA bundle), MariaDB on 3306.
4. Passwords and the app key are read from Key Vault by the CSI driver (over the Key Vault private endpoint), which copies them into a Kubernetes Secret that the pod reads as environment variables.
5. Photos are written and read in Blob Storage by the pod, authenticated with Workload Identity. The app streams each image to the browser; the browser never contacts storage.
6. A second pod runs Laravel's scheduler (database status every minute, dashboard statistics every five). A nightly CronJob runs `db:audit-orphans`, which checks the references between the five databases.

Delivery takes a separate path: you push the image to the registry from WSL, Argo CD pulls the manifests from GitHub, and AKS pulls the image with its own identity. All of that outbound traffic from the nodes goes through the firewall.

![Load balancer backend pools](evidence/23-load-balancer-backend-pools.png)
*The first build: the backend pools of the cluster's `kubernetes` load balancer, which then served the public address directly.*


## 4. Security

What the design does:

- **No public endpoint on any database.** PostgreSQL and MySQL are VNet-integrated; the MariaDB VM has no public IP and an NSG that admits port 3306 only from the AKS subnet. Admin access to the VM is `az vm run-command`, not SSH.
- **No stored cloud credentials.** The pod becomes a managed identity through Workload Identity: the cluster signs a token for the service account, Entra ID checks it against the federated credential, and the pod receives an Azure token. The same identity reads Key Vault and Blob Storage.
- **Least privilege.** The identity is `Key Vault Secrets User` (read only) on the vault and `Storage Blob Data Contributor` on one container.
- **Photos account:** shared keys disabled, no anonymous access, firewall default Deny with only one IP allowed (the cluster uses the private endpoint), versioning and soft delete.
- **Key Vault:** RBAC mode, firewall default Deny with only one IP allowed (the cluster uses the private endpoint).
- **Registry:** Premium, firewall default Deny with only one IP allowed; the cluster pulls over its private endpoint.
- **TLS to the managed databases.** The app is given a CA bundle path for the MySQL connections.
- **AKS API server** is public but restricted to your IP and, once the firewall is on, the firewall's public IP (the nodes reach the API server from it).
- **Outbound traffic** from the nodes goes through Azure Firewall and is allowed only to named destinations: AKS, the registry, Microsoft Container Registry, `quay.io`, ECR Public, GitHub and the payment sandbox.
- **WAF.** OWASP 3.2 in Prevention mode in front of the app, with one narrow exclusion: rule 942450 on the two Laravel cookies, which it mistook for SQL hex encoding.
- **Policy and Defender.** Azure Policy limits the project's resource groups to Malaysia West and audits storage network rules; Defender is on for Containers, Key Vault and Servers.
- **The public address** is HTTPS through the gateway, and the WAF lets through only the listed client IPs, so the seeded accounts are not exposed to the internet. The IP list lives in Terraform, not in the public manifests repo.
- **Public repositories hold no secrets.** The manifests repo contains names and identifiers only.

What it does not do: no network policy or pod security enforcement beyond non-root containers with dropped capabilities, no private AKS API (both need a runner inside the network, which the quota does not allow), and no certificate that browsers trust (the gateway's is self-issued; a trusted one needs a domain of your own). The seeded user accounts use a trivial password.

![Node network rules](evidence/22-node-network-rules.png)
*The first build: the node's network security group with the three default inbound rules (allow virtual network, allow load balancer, deny everything else).*

![Key Vault firewall and secrets](evidence/28-key-vault-firewall-and-secrets.png)
*The Key Vault network rules (the admin address and the AKS subnet) and the four secrets, listed from WSL. The address and subscription ID are blurred.*


## 5. Monitoring

One Log Analytics workspace (capped at 1 GB a day) receives Container Insights data from the cluster, the gateway's access and WAF logs, the firewall's rule log and Key Vault audit events. Four metric alerts (node CPU and memory, gateway unhealthy, MariaDB CPU) and a monthly budget (20, 50 and 80 per cent, and a forecast) mail one address. Container Insights is the expensive part in memory: it reserves about 860 Mi of the node's 2.78 Gi, which is why Argo CD's requests were lowered ([Testing](testing.md), finding 3). Managed Prometheus and Grafana were not enabled. Tests M1 to M7 check each part.

## 6. Design decisions

| Decision | Reason |
|---|---|
| One VNet instead of hub and spoke | A hub needs Bastion and a runner VM, which the 4 vCPU quota has no room for. The firewall sits in a subnet of the same VNet |
| One MySQL server for three databases | Cuts cost. The module uses `for_each`, so each database can become its own server later |
| MariaDB on a VM for `booking` | Azure has no managed MariaDB, and the booking procedures and triggers need it |
| One AKS node, one replica each | The 4 vCPU quota: AKS (2) plus the MariaDB VM (2) |
| `Standard_B2als_v2` for both | The size that is available in Malaysia West; older B-series sizes are not offered there |
| Public AKS API restricted to one IP | A private cluster needs a runner VM inside the network, which the quota does not allow |
| Key Vault CSI + Workload Identity | The pod authenticates with Azure identity; no password or token is stored |
| Argo CD from a separate public repo | GitOps: Git is the source of truth. The repo is public, so it holds no secrets |
| Argo CD and the internal Service in Terraform (`envs/platform`) | One `apply` rebuilds the cluster layer, and values that must not be public (your IP) stay out of Git |
| Application Gateway WAF_v2 instead of Front Door | Front Door is refused on free-trial subscriptions. The gateway gives TLS and a WAF from Azure services alone, at the cost of about $11 a day and a self-issued certificate ([ADR 0007](adr/0007-application-gateway-waf_v2-for-https.md)) |
| Private endpoints and a Premium registry | The services stop being reachable on a public address that a firewall merely filters ([ADR 0011](adr/0011-private-endpoints-for-key-vault-storage-and-registry.md)) |
| The reconciliation runs as a CronJob | The audit only ran inside `db:backup`, which needs tools the image does not have ([ADR 0012](adr/0012-nightly-audit-as-a-cronjob.md)) |
| Azure Firewall Standard, not Basic | A free trial allows 3 public IPs per region and Basic needs two ([ADR 0008](adr/0008-azure-firewall-standard-for-egress.md)) |
| Argo CD trimmed (no Dex, notifications, ApplicationSet) | The node has about 1.3 GiB of free memory |
| Separate storage account for photos | Different firewall, key and lifecycle needs from the Terraform state account. See [explainer 12](explainers/12-photos-in-blob-storage.md) |
| The app streams photos | Keeps the storage account private and keyless. A public container or signed links would be simpler but weaker |
| MySQL TLS handled in the app | The server keeps `require_secure_transport` on; the app passes a CA path |
| One Dockerfile, two images | nginx and php-fpm are separate processes with separate lifecycles. See [Docker images](docker.md) |

## 7. Naming

Pattern: `<type>-<project>-<env>-<region>[-<role>]`, for example `aks-ws2-dev-myw`, `vm-ws2-dev-myw-mariadb`, `rg-ws2-dev-myw-platform`. Resources that need a globally unique name add a four-character random suffix (for example `kv-ws2-dev-myw-gi5l`). The project, environment and region code are set in one place, so a region move only changes the local values.

## Diagram sources

The diagrams are drawn from [`architecture/architecture.drawio`](architecture/architecture.drawio), which has three pages: **as deployed** (the one to keep current), and the original plan with three database servers and with five. Edit it at [app.diagrams.net](https://app.diagrams.net), export the first page as `docs/architecture/architecture.png`, and commit both files. The as-deployed page was updated on 30/11/2026 to the environment that was tested.

<!-- docs-nav:start -->
**[← Docs index](README.md) | [Next: Docker images →](docker.md)**
<!-- docs-nav:end -->
