#!/bin/bash
# Runs INSIDE a pod in AKS: does each database name resolve (private DNS) and is its port reachable?
# Usage (WSL, from the project root):
#   kubectl run nettest --rm -it --restart=Never --image=nicolaka/netshoot -- bash -c "$(cat scripts/nettest.sh)"
targets="
psql-ws2-dev-myw-gi5l.postgres.database.azure.com 5432
mysql-ws2-dev-myw-gi5l.mysql.database.azure.com 3306
10.20.5.4 3306
"
echo "$targets" | while read -r host port; do
  [ -z "$host" ] && continue
  echo "== $host:$port"
  getent hosts "$host" || echo "DNS: does not resolve"
  nc -zv -w5 "$host" "$port" 2>&1
done
