#!/usr/bin/env bash
# devlab helpers for the `cloud` VM (Module 6, D81-D91), installed at /opt/devlab/lib/cloud.sh: Floci, an
# emulator of AWS, and floci-gcp, one of Google Cloud, both only inside this VM; the images they start;
# the AWS CLI and OpenTofu; and what checks need. vms/cloud-cloud-init.yaml runs devlab_cloud_provision
# once; all of it is part of `clean`, so no lab needs the internet. Lab setups call devlab_cloud_start.
# Every step returns on failure by itself, so the helpers are safe in `if` / `||`.
#
# Nothing here is a real account: the emulator's root has the key `test` with the secret `test`.

# The providers tofu.sh installs on this VM.
# shellcheck disable=SC2034 # tofu.sh reads it
DEVLAB_TOFU_PROVIDERS="aws google"
# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/tofu.sh"
# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/apps.sh"
# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/shop.sh"

# ---------------------------------------------------------------------------------------------
# Pins (2026-12-27; the emulators 2026-12-31). Bump by PR.

# Floci 2.8.0; never older than 2.7.0, 38 advisories are fixed in it or before (D81). Its image is signed; the bump PR
# checks that with a pinned cosign inside a VM:
#   cosign verify floci/floci@<digest> --certificate-oidc-issuer https://token.actions.githubusercontent.com \
#     --certificate-identity https://github.com/floci-io/floci/.github/workflows/release.yml@refs/tags/2.8.0
# floci-gcp's releases are not signed: its digest was trusted when it was first seen (2026-12-31).
# socat opens the machines' ports. "<tag> <index digest> <source>...": Docker Hub, then Google's mirror.
DEVLAB_CLOUD_IMAGES=(
  "floci/floci:2.8.0 sha256:092a38326ddcdee9f9c07bb1d192835951337ae7233e3c47c4e3939790a0bfea docker.io/floci/floci mirror.gcr.io/floci/floci"
  "floci/floci-gcp:0.17.0 sha256:db1fac9b53a9c0bb836aa80cd03a8ab9aa9c46af5a7333736f9e6a2876149c0e docker.io/floci/floci-gcp mirror.gcr.io/floci/floci-gcp"
  "alpine/socat:1.8.1.3 sha256:c20bdf9720e300a0bf4995b28f795e45ff76ad1ad154a659e8e5f4e8e91e9ef6 docker.io/alpine/socat mirror.gcr.io/alpine/socat"
)
# From docker.sh's list (D28). The two images that this VM builds on them add packages of Ubuntu and Alpine (apt, apk):
# those aren't pinned, the archives keep no old versions; they are signed, and come once, at the first boot.
DEVLAB_CLOUD_BASE_IMAGES=(alpine:3.25 eclipse-temurin:21-jre-noble postgres:17-alpine)

# AWS publishes a PGP signature and no checksum. The bump PR checks it inside a VM (2026-12-27: "Good
# signature" for both CPU types) with the key FB5D B77F D5C1 18B8 0511 ADA8 A631 0ACC 4672 475C, which ends
# on 2027-07-01: gpg --verify awscli-exe-linux-<cpu>-<version>.zip.sig awscli-exe-linux-<cpu>-<version>.zip
DEVLAB_AWSCLI_VERSION=2.44.8
DEVLAB_AWSCLI_SHA256_amd64=26bcf80dd4a42ea441b4d0e6a993bc517814e4aa2af56d9b943996148cbeae32
DEVLAB_AWSCLI_SHA256_arm64=6310548fa94e90bfa2a789495d841076a5997ae484ede67dca89c7e649a8e348

# ---------------------------------------------------------------------------------------------
# Settings

DEVLAB_CLOUD_DIR=/usr/local/share/devlab/cloud
# localhost, not 127.0.0.1: `aws s3control` puts the account's number in front of the name.
DEVLAB_CLOUD_URL=http://localhost:4566
DEVLAB_GCP_URL=http://localhost:4588
DEVLAB_CLOUD_REGION=us-east-1
DEVLAB_CLOUD_ACCOUNT=000000000000
# The AMI id of the labs, and the image behind it.
DEVLAB_CLOUD_AMI=ami-devlab
DEVLAB_CLOUD_AMI_IMAGE=devlab/ami:1
# The packet filter's helper; without one of ours Floci builds its own, from the internet.
DEVLAB_CLOUD_FILTER_IMAGE=devlab/floci-helper:1
# What 6.7 runs on Cloud Run: go-hello and nothing else.
DEVLAB_CLOUD_HELLO_IMAGE=devlab/hello:1

# The emulators have fixed addresses; what they start gets one of the upper half, so that it never takes theirs.
# 10.250.x as in D59: Windows' Default Switch, the VMs' way to the host, takes its addresses from 172.16-31 and 192.168.
DEVLAB_CLOUD_NET=devlab-cloud
DEVLAB_CLOUD_SUBNET=10.250.60.0/24
DEVLAB_CLOUD_RANGE=10.250.60.128/25
DEVLAB_CLOUD_IP=10.250.60.2
DEVLAB_GCP_IP=10.250.60.3

# The resolver of this VM (D91), an address of the loopback that nothing else uses.
DEVLAB_CLOUD_DNS=127.0.0.55
# pkg.dev has Google's images, also those of its examples for Cloud Run. Not gcr.io: mirror.gcr.io is our own second source.
DEVLAB_CLOUD_DOMAINS=(localhost.floci.io googleapis.com amazonaws.com pkg.dev)

# What the provider `google` reads from the environment: its addresses, and the one where it looks for a machine's own keys when
# the code names none (169.254.169.254, which no resolver can close). Port 1 refuses at once.
DEVLAB_GCP_SETTINGS=(
  "GOOGLE_STORAGE_CUSTOM_ENDPOINT=$DEVLAB_GCP_URL/storage/v1/"
  "GOOGLE_IAM_BETA_CUSTOM_ENDPOINT=$DEVLAB_GCP_URL/v1/"
  "GOOGLE_COMPUTE_CUSTOM_ENDPOINT=$DEVLAB_GCP_URL/compute/v1/"
  "GOOGLE_CLOUD_RUN_V2_CUSTOM_ENDPOINT=$DEVLAB_GCP_URL/v2/"
  "GOOGLE_RESOURCE_MANAGER_CUSTOM_ENDPOINT=$DEVLAB_GCP_URL/v1/"
  GCE_METADATA_HOST=127.0.0.1:1
)

# Every service of Floci 2.8.0 but IAM (with STS), S3, EC2, ELBv2, Auto Scaling and RDS is off (D91): the
# names of application.yml. devlab_cloud_services_ok finds one that a newer version adds.
DEVLAB_CLOUD_OFF="SSM SQS DYNAMODB SNS LAMBDA APIGATEWAY APIGATEWAYV2 MSK AMAZONMQ KINESIS_ANALYTICS ELASTICACHE \
MEMORYDB REDSHIFT RDS_DATA DSQL REDSHIFT_DATA REDSHIFT_SERVERLESS NEPTUNE EVENTBRIDGE EVENTBRIDGEV2 \
CLOUDMAP EMR WAFV2 SCHEDULER CLOUDWATCHLOGS CLOUDWATCHMETRICS PAYMENTCRYPTOGRAPHY SECRETSMANAGER \
KINESIS FIREHOSE KMS COGNITO STEPFUNCTIONS SWF CLOUDFORMATION ACM ATHENA GLUE SES OPENSEARCH ECS \
APPCONFIG APPCONFIGDATA ECR UI BEDROCK BEDROCK_RUNTIME EKS MWAA ELB CODEBUILD SAGEMAKER BATCH \
CODEDEPLOY CODEPIPELINE APPLICATIONAUTOSCALING ELASTICBEANSTALK BACKUP FIS ROUTE53 TRANSFER TEXTRACT \
COMPREHEND REKOGNITION TRANSLATE PRICING TRANSCRIBE CE CUR BCM_PRICING_CALCULATOR \
TIMESTREAM_INFLUXDB BCM_DATA_EXPORTS OAM CLOUDTRAIL LIGHTSAIL CLOUDCONTROL RESOURCEEXPLORER2 \
CLOUDFRONT APPSYNC S3VECTORS S3TABLES IOT IOTDATA CLOUDHSMV2 EFS EC2INSTANCECONNECT ORGANIZATIONS \
RUM NETWORKFIREWALL SERVICECATALOG GUARDDUTY EMRSERVERLESS EMRCONTAINERS SSOADMIN SSOOIDC MACIE2 \
KINESISVIDEO OBSERVABILITYADMIN ACCOUNT CONTROLCATALOG ACCESSANALYZER IDENTITYSTORE BUDGETS \
INSPECTOR2 SECURITYHUB DETECTIVE CONTROLTOWER ROUTE53RESOLVER CONNECT APPINTEGRATIONS DLM SIGNER \
XRAY COGNITOIDENTITY GLOBALACCELERATOR DATASYNC APS LAKEFORMATION RESOURCE_GROUPS TAGGING PIPES \
CONFIGSERVICE DOCDB BEDROCK_AGENT_CORE BEDROCK_AGENT_CORE_CONTROL SERVICEQUOTAS VERIFIEDPERMISSIONS \
RAM CODEGURUREVIEWER CODEARTIFACT QUICKSIGHT MARKETPLACE DMS PI AMPLIFY AMPLIFYBACKEND AMPLIFYGEN3 \
AMPLIFYUIBUILDER ROLESANYWHERE"
# What Floci's health page calls the six that stay on.
DEVLAB_CLOUD_ON="autoscaling ec2 elasticloadbalancing iam rds s3"
# The same for floci-gcp: on are Cloud Storage, IAM, IAM's credentials, Resource Manager and Cloud Run.
# Compute Engine has no switch in the documents and must answer: the provider asks it for the project whenever
# it makes a bucket. In its mock mode it starts no containers.
DEVLAB_GCP_ON="cloudrun compute gcs iam iamcredentials resourcemanager"
DEVLAB_GCP_OFF="BIGQUERY BIGTABLE BILLINGBUDGETS CLOUDBILLING CLOUDDNS CLOUDFUNCTIONS CLOUDSQL CLOUDTASKS DATASTORE EVENTARC FIREBASEAUTH FIRESTORE GKE KAFKA KMS LOGGING MONITORING PUBSUB SCHEDULER SECRETMANAGER SERVICEUSAGE STS SERVICENETWORKING CLOUDFTP ARTIFACTREGISTRY"

# ---------------------------------------------------------------------------------------------
# Install

# devlab_cloud_uptime: seconds since the boot; $SECONDS follows the clock, which jumps at the first boot.
devlab_cloud_uptime() { cut -d. -f1 /proc/uptime; }

# devlab_cloud_step <what> <command...>: runs it and says how long it took and how much came in.
devlab_cloud_step() {
  local what=$1 start dev before now
  start=$(devlab_cloud_uptime)
  shift
  dev=$(devlab_default_dev)
  before=$(cat "/sys/class/net/$dev/statistics/rx_bytes" 2>/dev/null || echo 0)
  if ! "$@"; then
    echo "devlab: $what: failed after $(($(devlab_cloud_uptime) - start)) s" >&2
    return 1
  fi
  now=$(cat "/sys/class/net/$dev/statistics/rx_bytes" 2>/dev/null || echo 0)
  echo "devlab: $what: $(($(devlab_cloud_uptime) - start)) s, $(((now - before) / 1000000)) MB"
}

# devlab_cloud_packages: the resolver (only the program: Ubuntu's service `dnsmasq` would want port 53 of
# every address), the codes of a second factor (6.1), and psql (6.4).
devlab_cloud_packages() {
  devlab_apt_install --no-upgrade dnsmasq-base oathtool postgresql-client
}

devlab_cloud_awscli_ok() {
  [[ "$(env -i PATH=/usr/bin:/bin HOME=/nonexistent /usr/local/bin/aws --version 2>/dev/null)" == \
    "aws-cli/$DEVLAB_AWSCLI_VERSION "* ]]
}

# devlab_cloud_past_names <name>: a curl setting with the name's real addresses, asked at the network's resolver and
# not at this VM's, which says 127.0.0.1 (D91). Nothing when that doesn't answer.
devlab_cloud_past_names() {
  local server list
  server=$(resolvectl dns "$(devlab_default_dev)" 2>/dev/null | sed 's/^[^:]*: *//' | cut -d' ' -f1)
  [ -n "$server" ] || return 0
  list=$(dig +short +time=5 +tries=2 "@$server" "$1" A 2>/dev/null | grep -E '^[0-9.]+$' | paste -sd,) || true
  [ -z "$list" ] || echo "resolve = \"$1:443:$list\""
}

# devlab_cloud_awscli: the AWS CLI at the pinned version, in /usr/local/aws-cli and /usr/local/bin. It is the only
# download of this VM whose name the VM's resolver keeps to itself, so only this one goes past it.
devlab_cloud_awscli() {
  (
    devlab_cloud_awscli_ok && exit 0
    cpu=$(devlab_sectools_by_arch x86_64 aarch64) || exit 1
    sha=$(devlab_sectools_by_arch "$DEVLAB_AWSCLI_SHA256_amd64" "$DEVLAB_AWSCLI_SHA256_arm64") || exit 1
    dir=$(mktemp -d) || exit 1
    trap 'rm -rf "${dir:?}"' EXIT
    trap 'exit 1' INT TERM HUP
    devlab_cloud_past_names awscli.amazonaws.com >"$dir/.curlrc" || exit 1
    # curl reads the file .curlrc in $CURL_HOME.
    CURL_HOME=$dir devlab_sectools_fetch "https://awscli.amazonaws.com/awscli-exe-linux-$cpu-$DEVLAB_AWSCLI_VERSION.zip" \
      "$sha" "$dir/awscli.zip" || exit 1
    unzip -q -d "$dir" "$dir/awscli.zip" || exit 1
    # What is left of a broken one would stop the installer.
    rm -rf /usr/local/aws-cli /usr/local/bin/aws /usr/local/bin/aws_completer
    "$dir/aws/install" >/dev/null || exit 1
    devlab_cloud_awscli_ok
  )
}

