#!/usr/bin/env bash
# ask <account> read|write <bucket>/<file>: asks Cloud Storage as this service account of the project, or as "stranger", who has no token.
# On the real Google Cloud: gcloud storage cat gs://<bucket>/<file> --impersonate-service-account=<account>
set -euo pipefail
cloud=http://localhost:4588
project=$(cat "$(dirname "$0")/project")
if [ $# -ne 3 ] || [[ ! $1 =~ ^[a-z][a-z0-9-]*$ || ! $2 =~ ^(read|write)$ || ! $3 =~ ^[a-z0-9.-]+/[A-Za-z0-9._-]+$ ]]; then
  echo "usage: ask <account or stranger> read|write <bucket>/<file>" >&2
  exit 2
fi
body=$(mktemp)
trap 'rm -f "$body"' EXIT
header=""
if [ "$1" != stranger ]; then
  # A token: a password for one hour. The real Google gives one only to somebody who may act for this account. This emulator gives it to everybody.
  status=$(curl -q -s -m 10 --noproxy '*' -o "$body" -w '%{http_code}' -X POST -H 'content-type: application/json' \
    --data '{"scope":["https://www.googleapis.com/auth/cloud-platform"]}' \
    "$cloud/v1/projects/-/serviceAccounts/$1@$project.iam.gserviceaccount.com:generateAccessToken") || true
  case "$status" in
    200) ;;
    # No such account: 404 here. The real Google says 403, and doesn't tell which of the two it is.
    403 | 404) echo "there is no account $1 in this project, or you may not act for it"; exit 1 ;;
    *) echo "no token for $1: the answer is $status"; exit 1 ;;
  esac
  # Through stdin: everybody on this machine can read a command line.
  header="header = \"Authorization: Bearer $(jq -r .accessToken "$body")\""
fi
if [ "$2" = read ]; then
  request=("$cloud/storage/v1/b/${3%/*}/o/${3#*/}?alt=media")
else
  request=(-X POST -H 'content-type: text/plain' --data "written by $1" "$cloud/upload/storage/v1/b/${3%/*}/o?uploadType=media&name=${3#*/}")
fi
status=$(curl -q -s -m 10 --noproxy '*' -K - -o "$body" -w '%{http_code}' "${request[@]}" <<<"$header") || true
case "$status" in
  200) if [ "$2" = read ]; then cat "$body"; else echo "written"; fi ;;
  401 | 403) echo "$status: refused" ;;
  404) echo "404: there is no such bucket or file" ;;
  *) echo "the answer is $status" ;;
esac
