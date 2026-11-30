# Runs the environment tests and writes evidence to docs/evidence/tests/.
#
#   .\scripts\tests\run-tests.ps1                       # everything that can run now
#   .\scripts\tests\run-tests.ps1 -Group infra,edge     # some groups
#   .\scripts\tests\run-tests.ps1 -Only E1,E2           # single tests
#
# Needs: az (logged in), terraform and curl.exe in Windows; kubectl, openssl and
# python3 in WSL. The environment must be deployed (docs/deploy.md).
param(
    [string[]]$Group = @('static', 'infra', 'data', 'identity', 'edge', 'gitops', 'app', 'capacity', 'monitoring', 'backup', 'hardening', 'ci'),   # opt-in groups: apptests (needs Docker in WSL, not Azure), firewall (needs enable_firewall), private (enable_private_endpoints), resilience, load, audit, restore (they stop or change things)
    [string[]]$Only
)

. "$PSScriptRoot\lib.ps1"
$script:Only = $Only
$Root = $script:Root
$Dev = Join-Path $Root 'envs\dev'
$Platform = Join-Path $Root 'envs\platform'

# --- context, read from Terraform and the tfvars (never printed) ----------------------
function Out-Dev([string]$name) { Push-Location $Dev; try { (terraform output -raw $name 2>$null) } finally { Pop-Location } }
$tfv = Get-Content (Join-Path $Dev 'terraform.tfvars') -Raw
$sub = ([regex]::Match($tfv, 'subscription_id\s*=\s*"([^"]+)"')).Groups[1].Value
$adminIp = ([regex]::Match($tfv, 'admin_ip\s*=\s*"([^"]+)"')).Groups[1].Value
$script:Redact = @($adminIp)

$appUrl = Out-Dev 'app_url'
$fqdn = $appUrl -replace '^https://', ''
$suffix = ($fqdn -split '\.')[0] -replace '^ws2-shelter-', ''
$kv = Out-Dev 'key_vault_name'
$acr = (Out-Dev 'acr_login_server') -replace '\.azurecr\.io$', ''
$img = (terraform "-chdir=$Dev" output -json images_storage | ConvertFrom-Json).account_name
$rgN = 'rg-ws2-dev-myw-network'; $rgD = 'rg-ws2-dev-myw-data'; $rgP = 'rg-ws2-dev-myw-platform'
$aks = 'aks-ws2-dev-myw'
$manifests = Join-Path (Split-Path $Root -Parent) 'ws2-azure-argocd'

# ============================================================================ static ===
if ($Group -contains 'static') {
    Test-Case 'S1' 'Terraform code is formatted (all roots and modules)' {
        Push-Location $Root; try { terraform fmt -check -recursive -no-color; "exit=$LASTEXITCODE" } finally { Pop-Location }
    } { param($o) $o -match 'exit=0' }

    Test-Case 'S2' 'Terraform validate passes in all three roots' {
        foreach ($d in 'bootstrap', 'envs\dev', 'envs\platform') { Push-Location (Join-Path $Root $d); try { "== $d"; terraform validate -no-color } finally { Pop-Location } }
    } { param($o) ([regex]::Matches($o, 'configuration is valid')).Count -eq 3 }

    Test-Case 'S3' 'GitHub workflow files are valid YAML with the expected jobs' {
        python -c "
import yaml,glob
for f in sorted(glob.glob(r'$Root\.github\workflows\*.yml')):
    d=yaml.safe_load(open(f,encoding='utf-8')); print(f.split('\\\\')[-1], list(d['jobs']))
"
    } { param($o) $o -match 'terraform.yml' -and $o -match 'image.yml' }

    Test-Case 'S4' 'No secret value appears in the files git tracks (infra repo and manifests repo)' {
        $names = @('mysql-admin-password', 'postgres-admin-password', 'mariadb-booking-password', 'laravel-app-key', 'toyyibpay-key', 'toyyibpay-category')
        $vals = @{}
        foreach ($n in $names) { $v = az keyvault secret show --vault-name $kv -n $n --query value -o tsv 2>$null; if ($v) { $vals[$n] = $v } }
        $vals['ssh-public-key'] = ([regex]::Match($tfv, 'ssh_public_key\s*=\s*"ssh-\S+\s+(\S+)')).Groups[1].Value
        $vals['subscription-id'] = $sub; $vals['admin-ip'] = $adminIp
        foreach ($repo in @($Root, $manifests)) {
            Push-Location $repo
            try {
                foreach ($k in $vals.Keys) {
                    if (-not $vals[$k]) { "skip   $k (value not available)"; continue }
                    $hit = git -c core.fsmonitor=false grep -I -l -F -- $vals[$k] 2>$null
                    "{0,-7} {1,-26} {2}" -f $(if ($hit) { 'LEAK' } else { 'clean' }), $k, (Split-Path $repo -Leaf)
                }
            } finally { Pop-Location }
        }
    } { param($o) ($o -notmatch 'LEAK') -and ($o -match 'clean') }
}

# ============================================================================ infra ====
if ($Group -contains 'infra') {
    Test-Case 'D1' 'envs/dev: a plan right after apply shows no changes (idempotent)' {
        Push-Location $Dev; try { terraform plan -input=false -lock=false -no-color -detailed-exitcode 2>&1 | Select-Object -Last 15; "exit=$LASTEXITCODE" } finally { Pop-Location }
    } { param($o) $o -match 'exit=0' }

    Test-Case 'D2' 'envs/platform: a plan right after apply shows no changes (idempotent)' {
        Push-Location $Platform; try { terraform plan -input=false -lock=false -no-color -detailed-exitcode 2>&1 | Select-Object -Last 15; "exit=$LASTEXITCODE" } finally { Pop-Location }
    } { param($o) $o -match 'exit=0' }

    Test-Case 'D3' 'Every resource in the project resource groups reports Succeeded' {
        foreach ($rg in $rgN, $rgD, $rgP, "MC_${rgP}_${aks}_malaysiawest") {
            $u = "https://management.azure.com/subscriptions/$sub/resourcegroups/$rg/resources?`$expand=provisioningState&api-version=2021-04-01"
            $r = az rest --method get --url $u -o json 2>$null | ConvertFrom-Json
            $bad = @($r.value | Where-Object { $_.provisioningState -and $_.provisioningState -ne 'Succeeded' })
            "{0,-48} {1,3} resources, not Succeeded: {2}" -f $rg, @($r.value).Count, $bad.Count
            $bad | ForEach-Object { "   $($_.name) = $($_.provisioningState)" }
        }
    } { param($o) ($o -match 'not Succeeded: 0') -and ($o -notmatch 'not Succeeded: [1-9]') }

    Test-Case 'D4' 'The expected kinds of resource exist' {
        $types = @()
        foreach ($rg in $rgN, $rgD, $rgP) { $types += (az resource list -g $rg --query '[].type' -o tsv 2>$null) }
        $want = 'Microsoft.ContainerService/managedClusters', 'Microsoft.DBforPostgreSQL/flexibleServers', 'Microsoft.DBforMySQL/flexibleServers',
        'Microsoft.Compute/virtualMachines', 'Microsoft.Network/applicationGateways', 'Microsoft.Network/applicationGatewayWebApplicationFirewallPolicies',
        'Microsoft.KeyVault/vaults', 'Microsoft.Storage/storageAccounts', 'Microsoft.ContainerRegistry/registries', 'Microsoft.RecoveryServices/vaults',
        'Microsoft.OperationalInsights/workspaces', 'Microsoft.Network/azureFirewalls', 'Microsoft.Network/routeTables', 'Microsoft.Network/virtualNetworks', 'Microsoft.ManagedIdentity/userAssignedIdentities'
        foreach ($w in $want) { "{0,-6} {1}" -f $(if ($types -contains $w) { 'found' } else { 'MISSING' }), $w }
    } { param($o) $o -notmatch 'MISSING' }
}