# devlab_cloud_built <tag> <folder>: builds an image from the folder's Dockerfile, unless the tag already is one
# built from exactly these files.
devlab_cloud_built() {
  local tag=$1 dir=$2 sum attempt
  sum=$(devlab_tofu_folder_sha "$dir") || return 1
  [ "$(docker image inspect -f '{{index .Config.Labels "devlab.files"}}' "$tag" 2>/dev/null)" = "$sum" ] &&
    return 0
  # Ubuntu's and Alpine's servers fail now and then.
  for attempt in 1 2 3; do
    docker build -q --label "devlab.files=$sum" -t "$tag" "$dir" >/dev/null && return 0
    echo "devlab: building $tag failed (attempt $attempt of 3)" >&2
    [ "$attempt" = 3 ] || sleep $((attempt * 15))
  done
  return 1
}

# devlab_cloud_ami_files <dir>: what the machines' image is made of (D85).
devlab_cloud_ami_files() {
  local dir=$1
  install -d -m 755 "$dir" || return 1
  devlab_fetch_go_hello "$dir/go-hello" || return 1
  devlab_fetch_shop_jar "$dir/shop.jar" || return 1
  # Floci's own needs in a machine are sshd, curl and socat; without them it would run apt-get there. SIGKILL:
  # the emulator's first program ignores a polite end, and a stop would take 30 s.
  cat >"$dir/Dockerfile" <<'FILE' || return 1
FROM eclipse-temurin:21-jre-noble
RUN apt-get update -q && DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends \
      openssh-server openssh-client curl jq socat iproute2 ca-certificates && \
    rm -rf /var/lib/apt/lists/* /etc/ssh/ssh_host_* && install -d /run/sshd
COPY --chmod=755 go-hello /opt/go-hello
COPY --chmod=644 shop.jar /opt/shop.jar
COPY --chmod=755 s3get /usr/local/bin/s3get
COPY --chmod=755 boot /usr/local/sbin/boot
STOPSIGNAL SIGKILL
ENTRYPOINT ["/usr/local/sbin/boot"]
FILE
  cat >"$dir/boot" <<'FILE' || return 1
#!/bin/bash
# The first program of a machine. A real server's systemd starts services at every boot; here /etc/rc.local
# does it, if there is one. Then the emulator's own command.
if [ -x /etc/rc.local ]; then /etc/rc.local & fi
exec "$@"
FILE
  cat >"$dir/s3get" <<'FILE' || return 1
#!/bin/bash
# s3get <bucket>/<key>: prints a file of S3. It uses the role of this machine, and nothing else: the keys come
# from the metadata address, never from the environment.
set -euo pipefail
if [ $# -ne 1 ]; then echo "usage: s3get <bucket>/<key>" >&2; exit 2; fi
meta=http://169.254.169.254/latest
token=$(curl -fsS -m 5 -X PUT "$meta/api/token" -H 'x-aws-ec2-metadata-token-ttl-seconds: 300')
get() { curl -fs -m 5 -H @- "$meta/meta-data/iam/security-credentials/$1" <<<"x-aws-ec2-metadata-token: $token"; }
if ! role=$(get "") || [ -z "$role" ] || ! keys=$(get "$role"); then
  echo "s3get: this machine has no role" >&2
  exit 1
fi
body=$(mktemp)
trap 'rm -f "$body"' EXIT
# The keys go to curl through stdin: a command line can be read by everybody on the machine.
code=$(jq -r '"user = \"\(.AccessKeyId):\(.SecretAccessKey)\"\nheader = \"x-amz-security-token: \(.Token)\""' \
  <<<"$keys" | curl -s -m 20 -K - --aws-sigv4 "aws:amz:${AWS_REGION:-us-east-1}:s3" -o "$body" \
  -w '%{http_code}' "${AWS_ENDPOINT_URL:-http://localhost.floci.io:4566}/$1") || code=000
if [ "$code" != 200 ]; then echo "s3get: $1: the answer is $code" >&2; exit 1; fi
cat "$body"
FILE
}

# devlab_cloud_images: everything that runs in Docker. The two images of ours keep their tag when their files
# are the same, so a second run builds nothing.
devlab_cloud_images() {
  local entry ref digest list
  local -a sources
  for entry in "${DEVLAB_CLOUD_IMAGES[@]}"; do
    read -r ref digest list <<<"$entry"
    read -ra sources <<<"$list"
    devlab_docker_pull "$ref" "$digest" "${sources[@]}" || return 1
  done
  devlab_docker_pull_all "${DEVLAB_CLOUD_BASE_IMAGES[@]}" >/dev/null || return 1
  install -d -m 755 "$DEVLAB_CLOUD_DIR/filter" || return 1
  cat >"$DEVLAB_CLOUD_DIR/filter/Dockerfile" <<'FILE' || return 1
FROM alpine:3.25
RUN apk add --no-cache nftables iproute2 socat curl iptables
CMD ["sleep", "2147483647"]
FILE
  devlab_cloud_built "$DEVLAB_CLOUD_FILTER_IMAGE" "$DEVLAB_CLOUD_DIR/filter" || return 1
  devlab_cloud_ami_files "$DEVLAB_CLOUD_DIR/ami" || return 1
  devlab_cloud_built "$DEVLAB_CLOUD_AMI_IMAGE" "$DEVLAB_CLOUD_DIR/ami" || return 1
  install -d -m 755 "$DEVLAB_CLOUD_DIR/hello" || return 1
  install -m 755 "$DEVLAB_CLOUD_DIR/ami/go-hello" "$DEVLAB_CLOUD_DIR/hello/go-hello" || return 1
  printf 'FROM scratch\nCOPY go-hello /go-hello\nENTRYPOINT ["/go-hello"]\n' >"$DEVLAB_CLOUD_DIR/hello/Dockerfile" ||
    return 1
  devlab_cloud_built "$DEVLAB_CLOUD_HELLO_IMAGE" "$DEVLAB_CLOUD_DIR/hello" || return 1
  devlab_cloud_catalog
}

# devlab_cloud_catalog: the only images that the emulator knows (D85). Its own list would have some more, and for an
# image it doesn't know, a mistyped one, it starts the default image: from its own list, that is a download (D91).
# The image has this VM's CPU type; the catalog says x86_64 on both, because the labs' machine types (t3...) are such ones.
devlab_cloud_catalog() {
  cat >"$DEVLAB_CLOUD_DIR/images.yaml" <<YAML
defaultDockerImage: $DEVLAB_CLOUD_AMI_IMAGE
images:
  - imageId: $DEVLAB_CLOUD_AMI
    dockerImage: $DEVLAB_CLOUD_AMI_IMAGE
    name: devlab-ubuntu-24.04
    description: Ubuntu 24.04 with Java 21 and the demo apps (devlab)
    ownerId: "$DEVLAB_CLOUD_ACCOUNT"
    architecture: x86_64
    creationDate: "2026-12-27T00:00:00.000Z"
YAML
}

# devlab_cloud_environment: for every login of this VM, so that `aws` and `tofu` go to the emulators. No keys
# here, least of all the root's.
devlab_cloud_environment() {
  local file=/etc/environment entry
  for entry in "AWS_ENDPOINT_URL=$DEVLAB_CLOUD_URL" "AWS_REGION=$DEVLAB_CLOUD_REGION" \
    "AWS_DEFAULT_REGION=$DEVLAB_CLOUD_REGION" AWS_EC2_METADATA_DISABLED=true AWS_PAGER=cat \
    "${DEVLAB_GCP_SETTINGS[@]}"; do
    grep -qxF -- "$entry" "$file" 2>/dev/null && continue
    sed -i "/^${entry%%=*}=/d" "$file" || return 1
    # A last line without its newline would be joined with ours.
    if [ -s "$file" ] && [ -n "$(tail -c 1 "$file")" ]; then echo >>"$file" || return 1; fi
    echo "$entry" >>"$file" || return 1
  done
}

# devlab_cloud_complete: everything that needs a download is here.
devlab_cloud_complete() {
  local entry ref digest list sum
  devlab_cloud_awscli_ok || return 1
  [ "$(tofu version 2>/dev/null | head -n 1)" = "OpenTofu v$DEVLAB_TOFU_VERSION" ] || return 1
  for entry in $DEVLAB_TOFU_PROVIDERS; do devlab_tofu_provider_ok "$entry" || return 1; done
  list=$(printf '%s\n' "${DEVLAB_CLOUD_IMAGES[@]}" && devlab_docker_images "${DEVLAB_CLOUD_BASE_IMAGES[@]}") ||
    return 1
  while read -r ref digest _; do
    [ "$(docker image inspect -f '{{.Id}}' "$ref" 2>/dev/null)" = "$digest" ] || return 1
  done <<<"$list"
  for entry in "$DEVLAB_CLOUD_AMI_IMAGE $DEVLAB_CLOUD_DIR/ami" \
    "$DEVLAB_CLOUD_FILTER_IMAGE $DEVLAB_CLOUD_DIR/filter" "$DEVLAB_CLOUD_HELLO_IMAGE $DEVLAB_CLOUD_DIR/hello"; do
    # First alone: with no folder and no image, both would be empty, and equal.
    sum=$(devlab_tofu_folder_sha "${entry#* }") && [ -n "$sum" ] || return 1
    [ "$(docker image inspect -f '{{index .Config.Labels "devlab.files"}}' "${entry% *}" 2>/dev/null)" = "$sum" ] ||
      return 1
  done
  # One by one: `command -v` with several names is content with one of them.
  for entry in dnsmasq oathtool psql; do command -v "$entry" >/dev/null || return 1; done
  [ -s "$DEVLAB_CLOUD_DIR/images.yaml" ]
}

# devlab_cloud_repair: Docker runs, and what is missing is downloaded (a learner may have removed it). The names of the
# clouds stay closed meanwhile.
devlab_cloud_repair() {
  # After three restarts in a minute systemd refuses the next start.
  systemctl reset-failed docker.service docker.socket 2>/dev/null || true
  if ! systemctl start docker 2>/dev/null; then
    # Docker requires the wall, and somebody may have broken that.
    devlab_cloud_wall_set || return 1
    systemctl reset-failed docker.service docker.socket 2>/dev/null || true
    systemctl start docker || return 1
  fi
  devlab_cloud_complete && return 0
  echo "Something of this VM is missing; downloading it again..."
  devlab_cloud_packages && devlab_cloud_awscli && devlab_tofu_install && devlab_cloud_images || return 1
  devlab_cloud_complete
}

# devlab_cloud_provision: everything, once, from cloud-init. The names of the real clouds are blocked only
# after the downloads. At the end nothing runs.
devlab_cloud_provision() {
  devlab_cloud_step "Docker" devlab_docker_install || return 1
  devlab_cloud_step "Packages" devlab_cloud_packages || return 1
  devlab_cloud_step "The AWS CLI" devlab_cloud_awscli || return 1
  devlab_cloud_step "OpenTofu with its providers" devlab_tofu_install || return 1
  devlab_cloud_step "The images of the emulators and their machines" devlab_cloud_images || return 1
  docker builder prune -a -f >/dev/null 2>&1 || true
  devlab_cloud_environment || return 1
  devlab_cloud_wall || return 1
  devlab_cloud_order || return 1
  devlab_cloud_names || return 1
  devlab_tofu_selftest || return 1
  devlab_cloud_step "The self-test" devlab_cloud_selftest || return 1
  devlab_cloud_reset || return 1
  echo "devlab: cloud ready"
}

# ---------------------------------------------------------------------------------------------
# Names and walls (D91)

# devlab_cloud_names: this VM's own resolver answers for the balancers' names and for everything of
# the real clouds with 127.0.0.1, so no request can reach them. address= alone would answer only questions
# for IPv4 and refuse the others, which then go out; local= keeps every type here. Other names go their usual way.
devlab_cloud_names() {
  local conf=/etc/systemd/resolved.conf.d/devlab-cloud.conf list
  systemctl is-enabled --quiet devlab-cloud-names.service 2>/dev/null && devlab_cloud_names_ok && return 0
  list=$(printf '%s/' "${DEVLAB_CLOUD_DOMAINS[@]}")
  install -d -m 755 "$DEVLAB_CLOUD_DIR" "${conf%/*}" || return 1
  cat >"$DEVLAB_CLOUD_DIR/dnsmasq.conf" <<CONF || return 1
# devlab (D91): the emulators' names, and the real clouds' names, are this VM.
port=53
listen-address=$DEVLAB_CLOUD_DNS
bind-interfaces
no-hosts
no-resolv
address=/${list}127.0.0.1
local=/$list
CONF
  cat >/etc/systemd/system/devlab-cloud-names.service <<UNIT || return 1
[Unit]
Description=devlab: the names of the clouds stay in this VM
After=network.target
Before=docker.service

[Service]
ExecStart=/usr/sbin/dnsmasq --keep-in-foreground --conf-file=$DEVLAB_CLOUD_DIR/dnsmasq.conf --pid-file
Restart=always
RestartSec=1

[Install]
WantedBy=multi-user.target
UNIT
  # "~": only the questions about these domains go there.
  printf '[Resolve]\nDNS=%s\nDomains=%s\n' "$DEVLAB_CLOUD_DNS" "${DEVLAB_CLOUD_DOMAINS[*]/#/\~}" >"$conf" || return 1
  systemctl daemon-reload || return 1
  systemctl enable --quiet devlab-cloud-names.service || return 1
  systemctl restart devlab-cloud-names.service systemd-resolved || return 1
  devlab_cloud_until 10 devlab_cloud_names_ok && return 0
  echo "devlab: the resolver of this VM doesn't answer for the names of the clouds" >&2
  return 1
}

# devlab_cloud_names_ok: IPv4 is 127.0.0.1 for each domain, and there is no IPv6 address (an empty answer, not
# a refusal). 127.0.0.53 is what the programs of this VM ask.
devlab_cloud_names_ok() {
  local domain name
  for domain in "${DEVLAB_CLOUD_DOMAINS[@]}"; do
    name=devlab-test.$domain
    [ "$(dig +short +time=2 +tries=1 @127.0.0.53 "$name" A 2>/dev/null)" = 127.0.0.1 ] || return 1
    dig +time=2 +tries=1 @127.0.0.53 "$name" AAAA 2>/dev/null | grep 'status: NOERROR' >/dev/null || return 1
    [ -z "$(dig +short +time=2 +tries=1 @127.0.0.53 "$name" AAAA 2>/dev/null)" ] || return 1
    # The resolver itself, not only the answer that systemd-resolved may still have.
    [ "$(dig +short +time=2 +tries=1 "@$DEVLAB_CLOUD_DNS" "$name" A 2>/dev/null)" = 127.0.0.1 ] || return 1
  done
}

# devlab_cloud_wall: a second wall (as D59): nothing outside this VM starts a connection to a container,
# whatever port an emulator opens. In DOCKER-USER, which Docker reads before its own rules and never empties;
# set at every boot, before Docker starts, and without it Docker doesn't start.
devlab_cloud_wall() { devlab_cloud_wall_set && devlab_cloud_wall_ok; }

devlab_cloud_wall_set() {
  cat >/usr/local/sbin/devlab-cloud-wall <<'SH' || return 1
#!/bin/sh
# devlab (D91): new connections to containers come from other containers or from this VM (those don't pass
# here), never from another network card. Safe to run again.
set -e
for t in iptables ip6tables; do
  if [ "$t" = ip6tables ] && ! { [ -e /proc/net/if_inet6 ] && ip6tables -w -S INPUT >/dev/null 2>&1; }; then
    continue
  fi
  $t -w -N DOCKER-USER 2>/dev/null || true
  $t -w -N DEVLAB-CLOUD 2>/dev/null || true
  $t -w -F DEVLAB-CLOUD
  $t -w -A DEVLAB-CLOUD -i docker0 -j RETURN
  $t -w -A DEVLAB-CLOUD -i br-+ -j RETURN
  $t -w -A DEVLAB-CLOUD -m conntrack --ctstate NEW -j DROP
  while $t -w -D DOCKER-USER -j DEVLAB-CLOUD 2>/dev/null; do :; done
  $t -w -I DOCKER-USER 1 -j DEVLAB-CLOUD
  # Docker's own jump, first again; at a boot Docker makes it later.
  if $t -w -D FORWARD -j DOCKER-USER 2>/dev/null; then $t -w -I FORWARD 1 -j DOCKER-USER; fi
done
SH
  chmod 755 /usr/local/sbin/devlab-cloud-wall || return 1
  cat >/etc/systemd/system/devlab-cloud-wall.service <<'UNIT' || return 1
[Unit]
Description=devlab: nothing outside this VM reaches a container
Before=docker.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/sbin/devlab-cloud-wall

[Install]
RequiredBy=docker.service
UNIT
  systemctl daemon-reload || return 1
  systemctl enable --quiet devlab-cloud-wall.service || return 1
  # Not `systemctl restart`: that would restart Docker too, which requires it.
  /usr/local/sbin/devlab-cloud-wall && systemctl start devlab-cloud-wall.service
}

# devlab_cloud_order: when Docker or this VM stops, Floci is killed first. With a polite end it stops its machines and
# writes down "stopped", and then doesn't start them at the next boot. When Docker ends everything at the same time,
# that still happens now and then (1 of about 13 restarts). Its data is on the disk after every change (`persistent`).
devlab_cloud_order() {
  cat >/etc/systemd/system/devlab-cloud-order.service <<'UNIT' || return 1
[Unit]
Description=devlab: the emulator of AWS ends before its machines
Requires=docker.service
After=docker.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/true
ExecStop=-/usr/bin/docker kill floci
TimeoutStopSec=30

[Install]
WantedBy=docker.service
UNIT
  systemctl daemon-reload || return 1
  systemctl enable --quiet devlab-cloud-order.service || return 1
  systemctl start devlab-cloud-order.service
}

devlab_cloud_order_ok() {
  systemctl is-enabled --quiet devlab-cloud-order.service 2>/dev/null &&
    systemctl is-active --quiet devlab-cloud-order.service
}

# devlab_gcp_back: when Docker starts, it brings floci-gcp back, but not the containers that floci-gcp has made for Cloud Run.
# So this starts them. The emulator goes on using such a container when it runs again before somebody visits the service; a
# visit that comes earlier makes it forget the container for good (503). Without such containers this does nothing.
devlab_gcp_back() {
  cat >/usr/local/sbin/devlab-gcp-back <<'SH' || return 1
#!/bin/sh
# devlab: the containers of Cloud Run that ended together with Docker or this VM.
docker ps -aq --filter 'name=^/?floci-gcp-cloudrun-' --filter status=exited | xargs -r docker start
SH
  chmod 755 /usr/local/sbin/devlab-gcp-back || return 1
  cat >/etc/systemd/system/devlab-gcp-back.service <<'UNIT' || return 1
[Unit]
Description=devlab: the containers of Cloud Run come back with Docker
Requires=docker.service
After=docker.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/sbin/devlab-gcp-back
TimeoutStartSec=60

[Install]
WantedBy=docker.service
UNIT
  systemctl daemon-reload || return 1
  systemctl enable --quiet devlab-gcp-back.service || return 1
  systemctl start devlab-gcp-back.service
}

devlab_gcp_back_ok() {
  systemctl is-enabled --quiet devlab-gcp-back.service 2>/dev/null &&
    systemctl is-active --quiet devlab-gcp-back.service
}

# devlab_cloud_wall_ok: exactly our rules, first in DOCKER-USER, and FORWARD goes there first, for IPv4 and, where the VM
# has it, IPv6; and the next boot sets them again.
devlab_cloud_wall_ok() {
  local t
  systemctl is-enabled --quiet devlab-cloud-wall.service 2>/dev/null || return 1
  for t in iptables ip6tables; do
    if [ "$t" = ip6tables ] && ! { [ -e /proc/net/if_inet6 ] && ip6tables -w -S INPUT >/dev/null 2>&1; }; then
      continue
    fi
    [ "$($t -w -S DEVLAB-CLOUD 2>/dev/null)" = "-N DEVLAB-CLOUD
-A DEVLAB-CLOUD -i docker0 -j RETURN
-A DEVLAB-CLOUD -i br-+ -j RETURN
-A DEVLAB-CLOUD -m conntrack --ctstate NEW -j DROP" ] || return 1
    [ "$($t -w -S DOCKER-USER 2>/dev/null | sed -n 2p)" = "-A DOCKER-USER -j DEVLAB-CLOUD" ] || return 1
    [ "$($t -w -S FORWARD 2>/dev/null | sed -n 2p)" = "-A FORWARD -j DOCKER-USER" ] || return 1
  done
}

# devlab_cloud_listen_ok: nothing but SSH listens outside the loopback, and Docker publishes nothing there, TCP or UDP. If
# not, it names what does, and takes both emulators and the containers it has named away: they aren't left running in reach of a network. For setups only,
# never in a check: a web server that the learner has started for a moment would cost the whole lab.
devlab_cloud_listen_ok() {
  local open published
  docker info >/dev/null 2>&1 || { echo "devlab: Docker doesn't answer, so nobody knows which ports it publishes." >&2; return 1; }
  # Two steps each, not one pipe: without `pipefail` a failing `ss` or `docker ps` would look like "nothing is open".
  open=$(ss -H -ltnp) && open=$(awk 'NF { a = $4; sub(/:[0-9]+$/, "", a); p = $4; sub(/.*:/, "", p)
    if (p != 22 && a !~ /^127\./ && a != "[::1]" && a !~ /^\[::ffff:127\./) print $4, $6 }' <<<"$open") || open="ss doesn't work"
  # "<name> <address>:<port>-><port>/<tcp or udp>, ..."; without "->" a port isn't published.
  published=$(docker ps --format '{{.Names}} {{.Ports}}') || { echo "devlab: Docker doesn't say which ports it publishes." >&2; return 1; }
  published=$(awk '{ n = $1; $1 = ""; k = split($0, e, ",")
    for (i = 1; i <= k; i++) { x = e[i]; gsub(/ /, "", x)
      if (x ~ /->/ && x !~ /^127\./ && x !~ /^\[::1\]:/) print n, x } }' <<<"$published") || return 1
  [ -z "$open$published" ] && return 0
  echo "devlab: these are open to the network outside this VM; stop them and start the lab again:" >&2
  printf '%s\n' "$open" "$published" | awk 'NF' >&2
  # What Docker publishes, too: it would stay open, and the next start would find it again.
  { echo floci; echo floci-gcp; awk 'NF { print $1 }' <<<"$published"; } | sort -u | xargs docker rm -f -v >/dev/null 2>&1 || true
  return 1
}

# ---------------------------------------------------------------------------------------------
# Start and reset

# devlab_cloud_until <seconds> <command...>: tries it until it works. `aws ... wait` looks only every 15 s.
devlab_cloud_until() {
  local end=$(($(devlab_cloud_uptime) + $1))
  shift
  while ! "$@" >/dev/null 2>&1; do
    [ "$(devlab_cloud_uptime)" -lt "$end" ] || return 1
    sleep 0.3
  done
}

# devlab_cloud_reset: no emulator, no machine, no database, no data; and the learner's keys of an older lab are
# gone (they belong to an account that no longer exists). So is what a check that was killed has left of the learner's code.
devlab_cloud_reset() {
  local _
  # A learner may have stopped it, and nothing below works without it.
  systemctl start docker || return 1
  # The emulators first: they start what is missing again.
  docker rm -f -v floci floci-gcp >/dev/null 2>&1 || true
  for _ in $(seq 30); do
    docker ps -aq | xargs -r docker rm -f -v >/dev/null 2>&1 || true
    [ -z "$(docker ps -aq)" ] && break
    sleep 1
  done
  [ -z "$(docker ps -aq)" ] || return 1
  docker volume prune -a -f >/dev/null || return 1
  docker network prune -f >/dev/null || return 1
  # Not a reason to stop: the next check that needs the place tries again.
  devlab_cloud_code_back || true
  rm -rf /home/learner/.aws /home/learner/.google /home/learner/.terraform.d "${DEVLAB_CLOUD_HOME:?}" "${DEVLAB_CLOUD_WORK:?}"
}

# devlab_cloud_network: the emulators' network; what is there with other settings is made again.
devlab_cloud_network() {
  local want="$DEVLAB_CLOUD_SUBNET $DEVLAB_CLOUD_RANGE"
  [ "$(docker network inspect -f '{{range .IPAM.Config}}{{.Subnet}} {{.IPRange}}{{end}}' "$DEVLAB_CLOUD_NET" \
    2>/dev/null)" = "$want" ] && return 0
  docker network rm "$DEVLAB_CLOUD_NET" >/dev/null 2>&1 || true
  docker network create --subnet "$DEVLAB_CLOUD_SUBNET" --ip-range "$DEVLAB_CLOUD_RANGE" "$DEVLAB_CLOUD_NET" >/dev/null
}

# devlab_cloud_settings <array> <prefix> <setting=value...>: adds "-e" options to the array; a setting that isn't
# one of the emulator's is a mistake.
devlab_cloud_settings() {
  local -n devlab_cloud_out=$1
  local prefix=$2 entry
  shift 2
  for entry in "$@"; do
    if [[ ! $entry =~ ^${prefix}[A-Z0-9_]+= ]]; then
      echo "devlab: not a setting of the emulator: $entry" >&2
      return 1
    fi
    devlab_cloud_out+=(-e "$entry")
  done
}

# devlab_cloud_start [setting=value...]: for setup scripts: an empty AWS with rights, S3's rules and signatures
# enforced (D86), and with these settings on top; ready when it returns. The packet filter is off. 6.2 and 6.3:
#   devlab_cloud_start FLOCI_NETWORK_SECURITY_GROUP_ENFORCEMENT_ENABLED=true
devlab_cloud_start() {
  local service
  local -a options=()
  devlab_cloud_repair || return 1
  devlab_cloud_reset || return 1
  devlab_cloud_environment || return 1
  devlab_cloud_catalog || return 1
  devlab_cloud_names || return 1
  devlab_cloud_wall_ok || devlab_cloud_wall || return 1
  devlab_cloud_order_ok || devlab_cloud_order || return 1
  devlab_cloud_network || return 1
  for service in $DEVLAB_CLOUD_OFF; do options+=(-e "FLOCI_SERVICES_${service}_ENABLED=false"); done
  devlab_cloud_settings options FLOCI_ \
    FLOCI_SERVICES_IAM_ENFORCEMENT_ENABLED=true \
    FLOCI_SERVICES_S3_ENFORCE_AUTH=true \
    FLOCI_AUTH_VALIDATE_SIGNATURES=true \
    FLOCI_NETWORK_SECURITY_GROUP_ENFORCEMENT_ENABLED=false \
    FLOCI_DOCKER_PUBLISHED_PORT_BIND_ADDRESS=127.0.0.1 \
    FLOCI_DNS_CONTAINER_FALLBACK_ENABLED=false \
    FLOCI_SERVICES_EC2_ALLOW_PRIVILEGED_INSTANCES=false \
    FLOCI_SERVICES_ECS_ALLOW_PRIVILEGED_CONTAINERS=false \
    FLOCI_SERVICES_ECS_ALLOW_UNSAFE_HOST_VOLUMES=false \
    FLOCI_SERVICES_CODEBUILD_ALLOW_PRIVILEGED_CONTAINERS=false \
    FLOCI_SERVICES_LAMBDA_HOT_RELOAD_ENABLED=false \
    FLOCI_REQUEST_LOG_ENABLED=false \
    FLOCI_STORAGE_MODE=persistent \
    FLOCI_STORAGE_PRUNE_VOLUMES_ON_DELETE=true \
    FLOCI_SERVICES_EC2_IMAGE_CATALOG_PATH=/etc/floci/devlab-images.yaml \
    FLOCI_SERVICES_EC2_CONTAINER_IPS_ROUTABLE=true \
    FLOCI_SERVICES_EC2_VOLUME_BLOCK_DEVICES=false \
    FLOCI_SERVICES_EC2_VPC_NETWORKS_ENABLED=false \
    FLOCI_SERVICES_EC2_SOCAT_IMAGE=alpine/socat:1.8.1.3 \
    "FLOCI_NETWORK_SECURITY_GROUP_ENFORCEMENT_HELPER_IMAGE=$DEVLAB_CLOUD_FILTER_IMAGE" \
    FLOCI_SERVICES_RDS_DEFAULT_POSTGRES_IMAGE=postgres:17-alpine \
    "$@" || return 1
  # The image itself starts Floci with allow-unsafe-network-exposure=true, and in a container it can't do without:
  # it would listen on the container's own loopback only. What keeps it inside this VM is the -p 127.0.0.1 here, the
  # bind address above, devlab_cloud_listen_ok, and the wall.
  # No VPC networks: Floci would make a Docker network of AWS's 172.31.0.0/16, and Docker would take its 172.31.0.1. If
  # Windows gives the Default Switch just that network, it is the host's own address, and nobody reaches the VM any more.
  # The machines keep their private addresses in AWS's answers and in the rules of security groups.
  # Published are the API and the port of the labs' balancer. No --hostname: Floci finds its own container by
  # its name, and with that the addresses it may open ports on.
  # --restart always: `unless-stopped` would keep it down after devlab_cloud_order's kill.
  docker run -d --pull=never --name floci --restart always \
    --network "$DEVLAB_CLOUD_NET" --ip "$DEVLAB_CLOUD_IP" \
    -p 127.0.0.1:4566:4566 -p 127.0.0.1:80:80 \
    -v /var/run/docker.sock:/var/run/docker.sock -v devlab-floci:/app/data \
    -v "$DEVLAB_CLOUD_DIR/images.yaml:/etc/floci/devlab-images.yaml:ro" \
    "${options[@]}" floci/floci:2.8.0 >/dev/null || return 1
  if ! devlab_cloud_until 90 devlab_cloud_services_ok; then
    echo "devlab: the emulator of AWS didn't start as expected; the end of its log:" >&2
    docker logs --tail 20 floci >&2
    return 1
  fi
  devlab_cloud_listen_ok
}

# devlab_cloud_services_ok: Floci answers, and exactly the services of the labs are on.
devlab_cloud_services_ok() { [ "$(devlab_cloud_running "$DEVLAB_CLOUD_URL")" = "$DEVLAB_CLOUD_ON" ]; }
devlab_gcp_services_ok() { [ "$(devlab_cloud_running "$DEVLAB_GCP_URL")" = "$DEVLAB_GCP_ON" ]; }

# devlab_cloud_running <address of an emulator>: the services that are on, in order.
devlab_cloud_running() {
  curl -q -fs -m 5 --noproxy '*' "$1/_floci/health" |
    jq -r '[.services | to_entries[] | select(.value == "running") | .key] | sort | join(" ")' || true
}

# devlab_gcp_start <project> [setting=value...]: an empty Google Cloud with this project, next to Floci or alone.
# deployer@<project> is its owner: the emulator's own admin setting is only about buckets.
devlab_gcp_start() {
  local project=$1 service
  local -a options=()
  shift
  if [[ ! $project =~ ^[a-z][a-z0-9-]{4,28}[a-z0-9]$ ]]; then
    echo "devlab: not a project's name: $project" >&2
    return 1
  fi
  devlab_cloud_repair || return 1
  devlab_cloud_names || return 1
  devlab_cloud_wall_ok || devlab_cloud_wall || return 1
  devlab_cloud_order_ok || devlab_cloud_order || return 1
  devlab_gcp_back_ok || devlab_gcp_back || return 1
  docker rm -f -v floci-gcp >/dev/null 2>&1 || true
  # What it started has names of its own; a machine of Floci is none of them.
  docker ps -aq --filter name=^/?floci-gcp- | xargs -r docker rm -f -v >/dev/null 2>&1
  docker volume rm -f devlab-floci-gcp >/dev/null 2>&1 || true
  devlab_cloud_network || return 1
  for service in $DEVLAB_GCP_OFF; do options+=(-e "FLOCI_GCP_SERVICES_${service}_ENABLED=false"); done
  devlab_cloud_settings options FLOCI_GCP_ \
    FLOCI_GCP_SERVICES_IAM_AUTHORIZATION_MODE=enforce \
    "FLOCI_GCP_SERVICES_IAM_BOOTSTRAP_ADMIN_MEMBER=serviceAccount:deployer@$project.iam.gserviceaccount.com" \
    "FLOCI_GCP_DEFAULT_PROJECT_ID=$project" \
    FLOCI_GCP_SERVICES_COMPUTE_MOCK=true \
    FLOCI_GCP_SERVICES_COMPUTE_ALLOW_PRIVILEGED_CONTAINERS=false \
    FLOCI_GCP_DNS_CONTAINER_FALLBACK_ENABLED=false \
    "FLOCI_GCP_SERVICES_DOCKER_NETWORK=$DEVLAB_CLOUD_NET" \
    FLOCI_GCP_STORAGE_MODE=persistent \
    "$@" || return 1
  docker run -d --pull=never --name floci-gcp --restart unless-stopped \
    --network "$DEVLAB_CLOUD_NET" --ip "$DEVLAB_GCP_IP" -p 127.0.0.1:4588:4588 \
    -v /var/run/docker.sock:/var/run/docker.sock -v devlab-floci-gcp:/app/data \
    "${options[@]}" floci/floci-gcp:0.17.0 >/dev/null || return 1
  if ! devlab_cloud_until 90 devlab_gcp_services_ok; then
    echo "devlab: the emulator of Google Cloud didn't start as expected; the end of its log:" >&2
    docker logs --tail 20 floci-gcp >&2
    return 1
  fi
  # Without a token: only buckets refuse a stranger (plan M13); the token of an account without rights is refused.
  if ! DEVLAB_GCP_TOKEN="" devlab_gcp_api POST "/v1/projects/$project/serviceAccounts" \
    '{"accountId":"deployer"}' >/dev/null ||
    ! DEVLAB_GCP_TOKEN="" devlab_gcp_api POST "/v1/projects/$project:setIamPolicy" \
      "{\"policy\":{\"bindings\":[{\"role\":\"roles/owner\",\"members\":[\"serviceAccount:deployer@$project.iam.gserviceaccount.com\"]}]}}" \
      >/dev/null; then
    echo "devlab: the project $project didn't get its owner" >&2
    return 1
  fi
  devlab_cloud_listen_ok
}

# ---------------------------------------------------------------------------------------------
# For setups and checks (D86, D90). Everything a check makes has a name that starts with devlab-check-, and
# machines, their disks and security groups the tag devlab-check, so devlab_cloud_check_back finds it, also after a kill.

# The home of `aws` in checks: empty, for root only. The command keeps the sessions of roles in its home, and with
# an old one a refusal would look like "allowed".
DEVLAB_CLOUD_HOME=/run/devlab-cloud-home

# What checks write down, for root only: it can hold a copy of a learner's seed. One fixed folder, so that the next check
# empties it after a kill (devlab_cloud_alone); a new name in it every time, so that what a killed check left running can't
# write into the files of the next one.
DEVLAB_CLOUD_WORK=/run/devlab-cloud-work

# devlab_cloud_temp <file|folder>: a new one in there; prints its name.
devlab_cloud_temp() {
  install -d -m 700 "$DEVLAB_CLOUD_WORK" || return 1
  if [ "$1" = folder ]; then mktemp -d -p "$DEVLAB_CLOUD_WORK"; else mktemp -p "$DEVLAB_CLOUD_WORK"; fi
}

# Why the last helper below failed, in words for the learner. Never the raw text of `aws`: it can hold keys.
DEVLAB_CLOUD_WHY=""

# devlab_cloud_aws <key id> <secret> <session token, or ""> <aws arguments...>: one call, in a clean environment and
# only to the emulator. The keys go through the environment: a command line can be read by everybody. `aws` reads a file
# for an argument with file:// or fileb://, here as root, so a value of the learner's could be the name of any file: such
# arguments are refused, unless the caller has written them itself and says so: DEVLAB_CLOUD_FILES=yes devlab_cloud_root ...
devlab_cloud_aws() {
  if [[ ${DEVLAB_CLOUD_FILES:-} != yes && "${*:4}" == *file://* || ${DEVLAB_CLOUD_FILES:-} != yes && "${*:4}" == *fileb://* ]]; then
    echo "devlab: an argument would make aws read a file; refused" >&2
    return 2
  fi
  (
    key=$1 secret=$2 token=$3
    shift 3
    while read -r name; do unset "$name"; done < <(compgen -e)
    export PATH=/usr/local/bin:/usr/bin:/bin LANG=C.UTF-8 HOME=$DEVLAB_CLOUD_HOME
    export AWS_CONFIG_FILE=/dev/null AWS_SHARED_CREDENTIALS_FILE=/dev/null AWS_EC2_METADATA_DISABLED=true
    export AWS_DEFAULT_REGION=$DEVLAB_CLOUD_REGION AWS_PAGER="" AWS_MAX_ATTEMPTS=2
    export AWS_ACCESS_KEY_ID=$key AWS_SECRET_ACCESS_KEY=$secret
    [ -z "$token" ] || export AWS_SESSION_TOKEN=$token
    install -d -m 700 "$HOME" || exit 1
    # Without the check's lock (9): a check that is killed must not hold it through what it has started.
    exec 9>&-
    exec timeout -k 5 60 aws --endpoint-url "$DEVLAB_CLOUD_URL" "$@"
  )
}

# devlab_cloud_alone: for the first lines of a check (it needs check.sh). Ends this one when another is still running (the
# page reloaded, a second window): both would clean up each other's users. The lock goes away with the process. Then it
# empties the folder of devlab_cloud_temp.
devlab_cloud_alone() {
  exec 9>/run/devlab-check.lock
  if flock -w 5 9; then
    rm -rf "${DEVLAB_CLOUD_WORK:?}"
    return
  fi
  check "no other check is running" 'false'
  info "Another check is still running, perhaps from another window. Wait until it has finished, then check again."
  finish
}

# The lines of a check in which something can stay unknown (it needs check.sh).
# devlab_cloud_line <message> <reason, or "" when all is well>: PASS, or FAIL and why. When the emulator has stopped answering in the
# middle of a check, a page is missing, too, or a server, and that looks like a mistake of the learner. So a reason counts only when the
# emulator answers now.
DEVLAB_CLOUD_ALIVE=devlab_cloud_services_ok
devlab_cloud_line() {
  local why=$2
  if [ -z "$why" ]; then
    check "$1" true
    return
  fi
  "$DEVLAB_CLOUD_ALIVE" 2>/dev/null || why=$DEVLAB_CLOUD_BROKEN
  check "$1" false
  info "$why"
}
# devlab_cloud_later <what>: a line that is left out. devlab_cloud_end, instead of `finish`, doesn't let the lab pass with one.
DEVLAB_CLOUD_UNTESTED=""
devlab_cloud_later() { DEVLAB_CLOUD_UNTESTED=yes; info "Not tested yet: $1"; }
devlab_cloud_end() {
  if [ -n "$DEVLAB_CLOUD_UNTESTED" ] && [ "$DEVLAB_FAILED" = 0 ]; then
    check "everything could be tested" false
    info "Something above wasn't tested. Check again in a moment. If it stays like this, click Reset."
  fi
  finish
}
# The reason when the emulator is to blame, and not the learner.
# shellcheck disable=SC2034 # the checks read it
DEVLAB_CLOUD_BROKEN="The test itself didn't work: the emulator doesn't answer as it should. Check again in a moment. If it stays like this, click Reset."

# devlab_cloud_plain [length]: only what a name, an address or an id has, on one line.
devlab_cloud_plain() { tr -cd 'A-Za-z0-9:/_+=,.;@%*"[] ()-' | cut -c 1-"${1:-300}"; }
# devlab_cloud_short: the same, and without tokens of floci-gcp and anything else that is as long as a key.
devlab_cloud_short() { sed -E 's#floci-gcp-[a-z]+-[A-Za-z0-9-]+#...#g; s#[A-Za-z0-9/+]{20,}#...#g' | devlab_cloud_plain; }

# Checks that run OpenTofu on code which the learner has written: never as root, and never in the learner's folder, but in a
# copy. A fixed place, so the next check finds what a killed one has left there.
DEVLAB_CLOUD_CODE=/var/cache/devlab/check-code

# devlab_cloud_code <file> <seconds> <array of limits> <array of settings> <command...>: runs it in the copy as `learner`, with
# nothing of root's environment, only the settings (NAME=value). What it says goes into <file> and <file>-error, that only
# root can read, 5 MB at most, as any file that it writes: they lie in the memory. That limit is set behind runuser, as in
# devlab_cloud_learner. Each run has a scope of systemd: for the limits (properties, for example MemoryMax=1500M), and as one name
# for all its processes, because nobody ends the provider of a tofu that was killed.
# With IPAddressDeny=any and some IPAddressAllow=... as limits the scope stops direct connections of tofu and its providers: a
# module from the internet, a wrong endpoint. It is no wall against code that wants out: `learner` may use docker and sudo, whose
# processes aren't in the scope, and the VM's resolver asks others.
# shellcheck disable=SC2016 # the $ belong to learner's bash
devlab_cloud_code() {
  local file=$1 seconds=$2 entry rc
  local -n devlab_cloud_limits=$3 devlab_cloud_values=$4
  local -a properties=()
  shift 4
  for entry in "${devlab_cloud_limits[@]}"; do properties+=(-p "$entry"); done
  (
    exec 9>&-
    exec systemd-run --quiet --scope --collect --unit="devlab-check-tofu-$(devlab_cloud_random 5)" "${properties[@]}" \
      timeout -k 5 "$seconds" runuser -u learner -- env -i HOME=/home/learner USER=learner LOGNAME=learner LANG=C.UTF-8 \
      PATH=/usr/local/bin:/usr/bin:/bin TF_CLI_CONFIG_FILE="$DEVLAB_TOFU_RC" TF_IN_AUTOMATION=1 "${devlab_cloud_values[@]}" \
      bash -o pipefail -c 'ulimit -f 5120 && cd "$0" && exec "$@"' "$DEVLAB_CLOUD_CODE/copy" "$@"
  ) </dev/null >"$file" 2>"$file-error"
  rc=$?
  devlab_cloud_code_stop
  return "$rc"
}
devlab_cloud_code_stop() { systemctl kill --signal=KILL 'devlab-check-tofu-*.scope' >/dev/null 2>&1 || true; }
# devlab_cloud_code_back: nothing runs, and the copy is gone.
devlab_cloud_code_back() {
  devlab_cloud_code_stop
  devlab_cloud_until 5 rm -rf "$DEVLAB_CLOUD_CODE"
}

# devlab_cloud_code_copy <folder in the learner's home> <file> <array of limits> <array of settings>: the copy, without the
# providers, 20 MB at most. The state in it is a copy, too, and the second file keeps it so: the state is the one in this folder,
# whatever place the code names. Of several such files the last one in the alphabet wins: after `init`, devlab_cloud_code_ours.
# shellcheck disable=SC2016 # the $ belong to learner's bash
devlab_cloud_code_copy() {
  install -d -m 755 "$DEVLAB_CLOUD_CODE" && install -d -o learner -g learner -m 700 "$DEVLAB_CLOUD_CODE/copy" || return 1
  devlab_cloud_code "$2" 15 "$3" "$4" bash -o pipefail -c 'tar -C "$HOME/$0" --exclude=./.terraform -cf - . | head -c 20M | tar -xf - &&
    printf "terraform {\n  backend \"local\" {}\n}\n" >zz_devlab_check_override.tf' "$1"
}
# devlab_cloud_code_ours <a copy of .terraform/terraform.tfstate>: the state is really the file in this folder.
devlab_cloud_code_ours() {
  timeout -k 5 20 jq -e '.backend | .type == "local" and (.config.path // "terraform.tfstate") == "terraform.tfstate"' "$1" >/dev/null 2>&1
}

# devlab_cloud_code_errors <file>: the titles of tofu's errors, on one line. Below them tofu shows lines of the code.
devlab_cloud_code_errors() {
  local text more=""
  text=$(sed -nE 's/^[^A-Za-z]*Error: //p' "$1" "$1-error" 2>/dev/null | sort -u | head -n 3 | paste -sd ';' - | devlab_cloud_short)
  if [[ $text == *"No value for required variable"* ]]; then
    more=". The check knows only what is in the folder: a default in the code or a file terraform.tfvars, but no -var and no TF_VAR_..."
  fi
  if [ -n "$text" ]; then echo "It says: $text$more"; else echo "It gave no answer in time."; fi
}
# devlab_cloud_code_changes <file>: what a plan wants to do.
devlab_cloud_code_changes() { sed -nE 's/^ *# (.*(will|must) be .*)/\1/p' "$1" | head -n 4 | paste -sd ';' - | sed 's/;/; /g' | devlab_cloud_short; }

# devlab_cloud_root <aws arguments...>: as the account's root, which may do everything.
devlab_cloud_root() { devlab_cloud_aws test test "" "$@"; }

# The keys of devlab_cloud_session, by a name of the check's own.
declare -A DEVLAB_CLOUD_KEYS=()

# devlab_cloud_session <name> <expected ARN> <key id> <secret> [session token]: keeps these keys for
# devlab_cloud_as, if they belong to exactly this user or role. 1: they are wrong or somebody else's; 2: the test
# itself didn't work. The key `test` is the root's: every line that used it would pass.
devlab_cloud_session() {
  local name=$1 want=$2 key=$3 secret=$4 token=${5:-} have error
  unset "DEVLAB_CLOUD_KEYS[$name]"
  if [ "$key" = test ]; then
    DEVLAB_CLOUD_WHY="the keys of $name are the root's"
    return 1
  fi
  if [[ ! $key =~ ^[A-Z0-9]{16,128}$ || ! $secret =~ ^[A-Za-z0-9/+=]{16,128}$ || ! $token =~ ^[A-Za-z0-9/+=._-]*$ ]]; then
    DEVLAB_CLOUD_WHY="the keys of $name don't look like keys"
    return 1
  fi
  error=$(devlab_cloud_temp file) || return 2
  if ! have=$(devlab_cloud_aws "$key" "$secret" "$token" sts get-caller-identity --query Arn --output text 2>"$error"); then
    if devlab_cloud_is_bad_key "$error"; then
      rm -f "$error"
      DEVLAB_CLOUD_WHY="AWS doesn't accept the keys of $name"
      return 1
    fi
    rm -f "$error"
    DEVLAB_CLOUD_WHY="the test itself didn't work: the emulator doesn't answer"
    return 2
  fi
  rm -f "$error"
  if [ "$have" != "$want" ]; then
    DEVLAB_CLOUD_WHY="the keys of $name belong to somebody else"
    [ "$have" != "arn:aws:iam::$DEVLAB_CLOUD_ACCOUNT:root" ] || DEVLAB_CLOUD_WHY="the keys of $name are the root's"
    return 1
  fi
  DEVLAB_CLOUD_KEYS[$name]="$key $secret $token"
}

# devlab_cloud_learner <command...>: runs it as `learner`, with a clean environment and for at most 10 seconds, and prints
# the first 4096 bytes of its output. For everything in the learner's home: a link there can lead to a file of root's, and
# `aws` starts what its settings name. Through a file and not through a pipe: a program left in the background would keep a
# pipe open, and the check would wait for it. The file has a limit, too (10 MB), and the locks (8 and 9) stay here. The limit is
# set by the program behind runuser, which would take away one that was set before (pam_limits). After the 10 seconds runuser needs
# about 2 more to kill a program that doesn't want to end; so `timeout` kills runuser itself only after 5.
# shellcheck disable=SC2016 # the $ belong to learner's bash
devlab_cloud_learner() {
  local out
  out=$(devlab_cloud_temp file) || return 1
  (
    cd / && exec 8>&- 9>&- &&
      exec timeout -k 5 10 runuser -u learner -- env -i PATH=/usr/local/bin:/usr/bin:/bin HOME=/home/learner \
        LANG=C.UTF-8 AWS_EC2_METADATA_DISABLED=true bash -c 'ulimit -f 10240 && exec "$@"' bash "$@" </dev/null >"$out" 2>/dev/null
  ) || true
  head -c 4096 "$out"
  rm -f "$out"
}

# devlab_cloud_profile <profile> <setting>: one value of the learner's ~/.aws, read as `learner`: such a file can name
# programs to run, and `aws` would run them as root. Empty when there is none.
devlab_cloud_profile() {
  [[ $1 =~ ^[A-Za-z0-9_-]+$ && $2 =~ ^[a-z_]+$ ]] || return 1
  devlab_cloud_learner aws configure get "$2" --profile "$1" | sed -n 1p || true
}

# devlab_cloud_login <profile> <expected ARN>: devlab_cloud_session with the keys of the learner's profile.
devlab_cloud_login() {
  local profile=$1 want=$2 key secret token
  unset "DEVLAB_CLOUD_KEYS[$profile]"
  if [ -n "$(devlab_cloud_profile "$profile" credential_process)" ]; then
    DEVLAB_CLOUD_WHY="the profile $profile gets its keys from a program (credential_process); write the keys into it with: aws configure --profile $profile"
    return 1
  fi
  key=$(devlab_cloud_profile "$profile" aws_access_key_id)
  secret=$(devlab_cloud_profile "$profile" aws_secret_access_key)
  token=$(devlab_cloud_profile "$profile" aws_session_token)
  if [ -z "$key" ] || [ -z "$secret" ]; then
    DEVLAB_CLOUD_WHY="there is no profile $profile with keys in ~/.aws; make it with: aws configure --profile $profile"
    return 1
  fi
  devlab_cloud_session "$profile" "$want" "$key" "$secret" "$token"
}

# devlab_cloud_as <name> <aws arguments...>: with the keys of a session or login from above; 2 without one, and says so.
devlab_cloud_as() {
  local key secret token name=$1
  shift
  if [ -z "${DEVLAB_CLOUD_KEYS[$name]:-}" ]; then
    echo "devlab: no checked keys for $name" >&2
    return 2
  fi
  read -r key secret token <<<"${DEVLAB_CLOUD_KEYS[$name]}"
  devlab_cloud_aws "$key" "$secret" "$token" "$@"
}

# devlab_cloud_error <file with the error text>: AWS's code for it, e.g. AccessDenied; empty without one.
devlab_cloud_error() { sed -nE 's/.*An error occurred \(([A-Za-z0-9.]+)\).*/\1/p' "$1" | head -n 1; }

# devlab_cloud_is_bad_key <file with the error text>: AWS doesn't take these keys at all.
devlab_cloud_is_bad_key() {
  case "$(devlab_cloud_error "$1")" in
    InvalidAccessKeyId | InvalidClientTokenId | SignatureDoesNotMatch | AuthFailure | ExpiredToken | ExpiredTokenException) return 0 ;;
    AccessDenied | AccessDeniedException | 403) return 0 ;;
    *) return 1 ;;
  esac
}

