# Manual steps

<!-- docs-nav:start -->
**[← Previous: Load and zero-downtime testing](loadtesting.md) | [Docs index](README.md) | [Next: Restore drill →](restore-drill.md)**
<!-- docs-nav:end -->

This article lists the commands that had to be run by hand while building, testing and tearing down the environment: what each is for, when to use it, and the exact command. The normal path is in [Deploy](deploy.md); this is what to do when something leaves the normal path.

Shells: `az`, `terraform`, `gh` and `curl.exe` run in Windows PowerShell; `kubectl`, `helm` and `docker` run in WSL (`wsl.exe -e bash -lc '...'`). In a non-interactive WSL command, start with `export KUBECONFIG=/mnt/c/Users/<you>/.kube/config`. Replace `<suffix>` with the environment's random suffix (the last part of the Key Vault name, for example `rmgn`).

## 1. Recovering Terraform

### 1.1 A state lock that will not release

Symptom: `Error acquiring the state lock: state blob is already locked`, and `terraform force-unlock` says the lock ID is empty. Cause: a run was killed or a connection reset.

First check that no Terraform process is running (`Get-Process terraform`). Then:

```powershell
az storage blob show --account-name <state account> --container-name tfstate --name dev.terraform.tfstate --auth-mode login --query "{lease:properties.lease.state,status:properties.lease.status}"
az storage blob lease break --blob-name dev.terraform.tfstate --container-name tfstate --account-name <state account> --auth-mode login --lease-break-period 0
```

Use `platform.terraform.tfstate` for the platform root. A lease already `available` means the error was a transient network failure: run the command again.

### 1.2 A cluster that failed to create is still in Azure

Symptom: the apply fails creating the cluster (for example `VMExtensionProvisioningError`), and Terraform's state does not contain the cluster, but Azure shows it as `Failed`. A second apply would collide with it.

```powershell
az aks list -g rg-ws2-dev-myw-platform --query "[].{name:name,state:provisioningState}" -o table
az aks delete -g rg-ws2-dev-myw-platform -n aks-ws2-dev-myw --yes --no-wait
# wait until it is gone (about 3 minutes)
az aks list -g rg-ws2-dev-myw-platform --query "[].name" -o tsv
```

Then fix the cause and plan again.

### 1.3 Replacing the cluster

