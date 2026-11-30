# Troubleshooting

<!-- docs-nav:start -->
**[← Previous: Implementation log](implementation-log.md) | [Docs index](README.md) | [Next: Cost and teardown →](cost-and-teardown.md)**
<!-- docs-nav:end -->

This article lists problems met while building this environment and how to resolve them. For the full story of each, see the [Implementation log](implementation-log.md#4-problems-and-fixes). The commands for the manual recoveries are in [Manual steps](manual-steps.md).

## 1. Read the deployment error

```powershell
terraform state list
terraform state show <address>
```

`terraform state show` prints a resource's last-known attributes, which is usually enough to see what Azure rejected.

## 2. Terraform

| Symptom | Cause | Fix |
|---|---|---|
| `No positional arguments are expected` on `init` | PowerShell splits `-backend-config=backend.hcl` at the dot | `terraform init "-backend-config=backend.hcl"` |
| `Module not installed` | A module was added; the local cache is out of date | `terraform init "-backend-config=backend.hcl"` again |
| `Error acquiring the state lock` and `force-unlock` says `terraformlockid was empty` | A run died or the connection reset, leaving the state blob leased | `az storage blob lease break --blob-name dev.terraform.tfstate --container-name tfstate --account-name <state account> --auth-mode login --lease-break-period 0` |
| `connection may have been reset` while saving state | Unreliable network to Azure Storage | Check for `errored.tfstate` in the folder; make a fresh `terraform plan` and apply that. Use a steadier connection |
| `Saved plan is stale` | The state changed after the plan was made | Discard the plan file and make a new one |
| 403 on `terraform init` right after the bootstrap | The role assignment on the state account has not propagated | Wait a minute or two and retry |
| `409 SkuNotAvailable` | Capacity is limited per region and SKU | `az vm list-skus --location <region> --size <size> --all -o table`, change the size, or the region (destroy first) |
| `Free Trial and Student account is forbidden for Azure Frontdoor resources` | Azure does not allow Front Door on a free-trial or student subscription | Use another approach for HTTPS (an in-cluster proxy with Let's Encrypt, or a self-signed certificate). If a failed apply already changed other resources, restore them with a fresh plan |
| A destroy stops with `HTTP response was nil; connection may have been reset` while saving state | The connection dropped; Azure has already deleted whatever finished | Check for `errored.tfstate` and that the state blob's lease is `available`, then run `terraform plan -destroy` again. It lists only what remains |
| Changing `location` moved nothing | Resources cannot move between regions | Destroy, change `location`, apply |

## 3. Azure CLI in PowerShell

| Symptom | Fix |
|---|---|
| A query prints nothing, or the command seems to echo itself | `&` and parentheses in a JMESPath query break in `az.cmd`. Output the data and sort or count it in PowerShell |
| A filtered command prints nothing | Run it without `--query` first: the JSON shape may differ from what you assumed |
| `az` sees the wrong IP, or a firewall says 403 after a while | Your public IP changed. Check `curl.exe -s https://checkip.amazonaws.com`, update `admin_ip`, apply |

## 4. Registry and images

| Symptom | Fix |
|---|---|
| `docker login` says `unauthorized` | Capture the token with `2>$null`, check `$token.Length` is about 1167, and pass it through `WSLENV` rather than a pipe |
| `docker push` says `unauthorized` later | The registry login lasts about 3 hours. Log in again |
| `ImagePullBackOff` | Check the image tag exists (`az acr repository show-tags`) and that AKS has `AcrPull` on the registry |

## 5. kubectl and Argo CD (WSL)

| Symptom | Fix |
|---|---|
| `kubectl` says `localhost:8080 was refused` | `KUBECONFIG` is not set. Export `KUBECONFIG=/mnt/c/Users/<you>/.kube/config`; in `wsl.exe -e bash -lc` commands set it inside the command |
| `kubectl` times out | The API server only admits `admin_ip`. Check your IP |
| Application shows `OutOfSync` or stays `Progressing` | `kubectl describe application shelter -n argocd`; a pod that is not ready keeps it `Progressing` |
| Argo CD UI does not load | The port-forward uses port 80 (`server.insecure` is on): `kubectl port-forward svc/argocd-server -n argocd 8080:80` |
| A pod stays `ContainerCreating` | `kubectl describe pod`; the usual cause is the Key Vault mount (see below) |

## 6. Pods, secrets and Workload Identity

| Symptom | Fix |
|---|---|
| Pod stuck on the secret volume mount | Confirm the pod has the label `azure.workload.identity/use: "true"`, the service account has the `azure.workload.identity/client-id` annotation, and the federated credential subject is `system:serviceaccount:shelter:shelter-app` |
| 403 from Key Vault | The role has not propagated (wait a few minutes), or the vault firewall does not admit the AKS subnet (service endpoint plus rule) |
| 403 `AuthorizationPermissionMismatch` from Blob Storage | The role on the container has not propagated, or it is missing |
| 403 `AuthorizationFailure` from Blob Storage | The storage firewall does not admit the AKS subnet. Check the `Microsoft.Storage` service endpoint on `snet-aks` |
| `AZURE_CLIENT_ID` and friends are missing in the pod | The workload identity label is missing from the pod template. (If your grep finds nothing, check the regex: `^AZURE_[A-Z_]*=`) |

## 7. Databases

| Symptom | Fix |
|---|---|
| A MySQL connection fails with an insecure-transport error | The app must pass a CA path: `DB1_SSL_CA` to `DB3_SSL_CA` set to `/etc/ssl/certs/ca-certificates.crt`, and the hostname must be the server's name, not an IP |
| `booking` fails but MySQL works | The MariaDB VM has no TLS. Do **not** set a CA for it. Check the NSG admits 3306 from the AKS subnet and the user's host pattern is `10.20.%` |
| A database name does not resolve | The private DNS zone is not linked to the VNet. Run `scripts/nettest.sh` from a pod |
| MariaDB VM cannot install packages | The NAT gateway is off (`enable_nat_gateway = false`) |

## 8. The app

| Symptom | Fix |
|---|---|
| Page loads but styling and scripts are missing | `APP_ENV=production` forces `https://` URLs over a plain-HTTP port-forward. Use `staging` until TLS is in front |
| `/` returns 403 from nginx | The web image must not use `try_files ... $uri/`; there is no `index.php` on its disk |
| Photos missing | Check `kubectl logs -n shelter deploy/shelter -c app`, that `IMAGES_DISK=images`, and that the blob exists |
| The public address gives `DNS_PROBE_FINISHED_NXDOMAIN` | `envs/platform` has not been applied, so no `shelter-public` Service exists. Apply it, then `kubectl get svc -n shelter` should show an external IP |
| The public address times out | Your IP is not the one allowed. Check `curl.exe -s https://checkip.amazonaws.com`, update `admin_ip` in `envs/platform/terraform.tfvars`, and apply again |
| The report-form map shows `API KEY REQUIRED` | Third-party basemap tiles. The app now uses OpenStreetMap tiles (image `v4` and later) |
| `db:check-connections` shows odd ports | The ports in that table are display text. The real ones are in the ConfigMap |

## 9. Edge, firewall and capacity

| Symptom | Cause | Fix |
|---|---|---|
| `PublicIPCountLimitReached` | A free-trial subscription allows 3 public IPs per region | Count them with `az network list-usages -l <region>`; use `firewall_sku = "Standard"`, create the cluster behind the firewall from the start, and as a last resort turn the NAT gateway off once the VM is set up |
| Nodes fail with `K8SAPIServerConnFail` after the firewall is on | The API server's authorized ranges do not include the firewall's public IP | Added by the code; check `authorized_ip_ranges` on the cluster |
| Gateway returns 403 to a browser but not to `curl` | OWASP rule 942450 matched a random-looking session cookie | `waf_cookie_exclusions` (default: `laravel_session`, `XSRF-TOKEN`). Confirm in the WAF log: `AzureDiagnostics | where Category == 'ApplicationGatewayFirewallLog'` |
| `AADSTS700213: No matching federated identity record` from GitHub Actions | The repository signs tokens with the immutable subject (`repo:<owner>@<id>/<repo>@<id>`) | Set `github_subject_prefix` in `bootstrap` to the `sub_claim_prefix` from `gh api repos/<owner>/<repo>/actions/oidc/customization/sub` |
| A pod stays `Pending`: `Insufficient memory`, though `kubectl top` shows free memory | The node's memory is reserved by requests, not used | `kubectl describe node` to see the reservation; lower requests |
| `terraform plan` right after apply shows a change on `snet-postgres` | Azure adds a `Microsoft.Storage` service endpoint to the PostgreSQL subnet itself | Declared in `modules/network` |
| `Invalid count argument ... cannot be determined until apply` | `count` or `for_each` depends on an ID that exists only after apply | Use a plain bool variable; `terraform validate` cannot catch this |
| `Error acquiring the state lock` straight after a failed apply | A connection reset left the lock, or a second Terraform run started | Check the blob's lease; if `available`, run again |
| A second VM cannot be created and `QuotaExceeded` says usage is 4 of 4 though a VM is deallocated | In this subscription a **deallocated VM still counts** against the regional vCPU quota (checked for ten minutes after deallocating) | Restore by swapping the failed VM's OS disk for the restored disk (`az vm update --os-disk`) instead of creating another VM |
| `az vm create` crashes with `RuntimeError: The content for this response was already consumed` | An Azure CLI bug that hides the real error (here: `QuotaExceeded`) | Run it again with `--debug` and read the `Code:` and `Message:` lines |
| A load test shows a few requests with no answer after 15 s while the rest are fast | Every request opens a new TLS connection, and the gateway's compute units handle only about 10 new handshakes a second each | Reuse connections (`loadtest.py --keepalive`), as a browser does. With keep-alive there were no errors at 10, 30 and 60 users |
| Throughput stops at about 33 pages a second whatever the PHP pool size | The node is CPU-bound (2 vCPUs); raising `pm.max_children` from 8 to 16 changed nothing measurable | Add CPU (a larger node needs quota) or reduce the work per page |
| `terraform validate` says `This object does not have an attribute named "..."` inside a `dynamic` block | In this provider version the argument is a list of objects, not a block, so the `dynamic` content cannot see `var` | Build the value instead: `network_rule_set = cond ? [{ ... }] : []` |
| A command passes `/` as an argument and gets `C:/Program Files/Git/` | Git Bash rewrites arguments that look like Unix paths | Run it from PowerShell, or set `MSYS_NO_PATHCONV=1` |
| A browser test suite hangs for tens of minutes in the container | Seen once (41 minutes, three tests passed, then nothing); not reproduced in five later runs, which each took 16 s. The cause is unknown | The runner stops a run after `TEST_TIMEOUT` seconds (default 900) and removes the container. Re-run it |
| `docker push` to the registry is refused after private endpoints are on | The registry firewall admits only `allowed_ip_ranges` | Push from the allowed IP; the GitHub-hosted image workflow cannot reach it |

<!-- docs-nav:start -->
**[← Previous: Implementation log](implementation-log.md) | [Docs index](README.md) | [Next: Cost and teardown →](cost-and-teardown.md)**
<!-- docs-nav:end -->