# devlab_cloud_refused <name> <aws arguments...>: 0 the right is missing, 1 allowed, 2 nobody knows: another error, or the
# keys don't work (any more), and then everything is refused.
devlab_cloud_refused() {
  local error code rc=2
  error=$(devlab_cloud_temp file) || return 2
  if devlab_cloud_as "$@" >/dev/null 2>"$error"; then
    rc=1
  else
    code=$(devlab_cloud_error "$error")
    case "$code" in
      AccessDenied | AccessDeniedException | UnauthorizedOperation) rc=0 ;;
      # The answer to a HEAD request has no text: a deleted key looks the same. So ask whether the key still works.
      403) if devlab_cloud_as "$1" sts get-caller-identity >/dev/null 2>&1; then rc=0; fi ;;
    esac
  fi
  rm -f "$error"
  return "$rc"
}

# devlab_cloud_http <curl arguments...>: the status of a request without any keys, a stranger's; 000 without an answer.
devlab_cloud_http() {
  curl -q -s -m 10 -o /dev/null --proto '=http' --noproxy '*' -w '%{http_code}' "$@" || true
}

# devlab_cloud_random <bytes>: as hex digits. (`tr </dev/urandom | head` fails under `pipefail`.)
devlab_cloud_random() { od -An -N"$1" -tx1 /dev/urandom | tr -d ' \n'; }

