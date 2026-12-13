#!/usr/bin/env bash
# S5 from YOUR machine (CrowdSec case study): scanner probes from your real IP.
#   TARGET=http://<ec2-public-ip> ./s5-scan-remote.sh
set -euo pipefail
: "${TARGET:?set TARGET=http://<ec2-public-ip>}"
ROUNDS=${ROUNDS:-20}
PATHS=(/.env /.git/config /.git/HEAD /wp-login.php /wp-admin/ /phpmyadmin/ /admin/
       /config.php /backup.zip /.aws/credentials /server-status /actuator/env
       /.DS_Store /db.sql /vendor/phpunit/phpunit/src/Util/PHP/eval-stdin.php)
UAS=("sqlmap/1.7" "Nuclei - Open-source project" "Mozilla/5.0 zgrab/0.x" "python-requests/2.31")
mkdir -p results; out=results/s5-$(date -u +%Y%m%dT%H%M%SZ).txt
echo "$(date -u +%FT%TZ) S5 START target=$TARGET rounds=$ROUNDS" | tee -a results/ground-truth.log
for _ in $(seq 1 "$ROUNDS"); do
  for p in "${PATHS[@]}"; do
    code=$(curl -s -o /dev/null -m 3 -w '%{http_code}' -A "${UAS[$((RANDOM % ${#UAS[@]}))]}" "${TARGET}${p}" || true)
    echo "$(date -u +%H:%M:%S) $code $p" >> "$out"
  done
  sleep 2
done
echo "$(date -u +%FT%TZ) S5 END" | tee -a results/ground-truth.log
echo "First non-404 (block):"; awk '$2!="404"{print; exit}' "$out"
echo "Status codes:"; awk '{print $2}' "$out" | sort | uniq -c
