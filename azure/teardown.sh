#!/usr/bin/env bash
# Removes the monitoring resources created by setup-monitoring.sh (VM stays).
# To remove everything, delete the resource group instead:  az group delete -n "$RG"
# The SRE agent is billed per hour while it exists: delete it at sre.azure.com too.
set -euo pipefail
: "${RG:?set RG}" "${VM_NAME:?set VM_NAME}"
WS_NAME=${WS_NAME:-lab-law}; DCR_NAME=${DCR_NAME:-lab-dcr}
for a in lab-nginx-5xx lab-nginx-404 lab-high-cpu lab-high-memory lab-disk-full lab-pg-connections lab-app-restarts; do
  az monitor scheduled-query delete -g "$RG" -n "$a" --yes -o none 2>/dev/null && echo "deleted alert $a" || true
done
VM_ID=$(az vm show -g "$RG" -n "$VM_NAME" --query id -o tsv)
az monitor data-collection rule association delete --name lab-dcr-vm --resource "$VM_ID" --yes -o none 2>/dev/null || true
az monitor data-collection rule delete -g "$RG" -n "$DCR_NAME" --yes -o none 2>/dev/null || true
az monitor log-analytics workspace delete -g "$RG" -n "$WS_NAME" --yes --force true -o none 2>/dev/null || true
echo "Monitoring removed. Remember to delete the SRE agent and stop/deallocate the VM."