# devlab_cloud_enforced: the control of D86, before a check believes any "refused": at the same moment the root is let
# in, and a user without rights, a stranger and a right key with a wrong secret are refused. 1: the test itself doesn't
# work (or somebody has switched the emulator's rules off).
devlab_cloud_enforced() {
  local name rc=1
  name=devlab-check-$(devlab_cloud_random 5)
  devlab_cloud_enforced_with "$name" && rc=0
  unset "DEVLAB_CLOUD_KEYS[$name]" "DEVLAB_CLOUD_KEYS[$name-wrong]"
  devlab_cloud_back_user "$name" || true
  devlab_cloud_back_bucket "$name" || true
  [ "$rc" = 0 ] || DEVLAB_CLOUD_WHY="the test itself didn't work: the emulator doesn't refuse what it must refuse"
  return "$rc"
}

devlab_cloud_enforced_with() {
  local name=$1 key secret error
  devlab_cloud_root iam create-user --user-name "$name" >/dev/null 2>&1 || return 1
  read -r key secret < <(devlab_cloud_root iam create-access-key --user-name "$name" \
    --query 'AccessKey.[AccessKeyId,SecretAccessKey]' --output text 2>/dev/null)
  devlab_cloud_session "$name" "arn:aws:iam::$DEVLAB_CLOUD_ACCOUNT:user/$name" "$key" "$secret" || return 1
  # Another last letter; not a session, which would test it first.
  DEVLAB_CLOUD_KEYS[$name-wrong]="$key ${secret%?}$([ "${secret: -1}" = A ] && echo B || echo A) "
  devlab_cloud_root s3api create-bucket --bucket "$name" >/dev/null 2>&1 || return 1
  devlab_cloud_root s3api put-object --bucket "$name" --key test >/dev/null 2>&1 || return 1
  devlab_cloud_refused "$name" s3api get-object --bucket "$name" --key test /dev/null || return 1
  devlab_cloud_refused "$name" iam list-users || return 1
  error=$(devlab_cloud_as "$name-wrong" sts get-caller-identity 2>&1 >/dev/null) && return 1
  devlab_cloud_is_bad_key <(echo "$error") || return 1
  [ "$(devlab_cloud_http "$DEVLAB_CLOUD_URL/$name/test")" = 403 ] || return 1
  devlab_cloud_root s3api head-object --bucket "$name" --key test >/dev/null 2>&1
}

