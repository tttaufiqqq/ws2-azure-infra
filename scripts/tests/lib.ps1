# Test harness for the environment. Dot-source this from run-tests.ps1.
#
# Each test has an ID, a title, a block that runs a command and returns its output,
# and a block that decides pass/fail from that output. The output is saved to
# docs/evidence/tests/<ID>.txt (with GUIDs, the admin IP and e-mail addresses
# redacted) and one line is added to docs/evidence/tests/results.tsv.

$script:Root = (Resolve-Path "$PSScriptRoot\..\..").Path
$script:Ev = Join-Path $script:Root "docs\evidence\tests"
New-Item -ItemType Directory -Force $script:Ev | Out-Null
$script:ResultsFile = Join-Path $script:Ev "results.tsv"
$script:Redact = @()   # extra literal strings to hide (set by run-tests.ps1)

function Protect-Text([string]$t) {
    $t = [regex]::Replace($t, '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}', '<guid>')
    $t = [regex]::Replace($t, '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}', '<email>')
    foreach ($s in $script:Redact) { if ($s) { $t = $t.Replace($s, '<redacted>') } }
    # ANSI colour codes from some tools
    $t = [regex]::Replace($t, "\x1b\[[0-9;]*m", '')
    return $t
}

function Add-Result([string]$id, [string]$title, [string]$status, [string]$note, [string]$output) {
    $stamp = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
    $header = "ID:      $id`nTitle:   $title`nResult:  $status`nNote:    $note`nRun at:  $stamp (local time)`n" + ("-" * 70) + "`n"
    $body = Protect-Text $output
    if ($body.Length -gt 30000) { $body = $body.Substring(0, 30000) + "`n... (cut)" }
    [IO.File]::WriteAllText((Join-Path $script:Ev "$id.txt"), $header + $body, (New-Object Text.UTF8Encoding($false)))
    # replace an earlier row for the same id
    $rows = @()
    if (Test-Path $script:ResultsFile) { $rows = @(Get-Content $script:ResultsFile | Where-Object { $_ -and -not $_.StartsWith("$id`t") }) }
    $rows += (@($id, $status, $title, ($note -replace "[\t\r\n]+", ' '), $stamp) -join "`t")
    $rows | Sort-Object | Set-Content $script:ResultsFile -Encoding utf8
    $color = switch ($status) { 'PASS' { 'Green' } 'FAIL' { 'Red' } default { 'Yellow' } }
    Write-Host ("[{0}] {1}  {2}  {3}" -f $status, $id, $title, $note) -ForegroundColor $color
}

# Run a block, decide the verdict from its output.
#   -Run     returns text (everything it prints is captured)
#   -Expect  receives the text, returns $true / $false, or a string = note on PASS
function Test-Case {
    param([string]$Id, [string]$Title, [scriptblock]$Run, [scriptblock]$Expect, [string]$Skip)
    if ($script:Only -and ($script:Only -notcontains $Id)) { return }
    if ($Skip) { Add-Result $Id $Title 'SKIP' $Skip $Skip; return }
    $out = ''
    try { $out = (& $Run 2>&1 | Out-String) } catch { $out = "EXCEPTION: $($_.Exception.Message)`n$out" }
    $verdict = $false; $note = ''
    try {
        $r = & $Expect $out
        if ($r -is [string]) { $verdict = $true; $note = $r } else { $verdict = [bool]$r }
    } catch { $note = "expect failed: $($_.Exception.Message)" }
    Add-Result $Id $Title ($(if ($verdict) { 'PASS' } else { 'FAIL' })) $note $out
}

# Run bash in WSL (kubectl, helm, docker, curl, openssl live there). The script is
# written to a file first so quoting never breaks.
function Invoke-Wsl([string]$bash) {
    $tmp = Join-Path $env:TEMP ("wsltest-" + [guid]::NewGuid().ToString("N") + ".sh")
    [IO.File]::WriteAllText($tmp, ("export KUBECONFIG=/mnt/c/Users/taufi/.kube/config`n" + $bash).Replace("`r`n", "`n"), (New-Object Text.UTF8Encoding($false)))
    $p = '/mnt/' + $tmp.Substring(0, 1).ToLower() + $tmp.Substring(2).Replace('\', '/')
    try { wsl.exe -e bash $p 2>&1 } finally { Remove-Item $tmp -ErrorAction SilentlyContinue }
}

function Get-AzJson([string]$cmdline) {
    # tiny wrapper: run az with the given arguments and parse JSON
    $o = Invoke-Expression "az $cmdline -o json 2>`$null"
    if ($o) { return ($o | Out-String | ConvertFrom-Json) }
}
