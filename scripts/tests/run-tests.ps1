# Runs the environment tests and writes evidence to docs/evidence/tests/.
#
#   .\scripts\tests\run-tests.ps1                       # everything that can run now
#   .\scripts\tests\run-tests.ps1 -Group infra,edge     # some groups
#   .\scripts\tests\run-tests.ps1 -Only E1,E2           # single tests
#
# Needs: az (logged in), terraform and curl.exe in Windows; kubectl, openssl and
# python3 in WSL. The environment must be deployed (docs/deploy.md).
param(
    [string[]]$Group = @('static', 'infra', 'data', 'identity', 'edge', 'gitops', 'app', 'capacity', 'monitoring', 'backup', 'hardening'),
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
        'Microsoft.OperationalInsights/workspaces', 'Microsoft.Network/natGateways', 'Microsoft.Network/virtualNetworks', 'Microsoft.ManagedIdentity/userAssignedIdentities'
        foreach ($w in $want) { "{0,-6} {1}" -f $(if ($types -contains $w) { 'found' } else { 'MISSING' }), $w }
    } { param($o) $o -notmatch 'MISSING' }
}

# ============================================================================ data =====
if ($Group -contains 'data') {
    Test-Case 'N1' 'Pods resolve the three database names privately and reach their ports' {
        Invoke-Wsl @"
cd '$($Root -replace '\\','/' -replace '^C:','/mnt/c')'
kubectl delete pod nettest -n default --ignore-not-found >/dev/null 2>&1
kubectl run nettest --rm -i --restart=Never --image=nicolaka/netshoot --env SUFFIX=$suffix -- bash -c "`$(cat scripts/nettest.sh)" 2>&1
"@
    } { param($o) ($o -match 'psql-ws2-dev-myw-\w+\.postgres.*5432.*succeeded') -and ([regex]::Matches($o, 'succeeded')).Count -ge 3 -and $o -notmatch 'does not resolve' }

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

    Test-Case 'N5' 'Migration and seeding completed on all five databases (one-off job)' {
        Invoke-Wsl 'kubectl get job db-fresh-all -n shelter; kubectl logs -n shelter job/db-fresh-all 2>&1 | grep -E "Running migrations on|DONE|refreshed" | tail -12; kubectl logs -n shelter job/db-fresh-all 2>&1 | grep -ciE "error|exception|failed"'
    } { param($o) $o -match 'Complete\s+1/1' -and $o -match 'All databases have been refreshed' }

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

    Test-Case 'M7' 'Alerts and budget' {
        'not created: no alert_email was set, so the action group, alert rules and budget are skipped by design'
    } { param($o) $false } -Skip 'Needs alert_email in terraform.tfvars (a personal address, kept out of the repo). Not run.'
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
        "disks created by the restore:"
        az disk list -g $rgD --query "[?contains(name,'mariadb')].{name:name,sizeGb:diskSizeGb,state:provisioningState}" -o table
    } { param($o) $o -match 'final job status: Completed' -and $o -match 'restored|osdisk|datadisk|OsDisk|DataDisk|mariadb' }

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

    Test-Case 'H3' 'Defender for Cloud plans' { 'not enabled in this run' } { param($o) $false } -Skip 'enable_defender = false for this run; the first apply keeps it off in case the subscription refuses a plan.'
}

$rows = @(Get-Content $script:ResultsFile -ErrorAction SilentlyContinue)
Write-Host "`nresults: $($rows.Count) tests recorded in $script:ResultsFile"