# devlab_cloud_from <instance id> <command> [seconds]: runs it inside a machine, in bash. Without the keys that Floci
# gives a machine that has no role: they are the root's. A failure alone proves no refusal: the machine may be gone, or
# the time over. Let the command print what it found, as devlab_cloud_port does. A check's lock (9) isn't handed on.
devlab_cloud_from() {
  [[ $1 =~ ^i-[0-9a-f]+$ ]] || return 1
  timeout -k 5 "${3:-30}" docker exec "floci-aws-ec2-$1" env -u AWS_ACCESS_KEY_ID -u AWS_SECRET_ACCESS_KEY \
    -u AWS_SESSION_TOKEN bash -c "$2" </dev/null 9>&-
}

# devlab_cloud_port <instance id> <address> <port>: does a connection from inside the machine open within 3 s? 0 open,
# 1 closed, 2 nobody knows (the machine isn't there, or couldn't try). "Closed" is also the answer without a route, so a
# line that wants it needs a way that is open, from the same place at the same moment.
devlab_cloud_port() {
  local answer
  [[ $2 =~ ^[0-9.]+$ && $3 =~ ^[0-9]+$ ]] || return 2
  # shellcheck disable=SC2016 # the machine's bash reads $?
  answer=$(devlab_cloud_from "$1" 'timeout 3 bash -c "exec 3<>/dev/tcp/'"$2/$3"'" 2>/dev/null
    case $? in 0) echo open ;; 1 | 124) echo closed ;; esac' 10 2>/dev/null) || true
  case "$answer" in
    open) return 0 ;;
    closed) return 1 ;;
    *) return 2 ;;
  esac
}

