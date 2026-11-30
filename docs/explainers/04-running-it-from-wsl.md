# Running it: Windows for Azure, WSL for Kubernetes

## The question

How do I set up the tools and deploy this, step by step?

## Which shell does what

| Shell | Tools | Used for |
|---|---|---|
| **Windows PowerShell** | `az`, `terraform` | Everything that creates or changes Azure resources |
| **WSL (Ubuntu)** | `kubectl`, `helm`, `docker` | Everything that talks to the cluster or builds containers |

The two sides meet at one file: the kubeconfig. `az aks get-credentials` (Windows) writes it to `C:\Users\taufi\.kube\config`, and WSL reads that same file through `/mnt/c/...`. Nothing else needs to be shared, and you never run `az login` in WSL.

## 1. Windows: sign in and gather values

```powershell
az login
az account show --query "{name:name,id:id}" -o table
```

```powershell
az account show --query id -o tsv                      # subscription_id
(Invoke-RestMethod https://api.ipify.org)              # admin_ip
Get-Content $env:USERPROFILE\.ssh\id_ed25519.pub       # ssh_public_key
```

If there is no SSH key yet: `ssh-keygen -t ed25519`.

## 2. Windows: bootstrap the state storage (once)

```powershell
cd "C:\Users\taufi\Documents\UTeM\Degree\Year 4 Sem 1\Azure Cloud Projects\ws2-azure-infra\bootstrap"
terraform init
terraform apply -var="subscription_id=<your id>"
terraform output backend_config
```

## 3. Windows: deploy the environment

```powershell
cd ..\envs\dev
Copy-Item terraform.tfvars.example terraform.tfvars     # fill in the three values
Copy-Item backend.hcl.example backend.hcl               # paste from backend_config
terraform init -backend-config=backend.hcl
terraform plan -out=plan.tfplan
terraform apply plan.tfplan
```

Read the plan before applying. Expect roughly 10 to 25 minutes; AKS and the Flexible Servers are the slow parts.

## 4. Windows: fetch the cluster credentials

```powershell
az aks get-credentials -g rg-ws2-dev-myw-platform -n <aks name from outputs>
```

The AKS name is in `terraform output aks_name`. This writes `C:\Users\taufi\.kube\config`.

![Cluster credentials](../evidence/16-cluster-credentials.png)
*`az aks get-credentials` merging the new cluster into the kubeconfig.*


## 5. WSL: install the tools that are missing

`kubectl` and `helm` are not installed yet. `docker` already is (29.7.0).

```bash
# kubectl
curl -LO "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
sudo install -o root -g root -m 0755 kubectl /usr/local/bin/kubectl && rm kubectl

# helm
curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash

kubectl version --client
helm version
```

![kubectl and helm in WSL](../evidence/17-kubectl-and-helm-in-wsl.png)
*Installing kubectl and helm in WSL, then `kubectl get nodes` showing the one node `Ready` on v1.36.5.*


## 6. WSL: point kubectl and helm at the Windows kubeconfig

Add this to `~/.bashrc`:

```bash
export KUBECONFIG=/mnt/c/Users/taufi/.kube/config
```

Then `source ~/.bashrc` and check:

```bash
kubectl get nodes
```

It works without `kubelogin` because the cluster uses its local admin account (the default). If you later switch the cluster to Entra-only login, install `kubelogin` in WSL and in Windows.

The API server only accepts your public IP (`admin_ip`). WSL shares the Windows machine's connection, so it comes from the same address. If your IP changes, update `admin_ip` and re-apply.

## 7. Building images

Two options, and the first needs no Docker at all:

```powershell
az acr build -r <acr name> -t shelter-app:v1 <path to the folder with a Dockerfile>
```

or in WSL, `docker build` and `docker push` after `az acr login -n <acr name>` has been run in Windows. Docker in WSL does not see the Windows `az` login, so for pushing from WSL use `az acr login --expose-token` and `docker login`, or just use `az acr build`.

## 8. Tear down (Windows)

```powershell
cd envs\dev;    terraform destroy
cd ..\..\bootstrap; terraform destroy        # last
```

Then check the portal for leftovers: the AKS-managed `MC_*` resource group should be gone, and no `rg-ws2-*` groups should remain.

## Watching the budget

The credit expires 02/12/2026 and the subscription pauses services when it runs out. Create a budget alert in Cost Management before the first apply, and do not click "Upgrade to pay-as-you-go" unless you mean to.