# ============================================================================ data =====
if ($Group -contains 'data') {
    Test-Case 'N1' 'The app pod resolves the database names to private addresses and reaches their ports' {
        # Run from inside the app pod (image from our own registry): no Docker Hub image is needed,
        # so this still works once the egress firewall is on.
        Invoke-Wsl (@'
kubectl exec -n shelter deploy/shelter -c app -- php -r '$t=[["psql-ws2-dev-myw-__S__.postgres.database.azure.com",5432],["mysql-ws2-dev-myw-__S__.mysql.database.azure.com",3306],["10.20.5.4",3306]];foreach($t as [$h,$p]){$ip=gethostbyname($h);$ok=@fsockopen($h,$p,$en,$es,5);echo "== $h:$p\n  resolves to $ip\n  port $p: ".($ok?"OPEN":"CLOSED ($es)")."\n";if($ok){fclose($ok);}}' 2>&1
'@ -replace '__S__', $suffix)
    } { param($o) ([regex]::Matches($o, 'port \d+: OPEN')).Count -eq 3 -and ([regex]::Matches($o, 'resolves to 10\.20\.\d+\.\d+')).Count -eq 3 }

    Test-Case 'N2' 'Database servers and the MariaDB VM have no public access' {
        $pg = az postgres flexible-server show -g $rgD -n "psql-ws2-dev-myw-$suffix" --query 'network.publicNetworkAccess' -o tsv
        $my = az mysql flexible-server show -g $rgD -n "mysql-ws2-dev-myw-$suffix" --query 'network.publicNetworkAccess' -o tsv
        $ips = az vm list-ip-addresses -g $rgD -n vm-ws2-dev-myw-mariadb --query '[0].virtualMachine.network.publicIpAddresses[].ipAddress' -o tsv
        "postgres publicNetworkAccess : $pg"; "mysql    publicNetworkAccess : $my"; "mariadb vm public IPs        : [$ips]"
    } { param($o) $o -match 'postgres publicNetworkAccess : Disabled' -and $o -match 'mysql    publicNetworkAccess : Disabled' -and $o -match 'public IPs\s+: \[\]' }

    Test-Case 'N3' 'The app connects to all five databases' {
        Invoke-Wsl 'kubectl exec -n shelter deploy/shelter -c app -- php artisan db:check-connections 2>&1'
    } { param($o) $o -match '5/5 databases online' }

    Test-Case 'N4' 'MySQL refuses a connection without TLS' {
        Invoke-Wsl @'
kubectl exec -n shelter deploy/shelter -c app -- php -r '$h=getenv("DB1_HOST");$u=getenv("DB1_USERNAME");$p=getenv("DB1_PASSWORD");try{new PDO("mysql:host=$h;port=3306;dbname=shelter",$u,$p);echo "CONNECTED_WITHOUT_TLS";}catch(Throwable $e){echo "REFUSED: ".$e->getMessage();}' 2>&1
'@
    } { param($o) $o -match 'REFUSED' -and $o -match 'insecure transport' }

    Test-Case 'N5' 'Migration and seeding run to completion on all five databases (the one-off job, run now)' {
        $m = ($manifests -replace '\\', '/') -replace '^([A-Za-z]):', { '/mnt/' + $_.Groups[1].Value.ToLower() }
        Invoke-Wsl (@'
kubectl delete job db-fresh-all -n shelter --ignore-not-found >/dev/null
kubectl apply -f "__M__/jobs/db-fresh-all.yaml"
kubectl wait --for=condition=complete job/db-fresh-all -n shelter --timeout=420s 2>&1 || true
kubectl get job db-fresh-all -n shelter
echo "--- last lines of the job log"; kubectl logs -n shelter job/db-fresh-all --tail=6
echo "--- errors in the log (count)"; kubectl logs -n shelter job/db-fresh-all 2>&1 | grep -ciE "exception|fatal|SQLSTATE"
'@ -replace '__M__', $m)
    } { param($o) $o -match 'Complete\s+1/1' -and $o -match 'All databases have been refreshed' -and $o -match '(?s)errors in the log \(count\)\s*\r?\n?0' }

    Test-Case 'N6' 'MariaDB kept its stored procedures and triggers after migration' {
        $s = 'mariadb -N -e "SELECT CONCAT(''routines='',COUNT(*)) FROM information_schema.ROUTINES WHERE ROUTINE_SCHEMA=''booking''; SELECT CONCAT(''triggers='',COUNT(*)) FROM information_schema.TRIGGERS WHERE TRIGGER_SCHEMA=''booking''; SELECT CONCAT(''tables='',COUNT(*)) FROM information_schema.TABLES WHERE TABLE_SCHEMA=''booking''"'
        $f = Join-Path $env:TEMP 'n6.sh'; [IO.File]::WriteAllText($f, $s.Replace("`r`n", "`n"))
        az vm run-command invoke -g $rgD -n vm-ws2-dev-myw-mariadb --command-id RunShellScript --scripts "@$f" --query 'value[0].message' -o tsv
    } { param($o) $o -match 'routines=[1-9]' -and $o -match 'triggers=[1-9]' -and $o -match 'tables=[1-9]' }
}

# ============================================================================ identity =
if ($Group -contains 'identity') {
    Test-Case 'K1' 'Key Vault: firewall default-deny, RBAC only, all secrets and the certificate present' {
        az keyvault show -n $kv --query '{defaultAction:properties.networkAcls.defaultAction,rbac:properties.enableRbacAuthorization,purgeProtection:properties.enablePurgeProtection}' -o json
        "secrets:"; az keyvault secret list --vault-name $kv --query '[].name' -o tsv
        "certificates:"; az keyvault certificate list --vault-name $kv --query '[].name' -o tsv
    } { param($o) $o -match '"defaultAction": "Deny"' -and $o -match '"rbac": true' -and $o -match 'mysql-admin-password' -and $o -match 'toyyibpay-key' -and $o -match 'tls-ws2-shelter' }

    Test-Case 'K2' 'No password or key is written into the pod spec (only references to the synced secret)' {
        Invoke-Wsl @'
for d in shelter shelter-scheduler; do
  echo "== $d"
  kubectl get deploy $d -n shelter -o json | python3 -c '
import json,sys,re
d=json.load(sys.stdin); bad=0
for c in d["spec"]["template"]["spec"]["containers"]:
    for e in c.get("env",[]) or []:
        if re.search(r"PASSWORD|SECRET|KEY|TOKEN",e["name"]) and "value" in e: print("LITERAL SECRET:",c["name"],e["name"]); bad+=1
print("literal secrets in the pod spec:",bad)'
done
echo "== synced secret keys (names only)"
kubectl get secret shelter-secrets -n shelter -o json | python3 -c 'import json,sys;print(sorted(json.load(sys.stdin)["data"]))'
'@
    } { param($o) $o -cnotmatch 'LITERAL SECRET:' -and $o -match 'APP_KEY' -and $o -match 'DB1_PASSWORD' }

    Test-Case 'K3' 'Workload Identity: the pod gets Azure identity variables and a token file, no stored credential' {
        Invoke-Wsl 'kubectl exec -n shelter deploy/shelter -c app -- sh -c "printenv | grep -E ''^AZURE_(CLIENT_ID|TENANT_ID|FEDERATED_TOKEN_FILE|STORAGE_ACCOUNT|STORAGE_CONTAINER)='' | sed -E ''s/=.*/=<set>/''; ls -l /var/run/secrets/azure/tokens/; printenv | grep -cE ''^AZURE_(CLIENT_SECRET|STORAGE_KEY)=''"'
    } { param($o) $o -match 'AZURE_CLIENT_ID=<set>' -and $o -match 'AZURE_FEDERATED_TOKEN_FILE=<set>' -and $o -match 'azure-identity-token' -and $o -match '(?m)^0\s*$' }

    Test-Case 'K4' 'Storage: shared keys off, no public blobs, TLS 1.2+, firewall default-deny' {
        az storage account show -g $rgP -n $img --query '{sharedKey:allowSharedKeyAccess,publicBlob:allowBlobPublicAccess,minTls:minimumTlsVersion,firewall:networkRuleSet.defaultAction,httpsOnly:enableHttpsTrafficOnly}' -o json
    } { param($o) $o -match '"sharedKey": false' -and $o -match '"publicBlob": false' -and $o -match '"firewall": "Deny"' -and $o -match 'TLS1_2' }

    Test-Case 'K5' 'Photos: the pod can write, read and delete a blob with its identity; anonymous access is refused' {
        Invoke-Wsl 'kubectl exec -n shelter deploy/shelter -c app -- php artisan tinker --execute="Storage::disk(\"images\")->put(\"healthcheck/t.txt\",\"ok\"); echo Storage::disk(\"images\")->get(\"healthcheck/t.txt\"), PHP_EOL; Storage::disk(\"images\")->delete(\"healthcheck/t.txt\"); echo (Storage::disk(\"images\")->exists(\"healthcheck/t.txt\") ? \"still there\" : \"deleted\"), PHP_EOL;" 2>&1'
        "--- anonymous request, no credentials:"
        curl.exe -s -o NUL -w "HTTP %{http_code}`n" "https://$img.blob.core.windows.net/shelter-images/animal_images/cat1.jpg"
    } { param($o) $o -match '(?m)^ok\s*$' -and $o -match 'deleted' -and $o -match 'HTTP (403|404|409)' }

    Test-Case 'K6' 'Registry: admin user off; the cluster pulls with a role, not a password' {
        az acr show -n $acr --query '{adminUser:adminUserEnabled,sku:sku.name}' -o json
        $kub = az aks show -g $rgP -n $aks --query 'identityProfile.kubeletidentity.objectId' -o tsv
        "AcrPull role assignments for the kubelet identity:"
        az role assignment list --assignee $kub --query "[?roleDefinitionName=='AcrPull'].roleDefinitionName" -o tsv
    } { param($o) $o -match '"adminUser": false' -and $o -match 'AcrPull' }
}

# ============================================================================ edge =====
if ($Group -contains 'edge') {
    $u = "https://$fqdn"
    Test-Case 'E1' 'HTTPS: the home page answers 200 through the gateway' {
        curl.exe -k -s -o NUL -w "HTTP %{http_code}  TLS %{ssl_verify_result}(0=trusted, anything else = self-issued)  time %{time_total}s`n" "$u/"
    } { param($o) $o -match 'HTTP 200' }

    Test-Case 'E2' 'HTTP is redirected to HTTPS (permanent)' {
        curl.exe -s -o NUL -w "HTTP %{http_code}  ->  %{redirect_url}`n" "http://$fqdn/login"
    } { param($o) $o -match 'HTTP 301' -and $o -match 'https://' -and $o -match '/login' }

    Test-Case 'E3' 'TLS 1.2 is accepted; TLS 1.0 and 1.1 are refused' {
        Invoke-Wsl @"
for v in tls1_2 tls1_1 tls1; do
  echo "== `$v"
  echo | openssl s_client -connect ${fqdn}:443 -servername $fqdn -`$v -cipher 'DEFAULT:@SECLEVEL=0' 2>&1 | grep -E "Protocol|Cipher is|alert|no protocols|handshake failure|wrong version|error" | head -3
done
"@
    } { param($o) $o -match '(?s)== tls1_2.*TLSv1\.2, Cipher is' -and ($o -match '(?s)== tls1_1.*(alert|handshake failure|wrong version)') }

    Test-Case 'E4' 'The certificate names the gateway address and is self-issued (as documented)' {
        Invoke-Wsl "echo | openssl s_client -connect ${fqdn}:443 -servername $fqdn 2>/dev/null | openssl x509 -noout -subject -issuer -dates -ext subjectAltName 2>&1"
    } { param($o) $o -match "CN\s*=\s*$([regex]::Escape($fqdn))" -and $o -match 'issuer=.*CN\s*=\s*' -and $o -match $suffix }

    Test-Case 'E5' 'WAF: normal requests pass, SQL injection and XSS probes are blocked' {
        $sqli = [uri]::EscapeDataString("1' OR '1'='1"); $xss = [uri]::EscapeDataString("<script>alert(1)</script>")
        "normal request   : " + (curl.exe -k -s -o NUL -w "HTTP %{http_code}" "$u/")
        "SQL injection    : " + (curl.exe -k -s -o NUL -w "HTTP %{http_code}" "$u/?id=$sqli")
        "script injection : " + (curl.exe -k -s -o NUL -w "HTTP %{http_code}" "$u/?q=$xss")
        "path traversal   : " + (curl.exe -k -s -o NUL -w "HTTP %{http_code}" "$u/?f=../../etc/passwd")
    } { param($o) $o -match 'normal request   : HTTP 200' -and $o -match 'SQL injection    : HTTP 403' -and $o -match 'script injection : HTTP 403' }

    Test-Case 'E6' 'Gateway backend health is Healthy' {
        az network application-gateway show-backend-health -g $rgN -n agw-ws2-dev-myw --query 'backendAddressPools[].backendHttpSettingsCollection[].servers[].{ip:address,health:health}' -o table
    } { param($o) $o -match 'Healthy' -and $o -notmatch 'Unhealthy' }

    Test-Case 'E7' 'WAF policy: enabled, Prevention mode, OWASP 3.2, client allow-list rule present' {
        az network application-gateway waf-policy show -g $rgN -n waf-ws2-dev-myw-agw --query '{state:policySettings.state,mode:policySettings.mode,ruleSet:managedRules.managedRuleSets[].{type:ruleSetType,version:ruleSetVersion},customRules:customRules[].{name:name,action:action}}' -o json
    } { param($o) $o -match '"mode": "Prevention"' -and $o -match '"version": "3.2"' -and $o -match 'BlockOutsideAllowList' }

    Test-Case 'E8' 'No mixed content: the HTML references no http:// assets' {
        Invoke-Wsl "curl -sk https://$fqdn/ | grep -oE '(src|href|action)=\`"http://[^\`"]+\`"' | head; echo mixed-content-matches=`$(curl -sk https://$fqdn/ | grep -cE '(src|href|action)=\`"http://')"
    } { param($o) $o -match 'mixed-content-matches=0' }

    Test-Case 'E10' 'WAF false positive: a browser holding Laravel session cookies is not blocked (cookie values that look like hex)' {
        # Laravel's session and XSRF cookies are long random strings. By chance they contain
        # things like 0xab3, which OWASP rule 942450 reads as SQL hex encoding.
        $cookieA = 'laravel_session=eyJpdiI6Ik0xZDBmZEFiQ0R4NDVhYjNjZGVmIn0%3D0xdeadbeef12ab; XSRF-TOKEN=eyJpdiI6IjB4YWJjMTIzIn0%3D0xcafe1234ff'
        "login page with session cookies : " + (curl.exe -k -s -o NUL -w "HTTP %{http_code}" -H "Cookie: $cookieA" "$u/login")
        "home page with session cookies  : " + (curl.exe -k -s -o NUL -w "HTTP %{http_code}" -H "Cookie: $cookieA" "$u/")
        "the attack from E5 is still blocked: " + (curl.exe -k -s -o NUL -w "HTTP %{http_code}" -H "Cookie: $cookieA" ("$u/?id=" + [uri]::EscapeDataString("1' OR '1'='1")))
    } { param($o) $o -match 'login page with session cookies : HTTP 200' -and $o -match 'home page with session cookies  : HTTP 200' -and $o -match 'still blocked: HTTP 403' }

    Test-Case 'E9' 'Only the allow-listed client IP can reach the site (rule configuration)' {
        $ip = $adminIp
        $r = az network application-gateway waf-policy show -g $rgN -n waf-ws2-dev-myw-agw --query 'customRules[0].matchConditions[0].{op:operator,negate:negationConditon,values:matchValues}' -o json
        $r
        "allow-list contains the admin IP: " + [bool](($r -join " ") -match [regex]::Escape($ip))
        "(a second source address is needed to test the block itself; not available from this machine)"
    } { param($o) $o -match '"negate": true' -and $o -match 'allow-list contains the admin IP: True' }
}

# ============================================================================ gitops ===
if ($Group -contains 'gitops') {
    Test-Case 'G1' 'Argo CD: the shelter application is Synced and Healthy' {
        Invoke-Wsl 'kubectl get applications -n argocd; kubectl get pods -n argocd --no-headers | awk "{print \$1, \$2, \$3}"'
    } { param($o) $o -match 'shelter\s+Synced\s+Healthy' }

    Test-Case 'G2' 'Self-heal: scaling the app to zero by hand is reverted by Argo CD, and the site comes back' {
        Invoke-Wsl (@'
kubectl scale deploy shelter -n shelter --replicas=0
echo "scaled to 0 at $(date +%T)"
for i in $(seq 1 40); do
  r=$(kubectl get deploy shelter -n shelter -o jsonpath='{.spec.replicas}')
  echo "[$i] replicas=$r"
  [ "$r" = "1" ] && echo "restored by Argo CD after about $((i*5)) seconds" && break
  sleep 5
done
kubectl rollout status deploy/shelter -n shelter --timeout=240s
echo "--- how long was the public site unavailable? (single replica, so it is down while the pod restarts)"
T0=$(date +%s)
for i in $(seq 1 60); do
  c=$(curl -sk -o /dev/null -w '%{http_code}' https://__FQDN__/)
  echo "[$i] public site HTTP $c"
  [ "$c" = "200" ] && echo "site back at 200 about $(( $(date +%s) - T0 )) seconds after the pod was ready" && break
  sleep 5
done
'@ -replace '__FQDN__', $fqdn)
    } { param($o) $o -match 'restored by Argo CD' -and $o -match 'successfully rolled out' -and $o -match 'site back at 200' }

    Test-Case 'G3' 'The manifests Argo CD deploys come from the public repo, at the pushed revision' {
        Invoke-Wsl 'kubectl get application shelter -n argocd -o jsonpath="{.spec.source.repoURL}{\"\n\"}{.status.sync.revision}{\"\n\"}"'
        "local HEAD of the manifests repo:"; git -C $manifests -c core.fsmonitor=false rev-parse HEAD
    } { param($o) $o -match 'github.com/tttaufiqqq/argocd-azure-ws2' -and (($o -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -match '^[0-9a-f]{40}$' } | Select-Object -Unique).Count -eq 1) }
}

# ============================================================================ app ======
if ($Group -contains 'app') {
    $u = "https://$fqdn"
    # after the self-heal test the pod may still be restarting; wait up to 5 minutes
    for ($i = 0; $i -lt 60; $i++) { if ((curl.exe -k -s -o NUL -w '%{http_code}' "$u/") -eq '200') { break }; Start-Sleep 5 }
    Test-Case 'A1' 'The login page and the landing page answer 200' {
        foreach ($p in '/', '/login') { "{0,-8} {1}" -f $p, (curl.exe -k -s -o NUL -w "HTTP %{http_code}" "$u$p") }
    } { param($o) ([regex]::Matches($o, 'HTTP 200')).Count -eq 2 }

    Test-Case 'A2' 'A seeded animal photo is served by the app from private Blob Storage' {
        curl.exe -k -s -I "$u/media/animal_images/cat1.jpg" | Select-String -Pattern '^HTTP|Content-Type|Cache-Control|Content-Length' | ForEach-Object { $_.Line }
    } { param($o) $o -match 'HTTP/\S+ 200' -and $o -match 'image/jpeg' }

    Test-Case 'A3' 'Bad media paths are refused (not found, no directory traversal)' {
        "missing file : " + (curl.exe -k -s -o NUL -w "HTTP %{http_code}" "$u/media/animal_images/does-not-exist.jpg")
        "traversal    : " + (curl.exe -k -s -o NUL -w "HTTP %{http_code}" --path-as-is "$u/media/../../.env")
    } { param($o) $o -match 'missing file : HTTP 404' -and $o -match 'traversal    : HTTP (400|403|404)' }

    Test-Case 'A4' 'The scheduler pod is running and the app has no restarts' {
        Invoke-Wsl 'kubectl get pods -n shelter --no-headers'
    } { param($o) $o -match 'shelter-scheduler\S*\s+1/1\s+Running\s+0' -and $o -match 'shelter-\w+-\w+\s+2/2\s+Running\s+0' }

    Test-Case 'A5' 'Sessions keep working over HTTPS: the login page sets a Secure-capable session cookie' {
        curl.exe -k -s -D - -o NUL "$u/login" | Select-String -Pattern '^HTTP|set-cookie' | ForEach-Object { ($_.Line -replace '=[^;]{20,};', '=<value>;') }
    } { param($o) $o -match 'HTTP/\S+ 200' -and $o -match 'set-cookie' }
}

# ============================================================================ capacity =
if ($Group -contains 'capacity') {
    Test-Case 'X1' 'Capacity: the node can still schedule a pod that asks for 128 Mi of memory' {
        Invoke-Wsl @'
kubectl delete pod captest -n shelter --ignore-not-found >/dev/null 2>&1
cat <<'EOF' | kubectl apply -f - >/dev/null
apiVersion: v1
kind: Pod
metadata: { name: captest, namespace: shelter }
spec:
  restartPolicy: Never
  containers:
    - name: c
      image: mcr.microsoft.com/azurelinux/base/core:3.0
      command: ["sleep", "60"]
      resources: { requests: { cpu: 50m, memory: 128Mi } }
EOF
sleep 25
kubectl get pod captest -n shelter --no-headers
kubectl describe pod captest -n shelter | grep -E "FailedScheduling" | head -2
kubectl delete pod captest -n shelter --ignore-not-found >/dev/null 2>&1
echo "--- memory requests on the node"
kubectl describe node | grep -A4 "Allocated resources" | tail -3
kubectl top node --no-headers
'@
    } { param($o) $o -match 'captest\s+1/1\s+Running' }

    Test-Case 'X2' 'Capacity: actual memory use leaves headroom (node under 85%)' {
        Invoke-Wsl 'kubectl top node --no-headers; kubectl top pod -A --no-headers --sort-by=memory | head -8'
    } { param($o) if ($o -match '(\d+)%\s*$' -or $o -match 'Mi\s+(\d+)%') { [int]$Matches[1] -lt 85 } else { $false } }
}

# ============================================================================ monitoring
if ($Group -contains 'monitoring') {
    $wsName = 'log-ws2-dev-myw'
    $wsId = az monitor log-analytics workspace show -g $rgP -n $wsName --query customerId -o tsv 2>$null
    Test-Case 'M1' 'Log Analytics workspace exists with the daily ingestion cap' {
        az monitor log-analytics workspace show -g $rgP -n $wsName --query '{sku:sku.name,retentionDays:retentionInDays,dailyCapGb:workspaceCapping.dailyQuotaGb,state:provisioningState}' -o json
    } { param($o) $o -match '"state": "Succeeded"' -and $o -match '"dailyCapGb": 1' }

    Test-Case 'M2' 'Container Insights: the data collection rule is attached to the cluster and the agents run' {
        $id = az aks show -g $rgP -n $aks --query id -o tsv
        az monitor data-collection rule association list --resource $id --query '[].{name:name}' -o table
        Invoke-Wsl 'kubectl get pods -n kube-system --no-headers | grep ama-logs'
    } { param($o) $o -match 'ContainerInsightsExtension' -and $o -match 'ama-logs' }

    Test-Case 'M3' 'Container logs and pod inventory reach Log Analytics' {
        az monitor log-analytics query -w $wsId --analytics-query "union withsource=T ContainerLogV2, KubePodInventory | where TimeGenerated > ago(1h) | summarize rows=count() by T" -o table
    } { param($o) $o -match 'ContainerLogV2|KubePodInventory' -and $o -match '\d+' }

    Test-Case 'M4' 'Application Gateway access and WAF logs reach Log Analytics' {
        az monitor log-analytics query -w $wsId --analytics-query "AzureDiagnostics | where TimeGenerated > ago(2h) and ResourceType == 'APPLICATIONGATEWAYS' | summarize rows=count() by Category" -o table
    } { param($o) $o -match 'ApplicationGatewayAccessLog' -and $o -match 'ApplicationGatewayFirewallLog' }

    Test-Case 'M5' 'The WAF log shows the blocked probes from test E5' {
        az monitor log-analytics query -w $wsId --analytics-query "AzureDiagnostics | where Category == 'ApplicationGatewayFirewallLog' and action_s == 'Blocked' | summarize blocked=count() by ruleSetType_s, Message | top 5 by blocked desc" -o table
    } { param($o) $o -match 'Blocked|SQL|XSS|Injection|Attack|\d+' -and $o -notmatch 'No results' }

    Test-Case 'M6' 'Key Vault audit events reach Log Analytics' {
        az monitor log-analytics query -w $wsId --analytics-query "AzureDiagnostics | where ResourceProvider == 'MICROSOFT.KEYVAULT' and TimeGenerated > ago(3h) | summarize rows=count() by OperationName | top 6 by rows desc" -o table
    } { param($o) $o -match 'Secret|Certificate|Vault' }

    Test-Case 'M7' 'Alerts and budget exist: action group, four alert rules, and a budget with 20/50/80% and forecast notifications' {
        "action group:"
        az monitor action-group show -g $rgP -n ag-ws2-dev-myw --query '{receivers:emailReceivers[].name,enabled:enabled}' -o json
        "alert rules:"
        az monitor metrics alert list -g $rgP -o json | ConvertFrom-Json | ForEach-Object { "  {0}  enabled={1}  severity={2}" -f $_.name, $_.enabled, $_.severity }
        "budget notifications:"
        $u = "https://management.azure.com/subscriptions/$sub/providers/Microsoft.Consumption/budgets/budget-ws2-dev-myw?api-version=2023-05-01"
        $bud = az rest --method get --url $u -o json 2>$null | ConvertFrom-Json
        "  amount=$($bud.properties.amount) timeGrain=$($bud.properties.timeGrain)"
        $bud.properties.notifications.PSObject.Properties | ForEach-Object { "  {0}: {1}% {2} enabled={3}" -f $_.Name, $_.Value.threshold, $_.Value.thresholdType, $_.Value.enabled }
    } { param($o)
        $rules = ([regex]::Matches($o, 'alert-ws2-dev-myw-\S+\s+enabled=True')).Count
        $notes = ([regex]::Matches($o, '\d+(\.\d+)?%\s+(Actual|Forecasted)\s+enabled=True')).Count
        ($o -match '"owner"') -and $rules -eq 4 -and $notes -eq 4 -and $o -match 'timeGrain=Monthly'
    }

}

# ============================================================================ backup ===
if ($Group -contains 'backup') {
    $v = 'rsv-ws2-dev-myw'; $vm = 'vm-ws2-dev-myw-mariadb'
    Test-Case 'B1' 'Recovery Services vault: policy exists and the MariaDB VM is protected' {
        az backup policy show -g $rgD -v $v -n daily-7d --query '{name:name,frequency:properties.schedulePolicy.schedulePolicyType,dailyRetention:properties.retentionPolicy.dailySchedule.retentionDuration.count}' -o json
        az backup item list -g $rgD -v $v --backup-management-type AzureIaasVM --query '[].{vm:properties.friendlyName,status:properties.protectionStatus,policy:properties.policyName}' -o table
    } { param($o) $o -match 'daily-7d' -and $o -match 'Healthy' }

    Test-Case 'B2' 'A backup job ran and finished with a recovery point' {
        az backup job list -g $rgD -v $v --query '[].{op:properties.operation,status:properties.status,duration:properties.duration}' -o table
        az backup recoverypoint list -g $rgD -v $v -c $vm -i $vm --backup-management-type AzureIaasVM --workload-type VM --query '[].{time:properties.recoveryPointTime}' -o table
    } { param($o) $o -match 'Backup\s+Completed' -and $o -match '\d{4}-\d{2}-\d{2}T\d{2}:' }

    Test-Case 'B5' 'Restore drill: the Azure Backup recovery point restores to managed disks' {
        $stg = 'strestore' + $suffix
        "scratch storage account: $stg"
        az storage account create -g $rgD -n $stg -l malaysiawest --sku Standard_LRS --allow-blob-public-access false --min-tls-version TLS1_2 --query provisioningState -o tsv 2>&1
        $rp = az backup recoverypoint list -g $rgD -v $v -c $vm -i $vm --backup-management-type AzureIaasVM --workload-type VM --query '[0].name' -o tsv
        "recovery point: $rp"
        $job = az backup restore restore-disks -g $rgD -v $v -c $vm -i $vm -r $rp --storage-account $stg --target-resource-group $rgD --restore-mode AlternateLocation -o json 2>&1 | Out-String | ConvertFrom-Json
        "restore job: $($job.name)"
        $status = ''
        for ($i = 0; $i -lt 90; $i++) {
            Start-Sleep 20
            $status = az backup job show -g $rgD -v $v -n $job.name --query 'properties.status' -o tsv 2>$null
            if ($i % 3 -eq 0) { "[{0}] job status: {1}" -f $i, $status }
            if ($status -in 'Completed', 'Failed', 'CompletedWithWarnings', 'Cancelled') { break }
        }
        "final job status: $status"
        $detail = az backup job show -g $rgD -v $v -n $job.name -o json 2>$null | Out-String | ConvertFrom-Json
        "data transfer from the vault: " + (($detail.properties.extendedInfo.tasksList | Where-Object { $_.taskId -like '*Transfer*' } | ForEach-Object { $_.status }) -join ',')
        $detail.properties.errorDetails | ForEach-Object { "warning: $($_.errorTitle): $($_.errorString)" }
        "restored disks (name, size, state):"
        az disk list -g $rgD -o json | ConvertFrom-Json | Where-Object { $_.name -like '*osdisk*' } | ForEach-Object { "  {0}  {1} GB  {2}" -f $_.name, $_.diskSizeGb, $_.provisioningState }
    } { param($o)
        $ok = ($o -match 'final job status: Completed(WithWarnings)?') -and ($o -match 'data transfer from the vault: Completed') -and ($o -match 'osdisk\S*\s+\d+ GB\s+Succeeded')
        if ($ok -and $o -match 'quota') { 'data and OS disk restored; the generated VM template could not be validated because another VM would exceed the 4 vCPU quota (expected here)' } else { $ok }
    }

    Test-Case 'B3' 'Logical dump of MariaDB works and keeps the stored procedures and triggers' {
        az vm run-command invoke -g $rgD -n $vm --command-id RunShellScript --scripts "@$Root\scripts\mariadb-dump.sh" --query 'value[0].message' -o tsv
    } { param($o) $o -match 'gzip ok' -and $o -match 'booking-.*\.sql\.gz' -and $o -match '(?m)^\d+\s*$' }

    Test-Case 'B4' 'Restore drill: the dump loads into a scratch database with the same row and routine counts' {
        $s = @'
set -e
FILE=$(ls -1t /var/backups/mariadb/booking-*.sql.gz | head -1)
mariadb -e "DROP DATABASE IF EXISTS booking_restore; CREATE DATABASE booking_restore"
zcat "$FILE" | mariadb booking_restore
for db in booking booking_restore; do
  t=$(mariadb -N -e "SELECT COUNT(*) FROM information_schema.TABLES WHERE TABLE_SCHEMA='$db'")
  r=$(mariadb -N -e "SELECT COUNT(*) FROM information_schema.ROUTINES WHERE ROUTINE_SCHEMA='$db'")
  g=$(mariadb -N -e "SELECT COUNT(*) FROM information_schema.TRIGGERS WHERE TRIGGER_SCHEMA='$db'")
  echo "$db tables=$t routines=$r triggers=$g"
done
# row counts for every table, original vs restored
for t in $(mariadb -N -e "SELECT TABLE_NAME FROM information_schema.TABLES WHERE TABLE_SCHEMA='booking' AND TABLE_TYPE='BASE TABLE'"); do
  a=$(mariadb -N -e "SELECT COUNT(*) FROM booking.\`$t\`"); b=$(mariadb -N -e "SELECT COUNT(*) FROM booking_restore.\`$t\`")
  [ "$a" = "$b" ] && echo "same   $t $a" || echo "DIFFER $t original=$a restored=$b"
done
mariadb -e "DROP DATABASE booking_restore"
echo restore-drill-finished
'@
        $f = Join-Path $env:TEMP 'b4.sh'; [IO.File]::WriteAllText($f, $s.Replace("`r`n", "`n"))
        az vm run-command invoke -g $rgD -n $vm --command-id RunShellScript --scripts "@$f" --query 'value[0].message' -o tsv
    } { param($o) $o -match 'restore-drill-finished' -and $o -notmatch 'DIFFER' -and $o -match 'same ' -and (([regex]::Match($o, 'booking tables=(\d+) routines=(\d+) triggers=(\d+)')).Groups[0].Value -replace 'booking ', '') -eq (([regex]::Match($o, 'booking_restore tables=(\d+) routines=(\d+) triggers=(\d+)')).Groups[0].Value -replace 'booking_restore ', '') }
}

# ============================================================================ hardening
if ($Group -contains 'hardening') {
    Test-Case 'H1' 'Azure Policy: allowed-locations and storage-network assignments exist on all three resource groups' {
        foreach ($rg in $rgN, $rgD, $rgP) { "== $rg"; az policy assignment list --resource-group $rg --query '[].name' -o tsv }
    } { param($o) ([regex]::Matches($o, 'allowed-locations')).Count -eq 3 -and ([regex]::Matches($o, 'storage-restrict-network')).Count -eq 3 }

    Test-Case 'H2' 'Azure Policy blocks creating a resource outside Malaysia West' {
        az network public-ip create -g $rgN -n policy-test-eastus -l eastus --sku Standard 2>&1
        "--- left behind (should be empty):"; az network public-ip list -g $rgN --query "[?name=='policy-test-eastus'].name" -o tsv
    } { param($o) $o -match 'RequestDisallowedByPolicy|disallowed by policy' -and $o -notmatch "(?s)left behind.*policy-test-eastus\s*$" }

    Test-Case 'H3' 'Microsoft Defender for Cloud: the Containers, Key Vault and Servers plans are on (the free trial accepts them)' {
        az security pricing list -o json 2>$null | ConvertFrom-Json | ForEach-Object { $_.value } | Where-Object { $_.name -in 'Containers', 'KeyVaults', 'VirtualMachines' } | ForEach-Object { "{0,-16} tier={1}  subPlan={2}" -f $_.name, $_.pricingTier, $_.subPlan }
    } { param($o) ([regex]::Matches($o, 'tier=Standard')).Count -eq 3 }
}

# ============================================================================ firewall =
# Run only after `enable_firewall = true` has been applied (docs/deploy.md section 13).
if ($Group -contains 'firewall') {
    # Runs a HEAD request from inside the app pod, so the traffic leaves the cluster like the app's own would.
    $phpTemplate = @'
kubectl exec -n shelter deploy/shelter -c app -- php -r '$c=stream_context_create(["http"=>["timeout"=>12,"method"=>"HEAD"]]);$h=@get_headers("__URL__",0,$c);echo $h?"REACHED ".$h[0]:"BLOCKED (no answer)";' 2>&1
'@
    function Get-PodRequest([string]$url) { $phpTemplate -replace '__URL__', $url }

    Test-Case 'F1' 'The cluster switched to user-defined routing and is healthy' {
        az aks show -g $rgP -n $aks --query '{state:provisioningState,outboundType:networkProfile.outboundType}' -o json
        Invoke-Wsl 'kubectl get nodes --no-headers'
    } { param($o) $o -match '"outboundType": "userDefinedRouting"' -and $o -match '"state": "Succeeded"' -and $o -match '\sReady\s' }

    Test-Case 'F2' 'The node subnet sends 0.0.0.0/0 to the firewall''s private IP' {
        $rt = az network route-table show -g $rgN -n rt-ws2-dev-myw-aks --query 'routes[].{name:name,prefix:addressPrefix,hop:nextHopType,ip:nextHopIpAddress}' -o json
        $rt
        $fw = az network firewall show -g $rgN -n fw-ws2-dev-myw --query 'ipConfigurations[0].privateIPAddress' -o tsv
        "firewall private IP: $fw"
        "route matches firewall: " + [bool](($rt -join ' ') -match [regex]::Escape($fw))
    } { param($o) $o -match 'VirtualAppliance' -and $o -match 'route matches firewall: True' }

    foreach ($t in @(@('F3a', 'https://github.com'), @('F3b', 'https://login.microsoftonline.com'), @('F3c', 'https://dev.toyyibpay.com'))) {
        $id = $t[0]; $url = $t[1]
        Test-Case $id "Allowed destination is reachable from a pod: $url" {
            Invoke-Wsl (Get-PodRequest $url)
        } { param($o) $o -match 'REACHED HTTP' }
    }

    foreach ($t in @(@('F4a', 'https://example.com'), @('F4b', 'https://www.bing.com'), @('F4c', 'https://api.ipify.org'))) {
        $id = $t[0]; $url = $t[1]
        Test-Case $id "Destination not on the list is blocked from a pod: $url" {
            Invoke-Wsl (Get-PodRequest $url)
        } { param($o) $o -match 'BLOCKED' }
    }

    Test-Case 'F5' 'The public site still works through the gateway and the backend is Healthy' {
        curl.exe -k -s -o NUL -w "home page HTTP %{http_code}`n" "https://$fqdn/"
        curl.exe -k -s -o NUL -w "photo      HTTP %{http_code}`n" "https://$fqdn/media/animal_images/cat1.jpg"
        az network application-gateway show-backend-health -g $rgN -n agw-ws2-dev-myw --query 'backendAddressPools[].backendHttpSettingsCollection[].servers[].health' -o tsv
        Invoke-Wsl 'kubectl exec -n shelter deploy/shelter -c app -- php artisan db:check-connections 2>&1 | grep -E "Connection Summary"'
    } { param($o) $o -match 'home page HTTP 200' -and $o -match 'photo\s+HTTP 200' -and $o -match 'Healthy' -and $o -match '5/5' }

    Test-Case 'F6' 'Image pulls: an image from an allowed registry starts, one from Docker Hub cannot be pulled' {
        Invoke-Wsl @'
kubectl delete pod pull-allowed pull-denied -n shelter --ignore-not-found >/dev/null 2>&1
kubectl run pull-allowed -n shelter --restart=Never --image=mcr.microsoft.com/azurelinux/busybox:1.36 --command -- sleep 30 >/dev/null
kubectl run pull-denied  -n shelter --restart=Never --image=docker.io/library/nginx:1.27-alpine >/dev/null
sleep 75
echo "== allowed: mcr.microsoft.com"; kubectl get pod pull-allowed -n shelter --no-headers
echo "== not on the list: docker.io";  kubectl get pod pull-denied -n shelter --no-headers
kubectl describe pod pull-denied -n shelter | grep -E "Failed|ErrImagePull|ImagePullBackOff" | head -2
kubectl delete pod pull-allowed pull-denied -n shelter --ignore-not-found >/dev/null 2>&1
'@
    } { param($o) $o -match 'pull-allowed\s+\d/\d\s+(Running|Completed)' -and $o -match 'pull-denied\s+\d/\d\s+(ErrImagePull|ImagePullBackOff)' }

    Test-Case 'F7' 'The firewall log records the denied requests from test F4' {
        $wsId = az monitor log-analytics workspace show -g $rgP -n log-ws2-dev-myw --query customerId -o tsv
        az monitor log-analytics query -w $wsId --analytics-query "AZFWApplicationRule | where TimeGenerated > ago(2h) and Action == 'Deny' | summarize denied=count() by Fqdn | top 8 by denied desc" -o table
    } { param($o) $o -match 'example\.com|bing\.com|ipify' }
}

# ============================================================================ ci =======
# Needs the repository variables from bootstrap's output, and one run of each workflow:
#   gh workflow run terraform.yml --ref main
#   gh workflow run image.yml --ref main -f tag=ci-test -f app_ref=main
if ($Group -contains 'ci') {
    $repoSlug = 'tttaufiqqq/ws2-azure-infra'
    function Get-LastRun([string]$wf) { (gh run list --repo $repoSlug --workflow $wf --status completed --limit 1 --json databaseId,conclusion,headSha -o json 2>$null) }

    Test-Case 'C1' 'GitHub Actions signs in to Azure with OIDC and pushes an image to the registry (no stored credential)' {
        $r = gh run list --repo $repoSlug --workflow image.yml --limit 1 --json databaseId,conclusion,status | ConvertFrom-Json
        "latest image.yml run: $($r[0].databaseId)  $($r[0].status)  $($r[0].conclusion)"
        gh run view $r[0].databaseId --repo $repoSlug --json jobs --jq '.jobs[] | "  job \(.name): \(.conclusion)"'
        "tags in the registry for shelter-app:"
        az acr repository show-tags -n $acr --repository shelter-app -o tsv
        "repository secrets that hold an Azure credential: " + @(gh secret list --repo $repoSlug --json name --jq '.[].name' | Where-Object { $_ -match 'AZURE|CLIENT_SECRET|ACR' }).Count
    } { param($o) $o -match 'completed\s+success' -and $o -match '(?m)^ci-test\s*$' -and $o -match 'hold an Azure credential: 0' }

    Test-Case 'C2' 'The Terraform workflow passes: format, validate (3 roots) and a state-only plan of envs/dev' {
        $r = gh run list --repo $repoSlug --workflow terraform.yml --limit 1 --json databaseId,conclusion,status | ConvertFrom-Json
        "latest terraform.yml run: $($r[0].databaseId)  $($r[0].status)  $($r[0].conclusion)"
        gh run view $r[0].databaseId --repo $repoSlug --json jobs --jq '.jobs[] | "  job \(.name): \(.conclusion)"'
    } { param($o) $o -match 'completed\s+success' -and ([regex]::Matches($o, 'job .*: success')).Count -ge 4 }

    Test-Case 'C3' 'The CI identity can read and plan but not change anything: no Contributor or Owner' {
        $ciPrincipal = (terraform "-chdir=$Root\bootstrap" output -raw ci_principal_id)
        az role assignment list --assignee $ciPrincipal --all --query '[].{role:roleDefinitionName,scope:scope}' -o json | ForEach-Object { $_ -replace '/subscriptions/[0-9a-f-]+', '/subscriptions/<id>' }
        "roles: " + ((az role assignment list --assignee $ciPrincipal --all --query '[].roleDefinitionName' -o tsv) -join ', ')
    } { param($o) $o -match 'Reader' -and $o -match 'Storage Blob Data Contributor' -and $o -match 'AcrPush' -and -not ((([regex]::Match($o, 'roles: (.*)')).Groups[1].Value.Trim() -split ', ') | Where-Object { $_ -in 'Contributor', 'Owner', 'User Access Administrator' }) }

    Test-Case 'C4' 'The federated credentials trust only this repository (immutable subject: main branch and pull requests)' {
        az identity federated-credential list -g rg-ws2-dev-myw-tfstate --identity-name id-ws2-dev-myw-ci --query '[].{name:name,subject:subject,issuer:issuer}' -o json | ForEach-Object { $_ -replace '@\d+', '@<id>' }
    } { param($o) $o -match 'token.actions.githubusercontent.com' -and $o -match 'ws2-azure-infra@<id>:ref:refs/heads/main' -and $o -match 'pull_request' }
}

# ============================================================================ private ===
# Needs enable_private_endpoints = true.
if ($Group -contains 'private') {
    $php2 = @'
kubectl exec -n shelter deploy/shelter -c app -- php -r 'foreach (["__KV__.vault.azure.net","__ST__.blob.core.windows.net","__ACR__.azurecr.io","__ACR__.malaysiawest.data.azurecr.io"] as $h) { echo str_pad($h, 62), gethostbyname($h), "\n"; }' 2>&1
'@ -replace '__KV__', $kv -replace '__ST__', $img -replace '__ACR__', $acr

    Test-Case 'P1' 'Three private endpoints exist and are approved (Key Vault, Blob Storage, registry)' {
        az network private-endpoint list -g $rgN -o json | ConvertFrom-Json | ForEach-Object { "{0,-44} {1}" -f $_.name, $_.privateLinkServiceConnections[0].privateLinkServiceConnectionState.status }
    } { param($o) $o -match 'key-vault\s+Approved' -and $o -match 'storage-blob\s+Approved' -and $o -match 'registry\s+Approved' }

    Test-Case 'P2' 'Inside the VNet the three service names resolve to private addresses' {
        Invoke-Wsl $php2
    } { param($o) ([regex]::Matches($o, '10\.20\.5\.(3[2-9]|[45]\d|6[0-3])')).Count -ge 3 }

    Test-Case 'P3' 'The private DNS zones exist and are linked to the VNet' {
        foreach ($z in 'privatelink.vaultcore.azure.net', 'privatelink.blob.core.windows.net', 'privatelink.azurecr.io') {
            $links = @(az network private-dns link vnet list -g $rgN -z $z --query '[].name' -o tsv 2>$null).Count
            "{0,-40} links={1}" -f $z, $links
        }
    } { param($o) ([regex]::Matches($o, 'links=1')).Count -eq 3 }

    Test-Case 'P4' 'Key Vault and Storage no longer admit the AKS subnet, yet the app still reads secrets after a restart (so it uses the private path)' {
        "key vault virtual network rules : " + @(az keyvault show -n $kv --query 'properties.networkAcls.virtualNetworkRules[].id' -o tsv).Count
        "storage virtual network rules   : " + @(az storage account show -g $rgP -n $img --query 'networkRuleSet.virtualNetworkRules[].virtualNetworkResourceId' -o tsv).Count
        Invoke-Wsl 'kubectl rollout restart deploy/shelter -n shelter >/dev/null; kubectl rollout status deploy/shelter -n shelter --timeout=300s; sleep 15; kubectl exec -n shelter deploy/shelter -c app -- php artisan db:check-connections 2>&1 | grep -E "Connection Summary"'
        Invoke-Wsl 'kubectl exec -n shelter deploy/shelter -c app -- php artisan tinker --execute="Storage::disk(\"images\")->put(\"healthcheck/pe.txt\",\"ok\"); echo Storage::disk(\"images\")->get(\"healthcheck/pe.txt\"), PHP_EOL; Storage::disk(\"images\")->delete(\"healthcheck/pe.txt\");" 2>&1'
    } { param($o) $o -match 'key vault virtual network rules : 0' -and $o -match 'storage virtual network rules   : 0' -and $o -match '5/5 databases online' -and $o -match '(?m)^ok\s*$' }

    Test-Case 'P5' 'Registry: Premium, firewall default-deny, and the cluster still pulls from it (forced pull, no cache)' {
        az acr show -n $acr --query '{sku:sku.name,publicAccess:publicNetworkAccess,defaultAction:networkRuleSet.defaultAction}' -o json
        Invoke-Wsl @"
kubectl delete pod pe-pull -n shelter --ignore-not-found >/dev/null 2>&1
kubectl run pe-pull -n shelter --restart=Never --image=$acr.azurecr.io/shelter-web:v5 --image-pull-policy=Always --command -- sleep 20 >/dev/null
sleep 40
kubectl get pod pe-pull -n shelter --no-headers
kubectl describe pod pe-pull -n shelter | grep -E 'Pulling|Pulled|Failed' | head -3
kubectl delete pod pe-pull -n shelter --ignore-not-found >/dev/null 2>&1
"@
    } { param($o) $o -match '"sku": "Premium"' -and $o -match '"defaultAction": "Deny"' -and $o -match 'pe-pull\s+\d/\d\s+(Running|Completed)' }
}

# ============================================================================ audit =====
if ($Group -contains 'audit') {
    Test-Case 'J1' 'The nightly audit job runs on the cluster and finds no orphans in a consistent database' {
        Invoke-Wsl @'
kubectl get cronjob shelter-db-audit -n shelter
kubectl delete job audit-now -n shelter --ignore-not-found >/dev/null 2>&1
kubectl create job --from=cronjob/shelter-db-audit audit-now -n shelter >/dev/null
kubectl wait --for=condition=complete job/audit-now -n shelter --timeout=180s 2>&1 || true
kubectl get job audit-now -n shelter
kubectl logs -n shelter job/audit-now --tail=16
'@
    } { param($o) $o -match 'audit-now\s+Complete\s+1/1' -and $o -match '0 orphan\(s\) in 12 check\(s\)' }

    Test-Case 'J2' 'The same job FAILS when a cross-database reference is broken (an orphan is planted, then removed)' {
        Invoke-Wsl @'
# plant one orphan: point an animal at a slot id that does not exist
kubectl exec -n shelter deploy/shelter -c app -- php artisan tinker --execute='$a=DB::connection("animals")->table("animal")->orderBy("id")->first(); file_put_contents("/tmp/orphan.json", json_encode(["id"=>$a->id,"slot"=>$a->slotID])); DB::connection("animals")->table("animal")->where("id",$a->id)->update(["slotID"=>999999]); echo "planted on animal ".$a->id, PHP_EOL;'
kubectl delete job audit-orphan -n shelter --ignore-not-found >/dev/null 2>&1
kubectl create job --from=cronjob/shelter-db-audit audit-orphan -n shelter >/dev/null
sleep 45
kubectl get job audit-orphan -n shelter
kubectl logs -n shelter job/audit-orphan --tail=20
# put it back
kubectl exec -n shelter deploy/shelter -c app -- php artisan tinker --execute='$o=json_decode(file_get_contents("/tmp/orphan.json"),true); DB::connection("animals")->table("animal")->where("id",$o["id"])->update(["slotID"=>$o["slot"]]); echo "restored animal ".$o["id"], PHP_EOL;'
kubectl delete job audit-orphan -n shelter --ignore-not-found >/dev/null 2>&1
'@
    } { param($o) $o -match 'planted on animal' -and $o -match 'animals\.animal\.slotID -> shelter\.slot\.id\s+1' -and $o -match 'Logical foreign key orphans were found' -and $o -match 'restored animal' }
}

# ============================================================================ load ======
# Standards. An "error" is any response that is not 2xx or 3xx, including no response within 15 s.
#   L1  10 users, keep-alive : errors under 1 %, 95th percentile under 3 s   (normal busy period)
#   L2  30 users, keep-alive : errors under 1 %, 95th percentile under 5 s   (heavy)
#   L3  60 users, keep-alive : errors under 1 %, 95th percentile under 8 s   (saturation: it must queue, not fail)
#   L4  30 users, a NEW TLS connection per request : errors under 2 %, 95th percentile under 5 s
#       (worst case for the gateway: every request pays a TLS handshake; a browser does not do this)
# After each run the site must answer 200 within 10 s and the app pod must not have restarted.
# Why keep-alive is the standard: the first version of these tests opened a new connection for every
# request and reported timeouts that were the gateway's handshake limit, not the app (docs/testing.md).
if ($Group -contains 'load') {
    $loads = @(
        @('L1', 10, 45, 1.0, 3000, $true, 'normal busy period: 10 concurrent users for 45 seconds'),
        @('L2', 30, 30, 1.0, 5000, $true, 'heavy: 30 concurrent users for 30 seconds'),
        @('L3', 60, 30, 1.0, 8000, $true, 'saturation: 60 concurrent users for 30 seconds, it must queue and not fail'),
        @('L4', 30, 30, 2.0, 5000, $false, 'worst case: 30 users, a new TLS connection for every request')
    )
    foreach ($cfg in $loads) {
        $id = $cfg[0]; $conc = $cfg[1]; $secs = $cfg[2]; $script:LoadMaxErr = $cfg[3]; $script:LoadMaxP95 = $cfg[4]; $ka = $cfg[5]; $label = $cfg[6]
        $loadArgs = @("https://$fqdn", '--paths', '/', '/login', '--concurrency', $conc, '--seconds', $secs)
        if ($ka) { $loadArgs += '--keepalive' }
        Test-Case $id "Load ($label): errors under $($cfg[3]) %, 95th percentile under $($cfg[4] / 1000) s, healthy afterwards" {
            python "$Root\scripts\tests\loadtest.py" @loadArgs
            "node and pods right after the run:"; Invoke-Wsl 'kubectl top node --no-headers; kubectl top pod -n shelter --no-headers'
            "after the run: home page HTTP " + (curl.exe -k -s -o NUL -w '%{http_code} in %{time_total}s' --max-time 10 "https://$fqdn/")
            "app pod restarts: " + (Invoke-Wsl "kubectl get pods -n shelter -l app=shelter --no-headers | awk '{print `$4}'")
        } {
            param($o)
            $j = [regex]::Match($o, '(?s)\{.*?\n\}\s*\n').Value | ConvertFrom-Json
            $healthy = ($o -match 'after the run: home page HTTP 200') -and ($o -match 'app pod restarts: 0')
            $note = "{0} requests, {1}/s, p50 {2} ms, p95 {3} ms, errors {4} % ({5})" -f $j.requests, $j.requests_per_second, $j.latency_ms.p50, $j.latency_ms.p95, $j.error_rate_percent, $j.mode
            # a run that produced no measurement must FAIL, not pass: $null -lt 2 is true in PowerShell
            if (-not $j -or -not $j.requests -or $null -eq $j.error_rate_percent) { return $false }
            if ($healthy -and ($j.error_rate_percent -lt $script:LoadMaxErr) -and ($j.latency_ms.p95 -lt $script:LoadMaxP95)) { $note } else { $false }
        }
    }
}

# ============================================================================ resilience
# These stop and restart real components. Run them last, then destroy.
if ($Group -contains 'resilience') {
    function Wait-SiteUp([int]$Max = 600) {
        $t0 = Get-Date
        while (((Get-Date) - $t0).TotalSeconds -lt $Max) {
            if ((curl.exe -k -s -o NUL -w '%{http_code}' --max-time 8 "https://$fqdn/") -eq '200') { return [int](((Get-Date) - $t0).TotalSeconds) }
            Start-Sleep 3
        }
        return -1
    }
    function Wait-DbCheck([string]$Want = '5/5', [int]$Max = 480) {
        $t0 = Get-Date
        while (((Get-Date) - $t0).TotalSeconds -lt $Max) {
            $o = Invoke-Wsl 'kubectl exec -n shelter deploy/shelter -c app -- php artisan db:check-connections 2>&1 | grep -E "Connection Summary"' | Out-String
            if ($o -match [regex]::Escape($Want)) { return [int](((Get-Date) - $t0).TotalSeconds) }
            Start-Sleep 10
        }
        return -1
    }
    $mc = "MC_${rgP}_${aks}_malaysiawest"

    Test-Case 'R1' 'Killing the app pod: the site comes back by itself' {
        Invoke-Wsl 'kubectl delete pod -n shelter -l app=shelter --wait=false'
        $secs = Wait-SiteUp 240
        "site back at 200 after $secs seconds"
    } { param($o) if ($o -match 'after (\d+) seconds' -and [int]$Matches[1] -ge 0 -and [int]$Matches[1] -le 180) { "recovered in $($Matches[1]) s" } else { $false } }

    Test-Case 'R2' 'Rebooting the AKS node: the node, the pods, Argo CD and the site all recover by themselves' {
        $vmss = az vmss list -g $mc --query '[0].name' -o tsv
        "restarting scale set $vmss, instance 0"
        $t0 = Get-Date
        az vmss restart -g $mc -n $vmss --instance-ids 0 2>&1 | Select-Object -Last 1
        $secs = Wait-SiteUp 900
        "site back at 200 $([int](((Get-Date) - $t0).TotalSeconds)) seconds after the reboot was started (waited $secs s after the command returned)"
        Invoke-Wsl 'kubectl get nodes --no-headers; kubectl get pods -n shelter --no-headers; kubectl get applications -n argocd --no-headers'
    } { param($o)
        $m = [regex]::Match($o, 'site back at 200 (\d+) seconds after the reboot')
        if ($m.Success -and $o -match '\sReady\s' -and $o -match 'shelter\s+Synced\s+Healthy') { "node, pods, Argo CD and the site recovered by themselves, $($m.Groups[1].Value) s after the reboot started" } else { $false }
    }

    foreach ($t in @(@('R3', 'MySQL', 'mysql', "mysql-ws2-dev-myw-$suffix", '2/5', 'the shelter, animals and reporting databases'), @('R4', 'PostgreSQL', 'postgres', "psql-ws2-dev-myw-$suffix", '4/5', 'the users database'))) {
        $id = $t[0]; $engine = $t[1]; $cli = $t[2]; $server = $t[3]; $want = $t[4]; $what = $t[5]
        Test-Case $id "Stopping the managed $engine server ($what): the app degrades without crashing, and recovers when it starts again" {
            $t0 = Get-Date
            "stopping $server"
            az $cli flexible-server stop -g $rgD -n $server 2>&1 | Select-Object -Last 1
            Start-Sleep 20
            $during = Invoke-Wsl 'kubectl exec -n shelter deploy/shelter -c app -- php artisan db:check-connections 2>&1 | grep -E "Connection Summary"' | Out-String
            "while stopped: $($during.Trim())"
            "home page while stopped : HTTP " + (curl.exe -k -s -o NUL -w '%{http_code}' --max-time 20 "https://$fqdn/")
            "pod restarts while stopped: " + (Invoke-Wsl "kubectl get pods -n shelter -l app=shelter --no-headers | awk '{print `$4}'")
            "starting $server"
            az $cli flexible-server start -g $rgD -n $server 2>&1 | Select-Object -Last 1
            $secs = Wait-DbCheck '5/5' 480
            "all five databases online again; total time from stopping the server: $([int](((Get-Date) - $t0).TotalSeconds)) seconds (waited $secs s after the start command returned)"
        } { param($o)
            $tot = [regex]::Match($o, 'total time from stopping the server: (\d+) seconds')
            if ($o -match [regex]::Escape($want) -and $o -match 'while stopped : HTTP (200|503)' -and $tot.Success -and $o -match 'pod restarts while stopped: 0') { "degraded to $want with the site still answering and no pod restarts, then fully recovered; stop-to-recovered $($tot.Groups[1].Value) s" } else { $false }
        }
    }

    Test-Case 'R5' 'Restarting the MariaDB VM: MariaDB starts by itself and the data is intact' {
        $counts = @'
mariadb -N -e "SELECT COUNT(*) FROM information_schema.TABLES WHERE TABLE_SCHEMA='booking'; SELECT COUNT(*) FROM information_schema.ROUTINES WHERE ROUTINE_SCHEMA='booking'"
'@
        $f = Join-Path $env:TEMP 'r5.sh'; [IO.File]::WriteAllText($f, $counts.Replace("`r`n", "`n") + "`n")
        $count = { az vm run-command invoke -g $rgD -n vm-ws2-dev-myw-mariadb --command-id RunShellScript --scripts "@$f" --query 'value[0].message' -o tsv }
        "before: " + ((& $count) -join ' ' -replace '\s+', ' ')
        $t0 = Get-Date
        az vm restart -g $rgD -n vm-ws2-dev-myw-mariadb 2>&1 | Select-Object -Last 1
        $secs = Wait-DbCheck '5/5' 480
        "all five databases online; total time from starting the restart: $([int](((Get-Date) - $t0).TotalSeconds)) seconds"
        "after : " + ((& $count) -join ' ' -replace '\s+', ' ')
    } { param($o)
        $b = [regex]::Match($o, 'before: .*?\[stdout\]\s*(\d+)\s+(\d+)'); $a = [regex]::Match($o, 'after : .*?\[stdout\]\s*(\d+)\s+(\d+)')
        $t = [regex]::Match($o, 'total time from starting the restart: (\d+) seconds')
        if ($t.Success -and $b.Success -and $a.Success -and ($b.Groups[1].Value -eq $a.Groups[1].Value) -and ($b.Groups[2].Value -eq $a.Groups[2].Value)) { "MariaDB started by itself; tables and routines unchanged ($($a.Groups[1].Value) and $($a.Groups[2].Value)); restart-to-recovered $($t.Groups[1].Value) s" } else { $false }
    }
}

# ============================================================================ restore ===
# A second VM cannot be created next to the cluster and the original VM: in this subscription a
# DEALLOCATED VM still counts against the 4 vCPU quota (found while writing this test), so there is
# no room. The realistic recovery action fits anyway: replace the failed VM's disk with the disk
# restored from the recovery point. A marker written AFTER the backup must be gone from the restored
# data, which proves the data came from the backup and not from the live disk.
if ($Group -contains 'restore') {
    Test-Case 'B6' 'Full restore: the VM boots from a disk restored from the Azure Backup recovery point, with the backed-up data and without what was written after the backup' {
        $v = 'rsv-ws2-dev-myw'; $vm = 'vm-ws2-dev-myw-mariadb'; $stg = "strestore$suffix"
        function Invoke-OnVm([string]$bash) { $f = Join-Path $env:TEMP 'b6.sh'; [IO.File]::WriteAllText($f, $bash.Replace("`r`n", "`n") + "`n"); az vm run-command invoke -g $rgD -n $vm --command-id RunShellScript --scripts "@$f" --query 'value[0].message' -o tsv }
        $countSql = @'
mariadb -N -e "SELECT COUNT(*) FROM information_schema.TABLES WHERE TABLE_SCHEMA='booking'; SELECT COUNT(*) FROM information_schema.ROUTINES WHERE ROUTINE_SCHEMA='booking'; SELECT COUNT(*) FROM information_schema.TRIGGERS WHERE TRIGGER_SCHEMA='booking'"
'@
        $flat = { param($x) (($x -join ' ') -replace '\s+', ' ') -replace '^.*?\[stdout\]\s*', '' -replace '\s*\[stderr\].*$', '' }
        # The first backup was taken before the databases were migrated, so it holds an empty booking database.
        # Take a fresh one, so the recovery point under test contains the data.
        "taking a fresh backup (incremental: much quicker than the first)"
        $bj = az backup protection backup-now -g $rgD -v $v -c $vm -i $vm --backup-management-type AzureIaasVM --workload-type VM --retain-until 31-12-2026 -o json 2>$null | Out-String | ConvertFrom-Json
        for ($i = 0; $i -lt 150; $i++) { Start-Sleep 20; $bst = az backup job show -g $rgD -v $v -n $bj.name --query 'properties.status' -o tsv 2>$null; if ($bst -in 'Completed', 'CompletedWithWarnings', 'Failed') { break } }
        "fresh backup job: $bst"
        "counts at backup time (tables routines triggers): " + (& $flat (Invoke-OnVm $countSql))
        "writing a marker table AFTER the backup (it must not survive the restore)"
        Invoke-OnVm "mariadb -e `"CREATE TABLE booking.restore_marker (created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP); INSERT INTO booking.restore_marker VALUES (NOW())`"" | Out-Null
        "counts with the marker (tables routines triggers): " + (& $flat (Invoke-OnVm $countSql))

        az storage account create -g $rgD -n $stg -l malaysiawest --sku Standard_LRS --allow-blob-public-access false -o none 2>&1
        $rpAll = az backup recoverypoint list -g $rgD -v $v -c $vm -i $vm --backup-management-type AzureIaasVM --workload-type VM -o json | Out-String | ConvertFrom-Json
        $rp = ($rpAll | Sort-Object { [datetime]$_.properties.recoveryPointTime } -Descending | Select-Object -First 1)
        "recovery points: $(@($rpAll).Count); restoring the newest, taken $($rp.properties.recoveryPointTime)"
        $job = az backup restore restore-disks -g $rgD -v $v -c $vm -i $vm -r $rp.name --storage-account $stg --target-resource-group $rgD --restore-mode AlternateLocation -o json | Out-String | ConvertFrom-Json
        for ($i = 0; $i -lt 90; $i++) { Start-Sleep 20; $st = az backup job show -g $rgD -v $v -n $job.name --query 'properties.status' -o tsv; if ($st -in 'Completed', 'CompletedWithWarnings', 'Failed') { break } }
        "restore job: $st"
        $disk = az disk list -g $rgD -o json | ConvertFrom-Json | Where-Object { $_.name -like '*osdisk*' } | Sort-Object timeCreated -Descending | Select-Object -First 1
        "restored disk: $($disk.name)"

        "swapping the VM's OS disk for the restored one (the VM must be deallocated first)"
        az vm deallocate -g $rgD -n $vm 2>&1 | Select-Object -Last 1
        az vm update -g $rgD -n $vm --os-disk $disk.id -o none 2>&1 | Select-Object -Last 3
        az vm start -g $rgD -n $vm 2>&1 | Select-Object -Last 1
        "VM state: " + (az vm show -g $rgD -n $vm -d --query powerState -o tsv)
        $up = $false
        for ($i = 0; $i -lt 30; $i++) { Start-Sleep 10; $c = Invoke-OnVm 'systemctl is-active mariadb'; if (($c -join ' ') -match 'active') { $up = $true; break } }
        "mariadb active after the restore: $up"
        "counts from the restored data (tables routines triggers): " + (& $flat (Invoke-OnVm $countSql))
        "marker table present after the restore: " + ((Invoke-OnVm "mariadb -N -e `"SELECT COUNT(*) FROM information_schema.TABLES WHERE TABLE_SCHEMA='booking' AND TABLE_NAME='restore_marker'`"") -join ' ' -replace '\s+', ' ' -replace '^.*?\[stdout\]\s*', '' -replace '\s*\[stderr\].*$', '')
        "all five databases through the app: " + ((Invoke-Wsl 'kubectl exec -n shelter deploy/shelter -c app -- php artisan db:check-connections 2>&1 | grep -E "Connection Summary"') | Out-String).Trim()
    } { param($o)
        $b = [regex]::Match($o, 'counts at backup time[^:]*: (\d+) (\d+) (\d+)'); $w = [regex]::Match($o, 'counts with the marker[^:]*: (\d+) (\d+) (\d+)'); $r = [regex]::Match($o, 'counts from the restored data[^:]*: (\d+) (\d+) (\d+)')
        $marker = [regex]::Match($o, 'marker table present after the restore: (\d+)')
        if ($o -match 'fresh backup job: Completed' -and $b.Success -and $w.Success -and $r.Success -and $marker.Success `
            -and ([int]$w.Groups[1].Value -eq [int]$b.Groups[1].Value + 1) `
            -and ($r.Value.Split(':')[1].Trim() -eq $b.Value.Split(':')[1].Trim()) `
            -and ($marker.Groups[1].Value -eq '0') -and $o -match 'mariadb active after the restore: True' -and $o -match 'VM state: VM running') {
            "restored from the recovery point: " + $r.Value.Split(':')[1].Trim() + " (tables routines triggers) as at backup time, and the marker written afterwards is gone"
        } else { $false }
    }
}

# ============================================================================ apptests ==
# The app's own Pest suite (343 tests) against throwaway PostgreSQL, MySQL and MariaDB containers in
# Docker. Needs no Azure. scripts/app-tests/run.sh explains the safety measures.
if ($Group -contains 'apptests') {
    $runSh = (Join-Path $Root 'scripts\app-tests\run.sh') -replace '\\', '/' -replace '^([A-Za-z]):', { '/mnt/' + $_.Groups[1].Value.ToLower() }
    $lastRun = Join-Path $Root 'scripts\app-tests\last-run.txt'

    Test-Case 'T1' "The app's own test suite, without the browser tests (Unit, Feature, Procedures) passes on throwaway databases" {
        Invoke-Wsl "export PEST_FLAGS=--compact; bash '$runSh' --exclude-testsuite=Browser > /dev/null 2>&1; sed -n '/== running the suite/,`$p' '$($runSh -replace 'run.sh', 'last-run.txt')' | grep -vE '^\s*$' | tail -14"
    } { param($o) if ($o -match 'Tests:\s+(\d+) passed' -and $o -notmatch 'failed') { "$($Matches[1]) tests passed" } else { $false } }

    Test-Case 'T2' "The app's 7 browser tests (headless Chromium) pass on throwaway databases" {
        Invoke-Wsl "export BROWSER=1 PEST_FLAGS=--compact; bash '$runSh' --testsuite=Browser > /tmp/browser-console.txt 2>&1; sed -n '/== running the suite/,`$p' '$($runSh -replace 'run.sh', 'last-run.txt')' | grep -vE '^\s*$' | tail -14"
    } { param($o) if ($o -match 'Tests:\s+(\d+) passed' -and $o -notmatch 'failed') { "$($Matches[1]) tests passed" } else { $false } }
}

$rows = @(Get-Content $script:ResultsFile -ErrorAction SilentlyContinue)
Write-Host "`nresults: $($rows.Count) tests recorded in $script:ResultsFile"
