#!/bin/bash
# Runs INSIDE a pod in AKS: does each database name resolve (private DNS) and is its port reachable?
#
# SUFFIX is the random suffix of the environment (the last part of the server names).
# Usage (WSL, from the project root):
#   kubectl run nettest --rm -i --restart=Never --image=nicolaka/netshoot --env SUFFIX=<suffix> -- bash -c "$(cat scripts/nettest.sh)"
: "${SUFFIX:?set SUFFIX, e.g. --env SUFFIX=abcd}"

targets="
psql-ws2-dev-myw-${SUFFIX}.postgres.database.azure.com 5432
mysql-ws2-dev-myw-${SUFFIX}.mysql.database.azure.com 3306
10.20.5.4 3306
"
fail=0
echo "$targets" | while read -r host port; do
  [ -z "$host" ] && continue
  echo "== $host:$port"
  getent hosts "$host" || echo "DNS: does not resolve"
  # </dev/null: nc must not read the loop's own input
  nc -zv -w5 "$host" "$port" 2>&1 </dev/null
done
