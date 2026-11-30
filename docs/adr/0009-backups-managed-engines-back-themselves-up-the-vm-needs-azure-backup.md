# 0009. Backups: managed engines back themselves up, the VM needs Azure Backup

**Status:** accepted, 2026-11-28 (decisions 0001 to 0006 date from the build on 27/11/2026).

## Context

PostgreSQL and MySQL Flexible Servers keep point-in-time backups; MariaDB runs on a VM and has none.

## Decision

A Recovery Services vault with a daily, 7-day policy for the VM, plus a logical dump script as a second copy.

## Consequences

VM backup is crash-consistent, which InnoDB recovers from. The restore drill in `docs/restore-drill.md` is the proof that it works, and it was not run as part of the build.
