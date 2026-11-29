#!/bin/bash
# Runs on the VM via Azure run-command. DB_NAME, DB_USER, ALLOWED_HOST and
# DB_PASSWORD arrive as environment variables (DB_PASSWORD is a protected parameter).
set -euo pipefail

# Wait until cloud-init has finished installing MariaDB.
cloud-init status --wait >/dev/null 2>&1 || true
for i in $(seq 1 60); do
  systemctl is-active --quiet mariadb && break
  sleep 5
done

mariadb <<SQL
CREATE DATABASE IF NOT EXISTS \`${DB_NAME}\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '${DB_USER}'@'${ALLOWED_HOST}' IDENTIFIED BY '${DB_PASSWORD}';
ALTER USER '${DB_USER}'@'${ALLOWED_HOST}' IDENTIFIED BY '${DB_PASSWORD}';
-- ALL on this one database includes CREATE ROUTINE and TRIGGER, which the
-- booking stored procedures and triggers need.
GRANT ALL PRIVILEGES ON \`${DB_NAME}\`.* TO '${DB_USER}'@'${ALLOWED_HOST}';
FLUSH PRIVILEGES;
SQL

echo "database ${DB_NAME} and user ${DB_USER} ready"
