#!/usr/bin/env bash
# S4 - A "deploy" ships version 1.1.0 with a wrong database password.
# Every DB request fails and nginx returns 5xx.
# Expected root cause: the most recent deploy (config change).
source "$(dirname "$0")/common.sh"
cd "$LAB_DIR" || exit 1
sed -e 's/^APP_VERSION=.*/APP_VERSION=1.1.0/' \
    -e 's#^DATABASE_URL=postgresql://app:[^@]*@#DATABASE_URL=postgresql://app:wrong-password@#' \
    app.env.good > app.env
docker compose up -d --force-recreate app >/dev/null 2>&1
event "S4 START deployed app 1.1.0 with wrong DATABASE_URL password"

# Some traffic so the failure is visible in the access log.
for _ in $(seq 1 300); do
  curl -s -o /dev/null -m 5 "${TARGET}/search?q=x" || true
  curl -s -o /dev/null -m 5 "${TARGET}/health" || true
  sleep 1
done
event "S4 traffic finished"