# devlab_cloud_ours <address>: is it in the network of the machines? Nothing is asked at another one: it could be outside.
devlab_cloud_ours() { [[ $1 =~ ^[0-9]+(\.[0-9]+){3}$ && $1 == "${DEVLAB_CLOUD_SUBNET%.*}."* ]]; }

# devlab_cloud_address <instance id>: where a machine answers. Its private address answers nowhere (D86).
devlab_cloud_address() {
  local address
  address=$(devlab_cloud_root ec2 describe-instances --instance-ids "$1" \
    --query 'Reservations[0].Instances[0].PublicIpAddress' --output text 2>/dev/null) || return 1
  devlab_cloud_ours "$address" && echo "$address"
}

# devlab_cloud_forget_targets <instance id> <file>: after this machine was taken away. Takes the entries of all machines that are gone out of the
# target groups. An Auto Scaling group does that only for its own ones, on the port of the target group. What somebody has made by hand stays, and
# it leads to the old address. A new machine often gets this address, and then it would get visitors although nobody has registered it.
# <file> is the answer of describe-instances from before. An entry can also be an address: then it stays only when it belongs to a machine that ran
# before and wasn't taken away, because a new one may have one of the old addresses already. 1: nobody knows whether they are all out.
devlab_cloud_forget_targets() {
  local groups group list targets="" machines gone target end
  end=$(($(devlab_cloud_uptime) + 60))
  groups=$(devlab_cloud_root elbv2 describe-target-groups --output json 2>/dev/null | jq -er '.TargetGroups | map(.TargetGroupArn) | join(" ")') || return 1
  for group in $groups; do
    [ "$(devlab_cloud_uptime)" -lt "$end" ] || return 1
    list=$(devlab_cloud_root elbv2 describe-target-health --target-group-arn "$group" --output json 2>/dev/null |
      jq -ec --arg group "$group" '.TargetHealthDescriptions | map(.Target | {group: $group, id: .Id, port: .Port})') || return 1
    targets+=$list
  done
  # Asked after the entries, so a new machine that has one is in this answer.
  # No machine at all is an answer, too: a group of one server has none until it starts the next. An empty text is none.
  machines=$(devlab_cloud_root ec2 describe-instances --output json 2>/dev/null) && [ -n "$machines" ] || return 1
  gone=$({ echo "$machines"; cat "$2"; echo "$targets"; } | jq -r -s --arg id "$1" '
    def alive: [.Reservations[].Instances[] | select(.State.Name | IN("pending", "running"))];
    (.[0] | alive | map(.InstanceId)) as $ids
    | (.[1] | alive | map(select(.InstanceId != $id) | .PublicIpAddress, .PrivateIpAddress)) as $addresses
    | .[2:][][] | select(if .id | startswith("i-") then .id == $id or (.id | IN($ids[]) | not)
        elif .id | startswith("arn:") then false else (.id | IN($addresses[]) | not) end)
    | "\(.group) Id=\(.id),Port=\(.port)"') || return 1
  while read -r group target; do
    [ -n "$group" ] || continue
    [ "$(devlab_cloud_uptime)" -lt "$end" ] || return 1
    devlab_cloud_root elbv2 deregister-targets --target-group-arn "$group" --targets "$target" </dev/null >/dev/null 2>&1 || return 1
  done <<<"$gone"
}

# devlab_cloud_machines_ok <number>: at least so many machines should run, and every one does, at the address that AWS
# names. After a restart of the VM this can take 20 s.
devlab_cloud_machines_ok() {
  local list id address real number=0
  list=$(devlab_cloud_root ec2 describe-instances --filters Name=instance-state-name,Values=running \
    --query 'Reservations[].Instances[].[InstanceId,PublicIpAddress]' --output text 2>/dev/null) || return 1
  while read -r id address; do
    [ -n "$id" ] || continue
    number=$((number + 1))
    [ "$(docker inspect -f '{{.State.Running}}' "floci-aws-ec2-$id" 2>/dev/null)" = true ] || return 1
    # With the filter on, the network belongs to the machine's helper.
    real=$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}} {{end}}' "floci-aws-sg-$id" 2>/dev/null) ||
      real=$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}} {{end}}' "floci-aws-ec2-$id" 2>/dev/null)
    # For one that was started without a public address AWS names none, and there is nothing to compare.
    [ "$address" = None ] || [[ " $real " == *" $address "* ]] || return 1
  done <<<"$list"
  [ "$number" -ge "$1" ]
}

# devlab_cloud_names_of <aws arguments with --query...>: a list of names, one per line; nothing for none.
devlab_cloud_names_of() {
  devlab_cloud_root "$@" --output text 2>/dev/null | tr '\t' '\n' | grep -vxE 'None|' || true
}

# devlab_cloud_back_user <name>: a user of the check, with all that hangs on it.
devlab_cloud_back_user() {
  local user=$1 item
  for item in $(devlab_cloud_names_of iam list-access-keys --user-name "$user" --query 'AccessKeyMetadata[].AccessKeyId'); do
    devlab_cloud_root iam delete-access-key --user-name "$user" --access-key-id "$item" >/dev/null 2>&1
  done
  for item in $(devlab_cloud_names_of iam list-mfa-devices --user-name "$user" --query 'MFADevices[].SerialNumber'); do
    devlab_cloud_root iam deactivate-mfa-device --user-name "$user" --serial-number "$item" >/dev/null 2>&1
    devlab_cloud_root iam delete-virtual-mfa-device --serial-number "$item" >/dev/null 2>&1
  done
  for item in $(devlab_cloud_names_of iam list-user-policies --user-name "$user" --query 'PolicyNames'); do
    devlab_cloud_root iam delete-user-policy --user-name "$user" --policy-name "$item" >/dev/null 2>&1
  done
  for item in $(devlab_cloud_names_of iam list-attached-user-policies --user-name "$user" --query 'AttachedPolicies[].PolicyArn'); do
    devlab_cloud_root iam detach-user-policy --user-name "$user" --policy-arn "$item" >/dev/null 2>&1
  done
  # AWS deletes no user that is in a group.
  for item in $(devlab_cloud_names_of iam list-groups-for-user --user-name "$user" --query 'Groups[].GroupName'); do
    devlab_cloud_root iam remove-user-from-group --user-name "$user" --group-name "$item" >/dev/null 2>&1
  done
  devlab_cloud_root iam delete-login-profile --user-name "$user" >/dev/null 2>&1
  devlab_cloud_root iam delete-user --user-name "$user" >/dev/null 2>&1
  return 0
}

devlab_cloud_back_role() {
  local role=$1 item
  for item in $(devlab_cloud_names_of iam list-role-policies --role-name "$role" --query 'PolicyNames'); do
    devlab_cloud_root iam delete-role-policy --role-name "$role" --policy-name "$item" >/dev/null 2>&1
  done
  for item in $(devlab_cloud_names_of iam list-attached-role-policies --role-name "$role" --query 'AttachedPolicies[].PolicyArn'); do
    devlab_cloud_root iam detach-role-policy --role-name "$role" --policy-arn "$item" >/dev/null 2>&1
  done
  devlab_cloud_root iam delete-role --role-name "$role" >/dev/null 2>&1
  return 0
}

# devlab_cloud_back_profile <name>: an instance profile; neither it nor its role can be deleted while the role is in it.
devlab_cloud_back_profile() {
  local item
  for item in $(devlab_cloud_names_of iam get-instance-profile --instance-profile-name "$1" --query 'InstanceProfile.Roles[].RoleName'); do
    devlab_cloud_root iam remove-role-from-instance-profile --instance-profile-name "$1" --role-name "$item" >/dev/null 2>&1
  done
  devlab_cloud_root iam delete-instance-profile --instance-profile-name "$1" >/dev/null 2>&1
  return 0
}

# devlab_cloud_back_bucket <name>: with every version of every file.
devlab_cloud_back_bucket() {
  local key version
  # The key last: it may have spaces.
  while read -r version key; do
    [ -n "$key" ] || continue
    devlab_cloud_root s3api delete-object --bucket "$1" --key "$key" --version-id "$version" >/dev/null 2>&1
  done < <(devlab_cloud_root s3api list-object-versions --bucket "$1" --output json 2>/dev/null |
    jq -r '((.Versions // []) + (.DeleteMarkers // []))[] | "\(.VersionId) \(.Key)"')
  devlab_cloud_root s3 rb --force "s3://$1" >/dev/null 2>&1
  return 0
}

# A machine's disk goes with it, unless its template says DeleteOnTermination: false. As long as the machine is just
# ending, it is refused.
devlab_cloud_back_volume() {
  local answer
  answer=$(devlab_cloud_root ec2 delete-volume --volume-id "$1" 2>&1) || [[ $answer == *InvalidVolume.NotFound* ]]
}

# devlab_cloud_check_left <iam|s3|ec2|rds>: what checks have made and is still there, "<sort> <name>" per line. 1 when a
# list doesn't come: that isn't an empty one.
devlab_cloud_check_left() {
  case "$1" in
    iam)
      devlab_cloud_left user iam list-users --query "Users[?starts_with(UserName, 'devlab-check-')].UserName" &&
        devlab_cloud_left profile iam list-instance-profiles \
          --query "InstanceProfiles[?starts_with(InstanceProfileName, 'devlab-check-')].InstanceProfileName" &&
        devlab_cloud_left mfa iam list-virtual-mfa-devices \
          --query "VirtualMFADevices[?contains(SerialNumber, ':mfa/devlab-check-')].SerialNumber" &&
        devlab_cloud_left role iam list-roles --query "Roles[?starts_with(RoleName, 'devlab-check-')].RoleName"
      ;;
    s3) devlab_cloud_left bucket s3api list-buckets --query "Buckets[?starts_with(Name, 'devlab-check-')].Name" ;;
    ec2)
      devlab_cloud_left machine ec2 describe-instances --filters Name=tag-key,Values=devlab-check \
        Name=instance-state-name,Values=pending,running,stopping,stopped --query 'Reservations[].Instances[].InstanceId' &&
        devlab_cloud_left group ec2 describe-security-groups --filters Name=tag-key,Values=devlab-check \
          --query 'SecurityGroups[].GroupId' &&
        devlab_cloud_left volume ec2 describe-volumes --filters Name=tag-key,Values=devlab-check \
          --query 'Volumes[].VolumeId'
      ;;
    rds)
      devlab_cloud_left database rds describe-db-instances \
        --query "DBInstances[?starts_with(DBInstanceIdentifier, 'devlab-check-')].DBInstanceIdentifier" &&
        devlab_cloud_left snapshot rds describe-db-snapshots \
          --query "DBSnapshots[?starts_with(DBSnapshotIdentifier, 'devlab-check-')].DBSnapshotIdentifier"
      ;;
    *) return 1 ;;
  esac
}

