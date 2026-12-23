#!/usr/bin/env bash
# devlab helpers for pipeline labs, installed at /opt/devlab/lib/hello-repo.sh: the repository
# acme/hello that the pipelines of Modules 5 and 8 build (D47), the learner's clone, and what checks need
# to push commits of their own and take them back (D48). Lab setups: devlab_ci_reset, devlab_hello_files,
# devlab_hello_publish. Every step returns on failure by itself. The settings below point the same code
# at another repository (D78); only the app itself (devlab_hello_files, _workflow, _environments) is
# always `hello`.

# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/gitea.sh"

# Settings. A lab with another repository changes them after `source`, before it calls anything: the
# functions read them when they run. (Sourcing this file again puts the defaults back.)
# The repository, always one of the organization acme. Everything that belongs to it has its name: the
# image ci:3000/<repository>, the Deployment and its container, the learner's clone in ~, the check's
# clone in $DEVLAB_CHECK_DIR and the folder for DEVLAB_CHECK_STATE, so none of these can be forgotten.
# Exported, because checks run some of these functions in shells of their own.
export DEVLAB_HELLO=acme/hello
# The message of its first commit.
DEVLAB_HELLO_FIRST_COMMIT="The greeting app"
# The namespaces whose Deployment goes back to what ran before the check's commits, and what of it goes
# back: `image`, or `template` for the whole description of its pods and which program owns its fields.
# That is for pipelines that apply manifests from the repository, where a commit of the check can change
# more than the image, also with `kubectl apply --server-side`. The app is the first container.
DEVLAB_HELLO_NAMESPACES=(staging production)
DEVLAB_HELLO_PUT_BACK=image
# How long the clean-up waits until the old version runs again, in seconds. 0: only a check whose next run waits for the
# pods itself.
DEVLAB_HELLO_BACK_WAIT=60

# devlab_hello_files <dir>: the app: a small web server without dependencies, its tests, and a
# Dockerfile for the binary `hello` that a pipeline builds first.
devlab_hello_files() {
  local dir=$1
  install -d "$dir" || return 1
  cat >"$dir/go.mod" <<'FILE' || return 1
module hello

go 1.26
FILE
  cat >"$dir/main.go" <<'FILE' || return 1
// hello is the greeting app of Acme Tea Co.
// GET / greets and names the version, GET /health tells whether the app is fine.
package main

import (
	"fmt"
	"log"
	"net/http"
	"os"
)

func greeting(version, host string) string {
	return fmt.Sprintf("Hello from hello %s on %s\n", version, host)
}

func newMux(version, host string) *http.ServeMux {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /{$}", func(w http.ResponseWriter, r *http.Request) {
		fmt.Fprint(w, greeting(version, host))
	})
	mux.HandleFunc("GET /health", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		fmt.Fprint(w, `{"status":"UP"}`)
	})
	return mux
}

// env is the environment variable name, or def when it isn't set.
func env(name, def string) string {
	if value := os.Getenv(name); value != "" {
		return value
	}
	return def
}

func main() {
	host, _ := os.Hostname()
	addr := ":" + env("PORT", "8080")
	log.Printf("hello listening on %s", addr)
	log.Fatal(http.ListenAndServe(addr, newMux(env("APP_VERSION", "dev"), host)))
}
FILE
  cat >"$dir/main_test.go" <<'FILE' || return 1
package main

import (
	"net/http/httptest"
	"strings"
	"testing"
)

func get(path string) *httptest.ResponseRecorder {
	answer := httptest.NewRecorder()
	newMux("1.2.3", "test-host").ServeHTTP(answer, httptest.NewRequest("GET", path, nil))
	return answer
}

func TestGreetingNamesVersionAndHost(t *testing.T) {
	body := get("/").Body.String()
	if !strings.Contains(body, "1.2.3") || !strings.Contains(body, "test-host") {
		t.Fatalf("GET / = %q, want the version and the host in it", body)
	}
}

// The load balancer takes the app out when this answer changes.
func TestHealthIsUp(t *testing.T) {
	if body := get("/health").Body.String(); body != `{"status":"UP"}` {
		t.Fatalf("GET /health = %q, want {\"status\":\"UP\"}", body)
	}
}
FILE
  cat >"$dir/Dockerfile" <<'FILE' || return 1
# Holds only the program: build it first with  CGO_ENABLED=0 go build -o hello .
FROM scratch
ARG VERSION=dev
ENV APP_VERSION=$VERSION
COPY hello /hello
USER 65534
EXPOSE 8080
ENTRYPOINT ["/hello"]
FILE
  printf 'hello\n' >"$dir/.gitignore" || return 1
  cat >"$dir/README.md" <<'FILE' || return 1
# hello

The greeting app of Acme Tea Co.

    go test ./...   # run the tests
    go run .        # start it on port 8080
FILE
}

# devlab_hello_workflow <dir> <test|image|broken>: the pipeline as it is at the end of 5.1 or 5.2, for
# labs that start there; or the one of the boss lab with its faults (5.7).
devlab_hello_workflow() {
  local file=$1/.github/workflows/ci.yml
  if [ "$2" = broken ]; then
    devlab_hello_workflow_broken "$1"
    return
  fi
  install -d "${file%/*}" || return 1
  cat >"$file" <<'FILE' || return 1
name: ci

on:
  pull_request:
  push:
    branches: [main]

jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
      - run: go vet ./...
      - run: go test ./...
      - run: go build -o hello .
FILE
  if [ "$2" = test ]; then return; fi
  cat >>"$file" <<'FILE'

  image:
    needs: test
    if: github.ref == 'refs/heads/main'
    runs-on: ubuntu-latest
    env:
      IMAGE: ci:3000/acme/hello:${{ github.sha }}
    steps:
      - uses: actions/checkout@v7
      - run: CGO_ENABLED=0 go build -o hello .
      - run: docker build --build-arg VERSION=${{ github.sha }} -t "$IMAGE" .
      - run: echo "$TOKEN" | docker login ci:3000 -u learner --password-stdin
        env:
          TOKEN: ${{ secrets.REGISTRY_TOKEN }}
      - run: docker push "$IMAGE"
FILE
}

