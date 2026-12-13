#!/usr/bin/env bash
# Quick view of the lab state while a scenario runs.
echo "== containers";     docker ps -a --format 'table {{.Names}}\t{{.Status}}' | grep lab-
echo "== app restarts";   docker inspect -f '{{.RestartCount}}' lab-app
echo "== disk /";         df -h / | tail -1
echo "== pg connections"; docker exec lab-postgres psql -U lab -d lab -tAc \
  "SELECT usename, count(*) FROM pg_stat_activity WHERE backend_type='client backend' GROUP BY 1" 2>&1
echo "== last 5 requests"; tail -n 5 /var/log/lab/nginx/access.log 2>/dev/null
echo "== fault log";      tail -n 5 /var/log/lab/faults.log 2>/dev/null
