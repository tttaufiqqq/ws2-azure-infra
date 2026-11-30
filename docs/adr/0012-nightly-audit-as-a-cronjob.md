# 0012. The nightly reconciliation runs as a CronJob, as its own command

**Status:** accepted, 2026-11-30.

## Context

The app has no foreign keys between its five databases, so references across them (a booking pointing at an animal in another server, for example) are kept right in code. The app's own documentation says a nightly audit detects broken references. The audit exists (`LogicalForeignKeyAudit`), but it only ran as the last step of `db:backup`, which needs `mysqldump` and `pg_dump`. The production image has neither, so on Kubernetes the audit never ran. The scheduler pod still tries `db:backup` at 02:00 UTC and fails; that is documented in `scheduler.yaml`.

## Decision

A small command, `db:audit-orphans`, that runs the existing audit on its own, and a Kubernetes **CronJob** (`shelter-db-audit`, 02:00 Malaysia time) in the manifests repository. The command exits 1 when it finds an orphan and 2 when a database could not be reached, so a problem makes the Job fail and shows up in `kubectl get jobs` instead of a log line.

## Consequences

- The audit runs on the cluster. Tests J1 and J2 check both directions: it passes on a consistent database, and it **fails** when a reference is broken on purpose (the orphan is planted and removed again).
- It uses the same image, the same Workload Identity and the same secrets as the app. A failed run keeps its logs for a week.
- Backups of the managed PostgreSQL and MySQL servers are the platform's job, and the MariaDB VM has Azure Backup, so `db:backup` is not needed here. It still fails nightly in the scheduler pod; turning it off is an app change this project did not make.
- The command was written in the app repository with its own tests, and found two problems on the way: a test helper in the app that did not simulate an outage on an already-open connection, and a bug in the command's `--json` output.