devlab_hello_workflow_broken() {
  install -d "$1/.github/workflows" || return 1
  cat >"$1/.github/workflows/deploy.yml" <<'FILE'
name: deploy

on:
  push:
    branches: [master]

jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
      - run: go vet ./...
      # was red too often
      - run: go test ./... || true

  image:
    needs: test
    runs-on: ubuntu-latest
    env:
      IMAGE: ci:3000/acme/hello:${{ github.sha }}
    steps:
      - uses: actions/checkout@v7
      - run: CGO_ENABLED=0 go build -o hello .
      - run: docker build --build-arg VERSION=${{ github.sha }} -t "$IMAGE" .
      - run: echo "$TOKEN" | docker login ci:3000 -u learner --password-stdin
        env:
          TOKEN: ${{ secrets.REGISTRY_TOKEN }}
      - run: docker push "$IMAGE"

  production:
    needs: image
    runs-on: ubuntu-latest
    env:
      KUBECONFIG: ./kubeconfig
    steps:
      - run: install -m 600 /dev/null kubeconfig && echo "$LOGIN" > kubeconfig
        env:
          LOGIN: ${{ secrets.KUBECONFIG }}
      - run: kubectl -n production set image deployment/hello hello=ci:3000/acme/hello:latest
      - run: kubectl -n production rollout status deployment/hello --timeout=90s
FILE
}

# devlab_hello_publish <dir> [secret value]...: makes the folder the first commit of the repository on the
# server, with the learner as an owner, and gives the learner a clone in ~ whose push needs no password.
# The secrets are there before the first run. The organization may exist: it can have two repositories.
devlab_hello_publish() {
  local dir=$1
  shift
  devlab_gitea_api GET /orgs/acme >/dev/null 2>&1 ||
    devlab_gitea_api POST /orgs '{"username":"acme","visibility":"public"}' >/dev/null || return 1
  # Team 1 of a new organization is its owners.
  local team
  team=$(devlab_gitea_api GET /orgs/acme/teams | jq -r '.[0].id') || return 1
  devlab_gitea_api PUT "/teams/$team/members/learner" || return 1
  devlab_gitea_api POST /orgs/acme/repos "{\"name\":\"${DEVLAB_HELLO#*/}\",\"default_branch\":\"main\"}" \
    >/dev/null || return 1
  while [ $# -ge 2 ]; do
    devlab_hello_secret "$1" "$2" || return 1
    shift 2
  done
  git init -q -b main "$dir" || return 1
  devlab_hello_commit "$dir" "$DEVLAB_HELLO_FIRST_COMMIT" || return 1
  devlab_gitea_git "$dir" push -q "$DEVLAB_GITEA_URL/$DEVLAB_HELLO" main || return 1
  (umask 077 && printf 'http://learner:%s@ci:3000\n' "$DEVLAB_GITEA_LEARNER_PASSWORD" \
    >/home/learner/.git-credentials) || return 1
  chown learner:learner /home/learner/.git-credentials || return 1
  sudo -iu learner bash -s "$DEVLAB_HELLO" <<'LEARNER' || return 1
set -e
git config --global user.name Learner
git config --global user.email learner@ci.invalid
git config --global credential.helper store
git config --global init.defaultBranch main
git config --global pull.rebase false
git clone -q "http://ci:3000/$1" ~/"${1#*/}"
LEARNER
}

# devlab_hello_commit <dir> <message> [author]: commits everything in <dir>.
devlab_hello_commit() {
  local author=${3:-devlab}
  git -C "$1" add -A || return 1
  git -C "$1" -c "user.name=$author" -c "user.email=${author,,}@ci.invalid" commit -q -m "$2"
}

# devlab_hello_learner <METHOD> <path in the repository's API> <JSON or ""> [curl options...]: the
# API as the learner, for questions about what the learner may do. Prints errors too.
devlab_hello_learner() {
  local method=$1 path=$2 data=$3
  shift 3
  curl -s -m 30 -X "$method" -u "learner:$DEVLAB_GITEA_LEARNER_PASSWORD" \
    ${data:+-H 'Content-Type: application/json' --data-binary "$data"} "$@" \
    "$DEVLAB_GITEA_URL/api/v1/repos/$DEVLAB_HELLO$path"
}

# ---------------------------------------------------------------------------------------------
# Where the app runs

# devlab_hello_secret <name> <value>: a secret of the repository for its workflows.
devlab_hello_secret() {
  devlab_gitea_api PUT "/repos/$DEVLAB_HELLO/actions/secrets/$1" "$(jq -cn --arg v "$2" '{data: $v}')"
}

# devlab_hello_registry_token <name>: an access token of the learner that may write packages.
devlab_hello_registry_token() {
  devlab_gitea admin user generate-access-token --username learner --token-name "$1" \
    --scopes write:package --raw
}

# devlab_hello_environments <image> <namespace...>: the app in each namespace, as somebody once
# deployed it by hand, at http://<namespace>/ inside the VM; and the secret KUBECONFIG, a login that
# may only work in these namespaces.
devlab_hello_environments() {
  local image=$1 ns token
  shift
  for ns in "$@"; do
    grep -qE "[[:space:]]$ns\$" /etc/hosts || echo "127.0.0.1 $ns" >>/etc/hosts
    kubectl apply -f - >/dev/null <<YAML || return 1
apiVersion: v1
kind: Namespace
metadata:
  name: $ns
  # No privileged pods, no access to the node: the pipeline's login may create pods here.
  labels: { pod-security.kubernetes.io/enforce: baseline }
---
apiVersion: apps/v1
kind: Deployment
metadata: { name: hello, namespace: $ns }
spec:
  replicas: 2
  progressDeadlineSeconds: 60
  strategy: { rollingUpdate: { maxUnavailable: 0, maxSurge: 1 } }
  selector: { matchLabels: { app: hello } }
  template:
    metadata: { labels: { app: hello } }
    spec:
      terminationGracePeriodSeconds: 10
      containers:
        - name: hello
          image: $image
          ports: [{ containerPort: 8080 }]
          readinessProbe: { httpGet: { path: /health, port: 8080 }, periodSeconds: 2 }
          # Traefik needs a moment to notice that a pod goes away (4.4).
          lifecycle: { preStop: { sleep: { seconds: 4 } } }
          resources: { requests: { cpu: 20m, memory: 16Mi }, limits: { memory: 64Mi } }
---
apiVersion: v1
kind: Service
metadata: { name: hello, namespace: $ns }
spec:
  selector: { app: hello }
  ports: [{ port: 80, targetPort: 8080 }]
---
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata: { name: hello, namespace: $ns }
spec:
  rules:
    - host: $ns
      http: { paths: [{ path: /, pathType: Prefix, backend: { service: { name: hello, port: { number: 80 } } } }] }
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata: { name: pipeline, namespace: $ns }
roleRef: { apiGroup: rbac.authorization.k8s.io, kind: ClusterRole, name: edit }
subjects: [{ kind: ServiceAccount, name: pipeline, namespace: $1 }]
YAML
  done
  kubectl apply -f - >/dev/null <<YAML || return 1
apiVersion: v1
kind: ServiceAccount
metadata: { name: pipeline, namespace: $1 }
---
apiVersion: v1
kind: Secret
metadata: { name: pipeline, namespace: $1, annotations: { kubernetes.io/service-account.name: pipeline } }
type: kubernetes.io/service-account-token
YAML
  for ns in "$@"; do
    kubectl -n "$ns" rollout status deployment/hello --timeout=120s >/dev/null || return 1
  done
  for ns in "$@"; do devlab_wait_http "http://$ns/health" 60 || return 1; done
  token=$(kubectl -n "$1" get secret pipeline -o jsonpath='{.data.token}' | base64 -d) || return 1
  [ -n "$token" ] || return 1
  devlab_hello_secret KUBECONFIG "$(kubectl config view --raw --minify -o json |
    jq -c --arg t "$token" --arg ns "$1" '.users[0].user = {token: $t} | .contexts[0].context.namespace = $ns')"
}

