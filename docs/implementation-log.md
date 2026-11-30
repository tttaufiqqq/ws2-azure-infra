# Implementation log

<!-- docs-nav:start -->
**[← Previous: Roadmap and status](roadmap.md) | [Docs index](README.md) | [Next: Troubleshooting →](troubleshooting.md)**
<!-- docs-nav:end -->

This log records how the environment was built on 27/11/2026, what failed, and why each decision was made.

## 1. Goal

Move the Laravel WS2 shelter system from a Proxmox and k3s homelab to Azure as a learning project, on a free-trial subscription. The requirements were:

- Keep the app's five database connections and three engines working, including the MariaDB stored procedures and triggers.
- No public endpoints on the databases, and no credential stored in the cluster or in Git.
- Define everything as code so the environment can be destroyed and rebuilt.
- Deploy the app with GitOps (Argo CD).

## 2. Decisions

| Decision | Choice | Reason |
|---|---|---|
| IaC tool | Terraform (`azurerm` ~> 4.0, 4.81 used) | Same tool as the homelab, one small module per layer |
| State | Azure Storage with Entra ID auth, versioned | Replaces MinIO; bootstrapped once with local state |
| Region | Malaysia West (`malaysiawest`) | Close to the user; the same size had worked there in an earlier project |
| VM size | `Standard_B2als_v2` for the node and the VM | Older B-series sizes are not offered in this region; 2 + 2 vCPUs is the whole 4 vCPU quota |
| Network | One VNet, delegated subnets | Hub and spoke needs a firewall, Bastion and a runner, which the credit and quota cannot carry |
| Compute | AKS with one node, public API limited to one IP | A private API needs a runner inside the network |
| Secrets | Key Vault CSI + Workload Identity | No password or token stored in pods |
| App delivery | Argo CD from a separate public repo | Git as the source of truth; the repo holds names, never secrets |
| MySQL TLS | App passes a CA path; server keeps TLS required | Keeps the server secure; costs a small app change |
| Photos | Private Blob Storage, app streams them | No keys, no public access; replaces Cloudinary |

## 3. Timeline

| Step | What happened | Result |
|---|---|---|
| 0 | Earlier project: a VM in Southeast Asia failed with `SkuNotAvailable` for `Standard_B2s` | Led to checking quota and SKUs in every candidate region first |
| 1 | Checked vCPU quota in five regions | 4 vCPUs per region everywhere; Malaysia West chosen |
| 2 | Checked SKUs in Malaysia West | `Standard_B2als_v2` available; PostgreSQL and MySQL Burstable `B1ms` available; AKS 1.36 available |
| 3 | Wrote and validated the Terraform: bootstrap, network, databases, ACR, Key Vault, AKS | `terraform validate` clean |
| 4 | Applied `bootstrap/` | State account created |
| 5 | Applied `envs/dev` | Interrupted by a network reset while saving state; recovered with a fresh plan (see 4.5) |
| 6 | Verified MariaDB, Key Vault and the in-cluster network | MariaDB set up through a run-command; all three database hosts reachable from a pod |
| 7 | Added Key Vault CSI, Workload Identity, a service endpoint and the app key | Applied, CSI pods running |
| 8 | Installed Argo CD with Helm, trimmed for one node | Four pods running, node memory 62% |
| 9 | Wrote the Dockerfile and built two images | 291 MB and 83 MB; a bug found by testing (see 4.14) |
| 10 | Wrote the manifests; pushed to the public repo | Argo CD synced; both pods running |
| 11 | Ran `db:check-connections` | 5/5 databases connected, including TLS to MySQL |
| 12 | Ran `db:fresh-all --seed` as a one-off job | All five databases migrated and seeded |
| 13 | Moved photos from Cloudinary to private Blob Storage | Storage account applied; write, read and delete tested from a pod |
| 14 | Re-seeded; browsed the app; uploaded a photo through the form | Photos served by the app; the new upload confirmed in storage |
| 15 | Fixed the report-form map (third-party tiles) and shipped `v4` | Both pods running `v4` |
| 16 | Moved Argo CD, its `Application` and a public load balancer into Terraform (`envs/platform`); adopted the hand-installed Argo CD with `terraform import` | Plan was 2 to add, 1 to change, 0 to destroy; `http://ws2-shelter-gi5l.malaysiawest.cloudapp.azure.com` serves the app to the owner's IP only |
| 17 | Tried to add Azure Front Door for HTTPS | Refused on a free-trial subscription; everything reverted (see 4.19) |
| 18 | Destroyed everything: `envs/platform` (4), `envs/dev` (51, in two runs after a connection reset), `bootstrap` (5) | Every state file empty; the subscription holds only Azure's own `NetworkWatcherRG` |

