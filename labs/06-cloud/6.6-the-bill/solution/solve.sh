#!/usr/bin/env bash
# Lab 6.6: solves the lab as `learner` would, without questions: only from the inventory, the price list and AWS's own lists. Safe to
# run more than once: the answers are written before anything is deleted, and never again.
set -euo pipefail
cd /
runuser -l learner -c 'bash -s' <<'LEARNER'
set -euo pipefail
export AWS_ENDPOINT_URL=http://localhost:4566 AWS_REGION=us-east-1 AWS_PAGER=""
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# {"shop": "malika", ...}: what is needed, and whose it is.
awk -F'|' 'NF == 5 && $2 !~ /^ Name|^-/ { gsub(/ /, "", $2); gsub(/ /, "", $4); print $2, $4 }' ~/inventory.md |
  jq -Rn '[inputs | split(" ") | {(.[0]): .[1]}] | add' >"$work/needed"

# Every region with a disk in it: servers have one, too.
regions=()
for region in $(aws ec2 describe-regions --query 'Regions[].RegionName' --output text); do
  number=$(aws ec2 describe-volumes --region "$region" --query 'length(Volumes)' --output text)
  [ "$number" = 0 ] || regions+=("$region")
done

# "<used|unused> <region> <kind> <id> <price> <owner>" per line
list() {
  local region=$1
  aws ec2 describe-instances --region "$region" --filters Name=instance-state-name,Values=pending,running,stopping,stopped \
    --output json >"$work/servers"
  aws ec2 describe-volumes --region "$region" --output json >"$work/disks"
  aws ec2 describe-addresses --region "$region" --output json >"$work/addresses"
  aws ec2 describe-snapshots --region "$region" --owner-ids self --output json >"$work/snapshots"
  jq -rn --arg region "$region" --slurpfile needed "$work/needed" --slurpfile servers "$work/servers" --slurpfile disks "$work/disks" \
    --slurpfile addresses "$work/addresses" --slurpfile snapshots "$work/snapshots" '
    $needed[0] as $owners
    | {"t3.micro": 10, "t3.small": 20, "t3.medium": 40, "m5.large": 80} as $prices
    | def name: [(.Tags // [])[] | select(.Key == "Name") | .Value][0] // "";
      def row($kind; $id; $price; $owner):
        "\(if $owner == null then "unused" else "used" end) \($region) \($kind) \($id) \($price) \($owner // "-")";
      ([$servers[0].Reservations[].Instances[] | {(.InstanceId): $owners[name]}] | add // {}) as $of
    | ($servers[0].Reservations[].Instances[]
        | row("server"; .InstanceId; (if .State.Name == "running" then $prices[.InstanceType] else 0 end); $of[.InstanceId])),
      ($disks[0].Volumes[] | row("disk"; .VolumeId; .Size / 10; $of[(.Attachments // [])[0].InstanceId // ""])),
      ($addresses[0].Addresses[] | row("address"; .AllocationId; 5; $of[.InstanceId // ""])),
      ($snapshots[0].Snapshots[] | row("snapshot"; .SnapshotId; .VolumeSize / 20; $owners[name]))'
}
for region in "${regions[@]}"; do list "$region"; done >"$work/all"

# First the answers.
if grep -q '^sum:$' ~/bill/answer.txt; then
  top=$(awk '$1 == "unused"' "$work/all" | sort -k5,5nr | awk 'NR == 1 { print $4 }')
  sum=$(awk '$1 == "unused" { sum += $5 } END { print sum }' "$work/all")
  printf 'most expensive: %s\nsum: %s\n' "$top" "$sum" >~/bill/answer.txt
fi

# unused <region> <kind>: the IDs.
unused() { awk -v region="$1" -v kind="$2" '$1 == "unused" && $2 == region && $3 == kind { print $4 }' "$work/all"; }
for region in "${regions[@]}"; do
  # Servers first: what is attached to them is free only then.
  for id in $(unused "$region" server); do
    aws ec2 terminate-instances --region "$region" --instance-ids "$id" >/dev/null
    for _ in $(seq 60); do
      state=$(aws ec2 describe-instances --region "$region" --instance-ids "$id" --query 'Reservations[0].Instances[0].State.Name' --output text)
      [ "$state" != terminated ] || break
      sleep 1
    done
  done
  # A server's first disk has gone with it.
  left=$(aws ec2 describe-volumes --region "$region" --query 'Volumes[].VolumeId' --output text | tr '\t' '\n')
  for id in $(unused "$region" disk); do
    if grep -qx "$id" <<<"$left"; then aws ec2 delete-volume --region "$region" --volume-id "$id"; fi
  done
  for id in $(unused "$region" address); do aws ec2 release-address --region "$region" --allocation-id "$id"; done
  for id in $(unused "$region" snapshot); do aws ec2 delete-snapshot --region "$region" --snapshot-id "$id"; done
done

# And the owners.
while read -r _ region _ id _ owner; do
  aws ec2 create-tags --region "$region" --resources "$id" --tags "Key=owner,Value=$owner"
done < <(awk '$1 == "used" && ($3 == "server" || $3 == "disk")' "$work/all")
for bucket in $(aws s3api list-buckets --query "Buckets[?starts_with(Name, 'acme-')].Name" --output text); do
  aws s3api put-bucket-tagging --bucket "$bucket" \
    --tagging "TagSet=[{Key=owner,Value=$(jq -r --arg name "$bucket" '.[$name]' "$work/needed")}]"
done
LEARNER