# devlab_hello_running <namespace>: the image its Deployment asks for; nothing when there is no
# Deployment. Non-zero when the cluster doesn't answer.
devlab_hello_running() {
  kubectl -n "$1" get deployment "${DEVLAB_HELLO#*/}" --ignore-not-found -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null
}

# ---------------------------------------------------------------------------------------------
# Runs

# devlab_hello_jobs <run> <attempt>: all jobs of it, as {"jobs": [{"id", "conclusion"}]}. Gitea gives them in pages (30, at most 50), and
# whoever reads only the first one doesn't see the rest. 1: no answer, or more than 500 jobs. 2: the run is gone.
devlab_hello_jobs() {
  local page part why all='{"jobs":[]}'
  why=$(mktemp) || return 1
  for page in 1 2 3 4 5 6 7 8 9 10; do
    if ! part=$(devlab_gitea_api GET "/repos/$DEVLAB_HELLO/actions/runs/$1/attempts/$2/jobs?limit=50&page=$page" 2>"$why"); then
      if grep -q 'error: 404' "$why"; then page=gone; fi
      rm -f "$why"
      if [ "$page" = gone ]; then return 2; else return 1; fi
    fi
    all=$(jq -c --argjson all "$all" '{total: .total_count, jobs: ($all.jobs + [.jobs[]? | {id, conclusion}])}' <<<"$part") || break
    if jq -e '(.total | type) == "number" and (.jobs | length) >= .total' <<<"$all" >/dev/null; then
      rm -f "$why"
      printf '%s\n' "$all"
      return 0
    fi
  done
  rm -f "$why"
  return 1
}

# devlab_hello_run <commit> <seconds> [workflow file or event...]: waits until the runs of this
# commit have finished and prints "success", "failure", ..., "running" when time is up, or "none" when
# no run has started within 15 seconds.
# Everything after the seconds filters: a word is compared with the event and the workflow's file.
devlab_hello_run() {
  local sha=$1 begin=$SECONDS deadline=$((SECONDS + $2)) runs result
  shift 2
  while :; do
    runs=$(devlab_gitea_api GET "/repos/$DEVLAB_HELLO/actions/runs?head_sha=$sha&limit=50" 2>/dev/null |
      jq -c --args '[.workflow_runs[]? | . as $run
        | select(all($ARGS.positional[]; . == $run.event or . == ($run.path | split("@")[0])))]' "$@")
    result=$(jq -r 'if length == 0 then "none"
      elif any(.[]; .status != "completed") then "running"
      elif all(.[]; .conclusion == "success") then "success"
      else ([.[] | select(.conclusion != "success")][0].conclusion) end' <<<"${runs:-[]}")
    case "$result" in
    none | running)
      if [ "$SECONDS" -ge "$deadline" ] || { [ "$result" = none ] && [ "$SECONDS" -ge $((begin + 15)) ]; }; then
        printf '%s\n' "$result"
        return
      fi
      sleep 1
      ;;
    *)
      printf '%s\n' "$result"
      return
      ;;
    esac
  done
}

# devlab_hello_dispatch <workflow file> <inputs as JSON> <seconds>: starts a workflow by hand, as the
# learner, waits for it and prints its result, or "refused" when the server doesn't start it.
devlab_hello_dispatch() {
  local deadline=$((SECONDS + $3)) last run="" id="" result
  last=$(devlab_gitea_api GET "/repos/$DEVLAB_HELLO/actions/runs?limit=1" | jq '.workflow_runs[0].id // 0')
  result=$(devlab_hello_learner POST "/actions/workflows/$1/dispatches" \
    "{\"ref\":\"main\",\"inputs\":$2}" -o /dev/null -w '%{http_code}')
  case "$result" in 20?) ;; *)
    echo refused
    return
    ;;
  esac
  while [ "$SECONDS" -lt "$deadline" ]; do
    run=$(devlab_gitea_api GET "/repos/$DEVLAB_HELLO/actions/runs?event=workflow_dispatch&limit=1" |
      jq -c --argjson last "$last" '.workflow_runs[0] // {} | select(.id > $last)')
    # Noted at once, for the cleanup after an interrupted check.
    if [ -z "$id" ] && id=$(jq -r '.id // empty' <<<"$run") && [ -n "$id" ]; then
      install -d -m 700 "$DEVLAB_CHECK_STATE" && echo "$id" >>"$DEVLAB_CHECK_STATE/runs"
    fi
    if [ "$(jq -r '.status // ""' <<<"$run")" = completed ]; then break; fi
    sleep 1
  done
  jq -r 'if .status == "completed" then .conclusion else "running" end' <<<"${run:-{\}}"
}

