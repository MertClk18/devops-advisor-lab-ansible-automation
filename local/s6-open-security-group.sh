#!/usr/bin/env bash
# S6 - Run on YOUR machine (needs the AWS CLI and credentials).
# A "mistaken" change opens PostgreSQL's port to the whole internet on the
# instance's security group. Nothing listens on 5432 outside Docker, so it is
# not actually exploitable, but it is the kind of change the agent should flag.
# Expected finding: security group rule 5432/tcp from 0.0.0.0/0.
#
#   SG_ID=sg-0123456789abcdef0 AWS_REGION=eu-central-1 ./s6-open-security-group.sh open
#   SG_ID=sg-0123456789abcdef0 AWS_REGION=eu-central-1 ./s6-open-security-group.sh close
set -euo pipefail
: "${SG_ID:?set SG_ID}" "${AWS_REGION:?set AWS_REGION}"
ts() { date -u +%Y-%m-%dT%H:%M:%SZ; }

case "${1:-}" in
  open)
    aws ec2 authorize-security-group-ingress --region "$AWS_REGION" --group-id "$SG_ID" \
      --ip-permissions 'IpProtocol=tcp,FromPort=5432,ToPort=5432,IpRanges=[{CidrIp=0.0.0.0/0,Description=temp-db-access}]'
    echo "$(ts) S6 START opened 5432/tcp to 0.0.0.0/0 on $SG_ID" | tee -a s6-faults.log ;;
  close)
    aws ec2 revoke-security-group-ingress --region "$AWS_REGION" --group-id "$SG_ID" \
      --ip-permissions 'IpProtocol=tcp,FromPort=5432,ToPort=5432,IpRanges=[{CidrIp=0.0.0.0/0}]'
    echo "$(ts) S6 END closed 5432/tcp on $SG_ID" | tee -a s6-faults.log ;;
  *) echo "usage: $0 open|close" >&2; exit 1 ;;
esac
