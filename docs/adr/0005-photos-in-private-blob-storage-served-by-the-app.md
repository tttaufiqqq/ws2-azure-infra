# 0005. Photos in private Blob Storage, served by the app

**Status:** accepted, 2026-11-28 (decisions 0001 to 0006 date from the build on 27/11/2026).

## Context

Photos were on Cloudinary, a third party outside Azure.

## Decision

A private container with shared keys disabled; the pod writes with its Workload Identity and the app streams images through `/media/{path}`.

## Consequences

No keys and no public access. The app, not the storage account, serves the images, which costs some CPU on the single node.
