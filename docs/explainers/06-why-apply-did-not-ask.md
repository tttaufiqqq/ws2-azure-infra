# Why `terraform apply` did not ask for confirmation

## The question

`terraform apply "plan.tfplan"` started creating resources without asking `yes` first. Why?

## The answer

A saved plan file counts as already-approved. You ran `terraform plan "-out=plan.tfplan"` and read the result, so passing that file to `apply` tells Terraform to execute exactly that plan.

| Command | Prompts? | What it applies |
|---|---|---|
| `terraform apply` | Yes | A new plan made on the spot, shown first |
| `terraform apply "plan.tfplan"` | **No** | The saved plan, exactly as reviewed |
| `terraform apply -auto-approve` | No | A new plan made on the spot, not shown first |

![Plan: Workload Identity and Key Vault CSI](../evidence/25-plan-workload-identity-and-key-vault-csi.png)
*The saved plan for the Workload Identity change: 5 to add, 3 to change, 0 to destroy, followed by `terraform apply "plan3.tfplan"`, which does not ask for confirmation. The tenant ID is blurred.*


## Why it works this way

- **What you reviewed is what runs.** A plain `apply` re-plans, so the result could differ from what you read. A saved plan cannot. Terraform refuses to apply it if the state changed since, with `Saved plan is stale`.
- **It suits pipelines.** A person approves a plan once, and a later job applies that exact file.

## When it bit here

After the connection reset, part of the stack existed and the remote state had moved. The old `plan.tfplan` was then stale and could not be applied. After a failure, prefer a plain `terraform apply` so you see the fresh plan and confirm it in one step, or make a new plan file and read it first.

## Habit worth keeping

Read the `Plan: X to add, Y to change, Z to destroy` line every time, especially the destroy count, before anything is applied.
