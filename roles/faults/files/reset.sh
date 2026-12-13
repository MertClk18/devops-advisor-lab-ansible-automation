#!/usr/bin/env bash
# Restores the lab to a healthy state after any scenario.
source "$(dirname "$0")/common.sh"
cd "$LAB_DIR" || exit 1
pkill -f "$LAB_DIR/faults/s1-crawler.sh" 2>/dev/null || true
pkill -f "$LAB_DIR/faults/s4-bad-deploy.sh" 2>/dev/null || true
pkill -f "$LAB_DIR/faults/s5-scan.sh" 2>/dev/null || true
pkill -f "$LAB_DIR/faults/s3-disk-fill.sh" 2>/dev/null || true
rm -f /var/lib/lab/flags/leak
rm -f /var/log/lab/app/debug.log.*
cp app.env.good app.env
docker compose up -d --force-recreate app >/dev/null 2>&1
event "RESET lab restored (leak off, disk files removed, app.env restored)"
