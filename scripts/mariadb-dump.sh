#!/bin/bash
# Logical backup of the MariaDB "booking" database, run on the VM through
# az vm run-command (see docs/restore-drill.md). Writes a compressed dump with
# the stored procedures, triggers and events, and checks that it can be read back.
set -euo pipefail

OUT=/var/backups/mariadb
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
FILE="$OUT/booking-$STAMP.sql.gz"
mkdir -p "$OUT"

# --routines/--triggers/--events: the app relies on stored procedures and triggers.
# --single-transaction: a consistent copy without locking InnoDB tables.
mariadb-dump --single-transaction --routines --triggers --events booking | gzip > "$FILE"

echo "== written"
ls -l "$FILE"
echo "== readable"
gzip -t "$FILE" && echo "gzip ok"
echo "== contents (procedures and triggers found in the dump)"
zcat "$FILE" | grep -cE "CREATE.*(PROCEDURE|TRIGGER)" || true
echo "== keep the last 7 dumps"
ls -1t "$OUT"/booking-*.sql.gz | tail -n +8 | xargs -r rm -f
