# 0010. CI with OIDC and a read-only identity

**Status:** accepted, 2026-11-28 (decisions 0001 to 0006 date from the build on 27/11/2026).

## Context

Pull requests should show what Terraform would change without anyone storing a cloud credential in GitHub.

## Decision

A managed identity with federated credentials for the repository's main branch and pull requests, holding Reader on the subscription and write access to the state only. A separate manual workflow builds and pushes images.

## Consequences

A pull request can plan but never apply. Because the Key Vault and Storage firewalls admit only one IP, the plan runs state-only (`-refresh=false`); a full plan needs a self-hosted runner in the VNet.
