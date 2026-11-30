# 0006. Argo CD from a separate public repository, installed by Terraform

**Status:** accepted, 2026-11-28 (decisions 0001 to 0006 date from the build on 27/11/2026).

## Context

Git should be the source of truth for the app, but values such as the admin IP must not be public.

## Decision

Argo CD and its single `Application` are installed by `envs/platform`; the app's manifests live in their own public repository. Anything environment-specific stays in Terraform.

## Consequences

A separate root is needed because the Kubernetes and Helm providers cannot be configured for a cluster created in the same apply.
