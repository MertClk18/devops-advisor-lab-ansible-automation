#!/usr/bin/env bash
# Shared helpers for the fault scripts.
# faults.log is the ground truth for the case study. It stays on the
# server and is NOT shipped to CloudWatch, so the agent cannot read it.
set -euo pipefail
export LAB_DIR=/opt/lab
FAULT_LOG=/var/log/lab/faults.log
TARGET=${TARGET:-http://127.0.0.1}

[[ $EUID -eq 0 ]] || { echo "Run with sudo." >&2; exit 1; }

event() {
  local line
  line="$(date -u +%Y-%m-%dT%H:%M:%SZ) $*"
  echo "$line" | tee -a "$FAULT_LOG"
}
