#!/usr/bin/env bash
# Publishes metrics the CloudWatch agent cannot collect on its own,
# through the agent's StatsD listener (namespace CWAgent):
#   pg_connections       client connections in PostgreSQL
#   app_restarts         app container restarts (counter, summed per minute)
#   app_up               1 if the app container is running, else 0
set -u
STATE=/var/lib/lab/app_restart_count

gauge()   { echo "$1:$2|g" > /dev/udp/127.0.0.1/8125; }
counter() { echo "$1:$2|c" > /dev/udp/127.0.0.1/8125; }

conns=$(docker exec lab-postgres psql -U lab -d lab -tAc \
  "SELECT count(*) FROM pg_stat_activity WHERE backend_type = 'client backend' AND usename = 'app'" 2>/dev/null)
[[ "$conns" =~ ^[0-9]+$ ]] && gauge pg_connections "$conns"

count=$(docker inspect -f '{{.RestartCount}}' lab-app 2>/dev/null || echo 0)
prev=$(cat "$STATE" 2>/dev/null || echo "$count")
delta=$(( count >= prev ? count - prev : 0 ))
echo "$count" > "$STATE"
counter app_restarts "$delta"

running=$(docker inspect -f '{{.State.Running}}' lab-app 2>/dev/null)
gauge app_up "$([[ "$running" == "true" ]] && echo 1 || echo 0)"
