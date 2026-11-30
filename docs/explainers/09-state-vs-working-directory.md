# State versus the working directory

## The question

The backend is in Azure Storage, so why does `terraform init` need to be run again, and why does Terraform complain `Module not installed`?

## Two different things

| What | Where | What it holds |
|---|---|---|
| **State** | Azure Storage, `tfstate` container | What Terraform has built: resources and their IDs |
| **Working directory** (`.terraform/`) | The machine running Terraform, inside `envs/dev` | Downloaded providers, installed modules, and a copy of the backend settings |

The state is data about the real world. The working directory is a local cache of the code Terraform needs to run. Modules are code, so they cannot live in the state.

## When `terraform init` must be run again

- A **new module** is added to the code (this happened with `workload-identity`).
- A **provider** or its version changes.
- The **backend** settings change.
- Terraform runs on a **new machine or fresh clone**, where `.terraform/` does not exist yet.

It is not needed for edits to existing resources or variables.

![`Module not installed`](../evidence/24-module-not-installed.png)
*`terraform plan` failing with `Module not installed` for `workload_identity`; `terraform init` fixes it.*

![`init` succeeds](../evidence/11-init-succeeds.png)
*`terraform init` on retry, reusing `azurerm` v4.81.0, `random` v3.9.1 and `time` v0.14.2.*


## The command

```powershell
terraform init "-backend-config=backend.hcl"
```

It reuses the existing remote state, so it only registers the new module and keeps the providers it already has. The quotes are needed in PowerShell, which otherwise splits the argument at the dot.

## Not to be confused with

| Error | Cause | Fix |
|---|---|---|
| `Module not installed` | Local cache out of date | `terraform init` |
| `Error acquiring the state lock` | A run died or the connection reset | Break the blob lease (see 05) |
| `connection may have been reset` | Unreliable network to Azure Storage | Retry, or use a steadier connection |
| `Saved plan is stale` | State changed after the plan was made | Make a new plan (see 06) |

The first is routine and expected. The other three are about the state and the network.
