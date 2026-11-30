# Argo CD in Terraform, and the public address

## The questions

1. Why was the Argo CD GitOps setup "local" and not part of the cloud infrastructure?
2. Can the app be reached through an Azure link?

## Where Argo CD really runs

Argo CD always ran in the cloud: inside the AKS cluster, in the `argocd` namespace. The manifests it deploys live on GitHub. The local parts were only a working copy of those manifests on a PC, the Helm values file, and the way it was installed (by hand with `helm install`).

| Part | Where |
|---|---|
| Argo CD (controller, server, repo-server, redis) | In AKS |
| The manifests (what should run) | GitHub, `argocd-azure-ws2` |
| The running app | In AKS |
| Working copies and the Helm values file | The author's PC (and the infra repo) |
| The Argo CD web page | Reached with `kubectl port-forward`; not exposed publicly |

The fair criticism was that Argo CD was installed by hand, so Terraform did not know it existed and a rebuild meant repeating steps. That is now fixed.

## What changed: `envs/platform`

A second Terraform root builds everything that lives inside the cluster and belongs to the platform:

| Resource | Purpose |
|---|---|
| `helm_release.argocd` | Installs Argo CD (chart 10.20.0) with the trimmed values in `argocd/values.yaml` |
| `helm_release.apps` | The `argocd-apps` chart, which declares one `Application`: deploy `apps/shelter` from the manifests repo, with auto-sync, prune and self-heal |
| `kubernetes_namespace_v1.app` | The `shelter` namespace |
| `kubernetes_service_v1.public` | The public address (below) |

It is a separate root from `envs/dev` because a Kubernetes or Helm provider cannot be configured for a cluster that is created in the same apply. `envs/platform` only reads the cluster (through a data source) and keeps its own state file in the same storage account.

Because Argo CD had already been installed by hand, Terraform adopted it instead of creating it: the hand-made `Application` was deleted (which leaves the running app untouched), then `terraform import helm_release.argocd argocd/argocd` and `terraform import kubernetes_namespace_v1.app shelter`. The first plan was 2 to add, 1 to change, 0 to destroy.

## The public address

The `shelter-public` Service has type `LoadBalancer`, which makes Azure create a load balancer rule and a public IP. An annotation (`service.beta.kubernetes.io/azure-dns-label-name`) gives that IP a free DNS name:

```
http://ws2-shelter-gi5l.malaysiawest.cloudapp.azure.com
```

- **Plain HTTP.** No certificate. Do not send anything sensitive.
- **Locked to one IP.** `loadBalancerSourceRanges` makes Azure create a network security group rule that allows only `admin_ip` (and anything in `public_allowed_ips`). Checked: one allow rule from the owner's IP to the load balancer address. Everyone else is blocked by Azure's default deny.
- **`externalTrafficPolicy: Local`** keeps the real client address.
- **It is in Terraform, not in the manifests repo.** The manifests repo is public, and an IP address is not something to publish.
- Turn it off with `enable_public_endpoint = false` in `envs/platform/terraform.tfvars`.

![`NXDOMAIN` before the platform apply](../evidence/46-nxdomain-before-the-platform-apply.png)
*The browser showing `DNS_PROBE_FINISHED_NXDOMAIN` for the Azure name before `envs/platform` had been applied.*


## Why not HTTPS

A certificate needs either an ingress controller plus cert-manager (extra pods on a node that has little memory left), or Front Door (which costs more than the credit allows). The `cloudapp.azure.com` name is fine for a certificate from Let's Encrypt, so TLS is possible later. Until then the lock to one IP is what keeps the seeded `password` accounts from being open to the internet.

## Checked after the apply

- The name resolves to the load balancer's public IP.
- `/up`, the home page and a photo (`/media/animal_images/cat1.jpg`) all return 200 through the public address.
- The new `Application` is `Synced` and `Healthy`, and the app pods kept running through the change.
- The generated network security group rule allows only the owner's IP.

Not checked: access from a different network (the request would simply time out), which follows from the rule above.

![Platform apply](../evidence/49-platform-apply.png)
*`terraform apply` in `envs/platform`: 2 added, 1 changed, 0 destroyed, and the outputs. The allowed address is blurred.*

![The public address](../evidence/48-the-public-address.png)
*The app served at the public Azure address over HTTP ("Not secure"), from the owner's IP.*


## Order matters at teardown

`envs/platform` is destroyed first, then `envs/dev`, then `bootstrap`. The load balancer and its public IP are created by Kubernetes in the cluster's managed resource group, so Terraform should remove them while the cluster still exists.
