# The quota-check command

## The question

How was the vCPU quota checked, and what did the result mean?

## The command

PowerShell, as run on the free-trial subscription:

```powershell
$regions = "southeastasia","eastasia","japaneast","indonesiacentral","malaysiawest"
$q = "[?name.value=='cores' || name.value=='standardBSFamily' || name.value=='standardDSv3Family' || name.value=='standardDASv5Family'].{Name:name.value,Used:currentValue,Limit:limit}"
foreach ($r in $regions) { "== $r"; az vm list-usage --location $r --query $q -o table 2>$null }
```

## What each part does

- `az vm list-usage --location <region>` lists the compute quotas for one region: how many vCPUs you use now (`currentValue`) and the most you may use (`limit`), per VM family.
- `--query` is a JMESPath filter. `[?name.value=='cores' || ...]` keeps only four rows. `.{Name:..., Used:..., Limit:...}` renames the fields so the table is readable.
- `-o table` prints columns. In Bash, `-o tsv` gives plain tab-separated text.
- `2>$null` hides the "az upgrade available" warning, which goes to the error stream.
- Putting the long query in `$q` avoids a PowerShell trap: a backtick line continuation only works if the backtick is the very last character, and pasting often adds a trailing space.

## What the result meant

| Row | Meaning |
|---|---|
| `cores` | Total regular vCPUs you may use in the region. **4 on this subscription.** |
| `standardBSFamily` | Cap for the older B-series. Also 4. |
| `standardDSv3Family` | Cap for D-v3. Missing in Malaysia West: the family is not offered there. |
| `standardDASv5Family` | Cap for D-as-v5. 4. |

The family limits and the total both apply. A VM must fit under its family limit **and** under `cores`.

![vCPU quota in five regions](../evidence/02-vcpu-quota-in-five-regions.png)
*`az vm list-usage` for five regions. Every region shows a limit of 4 vCPUs, with nothing used.*


## Two things this check does not cover

- `Standard_B2als_v2` belongs to the `standardBasv2Family`, not the B family above. The total (`cores`, 4) still applies. Check that family's own row with:

  ```powershell
  az vm list-usage --location malaysiawest --query "[?contains(name.value,'asv2') || name.value=='cores'].{Name:name.value,Used:currentValue,Limit:limit}" -o table
  ```
- PostgreSQL and MySQL Flexible Servers use a separate quota and do not count toward the 4 vCPUs.

## A related mistake worth remembering

The first MySQL SKU check printed nothing, which looked like "not available". The cause was a wrong query path, not a missing service: `az mysql flexible-server list-skus` returns a different JSON shape from the PostgreSQL command. Running it without `--query` (`-o table`) showed the SKUs. When a filtered command prints nothing, run it unfiltered before drawing a conclusion.
