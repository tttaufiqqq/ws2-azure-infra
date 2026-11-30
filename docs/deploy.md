# Deploy, redeploy and destroy

<!-- docs-nav:start -->
**[← Previous: Docker images](docker.md) | [Docs index](README.md) | [Next: Roadmap and status →](roadmap.md)**
<!-- docs-nav:end -->

This article shows how to deploy the infrastructure and the app, update the app, and delete everything. The commands are the ones used to build the environment on 27/11/2026.

## 1. Which shell runs what

| Shell | Tools | Used for |
|---|---|---|
| **Windows PowerShell** | `az`, `terraform` | Everything that creates or changes Azure resources |
| **WSL (Ubuntu)** | `kubectl`, `helm`, `docker` | Everything that talks to the cluster or builds containers |

The two meet at one file: `az aks get-credentials` (Windows) writes `C:\Users\<you>\.kube\config`, and WSL reads it through `KUBECONFIG=/mnt/c/Users/<you>/.kube/config` (add that line to `~/.bashrc`). You never run `az login` in WSL.

PowerShell notes: quote arguments that contain a dot, such as `"-backend-config=backend.hcl"`, and keep long commands on one line.

## 2. Before you begin

```powershell
az login
az account show --query "{name:name,id:id}" -o table
```

Check the regional quota. A free-trial subscription allows 4 vCPUs per region:

```powershell
az vm list-usage --location malaysiawest --query "[?name.value=='cores'].{Name:name.value,Used:currentValue,Limit:limit}" -o table
```

Check the SKUs exist in your region (the VM size is `Standard_B2als_v2`; the older B-series was not offered in Malaysia West):

```powershell
az vm list-skus --location malaysiawest --resource-type virtualMachines --query "[?name=='Standard_B2als_v2'].{Name:name,Restr:restrictions[0].reasonCode}" -o table
az postgres flexible-server list-skus --location malaysiawest -o table
az mysql flexible-server list-skus --location malaysiawest -o table
```

