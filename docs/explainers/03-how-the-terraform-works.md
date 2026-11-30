# How the Terraform works

## The question

How do the bootstrap, the modules and `envs/dev` fit together, and what does each piece do?

## Layout

```
bootstrap/        applied once, local state: creates the storage account that holds state
modules/          reusable building blocks, no environment-specific values
  network/        VNet, subnets, NSG, NAT gateway, private DNS zones
  postgres/       PostgreSQL Flexible Server  -> users
  mysql/          MySQL Flexible Server       -> shelter, animals, reporting
  mariadb-vm/     Ubuntu VM running MariaDB   -> booking
  acr/            container registry
  aks/            Kubernetes cluster
  keyvault/       secret store
envs/dev/         the one environment: wires modules together, holds the remote backend
```

A **module** is a folder of `.tf` files with inputs (`variables.tf`) and outputs (`outputs.tf`). `envs/dev/main.tf` calls each one with `module "x" { source = "../../modules/x" ... }` and passes one module's outputs into another's inputs. That is how the dependency order is decided: Terraform builds a graph from those references.

## Step 1: bootstrap (chicken and egg)

Terraform needs somewhere to store its state, but that place is itself infrastructure. `bootstrap/` solves it by creating the storage account **using local state once**. It enables blob versioning and 7-day soft delete so a damaged state file can be recovered, and gives you the `Storage Blob Data Contributor` role so the backend can use Entra ID login instead of an account key. Destroy it last.

![State container in the portal](../evidence/09-state-container-in-the-portal.png)
*The `tfstate` container in the portal, holding `dev.terraform.tfstate`.*


## Step 2: the network

One VNet, `10.20.0.0/16`:

| Subnet | Range | Why |
|---|---|---|
| `snet-aks` | `10.20.0.0/22` | AKS nodes |
| `snet-postgres` | `10.20.4.0/27` | Delegated to PostgreSQL Flexible Server |
| `snet-mysql` | `10.20.4.32/27` | Delegated to MySQL Flexible Server |
| `snet-vm` | `10.20.5.0/27` | MariaDB VM |

- **Delegation** hands a subnet to a managed service. The server gets a private IP inside it, so there is no public endpoint at all. Each engine needs its own delegated subnet.
- **Private DNS zones** (`ws2.private.postgres...`, `ws2.private.mysql...`) make the server names resolve to those private IPs, but only for things inside the VNet. The zone name must end in the engine's domain suffix.
- The **NSG on `snet-vm`** allows port 3306 only from the AKS subnet and denies all other inbound traffic.
- The **NAT gateway** gives the VM subnet outbound internet (to `apt install` MariaDB) without putting a public IP on the VM. It bills hourly; `enable_nat_gateway = false` turns it off but then the VM cannot install anything.

## Step 3: secrets

`random_password` generates three 24-character passwords at apply time. They are stored in **Key Vault** (RBAC mode, firewalled to your IP) and passed to the databases. They never appear in a file in this folder. They *do* live in Terraform state, which is why the state account is private and versioned.

Key Vault role assignments take a minute or more to take effect, and writing a secret too early returns 403. The `time_sleep` in the module waits 90 seconds, and the secrets depend on it.

## Step 4: the databases

| App connection | Engine | Where |
|---|---|---|
| `users` | PostgreSQL 16 | `psql-...` Flexible Server, Burstable B1ms |
| `shelter`, `animals`, `reporting` | MySQL 8.0.21 | one `mysql-...` Flexible Server, `for_each` over three database names |
| `booking` | MariaDB 10.11 | Ubuntu 24.04 VM |

- The MySQL module uses `for_each = toset(var.databases)`. Moving to one server per database later means calling the module three times instead.
- **MariaDB is set up in two steps so no password sits in cloud-init.** Cloud-init (`cloud-init.yaml`) only installs and starts MariaDB. Then an Azure **run-command** (`create-database.sh`) creates the `booking` database and user. The password goes in as a *protected parameter*, which Azure does not return from its API. The user is allowed from `10.20.%` only, and holds `ALL` on the `booking` database, which includes the privileges the stored procedures and triggers need.
- The VM has no public IP. To get a shell, use `az vm run-command invoke`, or reach it from a pod in AKS.

## Step 5: AKS and ACR

- One `Standard_B2als_v2` node, Free control-plane tier, Azure CNI **Overlay** (pods get addresses from `10.244.0.0/16`, not from your subnet).
- **OIDC issuer + Workload Identity** are enabled, so pods can later authenticate to Key Vault without secrets.
- The API server is public but restricted to your IP (`authorized_ip_ranges`).
- ACR is Basic. AKS gets the `AcrPull` role on it through its kubelet identity, so no registry password exists.

## Why a single remote backend with partial config

`versions.tf` declares `backend "azurerm" { use_azuread_auth = true }` and leaves the rest empty. The values come from `backend.hcl` at `terraform init -backend-config=backend.hcl`. That keeps account names out of the code, and the same code can point at a different state later.

## Known differences from the homelab, and open items

- **MySQL 8.0.21, not 9.5.** The app's README says MySQL 9.5 locally. Azure Flexible Server offers 8.0.21 here. Check that the migrations run; this is the likeliest compatibility surprise.
- **TLS is required** by both managed engines. The app's database config needs SSL settings (for example `sslmode=require` for PostgreSQL and a CA path for MySQL) or connections will be refused.
- **No ArgoCD yet.** The next layer is a second Terraform root (or a Helm step) that installs ArgoCD into the cluster, plus the app's Kubernetes manifests and a container image. The app repo has no Dockerfile; the homelab repo holds the container build.
- **Not applied.** `terraform validate` proves syntax and schema only. Expect to fix a few things on the first `plan` and `apply`, for example the run-command resource, quota on the `B2als_v2` family, and name collisions.
- **Single node, single replica.** There is no high availability anywhere.