# devlab_registry_list [more of the query]: acme's packages in the registry, as JSON arrays. Gitea gives
# 50 at most per answer, and one push of an image makes three or four. Non-zero when it doesn't answer, or
# when there are more than 40 pages: half a list would look like deleted images.
devlab_registry_list() {
  local page list
  for ((page = 1; page <= 40; page++)); do
    list=$(devlab_gitea_api GET "/packages/acme?type=container&limit=50&page=$page${1:-}" 2>/dev/null) || return 1
    printf '%s\n' "$list"
    [ "$(jq length <<<"$list")" = 50 ] || return 0
  done
  return 1
}

# devlab_hello_images: the versions of the repository's image in the registry, one per line. Non-zero
# when the server doesn't answer, so that nobody takes that for an empty registry.
devlab_hello_images() {
  local list
  list=$(devlab_registry_list "&q=${DEVLAB_HELLO#*/}") || return 1
  jq -r --arg name "${DEVLAB_HELLO#*/}" '.[]? | select(.name == $name) | .version' <<<"$list" | sort
}

# devlab_registry_pushes: everything in acme's registry, under any image name, one line each:
# "<image> <version> <number> <account that pushed it>". Every push of a tag gets a new number, also
# when the image is the same as before. Non-zero when the server doesn't answer.
devlab_registry_pushes() {
  local list
  list=$(devlab_registry_list) || return 1
  jq -r '.[]? | "\(.name) \(.version) \(.id) \(.creator.login)"' <<<"$list" | sort
}

# devlab_hello_manifest <GET|HEAD|PUT> <tag or digest> [curl options...]: a manifest of the
# repository's image in the registry, as the account devlab.
devlab_hello_manifest() {
  local method=$1 name=$2
  shift 2
  if [ "$method" = HEAD ]; then set -- -I "$@"; else set -- -X "$method" "$@"; fi
  curl -fsS -m 30 "$@" -H 'Accept: application/vnd.oci.image.index.v1+json' \
    -H 'Accept: application/vnd.oci.image.manifest.v1+json' \
    -H 'Accept: application/vnd.docker.distribution.manifest.list.v2+json' \
    -H 'Accept: application/vnd.docker.distribution.manifest.v2+json' \
    -K <(printf 'user = "devlab:%s"\n' "$(cat "$DEVLAB_GITEA_STATE/token")") \
    "$DEVLAB_GITEA_URL/v2/$DEVLAB_HELLO/manifests/$name"
}

# devlab_hello_digest <tag>: the digest behind a tag, or nothing.
devlab_hello_digest() {
  devlab_hello_manifest HEAD "$1" 2>/dev/null | tr -d '\r' |
    sed -nE 's/^docker-content-digest: *(sha256:[0-9a-f]+)$/\1/Ip'
}

# devlab_hello_head <branch>: its newest commit on the server.
devlab_hello_head() {
  devlab_gitea_api GET "/repos/$DEVLAB_HELLO/branches/$1" 2>/dev/null | jq -r '.commit.id // empty'
}

# ---------------------------------------------------------------------------------------------
# Check helpers (D48). A check script starts with
#   source /opt/devlab/lib/check.sh; source /opt/devlab/lib/hello-repo.sh; devlab_hello_check_trap
# Branches of checks start with devlab-check-; the cleanup finds them and their pull requests by it.

DEVLAB_CHECK_DIR=""
# Survives an interrupted check: the commit main had before the check pushed to it, and the images. One
# folder per repository: devlab_hello_check_trap names it after DEVLAB_HELLO.
DEVLAB_CHECK_STATE=/var/lib/devlab/check-hello
# Empty while the rest of an earlier, interrupted check is cleaned up. The learner may have gone on
# working since then, so only what certainly comes from that check is taken back.
DEVLAB_CHECK_OWN=""

# devlab_hello_check_runs: the runs that the commits of checks have started.
devlab_hello_check_runs() {
  devlab_gitea_api GET "/repos/$DEVLAB_HELLO/actions/runs?limit=50" 2>/dev/null |
    jq -r '.workflow_runs[]? | select(.display_title // "" | startswith("devlab check")) | .id'
}

# devlab_hello_runs_ended <run>...: waits until the runner works on none of these runs, 30 seconds at most;
# non-zero if it still does. A cancelled job lives on for about three seconds, and its script goes on when
# the command that it waited for is ended: an `if ! kubectl rollout status ...; then kubectl rollout undo`
# still does the undo. Jobs of other runs and repositories don't count: the environment of a job's
# processes says which one it is.
devlab_hello_runs_ended() {
  local pid child run job busy
  pid=$(systemctl show -p MainPID --value gitea-runner 2>/dev/null)
  [ "${pid:-0}" -gt 0 ] || return 0
  for _ in $(seq 60); do
    busy=no
    for child in $(pgrep -P "$pid"); do
      job=$(tr '\0' '\n' 2>/dev/null <"/proc/$child/environ" | grep -E '^GITHUB_(REPOSITORY|RUN_ID)=' | sort | paste -sd ' ' -)
      for run in "$@"; do
        if [ "$job" = "GITHUB_REPOSITORY=$DEVLAB_HELLO GITHUB_RUN_ID=$run" ]; then busy=yes; fi
      done
    done
    [ "$busy" = yes ] || return 0
    sleep 0.5
  done
  return 1
}

