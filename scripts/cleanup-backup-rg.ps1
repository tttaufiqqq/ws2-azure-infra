# Removes the resource group Azure Backup creates for instant-restore snapshots.
#
#   .\scripts\cleanup-backup-rg.ps1            # show what would be removed
#   .\scripts\cleanup-backup-rg.ps1 -Delete    # remove it
#
# Why this exists: when a VM is backed up, Azure Backup creates AzureBackupRG_<region>_<n> itself and
# keeps snapshots in it. Terraform does not know the group, so `terraform destroy` leaves it behind,
# and the snapshots keep billing. A restore test also leaves a shared access signature open on the
# snapshot, and Azure then refuses to delete it (DiskRestorePointUsedByCustomer: "Call EndGetAccess
# before deleting"). This script ends that access, then deletes the restore points, the collections
# and the group. See docs/manual-steps.md, section 5.4.
param([switch]$Delete)

$sub = az account show --query id -o tsv
$api = '2024-03-02'   # the API version must be one the region supports; the error message lists them
# filter in PowerShell: az.cmd breaks on the parentheses of a JMESPath function inside --query
$groups = @(az group list --query "[].name" -o tsv | Where-Object { $_ -like 'AzureBackupRG_*' })
if (-not $groups) { "No AzureBackupRG_* group found. Nothing to do."; return }

foreach ($rg in $groups) {
    "== $rg"
    $collections = @(az restore-point collection list -g $rg --query '[].name' -o tsv)
    foreach ($c in $collections) {
        $j = az restore-point collection show -g $rg --collection-name $c --restore-points -o json | Out-String | ConvertFrom-Json
        foreach ($rp in @($j.restorePoints)) {
            "   restore point $($rp.name) in $c"
            if (-not $Delete) { continue }
            $base = "https://management.azure.com/subscriptions/$sub/resourceGroups/$rg/providers/Microsoft.Compute/restorePointCollections/$c/restorePoints/$($rp.name)"
            $disks = az rest --method get --url "$base/diskRestorePoints?api-version=$api" -o json 2>$null | Out-String
            if ($disks.TrimStart().StartsWith('{')) {
                foreach ($d in ($disks | ConvertFrom-Json).value) {
                    "      ending open access on disk restore point $($d.name)"
                    az rest --method post --url "$base/diskRestorePoints/$($d.name)/endGetAccess?api-version=$api" 2>&1 | Out-Null
                }
            }
            Start-Sleep 30   # the grant takes a moment to clear
            az restore-point delete -g $rg --collection-name $c -n $rp.name --yes 2>&1 | Select-Object -Last 1
        }
        if ($Delete) { az restore-point collection delete -g $rg --collection-name $c --yes 2>&1 | Select-Object -Last 1 }
    }
    if ($Delete) { az group delete -n $rg --yes 2>&1 | Select-Object -Last 1; "   group deleted" } else { "   (dry run: nothing deleted; run again with -Delete)" }
}
"remaining resource groups: " + ((az group list --query '[].name' -o tsv) -join ', ')
