#!/usr/bin/env bash
# S1 from YOUR machine (CrowdSec case study): the crawler comes from your real
# public IP, so nginx and CrowdSec see a real client address.
#   TARGET=http://<ec2-public-ip> ./s1-crawler-remote.sh
# Every request is logged as "<UTC time> <HTTP code>" to results/s1-<time>.txt
# (code 000 = no answer, e.g. dropped by the firewall bouncer).
set -euo pipefail
: "${TARGET:?set TARGET=http://<ec2-public-ip>}"
DURATION=${DURATION:-300}
CONCURRENCY=${CONCURRENCY:-30}
UA="Mozilla/5.0 (compatible; FastCrawler/2.1; +http://crawler.example)"
mkdir -p results; out=results/s1-$(date -u +%Y%m%dT%H%M%SZ).txt
echo "$(date -u +%FT%TZ) S1 START target=$TARGET duration=${DURATION}s concurrency=$CONCURRENCY" | tee -a results/ground-truth.log
end=$((SECONDS + DURATION))
while (( SECONDS < end )); do
  seq 1 "$CONCURRENCY" | xargs -P "$CONCURRENCY" -I{} bash -c \
    'printf "%s %s\n" "$(date -u +%H:%M:%S)" "$(curl -s -o /dev/null -m 5 -w %{http_code} -A "$0" "$1/search?q=item{}&page=$RANDOM")"' \
    "$UA" "$TARGET" >> "$out"
done
echo "$(date -u +%FT%TZ) S1 END" | tee -a results/ground-truth.log
echo "Status codes per minute:"; awk '{print substr($1,1,5), $2}' "$out" | sort | uniq -c