# devlab_cloud_left <sort> <aws arguments...>
devlab_cloud_left() {
  local sort=$1 list name
  shift
  list=$(devlab_cloud_root "$@" --output text 2>/dev/null) || return 1
  for name in $list; do
    [ "$name" = None ] || echo "$sort $name"
  done
}

# devlab_cloud_check_back [iam] [s3] [ec2] [rds]: takes back what this check or a killed one made; without a word, all
# of it. For a check's trap and its first lines. Only a check's own things, by name or tag. 1 when something is left.
devlab_cloud_check_back() {
  local kind sort name left rc=0
  # Machines before the roles they have.
  [ $# -gt 0 ] || set -- ec2 rds s3 iam
  for kind in "$@"; do
    left=$(devlab_cloud_check_left "$kind") || rc=1
    [ -n "$left" ] || continue
    while read -r sort name; do
      case "$sort" in
        user) devlab_cloud_back_user "$name" || true ;;
        profile) devlab_cloud_back_profile "$name" || true ;;
        # One that isn't switched on belongs to no user; the others went with theirs.
        mfa) devlab_cloud_root iam delete-virtual-mfa-device --serial-number "$name" >/dev/null 2>&1 || true ;;
        role) devlab_cloud_back_role "$name" || true ;;
        bucket) devlab_cloud_back_bucket "$name" || true ;;
        machine) devlab_cloud_root ec2 terminate-instances --instance-ids "$name" >/dev/null 2>&1 || true ;;
        # Refused as long as a machine that is just ending is in it.
        group) devlab_cloud_until 15 devlab_cloud_root ec2 delete-security-group --group-id "$name" || true ;;
        volume) devlab_cloud_until 15 devlab_cloud_back_volume "$name" || true ;;
        database)
          devlab_cloud_root rds modify-db-instance --db-instance-identifier "$name" --no-deletion-protection >/dev/null 2>&1 || true
          devlab_cloud_root rds delete-db-instance --db-instance-identifier "$name" --skip-final-snapshot >/dev/null 2>&1 || true
          ;;
        snapshot) devlab_cloud_root rds delete-db-snapshot --db-snapshot-identifier "$name" >/dev/null 2>&1 || true ;;
      esac
    done <<<"$left"
    devlab_cloud_until 20 devlab_cloud_nothing_left "$kind" || rc=1
  done
  return "$rc"
}

devlab_cloud_nothing_left() {
  local left
  left=$(devlab_cloud_check_left "$1") && [ -z "$left" ]
}

# ---------------------------------------------------------------------------------------------
# The shop window of 6.5 when it is finished, with a role and a bucket for its settings. 6.8 begins with it, and breaks it.