Set a budget alert on the subscription (Portal: Cost Management, then Budgets) before creating anything. See [Cost and teardown](cost-and-teardown.md#3-budget-alerts).

Collect three values for `envs/dev/terraform.tfvars`:

```powershell
az account show --query id -o tsv                       # subscription_id
curl.exe -s https://checkip.amazonaws.com               # admin_ip (IPv4, no /32)
ssh-keygen -t ed25519 -C "ws2-azure-infra" -f $env:USERPROFILE\.ssh\id_ed25519_ws2
Get-Content $env:USERPROFILE\.ssh\id_ed25519_ws2.pub    # ssh_public_key
```

![Subscription check](evidence/05-subscription-check.png)
*`az account show` confirming the "Azure Subscription Free Trial". The subscription ID is blurred.*

![Public IP for `admin_ip`](evidence/06-public-ip-for-admin-ip.png)
*`curl.exe -s https://checkip.amazonaws.com` printing the address used for `admin_ip`. The address is blurred.*

![`terraform.tfvars`](evidence/07-terraform-tfvars.png)
*`terraform.tfvars` open in the editor. The subscription ID, admin IP and SSH public key are blurred.*


## 3. Deploy the infrastructure (PowerShell)

### 3.1 Bootstrap the remote state (once)

```powershell
cd bootstrap
# put subscription_id in terraform.tfvars
terraform init
terraform apply
terraform output backend_config
```

This creates the storage account for the Terraform state, using local state. Keep `bootstrap/terraform.tfstate`: it is the only record of this account.

![`backend.hcl`](evidence/08-backend-hcl.png)
*`backend.hcl` with the state resource group, storage account, container, key and subscription ID blurred.*


### 3.2 Deploy the environment

```powershell
cd ..\envs\dev
Copy-Item terraform.tfvars.example terraform.tfvars     # fill in the three values
Copy-Item backend.hcl.example backend.hcl               # paste from backend_config
terraform init "-backend-config=backend.hcl"
terraform plan "-out=plan.tfplan"
terraform apply plan.tfplan
```

Read the plan before applying, especially the destroy count. Applying a saved plan file does not ask for confirmation. Expect 10 to 25 minutes; AKS and the Flexible Servers are the slow parts.

If you add a module later, run `terraform init "-backend-config=backend.hcl"` again before the next plan.

## 4. Install Argo CD and the app (PowerShell)

A second Terraform root, `envs/platform`, builds the layer that lives inside the cluster: Argo CD (Helm chart 10.20.0), the `Application` that points it at the manifests repo, the app's namespace and, optionally, a public address. It reads the cluster that `envs/dev` built, and keeps its own state file in the same storage account.

```powershell
az aks get-credentials -g rg-ws2-dev-myw-platform -n aks-ws2-dev-myw     # for kubectl in WSL
cd envs\platform
Copy-Item terraform.tfvars.example terraform.tfvars      # subscription_id and admin_ip
Copy-Item backend.hcl.example backend.hcl                # same account, key platform.terraform.tfstate
terraform init "-backend-config=backend.hcl"
terraform plan "-out=plan.tfplan"
terraform apply plan.tfplan
terraform output
```

`terraform output` prints `public_url`, for example `http://ws2-shelter-gi5l.malaysiawest.cloudapp.azure.com`. See [the public address](#the-public-address).

Argo CD then pulls the manifests from [argocd-azure-ws2](https://github.com/tttaufiqqq/argocd-azure-ws2) and deploys the app. Check from WSL:

```bash
kubectl get applications -n argocd
kubectl get pods -n argocd -n shelter
```

To open the Argo CD UI:

```bash
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d; echo
kubectl port-forward svc/argocd-server -n argocd 8080:80
```

![Argo CD UI](evidence/30-argo-cd-ui.png)
*The Argo CD UI (v3.6.3) through a port-forward on `localhost:8080`, before any application existed.*


### If Argo CD was installed by hand first

Terraform has to adopt what already exists instead of creating it again. In WSL, remove the hand-made `Application` (this leaves the running app untouched), then in PowerShell import the two existing objects before the first plan:

```bash
kubectl delete application shelter -n argocd
```

```powershell
terraform import helm_release.argocd argocd/argocd
terraform import kubernetes_namespace_v1.app shelter
```

The first plan then shows an in-place update of the Argo CD release and creates the new `Application` release and the public Service.

## 5. Build and push the app image

The Dockerfile lives in this repo (`app-build/`); the app repo is the build context. In WSL:

```bash
cd ws2-azure-infra
docker buildx build --load --target app --build-context cfg=app-build -f app-build/Dockerfile -t shelter-app:v4 "/mnt/c/Users/<you>/Documents/Dev/Animal-Shelter-Workshop"
docker buildx build --load --target web --build-context cfg=app-build -f app-build/Dockerfile -t shelter-web:v4 "/mnt/c/Users/<you>/Documents/Dev/Animal-Shelter-Workshop"
```

Log in to the registry. WSL cannot see the Windows `az` login, so pass a short-lived token. In PowerShell:

```powershell
$token = az acr login --name <acr name> --expose-token --output tsv --query accessToken 2>$null
$env:ACR_TOKEN = $token
$env:WSLENV = "ACR_TOKEN"
wsl.exe -e bash -lc 'printf %s "$ACR_TOKEN" | docker login <acr name>.azurecr.io --username 00000000-0000-0000-0000-000000000000 --password-stdin'
Remove-Item Env:ACR_TOKEN
```

The `2>$null` matters: without it `az`'s warning lines end up inside `$token` and Docker rejects it. Then, in WSL:

```bash
docker tag shelter-app:v4 <acr name>.azurecr.io/shelter-app:v4
docker tag shelter-web:v4 <acr name>.azurecr.io/shelter-web:v4
docker push <acr name>.azurecr.io/shelter-app:v4
docker push <acr name>.azurecr.io/shelter-web:v4
```

The registry login lasts about 3 hours.

## 6. Deploy the app

The manifests are in [argocd-azure-ws2](https://github.com/tttaufiqqq/argocd-azure-ws2), and the `Application` that deploys them was created by Terraform in section 4. Names that came out of Terraform (registry, Key Vault, storage account, database hosts, identity client ID) are written into those manifests, so check them against `terraform output` in `envs/dev` first.

```bash
kubectl get applications -n argocd
kubectl get pods -n shelter -w
```

You want the application `Synced` and `Healthy`, and the `shelter` and `shelter-scheduler` pods `Running`.

### First-time database setup

This **drops every table in all five databases**, then migrates and seeds them. Use it for the first install or a deliberate reset, never as a normal deploy:

```bash
kubectl apply -f jobs/db-fresh-all.yaml
kubectl logs -n shelter job/db-fresh-all -f
```

![Fresh migration job](evidence/32-fresh-migration-job.png)
*The one-off `db-fresh-all` job dropping tables in all five databases and running the migrations.*


### Reach the app

```bash
kubectl port-forward -n shelter svc/shelter-web 8081:80
```

Open http://localhost:8081. Seeded accounts are listed in the app repo's `docs/getting-started.md`; they all use the password `password`.

![Landing page](evidence/38-landing-page.png)
*The app's landing page through a port-forward on `localhost:8081`.*


### The public address

`envs/platform` creates a Kubernetes `Service` of type `LoadBalancer`. Azure gives it a public IP and a free DNS name, `<label>.malaysiawest.cloudapp.azure.com` (the label is the variable `public_dns_label`). Open `terraform output public_url` in a browser.

- **Plain HTTP.** There is no certificate. Do not use it for anything sensitive.
- **Locked to your IP.** The load balancer only answers to `admin_ip` (and to `public_allowed_ips`, if you add some for a demo). Anyone else gets no response. If your IP changes, update `admin_ip` in `envs/platform/terraform.tfvars` and apply again.
- **It lives in this repo, not the manifests repo,** because the manifests repo is public and your IP is not.
- Turn it off with `enable_public_endpoint = false`; `kubectl port-forward -n shelter svc/shelter-web 8081:80` still works.

The seeded accounts all use the password `password`. That is only acceptable because the address is IP-restricted.

![The public address](evidence/48-the-public-address.png)
*The app served at the public Azure address over HTTP ("Not secure"), from the owner's IP.*


## 7. Test

| Check | Command | Expected |
|---|---|---|
| Argo CD | `kubectl get applications -n argocd` | `Synced` and `Healthy` |
| All five databases | `kubectl exec -n shelter deploy/shelter -c app -- php artisan db:check-connections` | 5/5 online |
| Identity reached the pod | `kubectl exec -n shelter deploy/shelter -c app -- sh -c 'printenv \| grep -E "^AZURE_[A-Z_]*="'` | client ID, tenant ID, token file, storage account |
| Blob Storage from the pod | `kubectl exec -n shelter deploy/shelter -c app -- php artisan tinker --execute='Storage::disk("images")->put("healthcheck/t.txt","ok"); echo Storage::disk("images")->get("healthcheck/t.txt"); Storage::disk("images")->delete("healthcheck/t.txt");'` | `ok` |
| MariaDB | `az vm run-command invoke -g rg-ws2-dev-myw-data -n vm-ws2-dev-myw-mariadb --command-id RunShellScript --scripts "@scripts/check-mariadb.sh" --query "value[0].message" -o tsv` | service active, `booking` database present |
| In-cluster network | `kubectl run nettest --rm -it --restart=Never --image=nicolaka/netshoot -- bash -c "$(cat scripts/nettest.sh)"` | all three names resolve to private addresses and ports open |

![Application healthy, 5/5 databases](evidence/31-application-healthy-5-5-databases.png)
*`kubectl get applications` showing `shelter` Synced and Healthy, and `php artisan db:check-connections` reporting 5/5 databases online.*


## 8. Update the app

1. Change the code in the app repo and rebuild and push a new image tag (section 5).
2. Change the tag in `deployment.yaml`, `scheduler.yaml` and `jobs/db-fresh-all.yaml` in the manifests repo, commit and push.
3. Argo CD syncs within a few minutes. To force it: `kubectl -n argocd annotate application shelter argocd.argoproj.io/refresh=hard --overwrite`.

**Planned, not yet tested:** the manifests now ask for two web pods with a rolling update (`maxSurge: 0`, `maxUnavailable: 1`), database-backed sessions and cache, a PodDisruptionBudget and a graceful shutdown, so one pod always serves. Until the next build this has not run on a cluster. In the tested builds the strategy was `Recreate`, with a short gap while the old pod stopped, because the node had no room for two copies side by side.

## 9. Change the configuration

| Variable | Default | Description |
|---|---|---|
| `subscription_id` | none | Your subscription |
| `admin_ip` | none | Your public IPv4. Allowed through the AKS API, Key Vault and Storage firewalls. Update it and apply again if your address changes. |
| `ssh_public_key` | none | Public key for the MariaDB VM |
| `toyyibpay_key`, `toyyibpay_category` | none | ToyyibPay **sandbox** credentials. Terraform stores them in Key Vault (`toyyibpay-key`, `toyyibpay-category`), so a rebuild needs no manual step. Keep them in the git-ignored `terraform.tfvars`, or in `TF_VAR_toyyibpay_key` and `TF_VAR_toyyibpay_category` |
| `location` | `malaysiawest` | Azure region |
| `region_code` | `myw` | Used in resource names |
| `environment` | `dev` | Used in resource names |
| `vm_size` | `Standard_B2als_v2` | Size of both the AKS node and the MariaDB VM (2 + 2 = the 4 vCPU quota) |
| `postgres_sku`, `mysql_sku` | `B_Standard_B1ms` | Flexible Server sizes |
| `enable_nat_gateway` | `true` | Outbound internet for the VM subnet. Without it the MariaDB VM cannot install packages. |

> [!IMPORTANT]
> You cannot change the region of existing resources by applying again. To switch regions, destroy first, then change `location` and apply.

## 10. Outputs

```powershell
terraform output
```

Outputs include the database hosts, the Key Vault name, the registry login server, the AKS name, the photos account name and the Workload Identity IDs. None is a secret.

## 11. Destroy

Destroy `envs/platform` first, then `envs/dev`, then `bootstrap`. See [Cost and teardown](cost-and-teardown.md#4-teardown).

## 12. Redeploy

The ToyyibPay secrets come back by themselves, because Terraform recreates them in the new Key Vault from `terraform.tfvars`.

After a full destroy, a new `apply` generates a new random suffix. Every name that contains it changes: the registry, Key Vault, database servers, photos account, and the identity's client ID. The manifests in `argocd-azure-ws2` hard-code those names, so update them from `terraform output` before Argo CD deploys, and push your images to the new registry.

## 13. Layers added after the first build (built and tested)

The first build used the layers above. These were added afterwards and deployed and tested on 30/11/2026 ([Testing](testing.md)). Read the plan before the first apply anyway.

### New values for `terraform.tfvars` (envs/dev)

```hcl
alert_email     = "you@example.com"   # alerts and budget warnings; leave out for none
budget_amount   = 100                 # monthly, in the billing currency; leave out for none
ci_principal_id = "<bootstrap output ci_principal_id>"   # optional, after the CI identity exists
# enable_firewall = false             # skip Azure Firewall
# enable_nat_gateway = false          # only if you hit the public IP limit (3 per region); see section 13
# firewall_sku = "Standard"           # the default; Basic needs a second public IP
# enable_defender = false             # if the subscription refuses a Defender plan
# allow_everyone  = true              # open the site to everyone instead of admin_ip only
```

### Order for a free-trial subscription with the firewall

A free-trial subscription allows 3 public IP addresses per region, and a running cluster cannot be switched to user-defined routing without a temporary fourth. So turn the firewall on **before the first apply**, not afterwards:

```hcl
enable_firewall = true
firewall_sku    = "Standard"   # the default; Basic needs a second address
```

The cluster is then created with user-defined routing from the start, behind the firewall, with no outbound address of its own. The public addresses are the gateway's, the firewall's and the NAT gateway's: three, and that exact combination was built in the third build (105 resources, no errors, public IPs at 3 of 3). The second build had to remove the NAT gateway instead, because its cluster had been created before the firewall and already held an address. If you do hit `PublicIPCountLimitReached`, set `enable_nat_gateway = false`, but only after the MariaDB VM has been set up, because without the NAT gateway the VM cannot install packages.

The cluster's API server allow-list includes the firewall's public IP. The first deploy behind the firewall found that the Argo CD chart pulls Redis from `ecr-public.aws.com`, which is on the allow-list now. If something else is denied, the firewall log (Log Analytics, `AZFWApplicationRule`, action *Deny*) names it.

### What changes in the order of work

1. `bootstrap`: apply as before. It now also creates the CI identity (set `github_repository = null` to skip it). Its output `github_actions_variables` lists the values for the repository variables.
2. `envs/dev`: apply as before. New things appear: the gateway and its certificate, Log Analytics, the Recovery Services vault, the firewall and its route, policy assignments. The gateway and the firewall each take 5 to 15 minutes. The cluster is created *after* the firewall's route, on purpose.
3. `envs/platform`: it now creates an **internal** load balancer with the fixed IP `10.20.0.100` instead of a public one. Keep `internal_lb_ip` equal in both roots. (`expose = "public_lb"` brings the old public address back.)
4. Manifests repository: set `APP_URL` to the `app_url` output of `envs/dev` (HTTPS), and set `APP_ENV: production` if you want, since the app can now see the scheme through `X-Forwarded-Proto`. New names (the random suffix changes) go in the same commit.
5. Browse to `app_url`. The certificate is self-issued, so the browser warns; that is expected ([ADR 0007](adr/0007-application-gateway-waf_v2-for-https.md)).

### If something does not come up

| Symptom | First thing to check |
|---|---|
| Gateway backend shows *Unhealthy* | `kubectl get svc -n shelter` shows `shelter-internal` with `10.20.0.100`; the gateway probes `/up` on port 80 |
| Gateway cannot read its certificate | The vault must allow trusted Microsoft services (`bypass = AzureServices`, already set), and the identity needs *Key Vault Secrets User* |
| Pods stay `ImagePullBackOff` or the node is `NotReady` after the firewall | Open the firewall log in Log Analytics (`AZFWApplicationRule`, action *Deny*) and add the denied name to `modules/firewall/main.tf` |
| A legitimate request returns 403 from the gateway | WAF log (`ApplicationGatewayFirewallLog`). Set `waf_mode = "Detection"` to stop blocking while you tune |
| `PublicIPCountLimitReached` | A free-trial subscription allows 3 public IPs per region (gateway, firewall, NAT gateway, and the cluster's own if it has no firewall). Use `firewall_sku = "Standard"` (one IP), create the cluster behind the firewall from the start, and as a last resort turn the NAT gateway off once the VM is set up |
| New nodes fail with `VMExtensionError_K8SAPIServerConnFail` after the firewall is on | The nodes now reach the API server from the firewall's public IP. It must be in `authorized_ip_ranges`; the code adds it |
| Changing `outbound_type` on a running cluster fails with a public IP error | The in-place switch needs a temporary public IP. Create or replace the cluster with `enable_firewall = true` from the start |
| A logged-in user gets 403 from the gateway, but `curl` works | WAF rule 942450 on a session cookie. The code excludes it for `laravel_session` and `XSRF-TOKEN`; for another cookie, add it to `waf_cookie_exclusions` |
| A one-off job stays `Pending` with `Insufficient memory` | Memory is *reserved* by requests, not used. Check `kubectl describe node`; Container Insights reserves about 860 Mi. Lower requests (Argo CD's are in `argocd/values.yaml`) or run the job with a smaller request |
| Container Insights makes the node run out of memory | The single node has little to spare; remove `log_analytics_workspace_id` from the `aks` module call |

### Destroy

The order is unchanged. The vault is purged with its backups on destroy (`purge_protected_items_from_vault_on_destroy`), and Defender plans return to Free. Allow another 15 to 20 minutes for the gateway and the firewall.

<!-- docs-nav:start -->
**[← Previous: Docker images](docker.md) | [Docs index](README.md) | [Next: Roadmap and status →](roadmap.md)**
<!-- docs-nav:end -->
