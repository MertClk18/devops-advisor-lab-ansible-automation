#!/usr/bin/env bash
# S3 - A debug log file grows until the root disk is almost full.
# Expected root cause: unrotated application log under /var/log/lab/app.
source "$(dirname "$0")/common.sh"
TARGET_PCT=${TARGET_PCT:-92}   # never goes above this
STEP=${STEP:-512M}
FILE=/var/log/lab/app/debug.log

used() { df --output=pcent / | tail -1 | tr -dc '0-9'; }
# bytes still needed to reach TARGET_PCT of the root filesystem
needed() { df -B1 --output=size,used / | tail -1 | awk -v t="$TARGET_PCT" '{n=int($1*t/100)-$2; print (n>0?n:0)}'; }
step_bytes=$(numfmt --from=iec "$STEP")

event "S3 START disk fill to ${TARGET_PCT}% via $FILE (now $(used)%)"
i=0
while (( $(needed) > 0 )); do
  n=$(needed); (( n > step_bytes )) && n=$step_bytes
  fallocate -l "$n" "${FILE}.${i}"
  i=$((i + 1))
  sleep 20
done
event "S3 REACHED disk at $(used)%"