Needed when a setting cannot be changed in place (for example switching to user-defined routing under the free trial's public IP limit). The platform layer lives *inside* the cluster, so it is removed first and installed again afterwards.

```powershell
# 1. in WSL: stop Argo CD from recreating things
kubectl delete application shelter -n argocd

# 2. remove the platform layer
cd envs\platform
terraform plan -destroy "-out=destroy-platform.tfplan"
terraform apply destroy-platform.tfplan
# if the namespace is stuck Terminating, forget it: the cluster is about to go
terraform state rm kubernetes_namespace_v1.app

# 3. replace the cluster (read the plan: the cluster and its role assignments are replaced)
cd ..\dev
terraform plan "-replace=module.aks.azurerm_kubernetes_cluster.this" "-out=replace.tfplan"
terraform apply replace.tfplan

# 4. fresh credentials, then the platform layer again
az aks get-credentials -g rg-ws2-dev-myw-platform -n aks-ws2-dev-myw --overwrite-existing
cd ..\platform
terraform plan "-out=platform.tfplan"
terraform apply platform.tfplan
```

Workload Identity follows by itself: the federated credential is updated in step 3 with the new cluster's issuer.

## 2. The cluster layer by hand

### 2.1 A Helm release left in `failed` state

Symptom: `helm_release.argocd` fails with `installation failed`, and `helm list` shows the release as `failed`. Cause: an earlier apply timed out while a pod could not start (for example a blocked image registry). Fix the cause first, then:

```bash
helm list -A --all
helm uninstall argocd -n argocd
```

and run `terraform apply` for `envs/platform` again.

### 2.2 A one-off job that cannot be scheduled

Symptom: the job's pod stays `Pending` with `Insufficient memory`, though `kubectl top node` shows free memory. The scheduler counts *requests*, not use.

```bash
kubectl describe node | grep -A8 "Allocated resources"
kubectl get pods -A -o json | python3 -c '...'   # see scripts/tests for a version that lists requests per pod
```

The proper fix is to lower requests (Argo CD's are in `argocd/values.yaml`). To get past it once, run the job with a smaller request (limits unchanged):

```bash
sed -E 's/memory: 128Mi/memory: 24Mi/; s/cpu: 100m/cpu: 50m/' jobs/db-fresh-all.yaml > /tmp/job.yaml
kubectl delete job db-fresh-all -n shelter --ignore-not-found
kubectl apply -f /tmp/job.yaml
kubectl wait --for=condition=complete job/db-fresh-all -n shelter --timeout=420s
kubectl logs -n shelter job/db-fresh-all --tail=30
```

### 2.3 Make Argo CD look again

```bash
kubectl annotate application shelter -n argocd argocd.argoproj.io/refresh=hard --overwrite
kubectl get applications -n argocd
```

## 3. Images

Build both images from the local app repository and push them to the new registry (the registry name is a Terraform output). The token goes through `WSLENV`, not a pipe ([explainer 10](explainers/10-registry-login-commands.md)).

```powershell
$token = az acr login --name <registry> --expose-token --output tsv --query accessToken 2>$null
$env:ACR_TOKEN = $token; $env:WSLENV = "ACR_TOKEN"
wsl.exe -e bash -lc 'echo "$ACR_TOKEN" | docker login <registry>.azurecr.io --username 00000000-0000-0000-0000-000000000000 --password-stdin'
```

```bash
cd "/mnt/c/Users/<you>/.../ws2-azure-infra"
APP="/mnt/c/Users/<you>/Documents/Dev/Animal-Shelter-Workshop"
docker buildx build --load --target app --build-context cfg=app-build -f app-build/Dockerfile -t <registry>.azurecr.io/shelter-app:v4 "$APP"
docker buildx build --load --target web --build-context cfg=app-build -f app-build/Dockerfile -t <registry>.azurecr.io/shelter-web:v4 "$APP"
docker push <registry>.azurecr.io/shelter-app:v4
docker push <registry>.azurecr.io/shelter-web:v4
```

## 4. Pointing the manifests at a new environment

Every rebuild has a new random suffix, so these values change in the manifests repository (`apps/shelter/*.yaml` and `jobs/*.yaml`):

| What | Where it comes from |
|---|---|
| The suffix in the registry, Key Vault, storage account and database host names | `terraform output` in `envs/dev` |
| `clientID` and `azure.workload.identity/client-id` | `terraform output -json workload_identity` |
| `APP_URL` (HTTPS) | `terraform output app_url` |

```powershell
cd ..\ws2-azure-argocd
(Get-Content apps\shelter\configmap.yaml -Raw) -replace '<old suffix>','<new suffix>' | Set-Content apps\shelter\configmap.yaml -NoNewline
git diff                  # check: names and IDs only, no secrets
git add -A; git commit -m "Point the manifests at the rebuilt environment"
git push origin main
```

Commit with the GitHub no-reply address and without a co-author line.

## 5. Backup and restore

### 5.1 Take a backup now and watch it

```powershell
az backup protection backup-now -g rg-ws2-dev-myw-data -v rsv-ws2-dev-myw -c vm-ws2-dev-myw-mariadb -i vm-ws2-dev-myw-mariadb --backup-management-type AzureIaasVM --workload-type VM --retain-until 31-12-2026
az backup job list -g rg-ws2-dev-myw-data -v rsv-ws2-dev-myw -o table
az backup recoverypoint list -g rg-ws2-dev-myw-data -v rsv-ws2-dev-myw -c vm-ws2-dev-myw-mariadb -i vm-ws2-dev-myw-mariadb --backup-management-type AzureIaasVM --workload-type VM -o table
```

The first backup took about 27 minutes. The friendly names work for `-c` and `-i`.

### 5.2 Restore the recovery point to disks

Needs a scratch storage account (no vCPU quota is used):

```powershell
az storage account create -g rg-ws2-dev-myw-data -n strestore<suffix> -l malaysiawest --sku Standard_LRS --allow-blob-public-access false
az backup restore restore-disks -g rg-ws2-dev-myw-data -v rsv-ws2-dev-myw -c vm-ws2-dev-myw-mariadb -i vm-ws2-dev-myw-mariadb -r <recovery point name> --storage-account strestore<suffix> --target-resource-group rg-ws2-dev-myw-data --restore-mode AlternateLocation
az backup job show -g rg-ws2-dev-myw-data -v rsv-ws2-dev-myw -n <job name> --query properties.status
```

`CompletedWithWarnings` with `RestoreTemplateNotValidated` is expected under the 4 vCPU quota: the data and the OS disk (`<vm>-osdisk-<date>`) are restored; only the generated VM template cannot be validated. List the disks in PowerShell, not with a JMESPath filter (`az.cmd` breaks on braces).

### 5.3 A logical dump, and a restore into a scratch database

`az.cmd` breaks on quotes and parentheses in an inline script, so send a file:

```powershell
az vm run-command invoke -g rg-ws2-dev-myw-data -n vm-ws2-dev-myw-mariadb --command-id RunShellScript --scripts "@scripts/mariadb-dump.sh" --query "value[0].message" -o tsv
```

The restore drill's own script is in `scripts/tests/run-tests.ps1` (test B4) and in [Restore drill](restore-drill.md).

### 5.4 After a restore test: remove what Azure Backup left behind

This **must** be done before or after the destroy if a backup ran, or `AzureBackupRG_<region>_1` is left in the subscription holding snapshot storage. Azure Backup creates that group itself, so Terraform does not know it. It also cannot be deleted while a restore left a shared access signature open on the snapshot (`DiskRestorePointUsedByCustomer`: *Call EndGetAccess before deleting*).

```powershell
$sub = "<subscription id>"; $rg = "AzureBackupRG_malaysiawest_1"
az resource list -g $rg --query "[].name" -o tsv                       # the restore point collection
$c = "<collection name>"
az restore-point collection show -g $rg --collection-name $c --restore-points -o json   # the restore point name
$base = "https://management.azure.com/subscriptions/$sub/resourceGroups/$rg/providers/Microsoft.Compute/restorePointCollections/$c/restorePoints/<restore point>"
az rest --method get  --url "$base/diskRestorePoints?api-version=2024-03-02"           # the disk restore point name
az rest --method post --url "$base/diskRestorePoints/<disk restore point>/endGetAccess?api-version=2024-03-02"
az restore-point delete -g $rg --collection-name $c -n <restore point> --yes
az restore-point collection delete -g $rg --collection-name $c --yes
az group delete -n $rg --yes
```

The API version must be one the region supports; the error lists them (`2024-03-01` was refused, `2024-03-02` worked).

## 6. GitHub

### 6.1 Which OIDC subject does the repository use?

```powershell
gh api repos/<owner>/<repo>/actions/oidc/customization/sub
```

Copy `sub_claim_prefix` into `github_subject_prefix` in `bootstrap/terraform.tfvars`. A wrong value fails the login with `AADSTS700213`.

### 6.2 Set the repository variables, run the workflows, clean up

```powershell
cd bootstrap
$v = terraform output -json github_actions_variables | ConvertFrom-Json
foreach ($p in $v.PSObject.Properties) { gh variable set $p.Name --repo <owner>/<repo> --body $p.Value }
gh variable set ACR_NAME --repo <owner>/<repo> --body <registry>
# only the optional plan job needs these; use placeholders, never real values
gh variable set ADMIN_IP --repo <owner>/<repo> --body 203.0.113.10
gh variable set SSH_PUBLIC_KEY --repo <owner>/<repo> --body "<a throwaway public key>"
gh secret set TOYYIBPAY_KEY --repo <owner>/<repo> --body placeholder
gh secret set TOYYIBPAY_CATEGORY --repo <owner>/<repo> --body placeholder

gh workflow run terraform.yml --repo <owner>/<repo> --ref main
gh workflow run image.yml --repo <owner>/<repo> --ref main -f tag=ci-test -f app_ref=main
gh run list --repo <owner>/<repo> --limit 3
gh run view <id> --repo <owner>/<repo> --log-failed
```

After the teardown, delete them (they point at destroyed IDs): `gh variable delete <name> --repo ...` and `gh secret delete <name> --repo ...` for each one in `gh variable list` / `gh secret list`.

### 6.3 Repository description and topics

```powershell
gh repo edit <owner>/<repo> --description "<text>" --add-topic terraform --add-topic azure
```

## 7. Diagnosing

```powershell
# how many public IPs are left (a free trial allows 3 per region)
az network list-usages -l malaysiawest --query "[?name.value=='PublicIPAddresses']"

# what the WAF blocked, and which rule (Log Analytics; allow a few minutes of ingestion delay)
$ws = az monitor log-analytics workspace show -g rg-ws2-dev-myw-platform -n log-ws2-dev-myw --query customerId -o tsv
az monitor log-analytics query -w $ws --analytics-query "AzureDiagnostics | where Category == 'ApplicationGatewayFirewallLog' and TimeGenerated > ago(1h) | project TimeGenerated, action_s, ruleId_s, Message, requestUri_s | order by TimeGenerated desc | take 20" -o json

# what the firewall denied
az monitor log-analytics query -w $ws --analytics-query "AZFWApplicationRule | where Action == 'Deny' | summarize denied=count() by Fqdn | top 10 by denied desc" -o table

# gateway backend health
az network application-gateway show-backend-health -g rg-ws2-dev-myw-network -n agw-ws2-dev-myw --query "backendAddressPools[].backendHttpSettingsCollection[].servers[].{ip:address,health:health}" -o table
```

The first time `az monitor log-analytics query` is used it needs an extension: `az config set extension.use_dynamic_install=yes_without_prompt`.

## 8. Tests and evidence

```powershell
.\scripts\tests\run-tests.ps1                         # everything that can run
.\scripts\tests\run-tests.ps1 -Group edge,firewall    # some groups
.\scripts\tests\run-tests.ps1 -Only E10               # single tests
python scripts\tests\make-report.py                   # rebuild docs\testing.md and the evidence index
```

A screenshot of the site from a headless browser (certificate warning ignored). A second visit with the same profile sends the session cookies, which is what the WAF bug needed:

```powershell
$edge = "C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"
$a = @("--headless=new","--ignore-certificate-errors","--user-data-dir=$env:TEMP\shot","--window-size=1280,800","--virtual-time-budget=9000")
& $edge @a "--screenshot=home.png"  "https://<fqdn>/"
& $edge @a "--screenshot=login.png" "https://<fqdn>/login"
```

## 9. After the teardown

The destroy order is in [Cost and teardown](cost-and-teardown.md). Then check that nothing is left, from Azure's side:

```powershell
az group list --query "[].name" -o tsv                 # only NetworkWatcherRG; also AzureBackupRG_* if section 5.4 was skipped
az resource list -o table                              # only the Network Watchers
az network public-ip list --query "[].name" -o tsv     # none
az keyvault list-deleted --query "[].name" -o tsv      # none of this project's
az security pricing list -o json                       # Containers, KeyVaults, VirtualMachines back to Free
az backup vault list --query "[].name" -o tsv          # none
az rest --method get --url "https://management.azure.com/subscriptions/<id>/providers/Microsoft.Consumption/budgets?api-version=2023-05-01" --query "value[].name" -o tsv   # none
```

## 10. Cleaning up this PC

```bash
kubectl config delete-context aks-ws2-dev-myw
kubectl config delete-cluster aks-ws2-dev-myw
kubectl config delete-user clusterUser_rg-ws2-dev-myw-platform_aks-ws2-dev-myw
docker rmi $(docker images --format '{{.Repository}}:{{.Tag}}' | grep -E '^(<registry>\.azurecr\.io/|shelter-app:|shelter-web:)')
docker logout <registry>.azurecr.io
helm repo remove argo
```

```powershell
# in each of bootstrap, envs\dev, envs\platform
Remove-Item .terraform -Recurse -Force; Remove-Item *.tfplan
Remove-Item envs\dev\backend.hcl, envs\platform\backend.hcl, bootstrap\terraform.tfstate*
```

Do **not** use `docker image prune -a`: it deletes every unused image on the machine, including other projects'.

<!-- docs-nav:start -->
**[← Previous: Load and zero-downtime testing](loadtesting.md) | [Docs index](README.md) | [Next: Restore drill →](restore-drill.md)**
<!-- docs-nav:end -->
