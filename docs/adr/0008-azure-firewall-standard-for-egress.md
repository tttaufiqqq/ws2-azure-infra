# 0008. Azure Firewall for egress: Standard SKU, with the API server's allow-list updated

**Status:** accepted, 2026-11-30 (revised after the first deployment; the first version chose the Basic SKU).

## Context

Outbound traffic from the cluster should be limited to what it needs. Two constraints from the subscription decided the design:

- The credit is limited, so the cheaper Basic SKU (about $0.40 an hour against about $1.25) was the first choice.
- A free-trial subscription allows **3 public IP addresses per region**. The Application Gateway uses one, the cluster's own outbound load balancer uses one, and the NAT gateway for the MariaDB VM uses one. Basic needs two more (a data address and a management address).

## Decision

Azure Firewall **Standard**, which needs one address. The cluster is created with user-defined routing from the start, so it never has an outbound address of its own. The SKU is a variable (`firewall_sku`).

In the second build the NAT gateway was removed to make room, because the cluster had been created before the firewall and already held an address. The third build created the firewall with the cluster from the first apply and kept all three addresses (gateway, firewall, NAT gateway): 105 resources, no errors.

The firewall's public IP is added to the API server's authorized IP ranges. Once nodes leave through the firewall, that is the address the API server sees them from; without it the nodes cannot join and the cluster fails with `VMExtensionError_K8SAPIServerConnFail`.

## Consequences

- Switching a running cluster to user-defined routing in place needs a temporary public IP, which the limit does not allow. The cluster has to be created that way (or replaced), so the firewall is a decision for the first deploy, not something to add later without recreating the cluster.
- Without the NAT gateway the MariaDB VM cannot install packages, so it can only be removed once the VM is set up.
- Standard costs about three times Basic. For a few hours of testing that is a few dollars.
- Basic is possible only if the NAT gateway is off and the cluster is already on user-defined routing.
- The allow-list was derived from documentation and tested ([Testing](../testing.md), group F). Anything the nodes need that is not on it fails; the firewall log names the denied name.
