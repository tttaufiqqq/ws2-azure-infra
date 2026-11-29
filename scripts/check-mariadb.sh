#!/bin/bash
# Read-only health check for the booking MariaDB. Run on the VM via:
#   az vm run-command invoke -g rg-ws2-dev-myw-data -n vm-ws2-dev-myw-mariadb --command-id RunShellScript --scripts "@scripts/check-mariadb.sh" --query "value[0].message" -o tsv
echo "== service";  systemctl is-active mariadb
echo "== version";  mariadb --version
echo "== listening on 3306"; ss -ltn | grep 3306 || echo "NOT LISTENING"
echo "== databases"; mariadb -e "SHOW DATABASES;"
echo "== users";    mariadb -e "SELECT user,host FROM mysql.user WHERE user NOT IN ('mariadb.sys','root','mysql');"
echo "== grants";   mariadb -e "SHOW GRANTS FOR 'booking_app'@'10.20.%';"
