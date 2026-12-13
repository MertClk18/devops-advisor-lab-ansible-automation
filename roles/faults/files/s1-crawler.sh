#!/usr/bin/env bash
# S1 - A crawler hammers /search. Each request holds a DB connection,
# PostgreSQL runs out of connections and the app returns 503 / 502.
# Expected root cause: bot traffic from one IP range exhausting DB connections.
source "$(dirname "$0")/common.sh"
DURATION=${DURATION:-600}      # seconds
CONCURRENCY=${CONCURRENCY:-60}
UA="Mozilla/5.0 (compatible; FastCrawler/2.1; +http://crawler.example)"

event "S1 START crawler duration=${DURATION}s concurrency=${CONCURRENCY} xff=203.0.113.0/24 target=${TARGET}/search"
end=$((SECONDS + DURATION))
while (( SECONDS < end )); do
  ip="203.0.113.$((RANDOM % 20 + 1))"
  seq 1 "$CONCURRENCY" | xargs -P "$CONCURRENCY" -I{} \
    curl -s -o /dev/null -m 10 -A "$UA" -H "X-Forwarded-For: $ip" "${TARGET}/search?q=item{}&page=$RANDOM"
done
event "S1 END crawler"
