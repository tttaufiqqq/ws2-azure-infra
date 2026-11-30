# 0011. Private endpoints for Key Vault, Blob Storage and the registry

**Status:** accepted, 2026-11-30 (built and tested in the third build).

## Context

The cluster reached Key Vault and Blob Storage through service endpoints on the node subnet. That keeps the traffic on Azure's network, but each service still has a public address, with a firewall filtering who may use it. The registry had no firewall at all (the Basic SKU cannot have one, and cannot have a private endpoint).

## Decision

A private endpoint for each of the three, in a subnet of its own (`snet-pe`), each with a private DNS zone linked to the VNet, so that the services' normal names resolve to private addresses inside the VNet. The registry becomes **Premium** (about $1.67 a day instead of $0.17), which is what allows both the private endpoint and a firewall.

When endpoints are on, the AKS subnet is **removed** from the Key Vault and Storage firewalls, and the registry's firewall defaults to deny with only the admin's IP allowed. That makes the test meaningful: the app can only keep working if its traffic really takes the private path.

The admin's PC keeps reaching the three services over their public addresses from the allowed IP (Terraform and the image push need it), so the firewalls are narrowed, not shut.

## Consequences

- Verified by tests P1 to P5: the endpoints are approved, the three names resolve to `10.20.5.x` from inside the cluster, and after the AKS subnet rules were removed the app still read its secrets from Key Vault after a restart, wrote and read a blob, and pulled a fresh image with `imagePullPolicy: Always`.
- The GitHub-hosted image workflow cannot push to a registry whose firewall admits only one IP. Pushing from the admin's PC works; a self-hosted runner in the VNet would be needed for CI pushes.
- This is not a private cluster. The API server is still public, restricted to the admin's IP and the firewall's address, because a private API server needs a runner inside the network and the 4 vCPU quota has none to spare.
- Cost: the Premium registry, plus the endpoints (small hourly charges and data).
