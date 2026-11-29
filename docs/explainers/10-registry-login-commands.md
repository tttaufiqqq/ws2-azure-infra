# What the registry login commands do

## The question

What do the commands that log Docker (in WSL) in to the Azure container registry actually do?

## The idea

Docker runs in WSL, but the Azure sign-in lives in `az` on Windows. The commands fetch a short-lived token from Windows and hand it to Docker in WSL, so nothing permanent is stored.

## Line by line

```powershell
$token = az acr login --name acrws2devmywgi5l --expose-token --output tsv --query accessToken 2>$null
```
Asks Azure for a temporary registry token using the signed-in account. `--expose-token` prints it instead of using it, `--query accessToken` keeps only the token text, `--output tsv` prints plain text, and `2>$null` discards the two WARNING lines (without it they end up inside `$token` and Docker rejects it).

```powershell
$env:ACR_TOKEN = $token
$env:WSLENV = "ACR_TOKEN"
```
Puts the token in an environment variable. `WSLENV` lists the Windows variables that WSL may see, so `ACR_TOKEN` becomes visible inside WSL for the next command only.

```powershell
wsl.exe -e bash -lc 'printf %s "$ACR_TOKEN" | docker login acrws2devmywgi5l.azurecr.io --username 00000000-0000-0000-0000-000000000000 --password-stdin'
```
Runs a command in WSL. `printf %s` prints the token with nothing added, and `docker login` reads it from the pipe (`--password-stdin`), so it never appears on a command line or in history. The username `00000000-0000-0000-0000-000000000000` is a fixed placeholder that tells Azure the password is a token, not a user's password.

```powershell
Remove-Item Env:ACR_TOKEN
```
Removes the variable from the session.

The result is a login stored in WSL that lasts about 3 hours.

## Why not pipe `$token` straight into `wsl.exe`

It works in some shells, but depending on the PowerShell version and encoding settings, extra bytes (a byte-order mark or CRLF) can be added to the text, and Docker then answers `unauthorized`. Passing the token as an environment variable avoids stdin altogether.

## The Terraform commands, for comparison

| Command | Effect |
|---|---|
| `terraform init "-backend-config=backend.hcl"` | Downloads providers, registers modules, connects to the remote state. Builds nothing. |
| `terraform plan "-out=plan3.tfplan"` | Compares code with Azure and lists what would change. Creates nothing. Saves the list. |
| `terraform apply "plan3.tfplan"` | Carries out the saved plan. The only one that changes Azure. |
