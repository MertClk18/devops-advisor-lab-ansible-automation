#!/usr/bin/env bash
# Azure counterpart of alarms.yml + the CloudWatch agent role.
# Run on YOUR machine after site.yml (needs the Azure CLI, `az login`).
#
#   RG=rg-lab VM_NAME=lab-vm ./setup-monitoring.sh
#
# Creates, in resource group $RG:
#   - Log Analytics workspace ($WS_NAME)
#   - system-assigned identity + Azure Monitor Agent on the VM
#   - data collection rule: syslog local0/local1 (app, postgres, nginx, lab_metrics)
#     and performance counters (CPU, memory, disk, network)
#   - 7 log search alert rules, same names and thresholds as the AWS alarms
#
# Telemetry is kept equal to the AWS lab on purpose: no kernel, auth or
# daemon syslog, so neither agent sees OOM-killer or SSH messages.
set -euo pipefail
: "${RG:?set RG (resource group of the VM)}" "${VM_NAME:?set VM_NAME}"
LOCATION=${LOCATION:-swedencentral}
WS_NAME=${WS_NAME:-lab-law}
DCR_NAME=${DCR_NAME:-lab-dcr}
HERE=$(cd "$(dirname "$0")" && pwd)

echo "== Log Analytics workspace"
az monitor log-analytics workspace create -g "$RG" -n "$WS_NAME" -l "$LOCATION" --retention-time 30 -o none
WS_ID=$(az monitor log-analytics workspace show -g "$RG" -n "$WS_NAME" --query id -o tsv)
VM_ID=$(az vm show -g "$RG" -n "$VM_NAME" --query id -o tsv)

echo "== VM identity and Azure Monitor Agent"
az vm identity assign -g "$RG" -n "$VM_NAME" -o none
az vm extension set -g "$RG" --vm-name "$VM_NAME" \
  --name AzureMonitorLinuxAgent --publisher Microsoft.Azure.Monitor \
  --enable-auto-upgrade true -o none

echo "== Data collection rule"
sed -e "s|__LOCATION__|$LOCATION|" -e "s|__WS_ID__|$WS_ID|" "$HERE/dcr.json" > /tmp/lab-dcr.json
az monitor data-collection rule create -g "$RG" -n "$DCR_NAME" -l "$LOCATION" --rule-file /tmp/lab-dcr.json -o none
DCR_ID=$(az monitor data-collection rule show -g "$RG" -n "$DCR_NAME" --query id -o tsv)
az monitor data-collection rule association create --name lab-dcr-vm \
  --rule-id "$DCR_ID" --resource "$VM_ID" -o none

echo "== Alert rules (scope: the VM, data from the workspace)"
# Each query returns one row with column `value`; the rule fires when value
# crosses the threshold. Per-minute bins inside a 5-minute window keep the
# AWS semantics (per-minute sum/avg) while tolerating ingestion delay.
NGINX='Syslog | where ProcessName == "lab_nginx" | extend j = parse_json(substring(SyslogMessage, indexof(SyslogMessage, "{")))'
METRICS='Syslog | where ProcessName == "lab_metrics" | extend j = parse_json(substring(SyslogMessage, indexof(SyslogMessage, "{")))'
PERF='Perf | where TimeGenerated > ago(5m)'

alert() { # name severity description condition query
  az monitor scheduled-query create -g "$RG" -n "$1" --scopes "$VM_ID" \
    --severity "$2" --description "$3" \
    --evaluation-frequency 1m --window-size 5m --auto-mitigate true \
    --condition "$4" --condition-query Q="$5" -o none
  echo "   $1"
}

alert lab-nginx-5xx 2 "20+ HTTP 5xx responses per minute from nginx" "max 'Q' value >= 20" \
  "$NGINX | where toint(j.status) >= 500 | summarize n = count() by bin(TimeGenerated, 1m) | summarize value = max(n)"
alert lab-nginx-404 3 "50+ HTTP 404 responses per minute from nginx (possible scanning)" "max 'Q' value >= 50" \
  "$NGINX | where toint(j.status) == 404 | summarize n = count() by bin(TimeGenerated, 1m) | summarize value = max(n)"
alert lab-high-cpu 2 "CPU above 80% for 2 minutes on the lab VM" "max 'Q' value > 80" \
  "$PERF | where ObjectName == \"Processor\" and CounterName == \"% Processor Time\" and InstanceName == \"_Total\" | summarize v = avg(CounterValue) by bin(TimeGenerated, 1m) | top 2 by TimeGenerated desc | summarize value = min(v)"
alert lab-high-memory 2 "Memory above 85% on the lab VM" "max 'Q' value > 85" \
  "$PERF | where ObjectName == \"Memory\" and CounterName == \"% Used Memory\" | summarize v = avg(CounterValue) by bin(TimeGenerated, 1m) | top 2 by TimeGenerated desc | summarize value = min(v)"
alert lab-disk-full 2 "Root disk above 85% on the lab VM" "max 'Q' value > 85" \
  "$PERF | where ObjectName == \"Logical Disk\" and CounterName == \"% Used Space\" and InstanceName == \"/\" | summarize value = max(CounterValue)"
alert lab-pg-connections 2 "PostgreSQL app connections near the limit (17)" "max 'Q' value >= 15" \
  "$METRICS | summarize value = max(toint(j.pg_connections))"
alert lab-app-restarts 2 "App container restarted 2+ times in a minute" "max 'Q' value >= 2" \
  "$METRICS | summarize n = sum(toint(j.app_restarts)) by bin(TimeGenerated, 1m) | summarize value = max(n)"

cat <<MSG

Done. Data needs 5-10 minutes to appear. Check in the workspace (Logs):
  Syslog | where ProcessName startswith "lab_" | summarize count() by ProcessName
  Perf   | summarize count() by ObjectName, CounterName, InstanceName
Workspace: $WS_ID
MSG
