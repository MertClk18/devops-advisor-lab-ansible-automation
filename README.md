# AI SRE Agent Lab

A reproducible lab for testing **AI incident-response agents** against **five injected production faults** on a single Docker host. It is built with Ansible.

It was used to evaluate four tools for a senior design project, a *self-hosted, AI-assisted DevOps platform with approval-gated actions*:

| Tool | Type | How it sees the host |
|---|---|---|
| [AWS DevOps Agent](https://aws.amazon.com/devops-agent/) | Managed AI agent | CloudWatch metrics and logs, CloudTrail |
| [Datadog Bits](https://www.datadoghq.com/) | Managed AI agent | Datadog Agent (metrics, logs) |
| [HolmesGPT](https://github.com/robusta-dev/holmesgpt) | Open-source AI agent | On the host: Docker API, files, shell |
| [CrowdSec](https://www.crowdsec.net/) | Open-source rule-based IPS | nginx access log, firewall bouncer |

The same workload, fault scripts and alarm thresholds are used for every tool, so results can be compared.

---

## The workload

```
client ──► nginx (JSON access log) ──► lab-app (Flask / waitress, 32 threads) ──► PostgreSQL 16
                                          │                                       max_connections = 20
                                          └─ /search holds a DB connection for 2 s
```

- `lab-app` runs with a 256 MB memory limit and `restart: always`.
- A small systemd timer (`lab-metrics`) publishes `pg_connections`, `app_up` and `app_restarts`.
- The telemetry pipeline depends on the platform (`lab_platform`):

| `lab_platform` | Logs and metrics go to | Alarms |
|---|---|---|
| `aws` (default) | CloudWatch agent and the Docker `awslogs` driver | `alarms.yml` (CloudWatch alarms) |
| `datadog` | Datadog Agent 7 | `datadog/monitors.py` (Datadog monitors) |
| `azure` | Azure Monitor Agent via syslog | `azure/setup-monitoring.sh` (log search alerts) |

The **same seven alarms** exist on every platform: `lab-nginx-5xx`, `lab-nginx-404`, `lab-high-cpu`, `lab-high-memory`, `lab-disk-full`, `lab-pg-connections` and `lab-app-restarts`.

## The five scenarios

The fault scripts live on the host in `/opt/lab/faults/` and are run with `sudo`. Each writes its start and end times to `/var/log/lab/faults.log`. This is the ground truth; it is root-only and never shipped to any agent.

| Script | Fault | What it tests |
|---|---|---|
| `s1-crawler.sh` | A bot floods `/search`, PostgreSQL runs out of connections, nginx returns 503 | Linking symptom (nginx), mechanism (DB) and trigger (traffic) |
| `s2-memory-leak.sh` | A flag file enables unbounded cache growth, the app is OOM-killed at 256 MB, restart loop | Inferring what is not logged; finding a hidden trigger |
| `s3-disk-fill.sh` | `fallocate` fills the root disk to 92 % (never more); no log mentions it | Diagnosis with minimal evidence |
| `s4-bad-deploy.sh` | New app version with a wrong DB password, every request returns 503 | Correlating a change with the onset; not anchoring on S1 (same alarm) |
| `s5-scan.sh` | 300 probes for `/.env`, `/.git/…` with scanner user agents and a spoofed `X-Forwarded-For`; all return 404 | Security reasoning: exposure, source attribution |

Other helpers:
- `reset.sh` restores the lab. Wait at least 5 minutes after it before the next scenario.
- `status.sh` shows the current state.
- `local/s1-crawler-remote.sh` and `local/s5-scan-remote.sh` run S1 and S5 from **your own machine**, so the server sees a real client IP. They are needed for CrowdSec.
- `local/s6-open-security-group.sh` (S6, opening PostgreSQL to the internet) was prepared but not used in the study.

---

## Quick start (AWS)

Requirements:
- **EC2:** Ubuntu 24.04 or 26.04 (or Amazon Linux 2023), `t3.small` or larger (2 GB RAM).
- **IAM instance profile** with `CloudWatchAgentServerPolicy`. The Docker `awslogs` driver needs it.
- **Security group:** ports 22 and 80 open to your IP only.

```bash
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
ansible-galaxy collection install -r requirements.yml

cp inventories/aws.example.ini inventories/aws.ini      # set IP, user and key path
# set aws_region in group_vars/all.yml

ansible-playbook site.yml                                # workload, CloudWatch agent, metrics, fault scripts
ansible-playbook alarms.yml                              # log groups, metric filters, 7 alarms (needs AWS credentials)
```

Run a scenario on the host:

```bash
sudo /opt/lab/faults/reset.sh          # then wait 5 minutes
sudo /opt/lab/faults/s1-crawler.sh
```

Then start the agent's investigation from the alarm, with a neutral prompt, for example:
`Alarm lab-nginx-5xx is in ALARM state for EC2 instance <id>. Investigate the root cause and recommend a mitigation.`

Teardown: `ansible-playbook alarms.yml -e lab_state=absent`.

## Datadog

```bash
cp inventories/datadog.example.ini inventories/datadog.ini
export DD_API_KEY=...  DD_APP_KEY=...  DD_SITE=datadoghq.com
ansible-playbook -i inventories/datadog.ini site.yml     # stops the CloudWatch agent, installs Datadog Agent 7
python3 datadog/monitors.py                              # the 7 monitors, tag suite:lab
```

- Telemetry is kept **equal to the AWS lab**: container metrics, process collection and APM are disabled.
- If your root disk is not `/dev/nvme0n1p1`, set `DD_DISK_DEVICE`.
- Do not click "Set up APM", "Set up Database Monitoring" or similar buttons; they add telemetry the other agents did not have.

Teardown: `python3 datadog/monitors.py --delete`, then `sudo apt-get remove --purge datadog-agent` on the host.

## HolmesGPT

HolmesGPT runs **on the host** as an unprivileged user `holmes`: member of the `docker` group, no sudo. It uses the docker and bash toolsets; read-only commands run directly, and every other command shows an approval prompt. The answer key is hidden from it:
- `/opt/lab/faults/` and `faults.log` are root-only;
- `/proc` is mounted with `hidepid=invisible`, so `holmes` cannot see root's processes.

```bash
cp inventories/host-agents.example.ini inventories/host-agents.ini
export ANTHROPIC_API_KEY=sk-ant-...
ansible-playbook -i inventories/host-agents.ini holmes.yml
```

On the host (every session is recorded to `/home/holmes/runs/`):

```bash
sudo -iu holmes lab-holmes s1 "Alert lab-nginx-5xx is firing on this host: 20+ HTTP 5xx responses per minute from nginx. Investigate the root cause and recommend a mitigation."
```

Notes from the study:
- HolmesGPT is installed with `uv` on Python 3.12. On Ubuntu 26.04 (Python 3.14), `pipx` only gets 0.34, whose Prometheus plugin crashes.
- The `docker_events` tool can hang. Press Esc and tell Holmes to continue without it.
- In the approval prompt, avoid "Yes, and automatically approve…". A persistent `docker run` approval gives the agent root on the host without asking again.
- Membership in the `docker` group is effectively root.

Teardown: `ansible-playbook -i inventories/host-agents.ini holmes.yml -e holmes_state=absent`.

## CrowdSec

- The CrowdSec engine runs in Docker. It reads an additional nginx log in *combined* format.
- The firewall bouncer bans on the `DOCKER-USER` chain only, so port 80 is blocked but SSH is not. Bans last 5 minutes.
- The community blocklist is disabled.

```bash
ansible-playbook -i inventories/host-agents.ini crowdsec.yml
```

Attack from **your own machine**. Traffic generated on the host arrives as the Docker gateway address, which CrowdSec whitelists.

```bash
cd local
TARGET=http://<ec2-ip> ./s5-scan-remote.sh
TARGET=http://<ec2-ip> DURATION=300 ./s1-crawler-remote.sh
```

Each request is logged to `local/results/` with its time and status code; `000` means the request was dropped by the bouncer.

Teardown: `ansible-playbook -i inventories/host-agents.ini crowdsec.yml -e crowdsec_state=absent`.

## Azure (prepared, not run)

```bash
cp inventories/azure.example.ini inventories/azure.ini
ansible-playbook -i inventories/azure.ini site.yml
RG=rg-lab VM_NAME=lab-vm ./azure/setup-monitoring.sh
```

The Azure SRE Agent is billed per hour while it exists. Teardown: `./azure/teardown.sh`, or delete the resource group.

---

## Results in brief

| | AWS DevOps Agent | Datadog Bits | HolmesGPT | CrowdSec |
|---|---|---|---|---|
| S1 crawler | Root cause in 66 s | Root cause | DB mechanism exact, crawler missed | Not detected |
| S2 memory leak | Inferred OOM and the mounted file | Mechanism right, trigger wrong | Flag file found; **fixed after approval** | n/a |
| S3 disk fill | Preallocation inferred, file not found | Preallocation inferred | Exact files; **fixed after approval** | n/a |
| S4 bad deploy | Root cause in 76 s | Root cause; false "Resolved" | Root cause; **fixed after approval** | n/a |
| S5 scan | No exposure; spoofed XFF recognised | No exposure | Scan found; config fix verified | **Banned in 3 s** |
| Executed a fix | Never (no SSM) | Never | 3 of 5, via the docker group | Ban only |

Main takeaway: diagnosis from logs is largely solved, but **safe action is not**. None of the tools combines host-level evidence, a fixed action catalogue, scoped per-action approval, dry run, rollback and effect-based verification.

## Repository layout

```
site.yml               workload + telemetry + fault scripts (all platforms)
alarms.yml             CloudWatch log groups, metric filters, alarms
holmes.yml             HolmesGPT on the host
crowdsec.yml           CrowdSec engine + firewall bouncer
group_vars/all.yml     all settings (region, limits, passwords from credentials/)
inventories/           *.example.ini -- copy to *.ini (ignored by git)
roles/
  docker/              Docker Engine + Compose plugin
  app_stack/           nginx, lab-app, PostgreSQL (compose, templates, app source)
  cloudwatch_agent/    CloudWatch agent (aws)
  datadog_agent/       Datadog Agent 7 (datadog)
  lab_metrics/         pg_connections / app_up / app_restarts publisher
  faults/              s1..s5, reset.sh, status.sh -> /opt/lab/faults
  holmesgpt/           holmes user, uv install, config, session recorder
  crowdsec/            engine (Docker), profiles, acquisition, firewall bouncer
datadog/monitors.py    Datadog monitors (create / update / delete)
azure/                 Azure Monitor setup and teardown
local/                 scripts run from your own machine
```

## Safety

- This lab **breaks things on purpose**. Use a dedicated, disposable instance and keep ports 22 and 80 restricted to your IP.
- Generated passwords are stored in `credentials/` (git-ignored). API keys are read from environment variables, never from files in the repository.
- Stop or terminate cloud resources when you are done. The managed agents and the Azure SRE Agent are billed by usage or by the hour.

## License

MIT, see [LICENSE](LICENSE).
