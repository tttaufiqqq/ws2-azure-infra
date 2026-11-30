# Cost and teardown

<!-- docs-nav:start -->
**[← Previous: Troubleshooting](troubleshooting.md) | [Docs index](README.md) | [Next: Testing →](testing.md)**
<!-- docs-nav:end -->

This article shows what drives the cost of this environment, how to keep it low, and how to tear it down.

> [!NOTE]
> *Not measured.* The figures here are estimates. Azure Cost Management lags by 8 to 24 hours, and the environment was built and used on the same day. Replace the estimate in [section 2](#2-estimated-cost) with the real numbers from Cost analysis.

## 1. What drives the cost

| Service | Why it costs | How to keep it low |
|---|---|---|
| AKS node (`Standard_B2als_v2`) | VM hours. The control plane is on the free tier. | Stop the cluster, or destroy it |
| MariaDB VM (`Standard_B2als_v2`) | VM hours plus a 64 GB disk | Deallocate when idle |
| PostgreSQL and MySQL Flexible Servers (B1ms) | Compute hours plus storage | Stop them when idle |
| NAT gateway and its public IP | Billed hourly whether or not traffic flows | Destroy, or turn off with `enable_nat_gateway = false` (the VM then cannot install packages) |
| Load balancer and public IP of the cluster | Standard load balancer for AKS outbound traffic, plus a public IP for the app's address | Part of AKS; turn off the app's address with `enable_public_endpoint = false` |
| Application Gateway WAF_v2 | Hourly, plus capacity units; about $0.40 to 0.50 an hour | Destroy; no off switch |
| Azure Firewall (Standard) | About $1.25 an hour, billed while it exists | `enable_firewall = false`, or destroy |
| Log Analytics, Container Insights | Per GB ingested (capped at 1 GB a day in the code) | `enable_container_insights` off; the node reserves about 860 Mi for it |
| Recovery Services vault and VM backup | Per protected instance and stored GB | Destroyed with the environment |
| Container Registry (Basic), Key Vault, two storage accounts | Small daily or per-use fees | Negligible at this scale |

Prices depend on region and change over time. Use the [Azure pricing calculator](https://azure.microsoft.com/en-us/pricing/calculator/) for current rates.

## 2. Estimated cost

About **$7 a day** for the first-build environment, and **about $50 a day** with the layers added later (the Application Gateway about $11, the Standard firewall about $30, plus Log Analytics, backup and Defender), from list prices at the time of writing. A previous project in the same region, with two regions, firewalls and Bastion running for about two days, cost $34.58 in total, of which Azure Firewall was about 72%. The first build had none of those and was far cheaper; the added firewall brings the same pattern back, at about 60% of the daily cost here. Only Cost analysis can confirm these figures.

| Service | Cost | Share |
|---|---|---|
| *to be filled in from Cost analysis* | | |

> [!NOTE]
> A free-trial subscription also limits **public IP addresses to 3 per region**. See [Troubleshooting](troubleshooting.md#9-edge-firewall-and-capacity).

## 3. Budget alerts

Set these before creating anything:

1. In the Azure Portal, open **Cost Management**, then **Budgets**.
2. Create a budget on the subscription.
3. Add alerts at 20%, 50% and 80% of the budget.

On a free-trial subscription the credit is a hard limit: services pause when it runs out or on the expiry date (here, 02/12/2026). Do not click "Upgrade to pay-as-you-go" unless you mean to be billed.

![Free-trial credit](evidence/01-free-trial-credit.png)
*Azure portal home before the build: $133.55 of free-trial credit remaining, expiring 02/12/2026. The name in the greeting is blurred.*


## 4. Teardown

Order matters. The cluster layer goes first, then the Azure layer, and the state storage last, because every earlier step needs the state account that the last step deletes. Do not run them in parallel.

> [!IMPORTANT]
> The credit expires on a fixed date. As far as I know, an expired free-trial subscription is disabled and read-only, so you cannot destroy anything afterwards. Destroy a day or two before the expiry, not on the last day. If you never upgraded to pay-as-you-go, running out of credit cannot bill you.

### Before you start

- Confirm your IP still matches `admin_ip`. The Key Vault and Storage firewalls only admit that address, and a mismatch makes the destroy fail with 403: `curl.exe -s https://checkip.amazonaws.com`.
- Keep the machine awake on a steady connection. A dropped connection mid-destroy is harmless (run it again) but wastes time.
- Close any `kubectl port-forward` windows.
- Capture anything you want as evidence first (portal screenshots, `terraform output`, the app). Cost Management keeps its history after the resources are gone.

### Step 1: stop Argo CD from recreating things (WSL)

```bash
kubectl delete application shelter -n argocd
```

This leaves the running app alone. Without it, Argo CD's self-heal could recreate the namespace while Terraform deletes it.

### Step 2: destroy the cluster layer (PowerShell)

```powershell
cd envs\platform
terraform plan -destroy "-out=destroy-platform.tfplan"
terraform apply destroy-platform.tfplan
```

Read the plan: it should say `0 to add, 0 to change, 4 to destroy` (the two Helm releases, the namespace and the public Service). The load balancer and its public IP are removed with the Service. Expect 3 to 6 minutes.

If it fails fetching a Helm chart from GitHub (a network timeout), remove the releases by hand and forget them in the state, then plan again:

```bash
helm uninstall argocd-apps -n argocd
helm uninstall argocd -n argocd
```

```powershell
terraform state rm helm_release.apps helm_release.argocd
terraform plan -destroy "-out=destroy-platform.tfplan"
```

### Step 3: destroy the Azure layer (PowerShell)

```powershell
cd ..\dev
terraform plan -destroy "-out=destroy-dev.tfplan"
terraform apply destroy-dev.tfplan
```

Read the plan: about 50 to destroy, nothing to add or change. Expect 15 to 30 minutes; AKS and the two Flexible Servers are the slow ones. Do not interrupt it.

- If it stops at a subnet with `InUseSubnetCannotBeDeleted` or a service association link, Azure is still releasing the database subnets. Wait five minutes and run `terraform plan -destroy` and `apply` again.
- If it stops with 403 on Key Vault or Storage, your IP has changed. Update `admin_ip` in `terraform.tfvars` and apply the *old* config first, or add your new IP to the firewalls by hand.
- Key Vault is purged as part of the destroy, because the provider is set to purge soft-deleted vaults.

### Step 4: check both roots are empty (PowerShell)

```powershell
terraform state list          # in envs\dev: should print nothing
cd ..\platform
terraform state list          # should print nothing
az group list --query "[?starts_with(name,'rg-ws2') || starts_with(name,'MC_')].name" -o tsv
```

Only `rg-ws2-dev-myw-tfstate` should be left in that last list. If `az keyvault list-deleted` shows `kv-ws2-dev-myw-gi5l`, purge it: `az keyvault purge --name kv-ws2-dev-myw-gi5l`.

### Step 5: destroy the state storage last (PowerShell)

```powershell
cd ..\..\bootstrap
terraform plan -destroy "-out=destroy-bootstrap.tfplan"
terraform apply destroy-bootstrap.tfplan
```

Read the plan: `5 to destroy` (the resource group, the storage account, the container, the role assignment and the random suffix). This uses the local state file `bootstrap/terraform.tfstate`, so do not delete that file before this step. Deleting the account deletes the state files of the other two roots.

### Step 5b: remove Azure Backup's own resource group (PowerShell)

If a backup ran, Azure Backup created `AzureBackupRG_<region>_1` to hold snapshots. It is not in Terraform's state, so the destroy leaves it, and a restore test leaves an open access grant that blocks its deletion. The commands are in [Manual steps, section 5.4](manual-steps.md#54-after-a-restore-test-remove-what-azure-backup-left-behind).

### Step 6: confirm nothing is left (PowerShell)

```powershell
az group list --query "[?starts_with(name,'rg-ws2') || starts_with(name,'MC_')].name" -o tsv
```

It should print nothing (`NetworkWatcherRG` is created by Azure itself and is harmless). Check Cost analysis again after a day; the numbers lag.

### Step 7: clean up this PC

```bash
kubectl config get-contexts
kubectl config delete-context aks-ws2-dev-myw
kubectl config delete-cluster aks-ws2-dev-myw
kubectl config delete-user clusterUser_rg-ws2-dev-myw-platform_aks-ws2-dev-myw
docker rmi $(docker images --format '{{.Repository}}:{{.Tag}}' | grep -E '^(<acr name>\.azurecr\.io/|shelter-app:|shelter-web:)')
docker logout <acr name>.azurecr.io
helm repo remove argo
```

Do **not** use `docker image prune -a`: it deletes every unused image on the machine, including other projects'. Remove only this project's images, as above. The build cache is shared too; `docker builder prune` clears it for all projects and only slows later rebuilds.

Delete the `.terraform` folders, the `*.tfplan` files and the stale `backend.hcl` files. The real `terraform.tfvars` files can stay if you plan to rebuild (the dev one holds the sandbox payment key); delete them if you do not. The GitHub repositories cost nothing and can stay.

## 5. Pausing instead of destroying

If you will return within days, stopping compute costs less than rebuilding. These are standard commands; they were not run during this build:

```powershell
az aks stop -g rg-ws2-dev-myw-platform -n aks-ws2-dev-myw
az vm deallocate -g rg-ws2-dev-myw-data -n vm-ws2-dev-myw-mariadb
az postgres flexible-server stop -g rg-ws2-dev-myw-data -n <postgres server name>
az mysql flexible-server stop -g rg-ws2-dev-myw-data -n <mysql server name>
```

The NAT gateway, disks and storage still bill while stopped, and Flexible Servers restart by themselves after 7 days. Start everything again with the matching `start` commands.

## 6. How to check your own cost

1. In the Azure Portal, open **Cost Management**, then **Cost analysis**.
2. Set the scope to your subscription and a date range that covers the deployment.
3. Group by **Resource group**, then by **Service name**.
4. Filter on `ws2` to show only this project's resource groups.
5. Data lags by 8 to 24 hours, so a deployment you just destroyed may not show its full cost yet.

<!-- docs-nav:start -->
**[← Previous: Troubleshooting](troubleshooting.md) | [Docs index](README.md) | [Next: Testing →](testing.md)**
<!-- docs-nav:end -->
