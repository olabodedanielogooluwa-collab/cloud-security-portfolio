#!/bin/bash
# Read-only path check for the Project 03 private tester
REG="--region us-east-1"

section() { echo; echo "== $1"; }
pass() { echo "ok:   $1"; }
flag() { echo "FLAG: $1"; }

section "0. Instance and console"
IID=$(aws ec2 describe-instances $REG \
  --filters Name=tag:Name,Values=project03-private-tester Name=instance-state-name,Values=running \
  --query 'Reservations[].Instances[].InstanceId' --output text)
if [ -z "$IID" ]; then
  flag "no running tester instance"
else
  pass "instance $IID is running"
    LINES=$(aws ec2 get-console-output $REG --instance-id "$IID" --latest --output text | grep 'https=' | sed 's/.*\(20[0-9-]*T[0-9:]*Z https=\)/\1/' | tail -4)
  echo "$LINES"
  if [ "$(echo "$LINES" | grep -c 'https=')" -ge 2 ]; then
    T1=$(echo "$LINES" | tail -2 | head -1 | awk '{print $1}')
    T2=$(echo "$LINES" | tail -1 | awk '{print $1}')
    GAP=$(( $(date -d "$T2" +%s) - $(date -d "$T1" +%s) ))
    echo "gap between last two checks: ${GAP}s (35 = last check timed out, 30 = it answered or failed fast)"
  fi
fi

section "1. App security group, outbound (expect tcp 443 to 0.0.0.0/0)"
aws ec2 describe-security-groups $REG --filters Name=group-name,Values=project03-app-sg \
  --query 'SecurityGroups[0].IpPermissionsEgress[].[IpProtocol,FromPort,ToPort,IpRanges[0].CidrIp]' --output table

section "2. Private NACL (expect egress 100, 110, 120 and ingress 100)"
aws ec2 describe-network-acls $REG --filters Name=tag:Name,Values=project03-private-nacl \
  --query 'NetworkAcls[0].Entries[?RuleNumber!=`32767`].[Egress,RuleNumber,RuleAction,Protocol,CidrBlock,PortRange.From,PortRange.To]' --output table
R100=$(aws ec2 describe-network-acls $REG --filters Name=tag:Name,Values=project03-private-nacl \
  --query 'NetworkAcls[0].Entries[?Egress==`true` && RuleNumber==`100`].RuleAction' --output text)
if [ "$R100" = "allow" ]; then pass "private NACL egress rule 100 allows"; else flag "private NACL egress rule 100 missing"; fi

section "3. Private route table (expect 0.0.0.0/0 to a nat-, active)"
aws ec2 describe-route-tables $REG --filters Name=tag:Name,Values=project03-private-rt \
  --query 'RouteTables[0].Routes[].[DestinationCidrBlock,GatewayId,NatGatewayId,State]' --output table
DEF=$(aws ec2 describe-route-tables $REG --filters Name=tag:Name,Values=project03-private-rt \
  --query "RouteTables[0].Routes[?DestinationCidrBlock=='0.0.0.0/0'].[NatGatewayId,GatewayId,State]" --output text)
case "$DEF" in
  nat-*active*) pass "default route uses a NAT and is active" ;;
  "") flag "no default route" ;;
  *) flag "default route is: $DEF" ;;
esac

section "4. NAT Gateway (expect one in state available)"
aws ec2 describe-nat-gateways $REG --filter Name=tag:Name,Values=project03-nat-gw \
  --query 'NatGateways[].[NatGatewayId,State,SubnetId]' --output table
NAT=$(aws ec2 describe-nat-gateways $REG --filter Name=tag:Name,Values=project03-nat-gw Name=state,Values=available \
  --query 'NatGateways[0].NatGatewayId' --output text)
if [ -n "$NAT" ] && [ "$NAT" != "None" ]; then pass "NAT $NAT is available"; else flag "no NAT in state available"; fi

section "5. Public subnet route (expect 0.0.0.0/0 to an igw-)"
SUB=$(aws ec2 describe-subnets $REG --filters Name=tag:Name,Values=project03-public-subnet \
  --query 'Subnets[0].SubnetId' --output text)
PUB=$(aws ec2 describe-route-tables $REG --filters Name=association.subnet-id,Values="$SUB" \
  --query "RouteTables[0].Routes[?DestinationCidrBlock=='0.0.0.0/0'].GatewayId" --output text)
case "$PUB" in
  igw-*) pass "public subnet default route goes to $PUB" ;;
  *) flag "public subnet has no IGW default route (association missing?)" ;;
esac

section "6. Public NACL (expect egress 100, 110, 120 and ingress 100, 110, 120, 130)"
aws ec2 describe-network-acls $REG --filters Name=tag:Name,Values=project03-public-nacl \
  --query 'NetworkAcls[0].Entries[?RuleNumber!=`32767`].[Egress,RuleNumber,RuleAction,Protocol,CidrBlock,PortRange.From,PortRange.To]' --output table

echo
echo "Flow logs (wait 5 minutes after a fault): REJECT lines point to a security group or NACL, silence points to a route or the NAT."
echo "Confirm with: terraform plan -var=\"my_ip=203.0.113.10\""
