#!/usr/bin/env bash
# Lab 8.6 (ci): acme/hello with a history that holds a token and the password of the user deployer
# (both real, both "removed" later) and a fake key in a test. All three are made here, new at every
# setup; none is written in this file. main is protected and needs the job test. The leaks as gitleaks
# reports them are kept for the check. Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/hello-repo.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/sectools.sh

STATE=/var/lib/devlab/8.6-leaked-secrets

devlab_ci_reset
devlab_sectools_ci
rm -rf "$STATE"
install -d -m 700 "$STATE"
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
repo=$dir/hello

# The account the pipeline pushes images with.
PASSWORD=$(openssl rand -hex 12)
devlab_gitea admin user create --username deployer --email deployer@ci.invalid \
  --password "$PASSWORD" --must-change-password=false >/dev/null
# gitleaks takes a text for a token only if it looks random enough and has none of its stop words in
# it; a few of 100 random ones don't.
random_enough() {
  if [[ "$1" =~ dead|feed|face|000000|aaaaaa ]]; then return 1; fi
  fold -w1 <<<"$1" | sort | uniq -c | awk '{ n[NR] = $1; sum += $1 }
    END { for (i in n) { p = n[i] / sum; e -= p * log(p) / log(2) } exit !(e > 3.6) }'
}
for number in $(seq 20); do
  TOKEN=$(devlab_gitea admin user generate-access-token --username deployer \
    --token-name "pipeline$number" --scopes write:package,read:user --raw)
  if random_enough "$TOKEN"; then break; fi
  curl -fsS -m 30 -X DELETE -K <(printf 'user = "deployer:%s"\n' "$PASSWORD") \
    "$DEVLAB_GITEA_URL/api/v1/users/deployer/tokens/pipeline$number"
done
FAKE=AKIA$(tr -dc 'A-Z2-7' </dev/urandom | head -c 16 || true)

# The history. Nothing is pushed before the end, so the pipeline runs once.
devlab_hello_files "$repo"
devlab_hello_publish "$repo" REGISTRY_TOKEN "$TOKEN"
team=$(devlab_gitea_api POST /orgs/acme/teams '{"name":"pipeline","permission":"write",
  "units":["repo.code","repo.packages"],"includes_all_repositories":true}' | jq -r .id)
devlab_gitea_api PUT "/teams/$team/members/deployer"

devlab_hello_workflow "$repo" image
sed -i -e 's/-u learner /-u deployer /' -e 's/^  pull_request:$/  pull_request:\n  workflow_dispatch:/' \
  "$repo/.github/workflows/ci.yml"
devlab_hello_commit "$repo" "A pipeline: test, build, push" Sam

install -d "$repo/scripts"
cat >"$repo/scripts/images.sh" <<FILE
#!/bin/sh
# Lists the images in our registry.
curl -s -u "deployer:$PASSWORD" "http://ci:3000/api/v1/packages/acme?type=container" | jq -r '.[].version'
FILE
chmod 755 "$repo/scripts/images.sh"
devlab_hello_commit "$repo" "A script that lists our images" Sam

cat >"$repo/.env" <<FILE
REGISTRY=ci:3000
REGISTRY_USER=deployer
REGISTRY_TOKEN=$TOKEN
FILE
devlab_hello_commit "$repo" "Push images from my laptop too" Nodira

cat >"$repo/mask.go" <<'FILE'
package main

import "regexp"

var cloudKey = regexp.MustCompile(`AKIA[A-Z2-7]{16}`)

// mask hides cloud keys in a line before it goes to the log.
func mask(line string) string {
	return cloudKey.ReplaceAllString(line, "***")
}
FILE
cat >"$repo/mask_test.go" <<FILE
package main

import "testing"

// Made up for this test. It has never opened anything.
const fakeKey = "$FAKE"

func TestMaskHidesCloudKeys(t *testing.T) {
	if got := mask("key " + fakeKey + " used"); got != "key *** used" {
		t.Fatalf("mask left something: %q", got)
	}
}
FILE
devlab_hello_commit "$repo" "Never write cloud keys to the log" Nodira

git -C "$repo" rm -q --cached .env
rm "$repo/.env"
echo .env >>"$repo/.gitignore"
devlab_hello_commit "$repo" "Oops, remove .env" Nodira

cat >"$repo/scripts/images.sh" <<'FILE'
#!/bin/sh
# Lists the images in our registry. The login comes from the environment: LOGIN=user:password
curl -s -u "$LOGIN" "http://ci:3000/api/v1/packages/acme?type=container" | jq -r '.[].version'
FILE
devlab_hello_commit "$repo" "No password in the script any more" Sam
printf "\nImages: scripts/images.sh lists them.\n" >>"$repo/README.md"
devlab_hello_commit "$repo" "Mention the script" Sam

# What the check expects, straight from the tool: exactly these three.
(cd "$repo" && gitleaks git --no-banner --log-level error --exit-code 0 --report-format json \
  --report-path "$STATE/report.json" .)
jq -r '.[] | [.Commit, .File, .RuleID, .Fingerprint] | @tsv' "$STATE/report.json" | sort >"$STATE/leaks"
if [ "$(cut -f2 "$STATE/leaks" | sort | paste -sd " " -)" != ".env mask_test.go scripts/images.sh" ]; then
  echo "gitleaks doesn't find the three planted leaks; please report this:" >&2
  cut -f2,3 "$STATE/leaks" >&2
  exit 1
fi
printf '%s' "$TOKEN" >"$STATE/token"
printf '%s' "$PASSWORD" >"$STATE/password"
rm "$STATE/report.json"

devlab_gitea_git "$repo" push -q "$DEVLAB_GITEA_URL/$DEVLAB_HELLO" main
sudo -iu learner git -C /home/learner/hello pull -q
echo "Waiting for the pipeline..."
if [ "$(devlab_hello_run "$(git -C "$repo" rev-parse HEAD)" 180 push)" != success ]; then
  echo "The first run of the pipeline failed." >&2
  exit 1
fi
devlab_gitea_api POST "/repos/$DEVLAB_HELLO/branch_protections" '{"rule_name":"main","enable_push":false,
  "enable_status_check":true,"status_check_contexts":["ci / test (pull_request)"]}' >/dev/null
echo "Lab ready: somewhere in the history of acme/hello there are secrets."