# devlab_hello_check_cleanup: non-zero when main couldn't be put back (2: because of a rule), or when a run
# of the check doesn't end. Then its notes stay, and the next check does the rest.
devlab_hello_check_cleanup() {
  local number branch run dispatched restored=0
  local -a runs
  # The runs end first. Otherwise one that is still going would push its image, or deploy, after
  # everything is back. Those that the check started by hand are in a file (devlab_hello_dispatch).
  dispatched=$(cat "$DEVLAB_CHECK_STATE/runs" 2>/dev/null)
  mapfile -t runs < <(printf '%s\n' "$dispatched" "$(devlab_hello_check_runs)" | grep .)
  for run in "${runs[@]}"; do
    if devlab_gitea_api GET "/repos/$DEVLAB_HELLO/actions/runs/$run" 2>/dev/null |
      jq -e '.status != "completed"' >/dev/null; then
      devlab_gitea_api POST "/repos/$DEVLAB_HELLO/actions/runs/$run/cancel" >/dev/null 2>&1
      # The runner hears of it a moment later.
      sleep 3
    fi
  done
  if ! devlab_hello_runs_ended "${runs[@]}"; then
    if [ -n "$DEVLAB_CHECK_DIR" ]; then rm -rf "$DEVLAB_CHECK_DIR"; fi
    return 1
  fi
  devlab_hello_main_restore || restored=$?
  # By the label: once the branch is gone, head.ref is refs/pull/<number>/head.
  for number in $(devlab_gitea_api GET "/repos/$DEVLAB_HELLO/pulls?state=all&limit=50" 2>/dev/null |
    jq -r '.[]? | select(.head.label // "" | startswith("devlab-check-")) | .number'); do
    devlab_gitea_api DELETE "/repos/$DEVLAB_HELLO/issues/$number" >/dev/null 2>&1
  done
  for branch in $(devlab_gitea_api GET "/repos/$DEVLAB_HELLO/branches?limit=50" 2>/dev/null |
    jq -r '.[]?.name | select(startswith("devlab-check-"))'); do
    devlab_gitea_api DELETE "/repos/$DEVLAB_HELLO/branches/$branch" >/dev/null 2>&1
  done
  for run in $dispatched $(devlab_hello_check_runs); do
    devlab_gitea_api DELETE "/repos/$DEVLAB_HELLO/actions/runs/$run" >/dev/null 2>&1
  done
  if [ -n "$DEVLAB_CHECK_DIR" ]; then rm -rf "$DEVLAB_CHECK_DIR"; fi
  return "$restored"
}

# devlab_check_alone: ends this check when another one is still running (the page reloaded, a second
# window, the command line): both would push to the same main and take back each other's commits. The
# lock goes away with the process.
devlab_check_alone() {
  exec 9>/run/devlab-check.lock
  flock -w 5 9 && return
  info "Another check is still running, perhaps from another window. Wait until it has finished, then check again."
  check "no other check is running" 'false'
  finish
}

# devlab_check_not_restored <status of the cleanup>: the message when main couldn't be put back.
devlab_check_not_restored() {
  if [ "$1" = 2 ]; then
    info "The commits of the check are still on main, because main is protected now and can't go back by force. Remove the rule or allow force pushes, then check again: the next check takes the commits back first."
    return
  fi
  info "Not everything the check changed is back yet, because the Git server or the cluster didn't answer, or a run of the check is still going on. The next check finishes this first."
  # The lab with GitLab comes here too, and has no such runner. `if`, not `&&`: the status stays 0.
  if systemctl is-active -q gitea-runner 2>/dev/null; then
    info "If this comes again, a run may hang: sudo systemctl restart gitea-runner"
  fi
}

# devlab_hello_check_trap [cleanup function]: cleans up after an earlier, interrupted check, and again
# when this check exits. It replaces any EXIT trap set before it.
devlab_hello_check_trap() {
  local status=0
  DEVLAB_CHECK_CLEANUP=${1:-devlab_hello_check_cleanup}
  DEVLAB_CHECK_STATE=/var/lib/devlab/check-${DEVLAB_HELLO#*/}
  devlab_check_alone
  "$DEVLAB_CHECK_CLEANUP" || status=$?
  if [ "$status" != 0 ]; then
    devlab_check_not_restored "$status"
    check "an earlier, interrupted check is cleaned up" 'false'
    finish
  fi
  DEVLAB_CHECK_OWN=yes
  trap '"$DEVLAB_CHECK_CLEANUP" || devlab_check_not_restored "$?"' EXIT
}

# devlab_hello_clone: a fresh clone of main for the check in $DEVLAB_CHECK_DIR/<name of the
# repository>. Without symlinks: the check writes into this folder as root, and a link could lead out of it.
devlab_hello_clone() {
  DEVLAB_CHECK_DIR=$(mktemp -d) || return 1
  export DEVLAB_CHECK_DIR
  devlab_gitea_git "$DEVLAB_CHECK_DIR" clone -q -c core.symlinks=false "$DEVLAB_GITEA_URL/$DEVLAB_HELLO" "${DEVLAB_HELLO#*/}"
}

# devlab_hello_leaks <file>: searches a text (a repository's history, logs) for secrets and prints
# "password", "token" or both. Every 40-character word that the server knows is a real token.
devlab_hello_leaks() {
  local word code
  {
    if grep -qF "$DEVLAB_GITEA_LEARNER_PASSWORD" "$1"; then echo password; fi
    for word in $(grep -oE '\b[0-9a-f]{40}\b' "$1" | sort -u | head -n 300); do
      code=$(curl -s -m 5 -o /dev/null -w '%{http_code}' -H "Authorization: token $word" \
        "$DEVLAB_GITEA_URL/api/v1/user")
      # 401: no such token. 403: a real one that may not read this page.
      case "$code" in 200 | 403) echo token ;; esac
    done
  } | sort -u | paste -sd " " -
}

