# Explainers

Short write-ups of things that were asked about while building this project. Each file answers one question. New questions get a new file and a line in this index.

| File | Question it answers |
|---|---|
| [01-quota-check-command.md](01-quota-check-command.md) | What does the quota-check command do, and what did its output mean? |
| [02-region-and-sku-choice.md](02-region-and-sku-choice.md) | Why Malaysia West and `Standard_B2als_v2`? What fits in 4 vCPUs? |
| [03-how-the-terraform-works.md](03-how-the-terraform-works.md) | How do the bootstrap, the modules and `envs/dev` fit together? |
| [04-running-it-from-wsl.md](04-running-it-from-wsl.md) | Which tools run in Windows and which in WSL, and how do I deploy step by step? |
| [05-state-locking-and-the-stuck-lease.md](05-state-locking-and-the-stuck-lease.md) | What is the state lock, why did it get stuck, and what does `lease break` do? |
| [06-why-apply-did-not-ask.md](06-why-apply-did-not-ask.md) | Why did `apply` start without asking for confirmation? |
| *07* | *Moved to [Docker images](../docker.md), which is now an article of its own.* |
| [08-ssl-tls-and-the-mysql-choice.md](08-ssl-tls-and-the-mysql-choice.md) | What is SSL/TLS, and why does it matter for connecting the app to MySQL? |
| [09-state-vs-working-directory.md](09-state-vs-working-directory.md) | Why does `terraform init` need to be re-run when the state is in Azure? |
| [10-registry-login-commands.md](10-registry-login-commands.md) | What do the commands that log Docker in to the registry actually do? |
| [11-database-ports.md](11-database-ports.md) | Why does the connection check show ports like 3307 when MySQL uses 3306? |
| [12-photos-in-blob-storage.md](12-photos-in-blob-storage.md) | Why move photos from Cloudinary to Blob Storage, and how does it work without a key? |
| [13-argocd-in-terraform-and-the-public-address.md](13-argocd-in-terraform-and-the-public-address.md) | Where does Argo CD really run, and how does the app get an Azure link? |

Status when these were written (27/11/2026): the Terraform passes `terraform validate`. Nothing has been applied to Azure yet, so every behaviour described here is the intended one, not an observed one.
