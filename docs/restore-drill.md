# Restore drill: the MariaDB VM

<!-- docs-nav:start -->
**[← Previous: Manual steps](manual-steps.md) | [Docs index](README.md)**
<!-- docs-nav:end -->

This article shows how to prove that the MariaDB backups work. A backup that has never been restored is a hope, not a backup.

> [!NOTE]
> Run on 30/11/2026 ([Testing](testing.md), tests B3 to B6). The dump and its restore, a restore to disks, and a full restore of the VM from a recovery point all passed. The commands below are the ones that worked.

## 1. What protects what

| Data | Protected by | Restore with |
|---|---|---|
| PostgreSQL (`users`), MySQL (`shelter`, `animals`, `reporting`) | The managed servers' own backups (7 days, point in time) | `az postgres flexible-server restore` and `az mysql flexible-server restore`, to a new server |
| MariaDB (`booking`) | Azure Backup of the whole VM, daily at 02:00, 7 days (`modules/backup`) | A restored disk or VM, below |
| MariaDB (`booking`) | A logical dump, `scripts/mariadb-dump.sh` | `gunzip` and `mariadb`, below |

The VM backup is crash-consistent: the disk is captured as if the power had been cut. InnoDB replays its log on start, so the data is recovered, but a write in flight at the moment of the snapshot is lost. The dump is consistent to the instant it starts.

## 2. Take a logical dump (PowerShell)

```powershell
az vm run-command invoke -g rg-ws2-dev-myw-data -n vm-ws2-dev-myw-mariadb --command-id RunShellScript --scripts "@scripts/mariadb-dump.sh" --query "value[0].message" -o tsv
```

It prints the file name, a `gzip ok` check and how many procedures and triggers the dump holds. That count is the quick test that the stored procedures survived.

## 3. Restore the dump into a scratch database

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

## 4. Restore the VM from Azure Backup (PowerShell)

Take a backup first (a few minutes to half an hour), so there is a recovery point that holds the current data. Then write something after it, so the restore has something to prove:

```powershell
az backup protection backup-now -g rg-ws2-dev-myw-data -v rsv-ws2-dev-myw -c vm-ws2-dev-myw-mariadb -i vm-ws2-dev-myw-mariadb --backup-management-type AzureIaasVM --workload-type VM --retain-until 31-12-2026
az backup job list -g rg-ws2-dev-myw-data -v rsv-ws2-dev-myw -o table        # wait for Completed
# on the VM, a marker written AFTER the backup (send it as a file, see manual-steps.md):
#   mariadb -e "CREATE TABLE booking.restore_marker (created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP); INSERT INTO booking.restore_marker VALUES (NOW())"
```

Restore the newest recovery point to disks (the CLI does not promise an order, so sort it yourself), then swap the VM's OS disk for the restored one:

```powershell
$rps = az backup recoverypoint list -g rg-ws2-dev-myw-data -v rsv-ws2-dev-myw -c vm-ws2-dev-myw-mariadb -i vm-ws2-dev-myw-mariadb --backup-management-type AzureIaasVM --workload-type VM -o json | ConvertFrom-Json
$rp = $rps | Sort-Object { [datetime]$_.properties.recoveryPointTime } -Descending | Select-Object -First 1
az backup restore restore-disks -g rg-ws2-dev-myw-data -v rsv-ws2-dev-myw -c vm-ws2-dev-myw-mariadb -i vm-ws2-dev-myw-mariadb -r $rp.name --storage-account <scratch storage account> --target-resource-group rg-ws2-dev-myw-data --restore-mode AlternateLocation
# the job finishes with "CompletedWithWarnings" under the 4 vCPU quota: the data and the OS disk are restored; only the generated VM template cannot be validated.
az vm deallocate -g rg-ws2-dev-myw-data -n vm-ws2-dev-myw-mariadb
az vm update -g rg-ws2-dev-myw-data -n vm-ws2-dev-myw-mariadb --os-disk <restored disk id>
az vm start -g rg-ws2-dev-myw-data -n vm-ws2-dev-myw-mariadb
```

**Why a swap and not a second VM:** in this subscription a deallocated VM still counts against the vCPU quota (checked for ten minutes), so a second 2 vCPU VM cannot be created next to the cluster and the original. Replacing the failed VM's disk is also what you would do after a real failure.

On the restored VM `systemctl is-active mariadb` should say `active` without help, `booking` should have the same tables, routines and triggers as at backup time (6, 24 and 11 here), and `restore_marker` should be **gone**. Test B6 does all of this and checks it.

## 5. Record it

Write down the date, the dump size, the counts from step 2 and how long it took. That is the evidence.

<!-- docs-nav:start -->
**[← Previous: Manual steps](manual-steps.md) | [Docs index](README.md)**
<!-- docs-nav:end -->
