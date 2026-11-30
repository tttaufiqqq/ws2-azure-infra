# State locking and the stuck lease

## The question

What does `az storage blob lease break` do, and why was the state locked at all?

## What the state is

Terraform records which real resources it created for each resource in the `.tf` files. That record is the **state**. It lives in the blob `dev.terraform.tfstate`, in the `tfstate` container of the bootstrap storage account. Terraform compares the state with your code to decide what to create, change or delete.

## Why it is locked

If two runs wrote the state at the same time, one could overwrite the other, and the state would stop matching reality. So Terraform takes a lock before any command that reads or writes the state, such as `init`, `plan` and `apply`.

On the Azure backend the lock has two parts:

| Part | What it is | Who enforces it |
|---|---|---|
| **Lease** on the blob | An infinite lease held by Terraform | Azure Storage: other writers are rejected |
| **Metadata tag** `terraformlockid` | Lock ID, who holds it, which operation | Terraform: used by `force-unlock` |

Releasing the lock is also two steps: clear the tag, then release the lease.

## What went wrong here

1. `terraform init` took the lock (lease and tag set).
2. On release, Terraform cleared the tag.
3. The connection reset before the lease was released: `connection may have been reset`.
4. Result: the blob was leased but had no lock ID.
5. `terraform plan` failed with `state blob is already locked`, and `terraform force-unlock <id>` failed with `blob metadata "terraformlockid" was empty`, because it works from the tag, which was already gone.

An infinite lease never expires by itself.

![`init` fails unlocking state](../evidence/10-init-fails-unlocking-state.png)
*`terraform init` succeeding at the backend but failing to release the lock: `HTTP response was nil; connection may have been reset`. The lock ID is blurred.*

![Stuck lock and failed `force-unlock`](../evidence/12-stuck-lock-and-failed-force-unlock.png)
*`terraform plan` failing with `state blob is already locked`, then `terraform force-unlock` failing with `blob metadata "terraformlockid" was empty`. The lock ID is blurred.*


## The fix

Break the lease directly:

```powershell
az storage blob lease break --blob-name dev.terraform.tfstate --container-name tfstate --account-name stws2tfmywblwo --auth-mode login --lease-break-period 0
```

- `--auth-mode login` uses your Entra ID sign-in. It works because the bootstrap gave you `Storage Blob Data Contributor` on the account.
- `--lease-break-period 0` ends the lease immediately instead of after a countdown.

Check the result:

```powershell
az storage blob show --name dev.terraform.tfstate --container-name tfstate --account-name stws2tfmywblwo --auth-mode login --query "properties.lease" -o json
```

Look for `"status": "unlocked"`.

## When it is safe to do this

Only when you are sure nothing else is using the state: no other Terraform process, no pipeline running. Breaking a lease under a live `apply` is how states get corrupted. Here the state file was empty and you were the only user.

## The underlying cause

The reset connection. It is the same network flakiness that made `api.ipify.org` fail earlier. A reset during a real `apply` is much worse than one during `init`, because it can leave resources half-created. Before applying, consider a wired connection or a different network, and check for a VPN or proxy.

## Ways the same thing is usually avoided

- Run Terraform from a stable machine, such as a CI runner in the cloud, rather than a laptop on Wi-Fi.
- Keep `-lock-timeout=60s` on commands so short collisions retry instead of failing.
- Never run `-lock=false` just to get past a lock.
