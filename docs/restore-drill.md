# Restore drill: the MariaDB VM

This article shows how to prove that the MariaDB backups work. A backup that has never been restored is a hope, not a backup.

> [!NOTE]
> *Not run.* The backup resources and the dump script are written and validated, but no restore was done as part of the build. Run the drill once while the environment is up and record the result in the [evidence](evidence/README.md) folder.

## What protects what

| Data | Protected by | Restore with |
|---|---|---|
| PostgreSQL (`users`), MySQL (`shelter`, `animals`, `reporting`) | The managed servers' own backups (7 days, point in time) | `az postgres flexible-server restore` and `az mysql flexible-server restore`, to a new server |
| MariaDB (`booking`) | Azure Backup of the whole VM, daily at 02:00, 7 days (`modules/backup`) | A restored disk or VM, below |
| MariaDB (`booking`) | A logical dump, `scripts/mariadb-dump.sh` | `gunzip` and `mariadb`, below |

The VM backup is crash-consistent: the disk is captured as if the power had been cut. InnoDB replays its log on start, so the data is recovered, but a write in flight at the moment of the snapshot is lost. The dump is consistent to the instant it starts.

## 1. Take a logical dump (PowerShell)

```powershell
az vm run-command invoke -g rg-ws2-dev-myw-data -n vm-ws2-dev-myw-mariadb --command-id RunShellScript --scripts "@scripts/mariadb-dump.sh" --query "value[0].message" -o tsv
```

It prints the file name, a `gzip ok` check and how many procedures and triggers the dump holds. That count is the quick test that the stored procedures survived.

## 2. Restore the dump into a scratch database

Do this on the VM (use `az vm run-command` again), never over the live `booking` database first:

```bash
FILE=$(ls -1t /var/backups/mariadb/booking-*.sql.gz | head -1)
mariadb -e "CREATE DATABASE booking_restore"
zcat "$FILE" | mariadb booking_restore
mariadb -e "SELECT COUNT(*) FROM booking_restore.bookings; SELECT COUNT(*) FROM booking.bookings"
mariadb -e "SELECT COUNT(*) FROM information_schema.ROUTINES WHERE ROUTINE_SCHEMA IN ('booking','booking_restore') GROUP BY ROUTINE_SCHEMA"
mariadb -e "DROP DATABASE booking_restore"
```

The two row counts and the two routine counts should match. (Table names depend on the app's schema; adjust the query.)

## 3. Restore the VM from Azure Backup (PowerShell)

The `az backup` commands below were written from the CLI reference and have not been run; check each with `az backup ... --help` (the container and item names in particular take a longer form than the VM name). Take a backup first, so there is a recovery point to restore from, then restore the disks to a scratch storage account:

```powershell
az backup protection backup-now -g rg-ws2-dev-myw-data -v rsv-ws2-dev-myw --container-name vm-ws2-dev-myw-mariadb --item-name vm-ws2-dev-myw-mariadb --backup-management-type AzureIaasVM --workload-type VM --retain-until 01-01-2027
az backup recoverypoint list -g rg-ws2-dev-myw-data -v rsv-ws2-dev-myw --container-name vm-ws2-dev-myw-mariadb --item-name vm-ws2-dev-myw-mariadb --backup-management-type AzureIaasVM --workload-type VM -o table
```

Then restore a recovery point to disks (`az backup restore restore-disks ... --storage-account <scratch account>`), attach the restored data disk to a scratch VM and start MariaDB on it. That last part needs 2 more vCPUs, which the 4 vCPU quota does not allow while the environment is running. Either deallocate the AKS node pool first, or settle for step 2, which proves the data and the procedures come back.

## 4. Record it

Write down the date, the dump size, the counts from step 2 and how long it took. That is the evidence.
