# Region and size choice

## The question

Why Malaysia West and `Standard_B2als_v2`, and what fits in a free-trial subscription?

## The constraints

| Constraint | Value | Source |
|---|---|---|
| Credit | $133.55 remaining, expires **02/12/2026** | Portal screenshot, 27/11/2026 |
| Regional vCPU quota | **4 total** per region | `az vm list-usage` |
| Earlier failure | `Standard_B2s` gave `SkuNotAvailable` in Southeast Asia | `azure-private-link-dns` implementation log |

## Why Malaysia West

- The earlier `azure-private-link-dns` project already deployed there successfully.
- Measured cost of that project: about $34.58 for roughly two days, with two regions, firewalls and Bastion running. About 72% of it was Azure Firewall.
- Availability checked for this project:

| Service | Result |
|---|---|
| AKS | default version 1.36 |
| PostgreSQL Flexible | Burstable `B1ms` and the `v2` burstable sizes |
| MySQL Flexible | Burstable `B1ms`, `B1s`, `B2s` and larger |
| VM | `B2als_v2` proven; v1 B-series (`B2s`, `B2ms`, `B1ms`, `B1s`) not offered |

## Why `Standard_B2als_v2`

- It is the size that deployed in Malaysia West last time: 2 vCPU, 4 GB, AMD, burstable.
- An AKS system node pool needs at least 2 vCPU and 4 GB, so this is also the smallest usable AKS node.
- The smallest size in this family is 2 vCPU. There is no 1-vCPU option.

![Malaysia West sizes](../evidence/03-malaysia-west-sizes.png)
*In Malaysia West the `Basv2` family has 4 vCPUs of quota, the PostgreSQL Burstable list includes `Standard_B1ms`, and the default AKS version is 1.36.*

![MySQL SKU query returning null](../evidence/04-mysql-sku-query-returning-null.png)
*`az mysql flexible-server list-skus` with a query that printed `"Skus": null` for every edition. The query shape was wrong, not the region (see [implementation log 4.2](../implementation-log.md#42-a-sku-check-printed-nothing)).*


## What fits in 4 vCPUs

| Component | vCPUs |
|---|---|
| AKS, 1 node | 2 |
| MariaDB VM | 2 |
| **Total** | **4 of 4** |

Consequences:

- No third VM: no self-hosted CI runner. Terraform runs from WSL instead.
- No second AKS node, so no multi-replica scheduling and no node surge during an AKS upgrade.
- Everything the app needs (nginx, php-fpm, Redis, ArgoCD) shares one 4 GB node. It fits at one replica each; the homelab's "x3" replicas do not fit.

If you want more room, move MariaDB into the cluster as a StatefulSet and give AKS two nodes. Same 4 vCPUs, but `booking` is then no longer on its own VM.

## What was cut from the original plan, and why

Azure Firewall, Front Door Premium, App Gateway for Containers, Bastion, Defender, Managed Grafana, ACR Premium and private AKS were dropped. They cost money per hour and add little to learning the heterogeneous-database and GitOps parts. Each can be added back as a module later.
