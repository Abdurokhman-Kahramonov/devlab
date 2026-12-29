#!/usr/bin/env bash
# Lab 6.6 (cloud): an account in the emulator in which things have been forgotten, in us-east-1 and in a second region that is
# another one at every setup. In use is what ~/inventory.md names, and what is attached to that. All the rest is unused: single
# disks, addresses and snapshots, a stopped server and a running one, and what is attached to these two. The learner is the user
# `builder`, who may do everything with EC2 and S3. Sizes, IDs, owners, the most expensive thing and the sum are new at every setup.
#
# For the check, and for root only: $STATE/notes has every thing, $STATE/answer the right answers. After the clean-up nobody could
# count them any more. The prices are made up; the emulator has none.
# Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/cloud.sh

STATE=/var/lib/devlab/6.6-the-bill
HOME_DIR=/home/learner
HERE=$DEVLAB_CLOUD_REGION
# The tutorial is in eu-north-1, so that isn't one of them. Each of these is on in every account.
AWAY_REGIONS=(eu-central-1 us-west-2 ap-southeast-1 ca-central-1 sa-east-1)
AWAY=${AWAY_REGIONS[RANDOM % ${#AWAY_REGIONS[@]}]}

fail() { echo "This lab didn't come up as it should: $1" >&2; exit 1; }

# As in 6.1 to 6.3: everything that is written into the learner's home below is deleted first (~/.aws by devlab_cloud_start). `rm`
# takes a link away and not what it leads to, so root writes only into new files.
rm -rf "$STATE" "$HOME_DIR/bill" "$HOME_DIR/inventory.md"
echo "Starting an empty cloud..."
devlab_cloud_start

echo "Making the user builder..."
umask 077
mkdir -p "$STATE"
install -d -o learner -g learner -m 700 "$HOME_DIR/.aws"
devlab_cloud_root iam create-user --user-name builder >/dev/null
devlab_cloud_root iam put-user-policy --user-name builder --policy-name builder --policy-document \
  '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Action":["ec2:*","s3:*"],"Resource":"*"}]}'
devlab_cloud_root iam create-access-key --user-name builder --output json |
  jq -r '.AccessKey | "[default]\naws_access_key_id = \(.AccessKeyId)\naws_secret_access_key = \(.SecretAccessKey)"' \
    >"$HOME_DIR/.aws/credentials"

# --- What is there ---

# small: GB of an ordinary disk, 100 to 300, so $10 to $30 a month. big: 700 to 940, $70 to $94. All divide by 20.
small() { echo $((RANDOM % 11 * 20 + 100)); }
big() { echo $((RANDOM % 13 * 20 + 700)); }
draw() {
  old_disk=$(small) loose_here=$(small) loose_away=$(small) test_disk=$(small)
  snapshot_here=$(small) snapshot_away=$(small) snapshot_audit=$(small)
  test_type=t3.medium
  # One unused thing is clearly the most expensive: the forgotten server, the single disk far away, or the stopped server's disk.
  case $((RANDOM % 3)) in
    0) test_type=m5.large ;;
    1) loose_away=$(big) ;;
    2) old_disk=$(big) ;;
  esac
  # More expensive than all of them, but in use.
  shop_data=$((RANDOM % 5 * 100 + 1000))
}

type_price() {
  case "$1" in
    t3.micro) echo 10 ;;
    t3.small) echo 20 ;;
    t3.medium) echo 40 ;;
    m5.large) echo 80 ;;
    *) return 1 ;;
  esac
}
ADDRESS_PRICE=5

# different <number...>: no two are the same.
different() { [ -z "$(printf '%s\n' "$@" | sort | uniq -d)" ]; }
# The right sum, and those of typical mistakes: the check tells the learner which mistake it was, so no two may be the same.
sums_differ() {
  local test single_here single_away here away used
  test=$(type_price "$test_type") || return 1
  single_here=$((loose_here / 10 + ADDRESS_PRICE + snapshot_here / 20))
  single_away=$((loose_away / 10 + ADDRESS_PRICE + snapshot_away / 20))
  here=$((single_here + old_disk / 10))
  away=$((single_away + test + 2 + test_disk / 10 + ADDRESS_PRICE))
  # The servers shop and reports, the disks of all three, the address and the snapshot.
  used=$((20 + 10 + 2 + shop_data / 10 + 4 + 2 + ADDRESS_PRICE + snapshot_audit / 20))
  # Right; only us-east-1; the stopped server counted as running; the running one as stopped; without what is attached to a
  # server (the servers themselves count); everything.
  different $((here + away)) "$here" $((here + away + 40)) $((here + away - test)) $((single_here + single_away + test)) \
    $((here + away + used))
}
for _ in $(seq 50); do
  draw
  if sums_differ; then break; fi