# devlab_cloud_with_network <text>: for a setup, after devlab_cloud_start. It builds all of it as a learner would: the user `builder` with his
# keys in ~/.aws, and the code in ~/shop-window, applied by `learner`, so the state is there, too. The servers get the text from
# s3://acme-settings/shop-window/settings.env when they start, and the page shows it. ~/.ssh has the key `acme` for them. It returns when
# two servers answer with the text. What the learner has at these places is deleted first.
devlab_cloud_with_network() {
  local text=$1 home=/home/learner dir office rc=0
  if [[ ! $text =~ ^[A-Za-z0-9._-]+$ ]]; then
    echo "devlab: not a text for the page: $text" >&2
    return 1
  fi
  # This VM's own address in the network of the servers: for them the office.
  office=$(ip -4 -o addr show to "$DEVLAB_CLOUD_SUBNET" | awk '{ sub("/.*", "", $4); print $4; exit }')
  if [[ ! $office =~ ^[0-9.]+$ ]]; then
    echo "devlab: this VM has no address in the servers' network" >&2
    return 1
  fi
  devlab_cloud_window_ssh || return 1
  # `rm` takes a link away and not what it leads to, so root writes only into new files.
  rm -rf "$home/.aws" "$home/shop-window" "$home/.ssh/config" "$home/.ssh/acme" || return 1
  dir=$(devlab_cloud_temp folder) || return 1
  devlab_cloud_window_keys "$dir" && devlab_cloud_window_code "$dir/code" "$office/32" &&
    install -d -o learner -g learner -m 700 "$home/.aws" "$home/.ssh" &&
    install -o learner -g learner -m 600 "$dir/credentials" "$home/.aws/credentials" &&
    install -o learner -g learner -m 600 "$dir/config" "$dir/acme" "$home/.ssh/" &&
    install -d -o learner -g learner -m 755 "$home/shop-window" &&
    install -o learner -g learner -m 644 "$dir"/code/* "$home/shop-window/" || rc=1
  rm -rf "${dir:?}"
  [ "$rc" = 0 ] || return 1
  devlab_cloud_window_tofu init -no-color -input=false >/dev/null || return 1
  devlab_cloud_window_tofu apply -no-color -input=false -auto-approve >/dev/null || return 1
  # After the bucket. Until the settings are there, the servers ask for them again and again.
  printf '# The settings of the shop window.\nTEXT=%s\n' "$text" |
    devlab_cloud_root s3 cp --quiet - s3://acme-settings/shop-window/settings.env || return 1
  devlab_cloud_until 120 devlab_cloud_window_shows "$text" && return 0
  echo "devlab: the shop window doesn't answer from two servers with its text" >&2
  return 1
}

# devlab_cloud_window_ssh: a ~/.ssh that is a link becomes a real folder, or root would write where it leads to, and give that folder away.
# `learner` does it himself, so nothing happens that he couldn't do. The keys that let him (and devlab's terminal) in come along.
# shellcheck disable=SC2016 # the $ belong to learner's bash
devlab_cloud_window_ssh() {
  [ -L /home/learner/.ssh ] || return 0
  timeout -k 2 10 runuser -u learner -- env -i PATH=/usr/bin:/bin HOME=/home/learner bash -c 'new=$(mktemp -d ~/.ssh-XXXXXX) || exit 1
    cp ~/.ssh/authorized_keys "$new/" 2>/dev/null
    rm ~/.ssh && mv -T "$new" ~/.ssh' </dev/null && [ ! -L /home/learner/.ssh ] && return 0
  echo "devlab: ~/.ssh is a link, and it can't be made a folder" >&2
  return 1
}

# devlab_cloud_window_shows <text>: twelve visitors in a row get the page with this text, from two servers.
devlab_cloud_window_shows() {
  local name answers
  name=$(devlab_cloud_root elbv2 describe-load-balancers --names front --query 'LoadBalancers[0].DNSName' --output text 2>/dev/null) || return 1
  [[ $name =~ ^[A-Za-z0-9.-]+$ ]] || return 1
  answers=$(for _ in {1..12}; do
    curl -q -s -m 2 --proto '=http' --noproxy '*' --resolve "$name:80:127.0.0.1" "http://$name/" || true
  done)
  [ "$(grep -cF "Hello from go-hello $1 on " <<<"$answers")" = 12 ] && [ "$(sort -u <<<"$answers" | wc -l)" = 2 ]
}

# devlab_cloud_window_tofu <tofu arguments>: in ~/shop-window, as `learner`, with a clean environment, without questions.
# shellcheck disable=SC2016 # the $ belong to learner's bash
devlab_cloud_window_tofu() {
  timeout -k 5 240 runuser -u learner -- env -i HOME=/home/learner USER=learner LOGNAME=learner LANG=C.UTF-8 \
    PATH=/usr/local/bin:/usr/bin:/bin TF_CLI_CONFIG_FILE="$DEVLAB_TOFU_RC" TF_IN_AUTOMATION=1 AWS_ENDPOINT_URL="$DEVLAB_CLOUD_URL" \
    AWS_REGION="$DEVLAB_CLOUD_REGION" AWS_DEFAULT_REGION="$DEVLAB_CLOUD_REGION" AWS_EC2_METADATA_DISABLED=true \
    bash -c 'umask 022 && cd ~/shop-window && exec tofu "$@"' bash "$@" </dev/null
}

# devlab_cloud_window_keys <folder>: the user `builder` and the key pair `acme`; the learner's files for both are in the folder then.
devlab_cloud_window_keys() {
  local dir=$1
  devlab_cloud_root iam create-user --user-name builder >/dev/null &&
    devlab_cloud_root iam put-user-policy --user-name builder --policy-name builder --policy-document \
      '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Action":["ec2:*","elasticloadbalancing:*","autoscaling:*","s3:*","iam:*"],"Resource":"*"}]}' ||
    return 1
  devlab_cloud_root iam create-access-key --user-name builder --output json |
    jq -er '.AccessKey | "[default]\naws_access_key_id = \(.AccessKeyId)\naws_secret_access_key = \(.SecretAccessKey)"' \
      >"$dir/credentials" || return 1
  ssh-keygen -q -t ed25519 -N '' -C acme -f "$dir/acme" </dev/null || return 1
  DEVLAB_CLOUD_FILES=yes devlab_cloud_root ec2 import-key-pair --key-name acme --public-key-material "fileb://$dir/acme.pub" \
    >/dev/null || return 1
  cat >"$dir/config" <<'FILE'
# Made by the lab. The servers of this lab are made new all the time and get used addresses again, so their host keys
# aren't compared here. At work, never switch that off.
Host 10.250.60.*
  User root
  IdentityFile ~/.ssh/acme
  StrictHostKeyChecking no
  UserKnownHostsFile /dev/null
  LogLevel ERROR
  ConnectTimeout 5
FILE
}

# devlab_cloud_window_code <folder> <the office's address, as a.b.c.d/32>: main.tf, network.tf, role.tf, servers.tf and start.sh.
# 6.5's solution is the pattern. Two things have to stay as they are: the rules of a group are blocks inside it (otherwise a plan says
# nothing about a rule made by hand), and the target group can be made new while the balancer still uses the old one.
devlab_cloud_window_code() {
  local dir=$1 office=$2
  install -d -m 700 "$dir" || return 1
  cat >"$dir/main.tf" <<'FILE' || return 1
# Acme's shop window: a load balancer, and behind it two servers in two zones. (Nodira)
#   network.tf   the network, and who may go where
#   role.tf      the bucket with the settings, and what the servers may read there
#   servers.tf   the load balancer and the servers
#   start.sh     what a new server does when it starts

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "6.75.0"
    }
  }
}

provider "aws" {
  region = "us-east-1"
}
FILE
  cat >"$dir/network.tf" <<'FILE' || return 1
locals {
  zones = { a = 1, b = 2 }

  # The address of our office. SSH to the servers is only for us.
  office = "@OFFICE@"
}

resource "aws_vpc" "main" {
  cidr_block = "10.20.0.0/16"
  tags       = { Name = "shop-window" }
}

resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id
}

resource "aws_subnet" "public" {
  for_each                = local.zones
  vpc_id                  = aws_vpc.main.id
  availability_zone       = "us-east-1${each.key}"
  cidr_block              = "10.20.${each.value}.0/24"
  map_public_ip_on_launch = true
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }
}

resource "aws_route_table_association" "public" {
  for_each       = aws_subnet.public
  subnet_id      = each.value.id
  route_table_id = aws_route_table.public.id
}

# The load balancer: everybody may come.
resource "aws_security_group" "front" {
  name   = "front"
  vpc_id = aws_vpc.main.id
  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# The servers: the page for the load balancer, SSH for the office, and nothing for anybody else.
resource "aws_security_group" "web" {
  name   = "web"
  vpc_id = aws_vpc.main.id
  ingress {
    from_port       = 8080
    to_port         = 8080
    protocol        = "tcp"
    security_groups = [aws_security_group.front.id]
  }
  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [local.office]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}
FILE
  sed -i "s#@OFFICE@#$office#" "$dir/network.tf" || return 1
  cat >"$dir/role.tf" <<'FILE' || return 1
# The settings of all of Acme's programs. The files in it come from the people in the office, not from this code.
resource "aws_s3_bucket" "settings" {
  bucket = "acme-settings"
}

resource "aws_s3_bucket_public_access_block" "settings" {
  bucket                  = aws_s3_bucket.settings.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# The role of the servers. They read their own settings with it, and nothing else.
resource "aws_iam_role" "web" {
  name = "shop-window"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "web" {
  name = "read-settings"
  role = aws_iam_role.web.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "s3:GetObject"
      Resource = "${aws_s3_bucket.settings.arn}/shop-window/settings.env"
    }]
  })
}

resource "aws_iam_instance_profile" "web" {
  name = "shop-window"
  role = aws_iam_role.web.name
}
FILE
  cat >"$dir/servers.tf" <<'FILE' || return 1
resource "aws_lb" "front" {
  name            = "front"
  security_groups = [aws_security_group.front.id]
  subnets         = [for subnet in aws_subnet.public : subnet.id]
}

resource "aws_lb_target_group" "web" {
  name_prefix          = "web-"
  vpc_id               = aws_vpc.main.id
  port                 = 8080
  protocol             = "HTTP"
  deregistration_delay = 5
  health_check {
    path                = "/health"
    interval            = 5
    timeout             = 2
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }
  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.front.arn
  port              = 80
  protocol          = "HTTP"
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.web.arn
  }
}

resource "aws_launch_template" "web" {
  name                   = "shop-window"
  image_id               = "ami-devlab"
  instance_type          = "t3.micro"
  key_name               = "acme"
  vpc_security_group_ids = [aws_security_group.web.id]
  user_data              = filebase64("${path.module}/start.sh")
  iam_instance_profile {
    name = aws_iam_instance_profile.web.name
  }
}

resource "aws_autoscaling_group" "web" {
  name                = "shop-window"
  min_size            = 2
  max_size            = 4
  desired_capacity    = 2
  vpc_zone_identifier = [for subnet in aws_subnet.public : subnet.id]
  target_group_arns   = [aws_lb_target_group.web.arn]
  health_check_type   = "ELB"
  launch_template {
    id      = aws_launch_template.web.id
    version = aws_launch_template.web.latest_version
  }
  instance_refresh {
    strategy = "Rolling"
  }
}

output "url" {
  value = "http://${aws_lb.front.dns_name}"
}
FILE
  cat >"$dir/start.sh" <<'FILE'
#!/usr/bin/env bash
# The user data of the servers: AWS runs this once, as root, when a new server starts. What it says goes into
# /var/log/cloud-init-output.log on the server.
set -euo pipefail

# The page: it gets its settings with the role of the server, and then it starts the app on port 8080.
# As long as there are no settings, it asks again every 5 seconds.
cat >/usr/local/bin/shop-window <<'PAGE'
#!/bin/bash
SETTINGS=acme-settings/shop-window/settings.env
until s3get "$SETTINGS" >/etc/shop-window.env; do sleep 5; done
APP_VERSION=$(sed -n 's/^TEXT=//p' /etc/shop-window.env) PORT=8080 exec /opt/go-hello
PAGE
chmod 755 /usr/local/bin/shop-window

# Now, and at every later start of the server. What the page says goes into /var/log/shop-window.log.
cat >/etc/rc.local <<'RC'
#!/bin/bash
/usr/local/bin/shop-window >>/var/log/shop-window.log 2>&1 &
RC
chmod 755 /etc/rc.local
/etc/rc.local
FILE
}

# ---------------------------------------------------------------------------------------------
# Self-test: at the end of the first boot, everything the labs build on. It leaves things behind;
# devlab_cloud_reset clears them.

# devlab_cloud_test <what> <command...>: says what failed.
devlab_cloud_test() {
  local what=$1
  shift
  "$@" && return 0
  echo "devlab: the self-test of this VM failed: $what" >&2
  return 1
}

devlab_cloud_selftest() {
  local dir rc=0
  dir=$(mktemp -d) || return 1
  { devlab_cloud_selftest_filter && devlab_cloud_selftest_aws "$dir" && devlab_cloud_selftest_gcp &&
    devlab_cloud_test "with everything running only SSH listens outside" devlab_cloud_listen_ok; } || rc=1
  rm -rf "${dir:?}"
  return "$rc"
}

# devlab_cloud_group <name> [port] [source, as an option of aws]...: a security group; prints its id.
devlab_cloud_group() {
  local id
  id=$(devlab_cloud_root ec2 create-security-group --group-name "$1" --description "$1" \
    --query GroupId --output text) || return 1
  shift
  while [ $# -ge 3 ]; do
    devlab_cloud_root ec2 authorize-security-group-ingress --group-id "$id" --protocol tcp --port "$1" "$2" "$3" \
      >/dev/null || return 1
    shift 3
  done
  echo "$id"
}

# devlab_cloud_machine <security group> [run-instances arguments...]: starts a machine; prints its id.
devlab_cloud_machine() {
  local group=$1
  shift
  devlab_cloud_root ec2 run-instances --image-id "$DEVLAB_CLOUD_AMI" --instance-type t3.micro \
    --security-group-ids "$group" "$@" --query 'Instances[0].InstanceId' --output text
}

# The packet filter (6.2, 6.3): SSH from `office` and not from `visitor`, at the same moment.
devlab_cloud_selftest_filter() {
  local office visitor web o v w address rc=0
  devlab_cloud_start FLOCI_NETWORK_SECURITY_GROUP_ENFORCEMENT_ENABLED=true || return 1
  office=$(devlab_cloud_group office) && visitor=$(devlab_cloud_group visitor) &&
    web=$(devlab_cloud_group web 22 --source-group "$office") || return 1
  # The visitor has a mistyped image: then the emulator must take ours, and not download one of its own (D91).
  o=$(devlab_cloud_machine "$office") && v=$(devlab_cloud_machine "$visitor" --image-id ami-0123456789abcdef0) &&
    w=$(devlab_cloud_machine "$web") || return 1
  devlab_cloud_test "machines start" devlab_cloud_until 60 devlab_cloud_address "$w" || return 1
  address=$(devlab_cloud_address "$w") || return 1
  devlab_cloud_test "SSH opens for a machine in the right group" \
    devlab_cloud_until 40 devlab_cloud_port "$o" "$address" 22 || return 1
  devlab_cloud_until 30 devlab_cloud_from "$v" true || return 1
  # First alone: two answers that don't come would be the same.
  docker image inspect "$DEVLAB_CLOUD_AMI_IMAGE" >/dev/null || return 1
  devlab_cloud_test "a machine with an unknown image gets ours" \
    test "$(docker inspect -f '{{.Image}}' "floci-aws-ec2-$v")" = "$(docker image inspect -f '{{.Id}}' "$DEVLAB_CLOUD_AMI_IMAGE")" ||
    return 1
  devlab_cloud_port "$v" "$address" 22 || rc=$?
  devlab_cloud_test "the packet filter closes SSH for the others" test "$rc" = 1 || return 1
  devlab_cloud_test "machines are where AWS says" devlab_cloud_machines_ok 3
}

# Rights, a machine with a role, a balancer by its name, a database. The filter is off.
devlab_cloud_selftest_aws() {
  local dir=$1 group id address subnets vpc target balancer name password
  devlab_cloud_start || return 1
  devlab_cloud_test "a service that is off is off" devlab_cloud_off || return 1
  devlab_cloud_test "rights are enforced" devlab_cloud_enforced || return 1
  for name in open closed; do
    devlab_cloud_root s3api create-bucket --bucket "devlab-check-$name" >/dev/null || return 1
    devlab_cloud_root s3 cp --quiet - "s3://devlab-check-$name/a" <<<"$name" || return 1
  done
  devlab_cloud_root iam create-role --role-name devlab-check-machine --assume-role-policy-document \
    '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"ec2.amazonaws.com"},"Action":"sts:AssumeRole"}]}' >/dev/null &&
    devlab_cloud_root iam put-role-policy --role-name devlab-check-machine --policy-name read --policy-document \
      '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Action":"s3:GetObject","Resource":"arn:aws:s3:::devlab-check-open/*"}]}' &&
    devlab_cloud_root iam create-instance-profile --instance-profile-name devlab-check-machine >/dev/null &&
    devlab_cloud_root iam add-role-to-instance-profile --instance-profile-name devlab-check-machine \
      --role-name devlab-check-machine || return 1
  cat >"$dir/user-data" <<'FILE' || return 1
#!/bin/bash
printf '#!/bin/bash\nPORT=8080 APP_VERSION=selftest /opt/go-hello >/var/log/app.log 2>&1 &\n' >/etc/rc.local
chmod 755 /etc/rc.local
/etc/rc.local
FILE
  group=$(devlab_cloud_group web 8080 --cidr 0.0.0.0/0) || return 1
  id=$(DEVLAB_CLOUD_FILES=yes devlab_cloud_machine "$group" --iam-instance-profile Name=devlab-check-machine \
    --user-data "file://$dir/user-data") || return 1
  devlab_cloud_until 60 devlab_cloud_address "$id" && address=$(devlab_cloud_address "$id") || return 1
  devlab_cloud_test "the app of a machine's user data answers" \
    devlab_cloud_until 60 curl -fs -m 2 "http://$address:8080/" || return 1
  devlab_cloud_test "a machine reads what its role may read" \
    test "$(devlab_cloud_from "$id" "s3get devlab-check-open/a")" = open || return 1
  devlab_cloud_test "a machine can't read more" \
    test "$(devlab_cloud_from "$id" "s3get devlab-check-closed/a" 2>&1)" = "s3get: devlab-check-closed/a: the answer is 403" ||
    return 1

  vpc=$(devlab_cloud_root ec2 describe-vpcs --query 'Vpcs[0].VpcId' --output text) || return 1
  read -ra subnets < <(devlab_cloud_root ec2 describe-subnets --query 'Subnets[0:2].SubnetId' --output text)
  target=$(devlab_cloud_root elbv2 create-target-group --name selftest --protocol HTTP --port 8080 --vpc-id "$vpc" \
    --health-check-interval-seconds 5 --health-check-timeout-seconds 2 --healthy-threshold-count 2 \
    --query 'TargetGroups[0].TargetGroupArn' --output text) || return 1
  devlab_cloud_root elbv2 register-targets --target-group-arn "$target" --targets "Id=$id" || return 1
  read -r balancer name < <(devlab_cloud_root elbv2 create-load-balancer --name selftest --subnets "${subnets[@]}" \
    --query 'LoadBalancers[0].[LoadBalancerArn,DNSName]' --output text)
  devlab_cloud_root elbv2 create-listener --load-balancer-arn "$balancer" --protocol HTTP --port 80 \
    --default-actions "Type=forward,TargetGroupArn=$target" >/dev/null || return 1
  devlab_cloud_test "a load balancer answers at its name" \
    devlab_cloud_until 60 curl -fs -m 2 "http://$name/" || return 1

  password=$(devlab_cloud_random 12)
  # In a file, not on the command line. The folder is for root only.
  SELFTEST_PASSWORD=$password jq -n '{DBInstanceIdentifier: "selftest", Engine: "postgres", EngineVersion: "17",
    DBInstanceClass: "db.t3.micro", AllocatedStorage: 20, DBName: "shop", MasterUsername: "shop",
    MasterUserPassword: env.SELFTEST_PASSWORD}' >"$dir/database" || return 1
  DEVLAB_CLOUD_FILES=yes devlab_cloud_root rds create-db-instance --cli-input-json "file://$dir/database" >/dev/null || return 1
  devlab_cloud_test "a database answers" devlab_cloud_until 90 devlab_cloud_sql selftest shop shop "$password" 'select 1'
}

# devlab_cloud_off: Lambda doesn't answer, not even the root.
devlab_cloud_off() { ! devlab_cloud_root lambda list-functions >/dev/null 2>&1; }

# devlab_cloud_sql <database instance> <database> <user> <password> <query>: one query, as psql -At prints it.
devlab_cloud_sql() {
  local host port
  read -r host port < <(devlab_cloud_root rds describe-db-instances --db-instance-identifier "$1" \
    --query 'DBInstances[0].Endpoint.[Address,Port]' --output text 2>/dev/null)
  [[ ${port:-} =~ ^[0-9]+$ ]] || return 1
  PGPASSWORD=$4 PGCONNECT_TIMEOUT=5 timeout -k 5 60 psql -X -h "$host" -p "$port" -U "$3" -d "$2" -v ON_ERROR_STOP=1 \
    -Atc "$5" </dev/null
}

# devlab_gcp_api <method> <path> [JSON]: a request to floci-gcp as deployer@<project>, whose token is in DEVLAB_GCP_TOKEN
# (empty: a stranger). The token goes through stdin, not through the command line.
devlab_gcp_api() {
  curl -q -fsS -m 30 --proto '=http' --noproxy '*' -K - -X "$1" -H 'content-type: application/json' \
    ${3:+--data "$3"} "$DEVLAB_GCP_URL$2" <<<"${DEVLAB_GCP_TOKEN:+header = \"Authorization: Bearer $DEVLAB_GCP_TOKEN\"}"
}

# devlab_gcp_token <project> <service account>: a token of it. floci-gcp gives one to everybody who asks (6.7 says so).
devlab_gcp_token() {
  DEVLAB_GCP_TOKEN="" devlab_gcp_api POST "/v1/projects/-/serviceAccounts/$2@$1.iam.gserviceaccount.com:generateAccessToken" \
    '{"scope":["https://www.googleapis.com/auth/cloud-platform"]}' | jq -er .accessToken
}

devlab_cloud_selftest_gcp() {
  local project=devlab-test DEVLAB_GCP_TOKEN="" url code
  devlab_gcp_start "$project" || return 1
  DEVLAB_GCP_TOKEN=$(devlab_gcp_token "$project" deployer) || return 1
  devlab_gcp_api POST "/storage/v1/b?project=$project" '{"name":"devlab-check-gcp"}' >/dev/null || return 1
  code=$(devlab_cloud_http "$DEVLAB_GCP_URL/storage/v1/b/devlab-check-gcp/o")
  devlab_cloud_test "a stranger can't look into a bucket of Google Cloud" test "$code" = 403 || return 1
  devlab_cloud_test "Cloud Run takes a service" devlab_gcp_api POST \
    "/v2/projects/$project/locations/europe-west1/services?serviceId=hello" \
    "{\"template\":{\"containers\":[{\"image\":\"$DEVLAB_CLOUD_HELLO_IMAGE\"}]}}" >/dev/null || return 1
  devlab_cloud_until 60 devlab_gcp_url "$project" hello && url=$(devlab_gcp_url "$project" hello) || return 1
  devlab_cloud_test "a Cloud Run service answers at its name" devlab_cloud_until 60 curl -fs -m 2 "$url/"
}

# devlab_gcp_url <project> <service>: the address of a Cloud Run service.
devlab_gcp_url() {
  devlab_gcp_api GET "/v2/projects/$1/locations/europe-west1/services/$2" 2>/dev/null | jq -er .uri
}
