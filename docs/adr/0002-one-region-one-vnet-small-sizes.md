# 0002. One region, one VNet, small sizes

**Status:** accepted, 2026-11-28 (decisions 0001 to 0006 date from the build on 27/11/2026).

## Context

A free-trial subscription has 4 vCPUs per region and a fixed credit. The original plan assumed a hub-and-spoke landing zone with a runner VM.

## Decision

Malaysia West, one VNet with delegated subnets, `Standard_B2als_v2` for both the AKS node and the MariaDB VM (2 + 2 vCPUs).

## Consequences

No runner VM, no second node, no replicas. Older B-series sizes are not offered in this region, which was found by checking quota and SKUs first.