# devlab_hello_propose <name>: commits what changed in the check's clone on the branch
# devlab-check-<name>, pushes it and opens a pull request. Prints "<number> <commit>".
devlab_hello_propose() {
  local repo=$DEVLAB_CHECK_DIR/${DEVLAB_HELLO#*/} branch=devlab-check-$1 number
  git -C "$repo" switch -q -c "$branch" || return 1
  devlab_hello_commit "$repo" "devlab check: $1" || return 1
  # So that a later check knows an image of this commit as the check's.
  if [ -e "$DEVLAB_CHECK_STATE/head" ]; then
    git -C "$repo" rev-parse HEAD >>"$DEVLAB_CHECK_STATE/commits" || return 1
  fi
  devlab_gitea_git "$repo" push -q origin "$branch" 2>/dev/null || return 1
  number=$(devlab_gitea_api POST "/repos/$DEVLAB_HELLO/pulls" \
    "{\"title\":\"devlab check: $1\",\"head\":\"$branch\",\"base\":\"main\"}" | jq -r '.number') || return 1
  printf '%s %s\n' "$number" "$(git -C "$repo" rev-parse HEAD)"
  git -C "$repo" switch -q main
}

# devlab_hello_main_push <name> <seconds>: commits what changed in the check's clone and pushes it
# to main. Exports MAIN_SHA and MAIN_RUN (its result). Only for labs where main isn't protected;
# devlab_hello_main_restore takes the commits back, also after an interrupted check.
devlab_hello_main_push() {
  local repo=$DEVLAB_CHECK_DIR/${DEVLAB_HELLO#*/} ns image
  export MAIN_SHA="" MAIN_RUN=none
  # Commits that can't be taken back by force must not get there in the first place.
  if [ "$(devlab_gitea_api GET "/repos/$DEVLAB_HELLO/branches/main" 2>/dev/null | jq -r .protected)" != false ]; then
    info "main is protected, so the check can't send its own commits through your pipeline. Remove the rule (Settings, Branches) and check again."
    return 1
  fi
  if [ ! -e "$DEVLAB_CHECK_STATE/head" ]; then
    install -d -m 700 "$DEVLAB_CHECK_STATE" || return 1
    rm -f "$DEVLAB_CHECK_STATE/running"
    devlab_hello_images >"$DEVLAB_CHECK_STATE/images" || return 1
    install -d -m 700 "$DEVLAB_CHECK_STATE/deployments" || return 1
    for ns in "${DEVLAB_HELLO_NAMESPACES[@]}"; do
      # Right after a boot, the cluster may need a moment.
      if ! image=$(devlab_hello_running "$ns") &&
        ! { devlab_k8s_wait 60 >/dev/null 2>&1 && image=$(devlab_hello_running "$ns"); }; then
        info "The cluster doesn't answer, so the check can't note what runs there and sends no commit. Check again in a moment."
        return 1
      fi
      [ -n "$image" ] || continue
      if [[ "$image" =~ [[:space:]] ]]; then
        info "The image of the Deployment ${DEVLAB_HELLO#*/} in $ns has a space or a line break in its name, so the check sends no commit."
        return 1
      fi
      echo "$ns $image" >>"$DEVLAB_CHECK_STATE/running" || return 1
      if [ "$DEVLAB_HELLO_PUT_BACK" = template ]; then
        devlab_hello_deployment "$ns" >"$DEVLAB_CHECK_STATE/deployments/$ns" || return 1
        [ -s "$DEVLAB_CHECK_STATE/deployments/$ns" ] || return 1
      fi
    done
    # Names that move, such as latest: the learner's pipeline puts them on the check's images.
    install -d -m 700 "$DEVLAB_CHECK_STATE/tags" || return 1
    while read -r image; do
      devlab_hello_manifest GET "$image" >"$DEVLAB_CHECK_STATE/tags/$image" 2>/dev/null
    done < <(grep -vE '^([0-9a-f]{40}|sha256:.*)$' "$DEVLAB_CHECK_STATE/images")
    git -C "$repo" rev-parse origin/main >"$DEVLAB_CHECK_STATE/head" || return 1
  fi
  devlab_hello_commit "$repo" "devlab check: $1" || return 1
  git -C "$repo" rev-parse HEAD >>"$DEVLAB_CHECK_STATE/commits"
  devlab_gitea_git "$repo" push -q origin main 2>/dev/null || return 1
  MAIN_SHA=$(git -C "$repo" rev-parse HEAD)
  MAIN_RUN=$(devlab_hello_run "$MAIN_SHA" "$2" push)
}

# devlab_hello_main_restore: takes back what devlab_hello_main_push did. What to go back to stays in
# $DEVLAB_CHECK_STATE until it is really done, so the next check can finish the job. Non-zero: not
# possible right now; 2: main is protected.
devlab_hello_main_restore() {
  local head now file image dir ns commits versions name=${DEVLAB_HELLO#*/}
  if [ ! -s "$DEVLAB_CHECK_STATE/head" ]; then
    rm -rf "$DEVLAB_CHECK_STATE"
    return 0
  fi
  head=$(cat "$DEVLAB_CHECK_STATE/head")
  # Right after a boot, the server and the cluster may need a moment.
  devlab_gitea_wait 60 >/dev/null 2>&1 || return 1
  now=$(devlab_hello_head main)
  [ -n "$now" ] || return 1
  if [ "$now" != "$head" ]; then
    dir=$(mktemp -d) || return 1
    git init -q --bare "$dir"
    if ! devlab_gitea_git "$dir" fetch -q "$DEVLAB_GITEA_URL/$DEVLAB_HELLO" main 2>/dev/null; then
      rm -rf "$dir"
      return 1
    fi
    # Only the check's own commits may go. After an interrupted check the learner may have pulled
    # them and pushed more work on top, or rewritten main.
    if ! git -C "$dir" merge-base --is-ancestor "$head" FETCH_HEAD 2>/dev/null ||
      git -C "$dir" log --format='%an|%s' "$head..FETCH_HEAD" | grep -qv '^devlab|devlab check: '; then
      commits=$(git -C "$dir" log --format='%h %an|%s' "$head..FETCH_HEAD" 2>/dev/null |
        sed -n 's/^\([0-9a-f]*\) devlab|devlab check: .*/\1/p' | paste -sd " " -)
      if [ -n "$commits" ]; then
        info "An earlier check was interrupted, and its commits are on main under your newer ones. Take them out with: git pull && git revert --no-edit $commits && git push"
      fi
      rm -rf "$dir"
      devlab_hello_workflows_on || return 1
      rm -rf "$DEVLAB_CHECK_STATE"
      return 0
    fi
    if [ "$(devlab_gitea_api GET "/repos/$DEVLAB_HELLO/branches/main" 2>/dev/null | jq -r .protected)" = true ]; then
      rm -rf "$dir"
      devlab_hello_workflows_on
      return 2
    fi
    # The workflows are off while main goes back, or the old commit would run (and deploy) again.
    devlab_gitea_api GET "/repos/$DEVLAB_HELLO/actions/workflows" 2>/dev/null |
      jq -r '.workflows[]? | select(.state == "active") | .id' >>"$DEVLAB_CHECK_STATE/workflows"
    while read -r file; do
      devlab_gitea_api PUT "/repos/$DEVLAB_HELLO/actions/workflows/$file/disable" >/dev/null 2>&1
    done <"$DEVLAB_CHECK_STATE/workflows"
    # The lease: only if nobody has pushed since the look at the commits above.
    devlab_gitea_git "$dir" push -q --force-with-lease="refs/heads/main:$(git -C "$dir" rev-parse FETCH_HEAD)" \
      "$DEVLAB_GITEA_URL/$DEVLAB_HELLO" "$head:refs/heads/main" 2>/dev/null
    rm -rf "$dir"
    # Gitea handles a push in the background, a moment later.
    sleep 3
  fi
  devlab_hello_workflows_on || return 1
  [ "$(devlab_hello_head main)" = "$head" ] || return 1
  # Back to what ran before the check, before the check's images go away.
  if [ -s "$DEVLAB_CHECK_STATE/running" ]; then
    devlab_k8s_wait 60 >/dev/null 2>&1 || return 1
    # The names come from the setting, not from the file: they become names of files.
    for ns in "${DEVLAB_HELLO_NAMESPACES[@]}"; do
      image=$(awk -v ns="$ns" '$1 == ns { print $2; exit }' "$DEVLAB_CHECK_STATE/running")
      [ -n "$image" ] || continue
      devlab_hello_deployment_back "$ns" "$image" || return 1
    done
  fi
  for file in "$DEVLAB_CHECK_STATE"/tags/*; do
    if [ -s "$file" ]; then devlab_hello_tag_back "${file##*/}" "$file"; fi
  done
  versions=$(devlab_hello_check_versions) || return 1
  for image in $versions; do
    devlab_gitea_api DELETE "/packages/acme/container/$name/$image" >/dev/null 2>&1
    docker image rm "ci:3000/$DEVLAB_HELLO:$image" >/dev/null 2>&1
  done
  rm -rf "$DEVLAB_CHECK_STATE"
}

# devlab_hello_kubectl <args...>: kubectl, tried five times: about ten seconds, or up to a minute when
# the API server hangs. 1: no answer. 2: the API server has refused it for good, so trying again later
# doesn't help.
devlab_hello_kubectl() {
  local try
  for try in 1 2 3 4 5; do
    if kubectl --request-timeout=10s "$@" 2>"$DEVLAB_CHECK_STATE/error"; then return 0; fi
    if grep -qE '\((NotFound|Invalid|BadRequest)\)|is invalid|unable to find container' "$DEVLAB_CHECK_STATE/error"; then return 2; fi
    [ "$try" = 5 ] || sleep 2
  done
  return 1
}

# devlab_hello_deployment <namespace>: its Deployment as JSON, with the owners of its fields; nothing
# when there is none.
devlab_hello_deployment() {
  devlab_hello_kubectl -n "$1" get deployment "${DEVLAB_HELLO#*/}" --ignore-not-found --show-managed-fields -o json
}

# devlab_hello_deployment_back <namespace> <image>: its Deployment as it was before the check. Non-zero:
# not possible right now.
devlab_hello_deployment_back() {
  local ns=$1 image=$2 name=${DEVLAB_HELLO#*/} saved=$DEVLAB_CHECK_STATE/deployments/$1
  local patch=$DEVLAB_CHECK_STATE/patch live current status=0
  live=$(devlab_hello_deployment "$ns") || return 1
  if [ -z "$live" ]; then
    info "The Deployment $name in $ns is gone, so the check can't put it back as it was."
    return 0
  fi
  current=$(jq -r '.spec.template.spec.containers[0].image' <<<"$live")
  if [ ! -s "$saved" ]; then
    if [ "$current" = "$image" ]; then return 0; fi
    if ! devlab_hello_check_image "$current"; then
      info "The Deployment $name in $ns has the image ${current//[[:space:]]/ }, which isn't recognisably from the interrupted check, so it stays."
      return 0
    fi
    devlab_hello_kubectl -n "$ns" set image "deployment/$name" "$name=$image" >/dev/null || status=$?
  else
    if ! jq -e --slurpfile old "$saved" '.spec.template == $old[0].spec.template' <<<"$live" >/dev/null; then
      if [ "$current" = "$image" ]; then
        devlab_hello_check_template "$ns" "$image" "$live" || status=$?
        [ "$status" != 1 ] || return 1
        if [ "$status" = 2 ]; then
          info "The Deployment $name in $ns has the old image, but isn't as it was before an interrupted check. That may be your work, so it stays."
          return 0
        fi
      elif ! devlab_hello_check_image "$current"; then
        info "The Deployment $name in $ns has the image ${current//[[:space:]]/ }, which isn't recognisably from the interrupted check, so it stays."
        return 0
      fi
      jq '[{op: "replace", path: "/spec/template", value: .spec.template}]' "$saved" >"$patch" || return 1
      devlab_hello_kubectl -n "$ns" patch deployment "$name" --type json --patch-file "$patch" >/dev/null || status=$?
    fi
    if [ "$status" = 0 ]; then devlab_hello_owners_back "$ns" || status=$?; fi
  fi
  case "$status" in
  0) [ "$DEVLAB_HELLO_BACK_WAIT" = 0 ] ||
    kubectl -n "$ns" rollout status "deployment/$name" --timeout="${DEVLAB_HELLO_BACK_WAIT}s" >/dev/null 2>&1 || true ;;
  2) info "The Deployment $name in $ns can't go back to what it was before the check: $(tr '\n' ' ' <"$DEVLAB_CHECK_STATE/error" | cut -c1-300)" ;;
  *) return 1 ;;
  esac
}