## 4. Problems and fixes

### 4.1 `SkuNotAvailable`

An earlier VM in Southeast Asia could not use `Standard_B2s`. Capacity is limited per region and per SKU, so quota and SKUs were checked in every candidate region before any Terraform ran. In Malaysia West the v1 B-series (`B1s`, `B1ms`, `B2s`, `B2ms`) are not offered at all; `Standard_B2als_v2` is.

### 4.2 A SKU check printed nothing

`az mysql flexible-server list-skus ... --query ...` returned an empty result and looked like "MySQL is not available". The query path was wrong: the MySQL CLI returns a different JSON shape from the PostgreSQL one. Running it without `--query` (`-o table`) showed the SKUs. Lesson: when a filtered command prints nothing, run it unfiltered before concluding anything.

![MySQL SKU query returning null](evidence/04-mysql-sku-query-returning-null.png)
*`az mysql flexible-server list-skus` with a query that printed `"Skus": null` for every edition. The query shape was wrong, not the region (see [implementation log 4.2](implementation-log.md#42-a-sku-check-printed-nothing)).*


### 4.3 PowerShell split `-backend-config=backend.hcl`

`terraform init -backend-config=backend.hcl` failed with "No positional arguments are expected". PowerShell splits an argument at the dot. Quote it: `terraform init "-backend-config=backend.hcl"`. The same applies to `"-out=plan.tfplan"`.

### 4.4 A stuck state lock

A connection reset while `init` released the state lock left the blob leased but with no lock ID: `terraform plan` said "state blob is already locked" and `terraform force-unlock` said `blob metadata "terraformlockid" was empty`. The fix was to break the lease directly:

```powershell
az storage blob lease break --blob-name dev.terraform.tfstate --container-name tfstate --account-name <state account> --auth-mode login --lease-break-period 0
```

See [explainer 05](explainers/05-state-locking-and-the-stuck-lease.md).

### 4.5 A connection reset in the middle of `apply`

The first `apply` failed with `Error: executing request: Put ... HTTP response was nil; connection may have been reset` while saving state. No `errored.tfstate` file was written. Re-applying the saved plan failed with "Saved plan is stale", because part of the state had been saved. The recovery was a fresh `terraform plan`, which listed only what was missing, and `apply` of that. A final `terraform plan` reported no changes. After the second reset the network was the suspect; keep the machine awake and on a steady connection during an apply.

![Connection reset and stale plan](evidence/15-connection-reset-and-stale-plan.png)
*The first apply failing with `HTTP response was nil; connection may have been reset` while saving state, then `Saved plan is stale` when the same plan is applied again.*

![Second apply of `plan2.tfplan`](evidence/14-second-apply-of-plan2-tfplan.png)
*The second apply after the reset: 3 added, 1 changed, 0 destroyed. The three database passwords were created in Key Vault. Subscription IDs are blurred.*


### 4.6 `Module not installed`

Adding a module made the local cache out of date. Terraform keeps state in Azure but providers and modules in the working directory, so `terraform init "-backend-config=backend.hcl"` is needed again after adding a module. See [explainer 09](explainers/09-state-vs-working-directory.md).

![`Module not installed`](evidence/24-module-not-installed.png)
*`terraform plan` failing with `Module not installed` for `workload_identity`; `terraform init` fixes it.*


### 4.7 Docker login to the registry failed

`az acr login --expose-token` prints two warning lines, which ended up inside the `$token` variable in PowerShell and made Docker answer `unauthorized`. Adding `2>$null` fixed it. Passing the token to WSL through `WSLENV` is more reliable than piping it, because piping can add bytes depending on the PowerShell encoding. See [explainer 10](explainers/10-registry-login-commands.md).

### 4.8 Long commands broke when pasted

A terminal wrapped long commands inside quotes, so the shell on the other end saw a broken command twice (a MariaDB check over `az vm run-command`, and the in-cluster network test). The fix was to put the logic in a script file (`scripts/check-mariadb.sh`, `scripts/nettest.sh`) and send the file.

![No changes, then an inline-script error](evidence/13-no-changes-then-an-inline-script-error.png)
*`terraform plan` reporting no changes, then an inline `az vm run-command invoke` failing with `Unterminated quoted string`.*

![MariaDB check](evidence/18-mariadb-check.png)
*`scripts/check-mariadb.sh` run through `az vm run-command`: MariaDB 10.11.14 active and listening on 3306, the `booking` database present, and the app user limited to host `10.20.%`. The password hash is blurred.*

![In-cluster network test](evidence/19-in-cluster-network-test.png)
*`scripts/nettest.sh` run in a pod: each database name resolves to a private address and the connection succeeds (5432 for PostgreSQL, 3306 for both MySQL and MariaDB).*


### 4.9 `az` queries with `&` or `(@)` failed silently

In PowerShell, the `az.cmd` wrapper treats `&` and parentheses in a JMESPath query as shell syntax, and `2>$null` hid the error. Queries such as `sort_by([],&properties.lastModified)` and `length(@)` returned nothing. List the data and sort or count it in PowerShell instead.

### 4.10 Provider deprecations

Two arguments were renamed in the provider: `parent_id` became `user_assigned_identity_id` on the federated credential, and `resource_manager_id` became `id` on the storage container. Both worked but warned; both were changed.

### 4.11 The Argo CD chart has no switch for ApplicationSet

`applicationSet.enabled: false` did nothing in chart 10.20.0; the controller was still in the rendered output. `applicationSet.replicas: 0` was used instead. Rendering the chart with `helm template` before installing caught it.

### 4.12 `kubectl` found no cluster from a non-interactive WSL shell

Commands run through `wsl.exe -e bash -lc` did not load `~/.bashrc`, so `KUBECONFIG` was unset and `kubectl` fell back to `localhost:8080`. Export `KUBECONFIG=/mnt/c/Users/<you>/.kube/config` explicitly in such commands.

### 4.13 The app forced `https://` in production

`AppServiceProvider` calls `URL::forceScheme('https')` when `APP_ENV=production` (written for a proxy that terminates TLS). Over a plain-HTTP port-forward that would break every link. The cluster sets `APP_ENV=staging` until TLS is in front.

### 4.14 nginx returned 403 for the home page

The first nginx config used `try_files $uri $uri/ /index.php?...`. The web image has no PHP files, so for `/` nginx matched the directory, found no index file, and answered 403 instead of passing the request to PHP. Removing `$uri/` fixed it. Found by running both containers together before any deploy.

### 4.15 MySQL refused unencrypted connections

Azure MySQL requires TLS, and the app's connections sent no SSL option. The fix was in the app: each MySQL connection reads an optional CA path from `DB1_SSL_CA` to `DB3_SSL_CA`. The system CA bundle in the image already contains the roots that sign Azure's certificates. See [explainer 08](explainers/08-ssl-tls-and-the-mysql-choice.md).

### 4.16 The report-form map showed "API KEY REQUIRED"

The pin map on the report form used a CARTO basemap that now needs an API key. Every other map in the app already used OpenStreetMap tiles; this one was switched to match. Not an Azure issue.

![Map tiles needing an API key](evidence/42-map-tiles-needing-an-api-key.png)
*The report form's pin map showing `API KEY REQUIRED` tiles from a third-party provider, before the switch to OpenStreetMap.*

![Map and photos](evidence/41-map-and-photos.png)
*The report details with the OpenStreetMap map and the two photos.*


### 4.17 The public name did not resolve (`NXDOMAIN`)

Browsing to the Azure name right after writing the Terraform gave `DNS_PROBE_FINISHED_NXDOMAIN`. The name only exists once Azure has built the load balancer, and nothing had been applied yet: no `platform.terraform.tfstate` in the state account, no `shelter-public` Service. Applying `envs/platform` created it within seconds, and it resolved straight away.

![`NXDOMAIN` before the platform apply](evidence/46-nxdomain-before-the-platform-apply.png)
*The browser showing `DNS_PROBE_FINISHED_NXDOMAIN` for the Azure name before `envs/platform` had been applied.*


### 4.18 Terraform had to adopt a hand-installed Argo CD

Argo CD was first installed with `helm install`, so creating it again from Terraform would have collided. The fix was `terraform import helm_release.argocd argocd/argocd` and `terraform import kubernetes_namespace_v1.app shelter`, after deleting the hand-made `Application` (which leaves the running app untouched). A separate root (`envs/platform`) is needed because a Kubernetes provider cannot be configured for a cluster created in the same apply.

### 4.19 Azure Front Door is not allowed on a free-trial subscription

Front Door Standard was added for HTTPS. The apply failed creating the profile: `BadRequest: Free Trial and Student account is forbidden for Azure Frontdoor resources.` It had already switched the load balancer to "Front Door only" (the Service change ran first), so the public address went down until a second apply restored the IP allow-list. All Front Door code, the nginx changes it needed and the images built for it were removed. Lesson: check what a subscription type may create before designing around a paid service.

### 4.20 A connection reset during the big destroy

The `envs/dev` destroy removed the cluster, databases, VM, registry, Key Vault and storage, then failed saving state: `Put ... dev.terraform.tfstate: HTTP response was nil; connection may have been reset`. There was no `errored.tfstate` and the blob's lease was `available`, so nothing was stuck. A fresh `terraform plan -destroy` found that Azure had already deleted most things and listed only the 10 that were left (the network, DNS zones and two resource groups); applying that finished the job.

### 4.21 New secrets did not reach the running pods

The ToyyibPay sandbox key and category were added to Key Vault after the pods were already running. The Key Vault CSI driver mounts and syncs secrets when a pod starts, so the running pods kept the old environment. `kubectl rollout restart deploy/shelter deploy/shelter-scheduler -n shelter` started new pods that mounted the new values.

![Restart after adding secrets](evidence/50-restart-after-adding-secrets.png)
*`kubectl rollout restart` of both Deployments after the ToyyibPay secrets were added, with the new pods coming up.*

## 5. What was not tried

A rebuild from scratch after the destroy (the destroy itself worked, and is recorded above), backup and restore, any failure of a database or the node, and the app's automated test suite.

## 6. The second build: the added layers, deployed and tested (30/11/2026)

The environment was rebuilt with the layers written after the first build: the Application Gateway WAF, monitoring, backup, the egress firewall, policy and Defender, and GitHub Actions. Then every claim was turned into a test ([Testing](testing.md)): 70 tests, with the output of each saved as evidence.

| Step | What happened |
|---|---|
| 1 | `terraform plan` failed before anything was created: four modules decided what to build from a value that does not exist until apply. Fixed with plain switches. |
| 2 | `envs/dev` applied: 78 resources, no errors. `envs/platform` applied: 4. |
| 3 | The new cluster had no room for the migration job: the node's memory was 98% *reserved*. Container Insights reserves about 860 Mi, and Argo CD asked for four times what it uses. Argo CD's requests were lowered. |
| 4 | The first test run: 28 of 39 passed. Several of the failures were bugs in the tests themselves; the real ones were the PostgreSQL subnet drift and the memory reservation. |
| 5 | GitHub Actions could not sign in to Azure: this repository uses an immutable OIDC subject. Fixed in `bootstrap`; both workflows then passed. |
| 6 | A browser screenshot of `/login` showed a 403 from the WAF, though `curl` had passed every test. The WAF log named rule 942450 matching Laravel's session cookie. Reproduced as a failing test (E10), fixed with a narrow exclusion. |
| 7 | The firewall failed to create: a free-trial subscription allows 3 public IPs per region. It was changed to the Standard SKU (one IP) with the NAT gateway off. |
| 8 | Switching the running cluster to user-defined routing failed: it needs a temporary fourth public IP. The cluster was replaced instead, which exposed two more things: the API server's allow-list must include the firewall's public IP, and one image registry (`ecr-public.aws.com`) was missing from the firewall's list. |
| 9 | Alerts, the budget and Defender were applied with a placeholder address on a reserved example domain; all three were then checked. |
| 10 | A final run of every test against the final environment: 70 of 70 pass. |
| 11 | Teardown in the usual order: platform (4), dev (91), bootstrap (10). A check from Azure's side found one orphan, `AzureBackupRG_malaysiawest_1`, which needed its snapshot's open access ended through the REST API before it could be deleted. Only Azure's `NetworkWatcherRG` remains. The commands for the manual steps are in [Manual steps](manual-steps.md). |

The nine findings, and the bugs in the tests, are in [Testing](testing.md#4-what-testing-found).

## 7. The third build: the remaining items (30/11/2026)

Built to close what the second build left open: private endpoints, the nightly reconciliation job, failure and load tests, a full restore, and the app's own tests. 89 tests were recorded in all ([Testing](testing.md)).

| Step | What happened |
|---|---|
| 1 | Built with the firewall, NAT gateway and gateway together from the first apply: 105 resources, no errors, exactly 3 public IPs. Before that, a read-only plan caught a registry argument that is a list in this provider version, not a block. |
| 2 | Private endpoints for Key Vault, Blob Storage and the registry (Premium). The AKS subnet was removed from their firewalls, and the app kept working: secrets, photos and image pulls all used the private path (P1 to P5). |
| 3 | `db:audit-orphans` and a nightly CronJob were written in the app and manifests repositories. It passes on a consistent database and fails on a planted orphan (J1, J2). |
| 4 | The app's own suite ran against throwaway PostgreSQL, MySQL and MariaDB containers: 377 tests pass. One existing test had a faulty helper, fixed in the app. The 7 browser tests pass when run directly but stalled once in the harness (T2). |
| 5 | Failure tests: a killed pod, a rebooted node (285 s to full recovery), stopped MySQL (298 s) and PostgreSQL (279 s) servers, a restarted VM (44 s). The site stayed up in the partial outages and no pod restarted (R1 to R5). |
| 6 | Load: about 33 pages a second, bound by the node's CPU, not by PHP workers; 0 errors with connection reuse. A first reading blamed the PHP pool, and that change was reverted. |
| 7 | Full restore from a recovery point: the VM booted from the restored disk with the backed-up data and without what was written later (B6). A deallocated VM still counts against the vCPU quota here, so the restore swaps the OS disk instead of creating a second VM. |
| 8 | Teardown: platform (4), dev (105), bootstrap (10), then the Azure Backup resource group, whose open snapshot access had to be ended first. A check from Azure's side found only `NetworkWatcherRG`, no public IPs and none of our vaults. |

## 8. Evidence by step

Screenshots taken while building, in the order they were made. All of them are listed, with captions, in the [evidence index](evidence/README.md).

### Workload Identity and Key Vault CSI (timeline step 7)

![Apply complete](evidence/26-apply-complete.png)
*That apply finished: 5 added, 3 changed, 0 destroyed, with the `parent_id` deprecation warning. Subscription IDs are blurred.*

![Key Vault CSI pods](evidence/27-key-vault-csi-pods.png)
*The Key Vault CSI driver and Azure provider pods running in `kube-system`.*

![Plan after the change](evidence/29-plan-after-the-change.png)
*`terraform plan` after the apply: "No changes". Resource IDs are blurred.*

### The app running (timeline steps 11 to 14)

![Application healthy, 5/5 databases](evidence/31-application-healthy-5-5-databases.png)
*`kubectl get applications` showing `shelter` Synced and Healthy, and `php artisan db:check-connections` reporting 5/5 databases online.*

![Fresh migration job](evidence/32-fresh-migration-job.png)
*The one-off `db-fresh-all` job dropping tables in all five databases and running the migrations.*

![Landing page](evidence/38-landing-page.png)
*The app's landing page through a port-forward on `localhost:8081`.*

![Report with photos](evidence/39-report-with-photos.png)
*The admin view of report #40 with its two photos, served from Blob Storage through `/media`. The reporter's email is blurred.*

<!-- docs-nav:start -->
**[← Previous: Roadmap and status](roadmap.md) | [Docs index](README.md) | [Next: Troubleshooting →](troubleshooting.md)**
<!-- docs-nav:end -->
