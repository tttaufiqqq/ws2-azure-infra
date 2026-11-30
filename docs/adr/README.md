# Architecture decision records

Short records of the decisions that shaped this environment: what forced the choice, what was chosen, and what it costs. The [implementation log](../implementation-log.md) has the story of how each came about.

| # | Decision |
|---|---|
| 0001 | [Terraform with remote state in Azure Storage](0001-terraform-with-remote-state-in-azure-storage.md) |
| 0002 | [One region, one VNet, small sizes](0002-one-region-one-vnet-small-sizes.md) |
| 0003 | [No stored credentials: Workload Identity and Key Vault CSI](0003-no-stored-credentials-workload-identity-and-key-vault-csi.md) |
| 0004 | [Keep MySQL's TLS requirement and change the app](0004-keep-mysql-tls-and-change-the-app.md) |
| 0005 | [Photos in private Blob Storage, served by the app](0005-photos-in-private-blob-storage-served-by-the-app.md) |
| 0006 | [Argo CD from a separate public repository, installed by Terraform](0006-argo-cd-from-a-separate-public-repository-installed-by-terraform.md) |
| 0007 | [Application Gateway WAF_v2 for HTTPS](0007-application-gateway-waf_v2-for-https.md) |
| 0008 | [Azure Firewall for egress: Standard SKU, with the API server's allow-list updated](0008-azure-firewall-standard-for-egress.md) |
| 0009 | [Backups: managed engines back themselves up, the VM needs Azure Backup](0009-backups-managed-engines-back-themselves-up-the-vm-needs-azure-backup.md) |
| 0010 | [CI with OIDC and a read-only identity](0010-ci-with-oidc-and-a-read-only-identity.md) |
| 0011 | [Private endpoints for Key Vault, Blob Storage and the registry](0011-private-endpoints-for-key-vault-storage-and-registry.md) |
| 0012 | [The nightly reconciliation runs as a CronJob, as its own command](0012-nightly-audit-as-a-cronjob.md) |
