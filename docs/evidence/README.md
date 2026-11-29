# Evidence

This folder holds the screenshots taken while the environment was built on 27 November 2026, and a text record of its final state ([`final-state-2026-11-27.txt`](final-state-2026-11-27.txt)). The environment has since been destroyed, so these are the only record of how it looked.

Sensitive values were blurred before the screenshots were added to the docs: subscription, tenant and client IDs, the public IP of the machine that managed the environment, email addresses, a password hash and the account name. The unblurred originals are not kept here.

Each screenshot is also shown in the article it supports. The last column links to those articles.

| # | Screenshot | What it shows | Used in |
|---|---|---|---|
| 1 | [Free-trial credit](Screenshot%202026-11-27%20151359.png) | Azure portal home before the build: $133.55 of free-trial credit remaining, expiring 2 December 2026. The name in the greeting is blurred. | [cost-and-teardown](../cost-and-teardown.md) |
| 2 | [vCPU quota in five regions](Screenshot%202026-11-27%20152249.png) | `az vm list-usage` for five regions. Every region shows a limit of 4 vCPUs, with nothing used. | [01-quota-check-command](../explainers/01-quota-check-command.md) |
| 3 | [Malaysia West sizes](Screenshot%202026-11-27%20152435.png) | In Malaysia West the `Basv2` family has 4 vCPUs of quota, the PostgreSQL Burstable list includes `Standard_B1ms`, and the default AKS version is 1.36. | [02-region-and-sku-choice](../explainers/02-region-and-sku-choice.md) |
| 4 | [MySQL SKU query returning null](Screenshot%202026-11-27%20152548.png) | `az mysql flexible-server list-skus` with a query that printed `"Skus": null` for every edition. The query shape was wrong, not the region (see [implementation log 4.2](../implementation-log.md#42-a-sku-check-printed-nothing)). | [02-region-and-sku-choice](../explainers/02-region-and-sku-choice.md), [implementation-log](../implementation-log.md) |
| 5 | [Subscription check](Screenshot%202026-11-27%20154002.png) | `az account show` confirming the *Azure Subscription Free Trial*. The subscription ID is blurred. | [deploy](../deploy.md) |
| 6 | [Public IP for `admin_ip`](Screenshot%202026-11-27%20154203.png) | `curl.exe -s https://checkip.amazonaws.com` printing the address used for `admin_ip`. The address is blurred. | [deploy](../deploy.md) |
| 7 | [`terraform.tfvars`](Screenshot%202026-11-27%20161856.png) | `terraform.tfvars` open in the editor. The subscription ID, admin IP and SSH public key are blurred. | [deploy](../deploy.md) |
| 8 | [`backend.hcl`](Screenshot%202026-11-27%20162043.png) | `backend.hcl` with the state resource group, storage account, container, key and subscription ID blurred. | [deploy](../deploy.md) |
| 9 | [State container in the portal](Screenshot%202026-11-27%20162243.png) | The `tfstate` container in the portal, holding `dev.terraform.tfstate`. | [03-how-the-terraform-works](../explainers/03-how-the-terraform-works.md) |
| 10 | [`init` fails unlocking state](Screenshot%202026-11-27%20162335.png) | `terraform init` succeeding at the backend but failing to release the lock: `HTTP response was nil; connection may have been reset`. The lock ID is blurred. | [05-state-locking-and-the-stuck-lease](../explainers/05-state-locking-and-the-stuck-lease.md) |
| 11 | [`init` succeeds](Screenshot%202026-11-27%20162341.png) | `terraform init` on retry, reusing `azurerm` v4.81.0, `random` v3.9.1 and `time` v0.14.2. | [09-state-vs-working-directory](../explainers/09-state-vs-working-directory.md) |
| 12 | [Stuck lock and failed `force-unlock`](Screenshot%202026-11-27%20162517.png) | `terraform plan` failing with `state blob is already locked`, then `terraform force-unlock` failing with `blob metadata "terraformlockid" was empty`. The lock ID is blurred. | [05-state-locking-and-the-stuck-lease](../explainers/05-state-locking-and-the-stuck-lease.md) |
| 13 | [No changes, then an inline-script error](Screenshot%202026-11-27%20164822.png) | `terraform plan` reporting no changes, then an inline `az vm run-command invoke` failing with `Unterminated quoted string`. | [implementation-log](../implementation-log.md) |
| 14 | [Second apply of `plan2.tfplan`](Screenshot%202026-11-27%20164833.png) | The second apply after the reset: 3 added, 1 changed, 0 destroyed. The three database passwords were created in Key Vault. Subscription IDs are blurred. | [implementation-log](../implementation-log.md) |
| 15 | [Connection reset and stale plan](Screenshot%202026-11-27%20164846.png) | The first apply failing with `HTTP response was nil; connection may have been reset` while saving state, then `Saved plan is stale` when the same plan is applied again. | [implementation-log](../implementation-log.md) |
| 16 | [Cluster credentials](Screenshot%202026-11-27%20164859.png) | `az aks get-credentials` merging the new cluster into the kubeconfig. | [04-running-it-from-wsl](../explainers/04-running-it-from-wsl.md) |
| 17 | [kubectl and helm in WSL](Screenshot%202026-11-27%20193437.png) | Installing kubectl and helm in WSL, then `kubectl get nodes` showing the one node `Ready` on v1.36.5. | [04-running-it-from-wsl](../explainers/04-running-it-from-wsl.md) |
| 18 | [MariaDB check](Screenshot%202026-11-27%20193448.png) | `scripts/check-mariadb.sh` run through `az vm run-command`: MariaDB 10.11.14 active and listening on 3306, the `booking` database present, and the app user limited to host `10.20.%`. The password hash is blurred. | [implementation-log](../implementation-log.md) |
| 19 | [In-cluster network test](Screenshot%202026-11-27%20194231.png) | `scripts/nettest.sh` run in a pod: each database name resolves to a private address and the connection succeeds (5432 for PostgreSQL, 3306 for both MySQL and MariaDB). | [11-database-ports](../explainers/11-database-ports.md), [implementation-log](../implementation-log.md) |
| 20 | [All resources in the portal](Screenshot%202026-11-27%20194507.png) | The 21 resources of the environment in Resource Manager. Account details are blurred. | [architecture](../architecture.md) |
| 21 | [AKS node scale set](Screenshot%202026-11-27%20194522.png) | The node's scale set: `Standard_B2als_v2`, 2 vCPUs and 4 GiB of memory, in the managed resource group `MC_...`. The subscription ID is blurred. | [architecture](../architecture.md) |
| 22 | [Node network rules](Screenshot%202026-11-27%20194539.png) | Network settings of the node scale set: the cluster's network security group with the three default inbound rules (allow virtual network, allow load balancer, deny everything else). | [architecture](../architecture.md) |
| 23 | [Load balancer backend pools](Screenshot%202026-11-27%20194600.png) | The backend pools of the cluster's `kubernetes` load balancer: an outbound pool and the `kubernetes` pool, each holding the single node (10.20.0.4). | [architecture](../architecture.md) |
| 24 | [`Module not installed`](Screenshot%202026-11-27%20202044.png) | `terraform plan` failing with `Module not installed` for `workload_identity`; `terraform init` fixes it. | [09-state-vs-working-directory](../explainers/09-state-vs-working-directory.md), [implementation-log](../implementation-log.md) |
| 25 | [Plan: Workload Identity and Key Vault CSI](Screenshot%202026-11-27%20202258.png) | The saved plan for the Workload Identity change: 5 to add, 3 to change, 0 to destroy, followed by `terraform apply "plan3.tfplan"`, which does not ask for confirmation. The tenant ID is blurred. | [06-why-apply-did-not-ask](../explainers/06-why-apply-did-not-ask.md) |
| 26 | [Apply complete](Screenshot%202026-11-27%20202609.png) | That apply finished: 5 added, 3 changed, 0 destroyed, with the `parent_id` deprecation warning. Subscription IDs are blurred. | [implementation-log](../implementation-log.md) |
| 27 | [Key Vault CSI pods](Screenshot%202026-11-27%20202802.png) | The Key Vault CSI driver and Azure provider pods running in `kube-system`. | [implementation-log](../implementation-log.md) |
| 28 | [Key Vault firewall and secrets](Screenshot%202026-11-27%20202855.png) | The Key Vault network rules (the admin address and the AKS subnet) and the four secrets, listed from WSL. The address and subscription ID are blurred. | [architecture](../architecture.md) |
| 29 | [Plan after the change](Screenshot%202026-11-27%20203125.png) | `terraform plan` after the apply: *No changes*. Resource IDs are blurred. | [implementation-log](../implementation-log.md) |
| 30 | [Argo CD UI](Screenshot%202026-11-27%20203438.png) | The Argo CD UI (v3.6.3) through a port-forward on `localhost:8080`, before any application existed. | [deploy](../deploy.md) |
| 31 | [Application healthy, 5/5 databases](Screenshot%202026-11-27%20204351.png) | `kubectl get applications` showing `shelter` Synced and Healthy, and `php artisan db:check-connections` reporting 5/5 databases online. | [deploy](../deploy.md), [implementation-log](../implementation-log.md) |
| 32 | [Fresh migration job](Screenshot%202026-11-27%20204732.png) | The one-off `db-fresh-all` job dropping tables in all five databases and running the migrations. | [deploy](../deploy.md), [implementation-log](../implementation-log.md) |
| 33 | [Storage apply](Screenshot%202026-11-27%20211101.png) | Apply of the storage module for the photos: 4 added, 1 changed, 0 destroyed, including the role assignment on the container. Resource IDs are blurred. | [12-photos-in-blob-storage](../explainers/12-photos-in-blob-storage.md) |
| 34 | [Pod environment before](Screenshot%202026-11-27%20211504.png) | The running pod's environment before the change: only `APP_ENV` and `IMAGES_DISK`, with no Azure variables. | [12-photos-in-blob-storage](../explainers/12-photos-in-blob-storage.md) |
| 35 | [Rollout](Screenshot%202026-11-27%20211509.png) | Argo CD refreshed and the pods rolling over to the new Deployment. | [12-photos-in-blob-storage](../explainers/12-photos-in-blob-storage.md) |
| 36 | [Pod environment after](Screenshot%202026-11-27%20211521.png) | After the rollout the pod has the Workload Identity variables and `IMAGES_DISK=images`. The client and tenant IDs are blurred. | [12-photos-in-blob-storage](../explainers/12-photos-in-blob-storage.md) |
| 37 | [Blob write, read, delete](Screenshot%202026-11-27%20211625.png) | `Storage::disk("images")` put, get and delete from `php artisan tinker` in the pod, printing `ok` and `deleted`. | [12-photos-in-blob-storage](../explainers/12-photos-in-blob-storage.md) |
| 38 | [Landing page](Screenshot%202026-11-27%20211939.png) | The app's landing page through a port-forward on `localhost:8081`. | [deploy](../deploy.md), [implementation-log](../implementation-log.md) |
| 39 | [Report with photos](Screenshot%202026-11-27%20212050.png) | The admin view of report #40 with its two photos, served from Blob Storage through `/media`. The reporter's email is blurred. | [12-photos-in-blob-storage](../explainers/12-photos-in-blob-storage.md), [implementation-log](../implementation-log.md) |
| 40 | [Photo in the lightbox](Screenshot%202026-11-27%20212242.png) | One of the report's photos opened full size. | [12-photos-in-blob-storage](../explainers/12-photos-in-blob-storage.md) |
| 41 | [Map and photos](Screenshot%202026-11-27%20212248.png) | The report details with the OpenStreetMap map and the two photos. | [implementation-log](../implementation-log.md) |
| 42 | [Map tiles needing an API key](Screenshot%202026-11-27%20212351.png) | The report form's pin map showing `API KEY REQUIRED` tiles from a third-party provider, before the switch to OpenStreetMap. | [implementation-log](../implementation-log.md) |
| 43 | [Report submitted](Screenshot%202026-11-27%20212426.png) | A report submitted through the form: *Report submitted successfully!* | [12-photos-in-blob-storage](../explainers/12-photos-in-blob-storage.md) |
| 44 | [My Reports list](Screenshot%202026-11-27%20212456.png) | *My Reports* listing the new report #201 with an image thumbnail. | [12-photos-in-blob-storage](../explainers/12-photos-in-blob-storage.md) |
| 45 | [Uploaded photo](Screenshot%202026-11-27%20212501.png) | The photo uploaded through the form, opened from report #201 and served by the app. | [12-photos-in-blob-storage](../explainers/12-photos-in-blob-storage.md) |
| 46 | [`NXDOMAIN` before the platform apply](Screenshot%202026-11-27%20214427.png) | The browser showing `DNS_PROBE_FINISHED_NXDOMAIN` for the Azure name before `envs/platform` had been applied. | [13-argocd-in-terraform-and-the-public-address](../explainers/13-argocd-in-terraform-and-the-public-address.md), [implementation-log](../implementation-log.md) |
| 47 | [The `/media` route](Screenshot%202026-11-27%20214606.png) | `curl -I` on `/media`: 404 for an empty path, 200 with `image/jpeg` and cache headers for `animal_images/cat1.jpg`, then `az storage blob list` over the container. | [12-photos-in-blob-storage](../explainers/12-photos-in-blob-storage.md) |
| 48 | [The public address](Screenshot%202026-11-27%20215338.png) | The app served at the public Azure address over HTTP (*Not secure*), from the owner's IP. | [deploy](../deploy.md), [13-argocd-in-terraform-and-the-public-address](../explainers/13-argocd-in-terraform-and-the-public-address.md) |
| 49 | [Platform apply](Screenshot%202026-11-27%20215425.png) | `terraform apply` in `envs/platform`: 2 added, 1 changed, 0 destroyed, and the outputs. The allowed address is blurred. | [13-argocd-in-terraform-and-the-public-address](../explainers/13-argocd-in-terraform-and-the-public-address.md) |
| 50 | [Restart after adding secrets](Screenshot%202026-11-27%20232529.png) | `kubectl rollout restart` of both Deployments after the ToyyibPay secrets were added, with the new pods coming up. | [implementation-log](../implementation-log.md) |

## Gallery

### Free-trial credit

![Free-trial credit](Screenshot%202026-11-27%20151359.png)

Azure portal home before the build: $133.55 of free-trial credit remaining, expiring 2 December 2026. The name in the greeting is blurred.

### vCPU quota in five regions

![vCPU quota in five regions](Screenshot%202026-11-27%20152249.png)

`az vm list-usage` for five regions. Every region shows a limit of 4 vCPUs, with nothing used.

### Malaysia West sizes

![Malaysia West sizes](Screenshot%202026-11-27%20152435.png)

In Malaysia West the `Basv2` family has 4 vCPUs of quota, the PostgreSQL Burstable list includes `Standard_B1ms`, and the default AKS version is 1.36.

### MySQL SKU query returning null

![MySQL SKU query returning null](Screenshot%202026-11-27%20152548.png)

`az mysql flexible-server list-skus` with a query that printed `"Skus": null` for every edition. The query shape was wrong, not the region (see [implementation log 4.2](../implementation-log.md#42-a-sku-check-printed-nothing)).

### Subscription check

![Subscription check](Screenshot%202026-11-27%20154002.png)

`az account show` confirming the *Azure Subscription Free Trial*. The subscription ID is blurred.

### Public IP for `admin_ip`

![Public IP for `admin_ip`](Screenshot%202026-11-27%20154203.png)

`curl.exe -s https://checkip.amazonaws.com` printing the address used for `admin_ip`. The address is blurred.

### `terraform.tfvars`

![`terraform.tfvars`](Screenshot%202026-11-27%20161856.png)

`terraform.tfvars` open in the editor. The subscription ID, admin IP and SSH public key are blurred.

### `backend.hcl`

![`backend.hcl`](Screenshot%202026-11-27%20162043.png)

`backend.hcl` with the state resource group, storage account, container, key and subscription ID blurred.

### State container in the portal

![State container in the portal](Screenshot%202026-11-27%20162243.png)

The `tfstate` container in the portal, holding `dev.terraform.tfstate`.

### `init` fails unlocking state

![`init` fails unlocking state](Screenshot%202026-11-27%20162335.png)

`terraform init` succeeding at the backend but failing to release the lock: `HTTP response was nil; connection may have been reset`. The lock ID is blurred.

### `init` succeeds

![`init` succeeds](Screenshot%202026-11-27%20162341.png)

`terraform init` on retry, reusing `azurerm` v4.81.0, `random` v3.9.1 and `time` v0.14.2.

### Stuck lock and failed `force-unlock`

![Stuck lock and failed `force-unlock`](Screenshot%202026-11-27%20162517.png)

`terraform plan` failing with `state blob is already locked`, then `terraform force-unlock` failing with `blob metadata "terraformlockid" was empty`. The lock ID is blurred.

### No changes, then an inline-script error

![No changes, then an inline-script error](Screenshot%202026-11-27%20164822.png)

`terraform plan` reporting no changes, then an inline `az vm run-command invoke` failing with `Unterminated quoted string`.

### Second apply of `plan2.tfplan`

![Second apply of `plan2.tfplan`](Screenshot%202026-11-27%20164833.png)

The second apply after the reset: 3 added, 1 changed, 0 destroyed. The three database passwords were created in Key Vault. Subscription IDs are blurred.

### Connection reset and stale plan

![Connection reset and stale plan](Screenshot%202026-11-27%20164846.png)

The first apply failing with `HTTP response was nil; connection may have been reset` while saving state, then `Saved plan is stale` when the same plan is applied again.

### Cluster credentials

![Cluster credentials](Screenshot%202026-11-27%20164859.png)

`az aks get-credentials` merging the new cluster into the kubeconfig.

### kubectl and helm in WSL

![kubectl and helm in WSL](Screenshot%202026-11-27%20193437.png)

Installing kubectl and helm in WSL, then `kubectl get nodes` showing the one node `Ready` on v1.36.5.

### MariaDB check

![MariaDB check](Screenshot%202026-11-27%20193448.png)

`scripts/check-mariadb.sh` run through `az vm run-command`: MariaDB 10.11.14 active and listening on 3306, the `booking` database present, and the app user limited to host `10.20.%`. The password hash is blurred.

### In-cluster network test

![In-cluster network test](Screenshot%202026-11-27%20194231.png)

`scripts/nettest.sh` run in a pod: each database name resolves to a private address and the connection succeeds (5432 for PostgreSQL, 3306 for both MySQL and MariaDB).

### All resources in the portal

![All resources in the portal](Screenshot%202026-11-27%20194507.png)

The 21 resources of the environment in Resource Manager. Account details are blurred.

### AKS node scale set

![AKS node scale set](Screenshot%202026-11-27%20194522.png)

The node's scale set: `Standard_B2als_v2`, 2 vCPUs and 4 GiB of memory, in the managed resource group `MC_...`. The subscription ID is blurred.

### Node network rules

![Node network rules](Screenshot%202026-11-27%20194539.png)

Network settings of the node scale set: the cluster's network security group with the three default inbound rules (allow virtual network, allow load balancer, deny everything else).

### Load balancer backend pools

![Load balancer backend pools](Screenshot%202026-11-27%20194600.png)

The backend pools of the cluster's `kubernetes` load balancer: an outbound pool and the `kubernetes` pool, each holding the single node (10.20.0.4).

### `Module not installed`

![`Module not installed`](Screenshot%202026-11-27%20202044.png)

`terraform plan` failing with `Module not installed` for `workload_identity`; `terraform init` fixes it.

### Plan: Workload Identity and Key Vault CSI

![Plan: Workload Identity and Key Vault CSI](Screenshot%202026-11-27%20202258.png)

The saved plan for the Workload Identity change: 5 to add, 3 to change, 0 to destroy, followed by `terraform apply "plan3.tfplan"`, which does not ask for confirmation. The tenant ID is blurred.

### Apply complete

![Apply complete](Screenshot%202026-11-27%20202609.png)

That apply finished: 5 added, 3 changed, 0 destroyed, with the `parent_id` deprecation warning. Subscription IDs are blurred.

### Key Vault CSI pods

![Key Vault CSI pods](Screenshot%202026-11-27%20202802.png)

The Key Vault CSI driver and Azure provider pods running in `kube-system`.

### Key Vault firewall and secrets

![Key Vault firewall and secrets](Screenshot%202026-11-27%20202855.png)

The Key Vault network rules (the admin address and the AKS subnet) and the four secrets, listed from WSL. The address and subscription ID are blurred.

### Plan after the change

![Plan after the change](Screenshot%202026-11-27%20203125.png)

`terraform plan` after the apply: *No changes*. Resource IDs are blurred.

### Argo CD UI

![Argo CD UI](Screenshot%202026-11-27%20203438.png)

The Argo CD UI (v3.6.3) through a port-forward on `localhost:8080`, before any application existed.

### Application healthy, 5/5 databases

![Application healthy, 5/5 databases](Screenshot%202026-11-27%20204351.png)

`kubectl get applications` showing `shelter` Synced and Healthy, and `php artisan db:check-connections` reporting 5/5 databases online.

### Fresh migration job

![Fresh migration job](Screenshot%202026-11-27%20204732.png)

The one-off `db-fresh-all` job dropping tables in all five databases and running the migrations.

### Storage apply

![Storage apply](Screenshot%202026-11-27%20211101.png)

Apply of the storage module for the photos: 4 added, 1 changed, 0 destroyed, including the role assignment on the container. Resource IDs are blurred.

### Pod environment before

![Pod environment before](Screenshot%202026-11-27%20211504.png)

The running pod's environment before the change: only `APP_ENV` and `IMAGES_DISK`, with no Azure variables.

### Rollout

![Rollout](Screenshot%202026-11-27%20211509.png)

Argo CD refreshed and the pods rolling over to the new Deployment.

### Pod environment after

![Pod environment after](Screenshot%202026-11-27%20211521.png)

After the rollout the pod has the Workload Identity variables and `IMAGES_DISK=images`. The client and tenant IDs are blurred.

### Blob write, read, delete

![Blob write, read, delete](Screenshot%202026-11-27%20211625.png)

`Storage::disk("images")` put, get and delete from `php artisan tinker` in the pod, printing `ok` and `deleted`.

### Landing page

![Landing page](Screenshot%202026-11-27%20211939.png)

The app's landing page through a port-forward on `localhost:8081`.

### Report with photos

![Report with photos](Screenshot%202026-11-27%20212050.png)

The admin view of report #40 with its two photos, served from Blob Storage through `/media`. The reporter's email is blurred.

### Photo in the lightbox

![Photo in the lightbox](Screenshot%202026-11-27%20212242.png)

One of the report's photos opened full size.

### Map and photos

![Map and photos](Screenshot%202026-11-27%20212248.png)

The report details with the OpenStreetMap map and the two photos.

### Map tiles needing an API key

![Map tiles needing an API key](Screenshot%202026-11-27%20212351.png)

The report form's pin map showing `API KEY REQUIRED` tiles from a third-party provider, before the switch to OpenStreetMap.

### Report submitted

![Report submitted](Screenshot%202026-11-27%20212426.png)

A report submitted through the form: *Report submitted successfully!*

### My Reports list

![My Reports list](Screenshot%202026-11-27%20212456.png)

*My Reports* listing the new report #201 with an image thumbnail.

### Uploaded photo

![Uploaded photo](Screenshot%202026-11-27%20212501.png)

The photo uploaded through the form, opened from report #201 and served by the app.

### `NXDOMAIN` before the platform apply

![`NXDOMAIN` before the platform apply](Screenshot%202026-11-27%20214427.png)

The browser showing `DNS_PROBE_FINISHED_NXDOMAIN` for the Azure name before `envs/platform` had been applied.

### The `/media` route

![The `/media` route](Screenshot%202026-11-27%20214606.png)

`curl -I` on `/media`: 404 for an empty path, 200 with `image/jpeg` and cache headers for `animal_images/cat1.jpg`, then `az storage blob list` over the container.

### The public address

![The public address](Screenshot%202026-11-27%20215338.png)

The app served at the public Azure address over HTTP (*Not secure*), from the owner's IP.

### Platform apply

![Platform apply](Screenshot%202026-11-27%20215425.png)

`terraform apply` in `envs/platform`: 2 added, 1 changed, 0 destroyed, and the outputs. The allowed address is blurred.

### Restart after adding secrets

![Restart after adding secrets](Screenshot%202026-11-27%20232529.png)

`kubectl rollout restart` of both Deployments after the ToyyibPay secrets were added, with the new pods coming up.
