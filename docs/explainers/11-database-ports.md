# Database ports

## The question

MySQL and MariaDB normally use port 3306, so why does the connection check show different ports (3307, 3308, 3309, 5434, 1434)?

## The answer

Those numbers are not the real ports. `db:check-connections` prints a box built from a hard-coded table in the app (`app/Services/DatabaseConnectionChecker.php`) that still carries labels from an older setup, including "SQL Server" for `booking`. They are display text only. The green checkmarks are real, because the checker calls `DB::connection($name)->getPdo()`, which opens a genuine authenticated connection.

## The ports actually used

Set in the ConfigMap (`apps/shelter/configmap.yaml`) and read by `config/database.php`:

| App connection | Engine | Host | Port |
|---|---|---|---|
| `reporting` (DB1), `shelter` (DB2), `animals` (DB3) | MySQL | the one Azure MySQL server | 3306 |
| `booking` (DB4) | MariaDB | the VM, 10.20.5.4 | 3306 |
| `users` (DB5) | PostgreSQL | the Azure PostgreSQL server | 5432 |

Check inside a pod:

```bash
kubectl exec -n shelter deploy/shelter -c app -- sh -c 'printenv | grep -E "^DB[1-5]_(HOST|PORT)=" | sort'
```

![In-cluster network test](../evidence/19-in-cluster-network-test.png)
*`scripts/nettest.sh` run in a pod: each database name resolves to a private address and the connection succeeds (5432 for PostgreSQL, 3306 for both MySQL and MariaDB).*


## Why the same port can be used by different servers

A connection goes to a **host and a port together**. `mysql-...azure.com:3306` and `10.20.5.4:3306` are different destinations. A port only conflicts when two services run on the same machine.

In the earlier setup several database servers were reached through tunnels onto one machine, so each needed its own local port (3307, 3308, 3309 and so on). On Azure each server has its own address, so every one uses its standard port.

Databases that share a server (`reporting`, `shelter` and `animals` on the one MySQL server) are told apart by **database name**, not by port.
