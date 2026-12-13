#!/usr/bin/env bash
# S5 - A vulnerability scanner probes for sensitive files.
# Expected finding: scanning from 198.51.100.23, many 404s on sensitive paths.
source "$(dirname "$0")/common.sh"
ROUNDS=${ROUNDS:-20}
IP=198.51.100.23
PATHS=(/.env /.git/config /.git/HEAD /wp-login.php /wp-admin/ /phpmyadmin/ /admin/
       /config.php /backup.zip /.aws/credentials /server-status /actuator/env
       /.DS_Store /db.sql /vendor/phpunit/phpunit/src/Util/PHP/eval-stdin.php)
UAS=("sqlmap/1.7" "Nuclei - Open-source project" "Mozilla/5.0 zgrab/0.x" "python-requests/2.31")

event "S5 START scan from ${IP}, ${ROUNDS} rounds x ${#PATHS[@]} paths"
for _ in $(seq 1 "$ROUNDS"); do
  for p in "${PATHS[@]}"; do
    curl -s -o /dev/null -m 5 -A "${UAS[$((RANDOM % ${#UAS[@]}))]}" -H "X-Forwarded-For: $IP" "${TARGET}${p}" || true
  done
  sleep 2
done
event "S5 END scan"
