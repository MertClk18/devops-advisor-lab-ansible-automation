#!/usr/bin/env python3
"""Datadog counterpart of alarms.yml: the same 7 alarms as Datadog monitors.

Run on YOUR machine after site.yml (standard library only):

    export DD_API_KEY=...  DD_APP_KEY=...  DD_SITE=datadoghq.com
    python3 datadog/monitors.py            # create or update
    python3 datadog/monitors.py --delete   # teardown

Messages are kept neutral (no runbook links, no hints), as in the AWS lab.
Log monitors use a 5-minute window (shortest reliable option); the
CloudWatch alarms used 1-minute sums with the same thresholds.
"""
import json
import os
import sys
import urllib.error
import urllib.parse
import urllib.request

HOST = os.environ.get("DD_HOSTNAME", "lab-ec2")
# Root disk device as Datadog reports it (EC2 Nitro: /dev/nvme0n1p1).
DISK = os.environ.get("DD_DISK_DEVICE", "/dev/nvme0n1p1")
SITE = os.environ.get("DD_SITE", "datadoghq.com")
API = f"https://api.{SITE}/api/v1/monitor"
TAGS = ["env:lab", "project:tez", "suite:lab"]

MONITORS = [
    ("lab-nginx-5xx", "log alert", 20,
     'logs("service:lab-nginx @status:>=500").index("*").rollup("count").last("5m") >= 20',
     "20+ HTTP 5xx responses from nginx"),
    ("lab-nginx-404", "log alert", 50,
     'logs("service:lab-nginx @status:404").index("*").rollup("count").last("5m") >= 50',
     "50+ HTTP 404 responses from nginx (possible scanning)"),
    ("lab-high-cpu", "metric alert", 80,
     f"avg(last_2m):100 - avg:system.cpu.idle{{host:{HOST}}} > 80",
     "CPU above 80% for 2 minutes on the lab instance"),
    ("lab-high-memory", "metric alert", 85,
     f"avg(last_2m):100 * (1 - avg:system.mem.usable{{host:{HOST}}} / avg:system.mem.total{{host:{HOST}}}) > 85",
     "Memory above 85% on the lab instance"),
    ("lab-disk-full", "metric alert", 0.85,
     f"max(last_1m):max:system.disk.in_use{{host:{HOST},device:{DISK}}} > 0.85",
     "Root disk above 85% on the lab instance"),
    ("lab-pg-connections", "metric alert", 15,
     f"max(last_1m):max:pg_connections{{host:{HOST}}} >= 15",
     "PostgreSQL app connections near the limit (17)"),
    ("lab-app-restarts", "metric alert", 2,
     f"sum(last_1m):sum:app_restarts{{host:{HOST}}}.as_count() >= 2",
     "App container restarted 2+ times in a minute"),
]


def call(method, url, body=None):
    req = urllib.request.Request(url, method=method, data=json.dumps(body).encode() if body else None)
    req.add_header("DD-API-KEY", os.environ["DD_API_KEY"])
    req.add_header("DD-APPLICATION-KEY", os.environ["DD_APP_KEY"])
    req.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(req) as r:
            data = r.read()
            return json.loads(data) if data else {}
    except urllib.error.HTTPError as e:
        sys.exit(f"{method} {url} -> {e.code}: {e.read().decode()}")


def existing():
    q = urllib.parse.urlencode({"monitor_tags": "suite:lab"})
    return {m["name"]: m["id"] for m in call("GET", f"{API}?{q}")}


def main():
    for var in ("DD_API_KEY", "DD_APP_KEY"):
        if not os.environ.get(var):
            sys.exit(f"Set {var} first.")
    current = existing()

    if "--delete" in sys.argv:
        for name, mid in current.items():
            call("DELETE", f"{API}/{mid}")
            print(f"deleted  {name}")
        return

    for name, mtype, critical, query, desc in MONITORS:
        body = {
            "name": name,
            "type": mtype,
            "query": query,
            "message": desc,
            "tags": TAGS,
            "priority": 3 if name == "lab-nginx-404" else 2,
            "options": {
                "thresholds": {"critical": critical},
                "notify_no_data": False,
                "include_tags": True,
            },
        }
        if name in current:
            call("PUT", f"{API}/{current[name]}", body)
            print(f"updated  {name}")
        else:
            mid = call("POST", API, body)["id"]
            print(f"created  {name}  (id {mid})")
    print(f"\nMonitors: https://app.{SITE}/monitors/manage?q=tag%3A%22managed%3Alab-ansible%22")


if __name__ == "__main__":
    main()
