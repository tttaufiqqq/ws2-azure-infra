# 0003. No stored credentials: Workload Identity and Key Vault CSI

**Status:** accepted, 2026-11-28 (decisions 0001 to 0006 date from the build on 27/11/2026).

## Context

The app needs database passwords and a payment key. Putting them in manifests or Kubernetes Secrets in Git is not acceptable.

## Decision

Pods become an Azure identity through a federated credential (`system:serviceaccount:shelter:shelter-app`) and read Key Vault through the CSI driver. Terraform generates the passwords and stores them in Key Vault; the manifests repository holds names only.

## Consequences

Nothing secret is in Git or in a pod spec. A new secret reaches pods only after a restart (implementation log 4.21).
