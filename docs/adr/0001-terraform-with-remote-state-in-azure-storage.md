# 0001. Terraform with remote state in Azure Storage

**Status:** accepted, 2026-11-28 (decisions 0001 to 0006 date from the build on 27/11/2026).

## Context

The environment must be rebuildable from code, and more than one root (bootstrap, dev, platform) needs the same state to be safe against loss.

## Decision

Terraform (`azurerm` ~> 4.0). State lives in a versioned Storage account with Entra ID authentication, created once by `bootstrap/` with local state and destroyed last.

## Consequences

Versioning and 7-day soft delete allow recovery of a damaged state. The state account is the one thing that must outlive everything else, which fixes the teardown order. Dropped connections while saving state were the main source of trouble (see the implementation log, 4.4, 4.5 and 4.20).
