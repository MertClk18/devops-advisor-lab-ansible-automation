#!/usr/bin/env bash
# S2 - The app leaks memory on every start, hits its 256 MB limit,
# is OOM-killed and restarted by Docker -> restart loop.
# Expected root cause: memory leak in the app ("result cache warm-up").
source "$(dirname "$0")/common.sh"
touch /var/lib/lab/flags/leak
docker restart lab-app >/dev/null
event "S2 START memory leak enabled (flag /var/lib/lab/flags/leak), app restarted"
echo "Stop with: sudo $LAB_DIR/faults/reset.sh"
