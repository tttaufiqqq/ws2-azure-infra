# Injects failures into the cluster WHILE k6 is running, and writes the time of each one
# to events.tsv, so analyse.py can count the errors k6 saw in each window.
#
#   Terminal 1:  k6 run ... --out json=run.json scripts/loadtest/journeys.js     (about 12 minutes)
#   Terminal 2:  .\scripts\loadtest\chaos.ps1                                    (starts 90 s in)
#   After:       python scripts\loadtest\analyse.py run.json events.tsv
#
# STATUS: written, NOT yet run (it needs the cluster and two web pods).
# kubectl runs in WSL, as everywhere else in this project.
param(
    [int]$WarmupSeconds = 90,     # steady state first, so the baseline is clean
    [int]$GapSeconds = 120,       # quiet time between events, to see recovery
    [string]$Events = (Join-Path $PSScriptRoot 'events.tsv'),
    [switch]$IncludeBothPods      # off by default: killing both is an outage by design
)

function Invoke-K([string]$cmd) {
    wsl.exe -e bash -lc "export KUBECONFIG=/mnt/c/Users/taufi/.kube/config; $cmd" 2>&1
}
function Add-Event([string]$name, [string]$what) {
    "$((Get-Date).ToUniversalTime().ToString('o'))`t$name`t$what" | Add-Content $Events
    Write-Host "[$((Get-Date).ToString('HH:mm:ss'))] $name  $what"
}
function Wait-Ready([int]$want = 2, [int]$timeout = 300) {
    $t = [Diagnostics.Stopwatch]::StartNew()
    while ($t.Elapsed.TotalSeconds -lt $timeout) {
        $n = (Invoke-K "kubectl get deploy shelter -n shelter -o jsonpath='{.status.readyReplicas}'") -join ''
        if ($n -eq "$want") { return [int]$t.Elapsed.TotalSeconds }
        Start-Sleep 2
    }
    return -1
}

Remove-Item $Events -ErrorAction SilentlyContinue
"utc_time`tevent`tdetail" | Set-Content $Events
Write-Host "warming up for $WarmupSeconds s"
Start-Sleep $WarmupSeconds

# R6: one pod crashes (the load balancer must route around it)
$pod = ((Invoke-K "kubectl get pods -n shelter -l app=shelter -o name | head -1") -join '').Trim()
Add-Event 'R6_pod_delete' "kubectl delete $pod (gracefully)"
Invoke-K "kubectl delete $pod -n shelter --wait=false" | Out-Null
$s = Wait-Ready; Add-Event 'R6_recovered' "2 ready replicas again after $s s"
Start-Sleep $GapSeconds

# R6b: a hard kill, no graceful shutdown (the worst case for the gateway's health probe)
$pod = ((Invoke-K "kubectl get pods -n shelter -l app=shelter -o name | head -1") -join '').Trim()
Add-Event 'R6b_pod_force_delete' "kubectl delete $pod --grace-period=0 --force"
Invoke-K "kubectl delete $pod -n shelter --grace-period=0 --force --wait=false" | Out-Null
$s = Wait-Ready; Add-Event 'R6b_recovered' "2 ready replicas again after $s s"
Start-Sleep $GapSeconds

# R7: a deploy (the zero-downtime test proper)
Add-Event 'R7_rollout_restart' 'kubectl rollout restart deploy/shelter'
Invoke-K "kubectl rollout restart deploy/shelter -n shelter" | Out-Null
Invoke-K "kubectl rollout status deploy/shelter -n shelter --timeout=300s" | Out-Null
Add-Event 'R7_rollout_done' 'rollout finished'
Start-Sleep $GapSeconds

# R8: a node drain. On one node the PodDisruptionBudget must stop it at the second pod, which is the point.
$node = ((Invoke-K "kubectl get nodes -o name | head -1") -join '').Trim()
Add-Event 'R8_drain' "kubectl drain $node (timeout 60 s; expected to be blocked by the budget)"
$out = Invoke-K "kubectl drain $node --ignore-daemonsets --delete-emptydir-data --timeout=60s"
Add-Event 'R8_drain_result' (($out | Select-Object -Last 2) -join ' | ')
Invoke-K "kubectl uncordon $node" | Out-Null
Add-Event 'R8_uncordon' 'node schedulable again'
Start-Sleep $GapSeconds

if ($IncludeBothPods) {
    # R9: both pods at once: an outage by design; measures how long it lasts
    Add-Event 'R9_kill_both' 'delete both web pods at once'
    Invoke-K "kubectl delete pod -n shelter -l app=shelter --grace-period=0 --force --wait=false" | Out-Null
    $s = Wait-Ready; Add-Event 'R9_recovered' "2 ready replicas again after $s s"
    Start-Sleep $GapSeconds
}
Add-Event 'done' 'all events injected; let k6 finish'