# devlab_hello_owners_back <namespace>: the owners of the pod template's fields are the programs from
# before the check. Whoever changes a field owns it from then on (here kubectl's patch, or a `rollout
# undo` of the pipeline), and the learner's next `kubectl apply --server-side` would end in a conflict.
# A request of its own: in the one that changes a field, the API server notes the owner itself.
devlab_hello_owners_back() {
  local patch=$DEVLAB_CHECK_STATE/patch live
  live=$(devlab_hello_deployment "$1") || return 1
  [ -n "$live" ] || return 0
  jq --slurpfile old "$DEVLAB_CHECK_STATE/deployments/$1" '
    def who: [.manager, .operation, .apiVersion, .subresource];
    def fields: .fieldsV1["f:spec"]["f:template"];
    def owners: map(select(fields) | [who, fields]) | sort;
    ($old[0].metadata.managedFields // []) as $before
    | (.metadata.managedFields // []) as $now
    | if ($now | owners) == ($before | owners) then empty else
        reduce ($before[] | select(fields)) as $b (
          $now | map(del(.fieldsV1["f:spec"]["f:template"]) | if .fieldsV1["f:spec"] == {} then del(.fieldsV1["f:spec"]) else . end);
          (map(who == ($b | who)) | index(true)) as $i
          | if $i == null then . + [$b | .fieldsV1 = {"f:spec": {"f:template": fields}}]
            else .[$i].fieldsV1["f:spec"]["f:template"] = ($b | fields) end)
        | [{op: "replace", path: "/metadata/managedFields", value: map(select(.fieldsV1 != {}))}]
      end' <<<"$live" >"$patch" || return 1
  [ -s "$patch" ] || return 0
  devlab_hello_kubectl -n "$1" patch deployment "${DEVLAB_HELLO#*/}" --type json --patch-file "$patch" >/dev/null
}

# devlab_hello_check_template <namespace> <image> <Deployment as JSON>: true if the check brought the
# pod template, although it has the old image: a pipeline whose rollout failed may put back only that.
# The ReplicaSets remember each template the Deployment had. 1: no answer, 2: not the check's.
devlab_hello_check_template() {
  local sets entry
  if [ -n "$DEVLAB_CHECK_OWN" ]; then return 0; fi
  sets=$(devlab_hello_kubectl -n "$1" get replicasets -o json) || return 1
  while read -r entry; do
    if devlab_hello_check_image "$(jq -r '.spec.containers[0].image' <<<"$entry")" &&
      jq -e --arg image "$2" --argjson live "$3" '.spec.containers[0].image = $image
        | . == $live.spec.template' <<<"$entry" >/dev/null; then return 0; fi
  done < <(jq -c --argjson live "$3" '.items[]
    | select(any(.metadata.ownerReferences[]?; .uid == $live.metadata.uid))
    | .spec.template | del(.metadata.labels["pod-template-hash"])' <<<"$sets")
  return 2
}

# devlab_hello_check_image <image>: true if this image is the check's: its tag names a commit of the
# check (whole, or its first 7 characters or more), or it is the same image as such a tag. While the
# check itself runs, every new image is its own.
devlab_hello_check_image() {
  local version=${1##*/} commit digest=""
  if [ -n "$DEVLAB_CHECK_OWN" ]; then return 0; fi
  case "$version" in
  *@*) digest=${version##*@} ;;
  *:*) version=${version##*:} ;;
  *) version=latest ;;
  esac
  if [ -z "$digest" ]; then
    # Only what can be a tag goes on into an address.
    [[ "$version" =~ ^[A-Za-z0-9_][A-Za-z0-9._-]{0,127}$ ]] || return 1
    if devlab_hello_check_commit "$version"; then return 0; fi
    while read -r commit; do
      if [ -n "$commit" ] && [[ "$version" == *"${commit:0:7}"* ]]; then return 0; fi
    done < <(cat "$DEVLAB_CHECK_STATE/commits" 2>/dev/null)
    # Another image's tag says nothing about the same tag of this one.
    case "$1" in "ci:3000/$DEVLAB_HELLO" | "ci:3000/$DEVLAB_HELLO:"*) digest=$(devlab_hello_digest "$version") ;; esac
  fi
  [ -n "$digest" ] || return 1
  while read -r commit; do
    if [ "$(devlab_hello_digest "$commit")" = "$digest" ]; then return 0; fi
  done < <(cat "$DEVLAB_CHECK_STATE/commits" 2>/dev/null)
  return 1
}

# devlab_hello_check_versions: the check's versions of the image in the registry, one per line. After an
# interrupted check, new ones may be the learner's. An image consists of several versions: its tag, and
# "sha256:..." for its parts, which two tags may share.
devlab_hello_check_versions() {
  local all new version parts ours="" theirs=""
  all=$(devlab_hello_images) || return 1
  new=$(comm -13 "$DEVLAB_CHECK_STATE/images" - <<<"$all")
  if [ -n "$DEVLAB_CHECK_OWN" ]; then
    printf '%s\n' "$new"
    # With a number: a bare `return` in an EXIT trap gives the status from before the trap, so 1 after a
    # check that has failed.
    return 0
  fi
  for version in $new; do
    case "$version" in sha256:*) continue ;; esac
    parts=$(devlab_hello_manifest GET "$version" 2>/dev/null) || return 1
    parts=$(devlab_hello_digest "$version")$'\n'$(jq -r '.manifests[]?.digest' <<<"$parts")
    if devlab_hello_check_image "ci:3000/$DEVLAB_HELLO:$version"; then
      echo "$version"
      ours+=$parts$'\n'
    else
      theirs+=$parts$'\n'
    fi
  done
  comm -12 <(sort -u <<<"$new") <(comm -23 <(sort -u <<<"$ours") <(sort -u <<<"$theirs")) | grep . || true
}

# devlab_hello_check_commit <commit>: true if the check has pushed this commit to main, or asked for
# this version by hand.
devlab_hello_check_commit() {
  [ "$1" = "$(printf 'f%.0s' {1..40})" ] || grep -qxF -- "$1" "$DEVLAB_CHECK_STATE/commits" 2>/dev/null
}

# devlab_hello_tag_back <tag> <file>: the tag points to the manifest in the file again. After an
# interrupted check only if it still points to an image of that check.
devlab_hello_tag_back() {
  local now commit
  now=$(devlab_hello_digest "$1")
  if [ "$now" = "sha256:$(sha256sum "$2" | cut -d' ' -f1)" ]; then return 0; fi
  if [ -z "$DEVLAB_CHECK_OWN" ]; then
    while read -r commit; do
      if [ -n "$now" ] && [ "$(devlab_hello_digest "$commit")" = "$now" ]; then now=ours; fi
    done < <(cat "$DEVLAB_CHECK_STATE/commits" 2>/dev/null)
    [ "$now" = ours ] || return 0
  fi
  devlab_hello_manifest PUT "$1" -o /dev/null -H "Content-Type: $(jq -r .mediaType "$2")" \
    --data-binary "@$2" 2>/dev/null
}

# devlab_hello_workflows_on: switches on again what the restore has switched off, also when an
# earlier one was cut off in between.
devlab_hello_workflows_on() {
  local file
  [ -s "$DEVLAB_CHECK_STATE/workflows" ] || return 0
  while read -r file; do
    devlab_gitea_api PUT "/repos/$DEVLAB_HELLO/actions/workflows/$file/enable" >/dev/null 2>&1
  done <"$DEVLAB_CHECK_STATE/workflows"
  devlab_gitea_api GET "/repos/$DEVLAB_HELLO/actions/workflows" 2>/dev/null |
    jq -e --rawfile off "$DEVLAB_CHECK_STATE/workflows" '($off | split("\n")) as $off
      | all(.workflows[]?; .state == "active" or (.id as $id | $off | index($id) == null))' >/dev/null || return 1
  rm -f "$DEVLAB_CHECK_STATE/workflows"
}
