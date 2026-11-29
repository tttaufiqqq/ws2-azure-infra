# 0008. Azure Firewall Basic for egress, not Standard

**Status:** accepted, 2026-11-28 (decisions 0001 to 0006 date from the build on 27 November 2026).

## Context

Outbound traffic from the cluster should be restricted to what it needs, but the credit is limited.

## Decision

Azure Firewall Basic with a policy that allows the AKS FQDN tag and a short list of names. The node subnet's default route points at it.

## Consequences

Basic costs about a third of Standard and still filters by FQDN. It has no TLS inspection or intrusion detection. The rules were derived from documentation and are untested here; the firewall log names anything denied.