done
sums_differ || fail "two of the sums are the same."

# ec2 <region> <aws arguments...>
ec2() { devlab_cloud_root ec2 "${@:2}" --region "$1"; }

# note <used|unused> <region> <server|disk|address|snapshot|bucket> <id> <price a month> <price if it ran> <owner, or -> <the
# server that it is attached to, or -> <what it is>: one line of the notes.
note() { echo "$*" >>"$STATE/notes"; }

# server <region> <name> <type> <GB of its disk> [GB of a second disk, which stays when the server goes]: prints its ID.
server() {
  local id
  id=$(ec2 "$1" run-instances --image-id "$DEVLAB_CLOUD_AMI" --instance-type "$3" \
    --block-device-mappings "$(jq -nc --argjson first "$4" --argjson second "${5:-0}" '
      [{DeviceName: "/dev/xvda", Ebs: {VolumeSize: $first, VolumeType: "gp3", DeleteOnTermination: true}}]
      + (if $second > 0 then [{DeviceName: "/dev/xvdb", Ebs: {VolumeSize: $second, VolumeType: "gp3", DeleteOnTermination: false}}]
         else [] end)')" \
    --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=$2}]" --query 'Instances[0].InstanceId' --output text)
  [[ $id =~ ^i-[0-9a-f]+$ ]] || return 1
  echo "$id"
}
# state_is <region> <server> <state>
state_is() {
  [ "$(ec2 "$1" describe-instances --instance-ids "$2" --query 'Reservations[0].Instances[0].State.Name' --output text)" = "$3" ]
}
# wait_for <region> <server> <state>
wait_for() { devlab_cloud_until 60 state_is "$@" || fail "a server in $1 isn't $3."; }
# disk_of <region> <server> <device>: prints the ID of the disk.
disk_of() {
  local id
  id=$(ec2 "$1" describe-volumes --filters "Name=attachment.instance-id,Values=$2" "Name=attachment.device,Values=$3" \
    --query 'Volumes[0].VolumeId' --output text)
  [[ $id =~ ^vol-[0-9a-f]+$ ]] || return 1
  echo "$id"
}
# disk <region> <GB>: a single disk; prints its ID.
disk() {
  ec2 "$1" create-volume --availability-zone "$1a" --size "$2" --volume-type gp3 --query VolumeId --output text
}
# address <region>: a new Elastic IP; prints its ID.
address() { ec2 "$1" allocate-address --domain vpc --query AllocationId --output text; }
# snapshot <region> <GB> <description>: of a disk that is gone by now, as most old ones are; prints its ID.
snapshot() {
  local from id
  from=$(disk "$1" "$2") || return 1
  id=$(ec2 "$1" create-snapshot --volume-id "$from" --description "$3" --query SnapshotId --output text) || return 1
  ec2 "$1" delete-volume --volume-id "$from" >/dev/null || return 1
  echo "$id"
}

echo "Filling the account..."
shop=$(server "$HERE" shop t3.small 20 "$shop_data")
month_end=$(server "$HERE" month-end t3.medium 40)
old=$(server "$HERE" shop-old t3.medium "$old_disk")
reports=$(server "$AWAY" reports t3.micro 20)
test=$(server "$AWAY" timur-test "$test_type" 20 "$test_disk")
wait_for "$HERE" "$shop" running
wait_for "$HERE" "$month_end" running
wait_for "$HERE" "$old" running
wait_for "$AWAY" "$reports" running
wait_for "$AWAY" "$test" running
ec2 "$HERE" stop-instances --instance-ids "$month_end" "$old" >/dev/null

# Three different people, new at every setup: who asks for what.
mapfile -t people < <(shuf -n 3 -e anvar dilnoza jamshid malika rustam zarina)
[ "${#people[@]}" = 3 ] || fail "there are no owners."

shop_address=$(address "$HERE")
ec2 "$HERE" associate-address --allocation-id "$shop_address" --instance-id "$shop" >/dev/null
test_address=$(address "$AWAY")
ec2 "$AWAY" associate-address --allocation-id "$test_address" --instance-id "$test" >/dev/null

note used "$HERE" server "$shop" 20 20 "${people[0]}" - "the server shop"
note used "$HERE" server "$month_end" 0 40 "${people[1]}" - "the server month-end"
note used "$AWAY" server "$reports" 10 10 "${people[2]}" - "the server reports"
id=$(disk_of "$HERE" "$shop" /dev/xvda)
note used "$HERE" disk "$id" 2 2 "${people[0]}" "$shop" "the first disk of the server shop"
id=$(disk_of "$HERE" "$shop" /dev/xvdb)
note used "$HERE" disk "$id" $((shop_data / 10)) $((shop_data / 10)) "${people[0]}" "$shop" "the second disk of the server shop"
id=$(disk_of "$HERE" "$month_end" /dev/xvda)
note used "$HERE" disk "$id" 4 4 "${people[1]}" "$month_end" "the disk of the server month-end"
id=$(disk_of "$AWAY" "$reports" /dev/xvda)
note used "$AWAY" disk "$id" 2 2 "${people[2]}" "$reports" "the disk of the server reports"
note used "$HERE" address "$shop_address" "$ADDRESS_PRICE" "$ADDRESS_PRICE" - "$shop" "the address of the server shop"
id=$(snapshot "$HERE" "$snapshot_audit" "The books of last year")
ec2 "$HERE" create-tags --resources "$id" --tags Key=Name,Value=keep-until-audit
note used "$HERE" snapshot "$id" $((snapshot_audit / 20)) $((snapshot_audit / 20)) - - "the snapshot keep-until-audit"

price=$(type_price t3.medium)
note unused "$HERE" server "$old" 0 "$price" - - "the server shop-old"
id=$(disk_of "$HERE" "$old" /dev/xvda)
note unused "$HERE" disk "$id" $((old_disk / 10)) $((old_disk / 10)) - "$old" "the disk of the server shop-old"
id=$(disk "$HERE" "$loose_here")
note unused "$HERE" disk "$id" $((loose_here / 10)) $((loose_here / 10)) - - "a single disk"
id=$(address "$HERE")
note unused "$HERE" address "$id" "$ADDRESS_PRICE" "$ADDRESS_PRICE" - - "a single address"
id=$(snapshot "$HERE" "$snapshot_here" "Before the update, only for a week")
note unused "$HERE" snapshot "$id" $((snapshot_here / 20)) $((snapshot_here / 20)) - - "an old snapshot"

price=$(type_price "$test_type")
note unused "$AWAY" server "$test" "$price" "$price" - - "the server timur-test"
id=$(disk_of "$AWAY" "$test" /dev/xvda)
note unused "$AWAY" disk "$id" 2 2 - "$test" "the first disk of the server timur-test"
id=$(disk_of "$AWAY" "$test" /dev/xvdb)
note unused "$AWAY" disk "$id" $((test_disk / 10)) $((test_disk / 10)) - "$test" "the second disk of the server timur-test"
note unused "$AWAY" address "$test_address" "$ADDRESS_PRICE" "$ADDRESS_PRICE" - "$test" "the address of the server timur-test"
id=$(disk "$AWAY" "$loose_away")
note unused "$AWAY" disk "$id" $((loose_away / 10)) $((loose_away / 10)) - - "a single disk"
id=$(address "$AWAY")
note unused "$AWAY" address "$id" "$ADDRESS_PRICE" "$ADDRESS_PRICE" - - "a single address"
id=$(snapshot "$AWAY" "$snapshot_away" "Timur, just to be safe")
note unused "$AWAY" snapshot "$id" $((snapshot_away / 20)) $((snapshot_away / 20)) - - "an old snapshot"

for bucket in "acme-invoices ${people[1]}" "acme-pictures ${people[0]}"; do
  read -r name owner <<<"$bucket"
  devlab_cloud_root s3api create-bucket --bucket "$name" >/dev/null
  devlab_cloud_root s3 cp --quiet - "s3://$name/readme.txt" <<<"In use. Ask $owner."
  note used - bucket "$name" 0 0 "$owner" - "the bucket $name"
done
wait_for "$HERE" "$month_end" stopped
wait_for "$HERE" "$old" stopped

echo "Adding up the bill..."
# "<the most expensive unused thing> <the sum of all unused ones>"; nothing when two are the most expensive.
awk '$1 == "unused" { sum += $5; if ($5 > top) { top = $5; id = $4; n = 1 } else if ($5 == top) n++ }
  END { if (n == 1) print id, sum }' "$STATE/notes" >"$STATE/answer"
[[ $(cat "$STATE/answer") =~ ^[a-z]+-[0-9a-f]+\ [0-9]+$ ]] || fail "there is no right answer."
# The same with the real notes: right, only us-east-1, stopped as running, running as stopped, without what is attached, everything.
sums=$(awk -v here="$HERE" '{ all += $5 }
  $1 == "unused" { sum += $5; awake += $6; if ($2 == here) first += $5; if ($8 == "-") single += $5; if ($3 == "server") servers += $5 }
  END { print sum, first, awake, sum - servers, single, all }' "$STATE/notes")
# shellcheck disable=SC2086 # six numbers
different $sums || fail "two of the sums are the same."
# AWS's lists have exactly what is in the notes: a thing too many would make the right sum wrong.
listed() {
  local list
  for list in "describe-instances Reservations[].Instances[].InstanceId" "describe-volumes Volumes[].VolumeId" \
    "describe-addresses Addresses[].AllocationId" "describe-snapshots Snapshots[].SnapshotId"; do
    ec2 "$1" "${list% *}" --query "${list#* }" --output text | tr '\t' '\n'
  done
}
for region in "$HERE" "$AWAY"; do
  things=$(listed "$region") || fail "AWS doesn't list what is in $region."
  [ "$(sort <<<"$things")" = "$(awk -v region="$region" '$2 == region { print $4 }' "$STATE/notes" | sort)" ] ||
    fail "in $region something is missing, or there is something too much."
done

echo "Writing the inventory and the price list..."
mkdir -p "$HOME_DIR/bill"
cat >"$HOME_DIR/inventory.md" <<FILE
# Inventory: what Acme needs in the cloud

Kept by Nodira. It is complete and up to date.
What isn't here, and isn't attached to a server that is here, nobody needs.

| Name | What it is | Owner |
|---|---|---|
| shop | A server: the shop. With two disks and an Elastic IP, which our customers have in their firewalls | ${people[0]} |
| month-end | A server: writes the invoices on the last day of each month. The rest of the month it is stopped, on purpose | ${people[1]} |
| reports | A server: the numbers for our sales people abroad. It stands near them | ${people[2]} |
| keep-until-audit | A snapshot: the books of last year. The auditors come in March | ${people[1]} |
| acme-invoices | A bucket | ${people[1]} |
| acme-pictures | A bucket | ${people[0]} |

The names of servers and snapshots are their tags \`Name\`.
In which regions all this is, nobody has written down. Timur knew it.
FILE
cat >"$HOME_DIR/bill/prices.md" <<'FILE'
# Price list

Made up for this lab, with round numbers. Everything is for one month, in dollars. The same in every region.

| What | Price |
|---|---|
| Server t3.micro, running | 10 |
| Server t3.small, running | 20 |
| Server t3.medium, running | 40 |
| Server m5.large, running | 80 |
| Server of any type, stopped | 0, but its disks still cost |
| Disk (EBS volume) | 1 for every 10 GB, no matter whether anybody uses it |
| Snapshot | 1 for every 20 GB of the disk that it was made of |
| Elastic IP | 5, no matter whether it is attached |
| Bucket | don't count it here: these two cost only cents |

Each thing counts for itself: a server is one thing, and each of its disks is another one.
FILE
cat >"$HOME_DIR/bill/answer.txt" <<'FILE'
# Your answers. Write each one behind its colon. Nothing else belongs in this file: your list can go into another one.
# Add up BEFORE you stop or delete anything. What counts is how everything was at the start.

# The ID of the unused thing that costs most (i-..., vol-..., eipalloc-... or snap-...)
most expensive:

# What all unused things cost together in one month, in dollars
sum:
FILE
chown -R learner:learner "$HOME_DIR"/{.aws,bill,inventory.md}
chmod 755 "$HOME_DIR/bill"
chmod 644 "$HOME_DIR/inventory.md" "$HOME_DIR"/bill/*
echo "Lab ready: the bill has doubled, and nobody knows why."
