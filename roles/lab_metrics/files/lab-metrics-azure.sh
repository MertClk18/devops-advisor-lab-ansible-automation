#!/usr/bin/env bash
# Azure variant of lab-metrics.sh. Writes the same three values as one JSON
# line to syslog (facility local0, tag lab_metrics). The Azure Monitor Agent
# ships it to the Syslog table, where the alert queries parse it:
#   pg_connections       client connections of the app role in PostgreSQL
#   app_restarts         app container restarts since the previous run
#   app_up               1 if the app container is running, else 0
set -u
STATE=/var/lib/lab/app_restart_count

conns=$(docker exec lab-postgres psql -U lab -d lab -tAc \
  "SELECT count(*) FROM pg_stat_activity WHERE backend_type = 'client backend' AND usename = 'app'" 2>/dev/null)
[[ "$conns" =~ ^[0-9]+$ ]] || conns=null

count=$(docker inspect -f '{{.RestartCount}}' lab-app 2>/dev/null || echo 0)
prev=$(cat "$STATE" 2>/dev/null || echo "$count")
delta=$(( count >= prev ? count - prev : 0 ))
echo "$count" > "$STATE"

running=$(docker inspect -f '{{.State.Running}}' lab-app 2>/dev/null)
up=$([[ "$running" == "true" ]] && echo 1 || echo 0)

logger -t lab_metrics -p local0.info "{\"pg_connections\":${conns},\"app_restarts\":${delta},\"app_up\":${up}}"
