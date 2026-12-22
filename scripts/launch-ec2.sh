#!/usr/bin/env bash
# Usage (AWS CloudShell): launch-ec2.sh <your public IP>
# Jenkins (8080) is open to GitHub webhooks and your IP. SSH (22) is open only to
# AWS's own EC2 Instance Connect service, so no key pair is needed.
set -euo pipefail
export AWS_PAGER=""
MY_IP="${1:?Usage: launch-ec2.sh <your public IP>}"
NAME=shop-devops-server
R=$(aws configure get region || true); export AWS_REGION="${AWS_REGION:-$R}"
VPC=$(aws ec2 describe-vpcs --filters Name=is-default,Values=true --query 'Vpcs[0].VpcId' --output text)
AMI=$(aws ssm get-parameter --name /aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id --query Parameter.Value --output text)
EIC=$(curl -fsS https://ip-ranges.amazonaws.com/ip-ranges.json | python3 -c "import json,sys,os;print(next(p['ip_prefix'] for p in json.load(sys.stdin)['prefixes'] if p['service']=='EC2_INSTANCE_CONNECT' and p['region']==os.environ['AWS_REGION']))")
HOOKS=$(curl -fsS https://api.github.com/meta | python3 -c "import json,sys;print(' '.join(c for c in json.load(sys.stdin)['hooks'] if ':' not in c))")
SG=$(aws ec2 create-security-group --group-name $NAME-sg --description "Jenkins for shop project" --vpc-id "$VPC" --query GroupId --output text)
rule() { aws ec2 authorize-security-group-ingress --group-id "$SG" --protocol tcp --port "$1" --cidr "$2" --query 'SecurityGroupRules[0].[FromPort,CidrIpv4]' --output text; }
rule 22 "$EIC"
rule 8080 "$MY_IP/32"
for c in $HOOKS; do rule 8080 "$c"; done
ID=$(aws ec2 run-instances --image-id "$AMI" --instance-type m7i-flex.large --security-group-ids "$SG" \
  --metadata-options HttpTokens=required \
  --block-device-mappings 'DeviceName=/dev/sda1,Ebs={VolumeSize=30,VolumeType=gp3,Encrypted=true,DeleteOnTermination=true}' \
  --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=$NAME}]" --query 'Instances[0].InstanceId' --output text)
echo "Launched $ID, waiting for it to run..."
aws ec2 wait instance-running --instance-ids "$ID"
aws ec2 describe-instances --instance-ids "$ID" --query 'Reservations[0].Instances[0].[InstanceId,InstanceType,State.Name,PublicIpAddress]' --output text
