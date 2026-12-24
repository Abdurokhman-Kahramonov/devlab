#!/usr/bin/env bash
# Lab 8.7 check. Commands are single-quoted on purpose (they run later, in check()).
# The road is judged by a new value (D48): the check, as the teammate, decrypts the Secret in the
# repository, adds an entry for a registry that doesn't exist, encrypts it for the same keys and pushes
# it to main. Only the pipeline can bring it into the cluster. The login that counts stays in it, so
# the app goes on running. Afterwards main, the image and the cluster's Secret are as before; the Secret
# is kept in $RESTORE until it is back, so the next check repairs a killed one. $MINE is what the check
# brings there: a Secret with something else in it holds work of the learner's, and only the check's entry goes.
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/hello-repo.sh

STATE=/var/lib/devlab/8.7-sops-age
RESTORE=$STATE/secret-before.json
MINE=$STATE/secret-of-check.json
FILE=k8s/registry.yaml
# The entry that the check adds: it also tells the check's Secret from the learner's.
MARK=devlab-check.invalid

# cluster_secret: the Secret in the cluster as JSON; nothing when there is none.
cluster_secret() {
  kubectl -n production get secret registry --ignore-not-found -o json 2>/dev/null
}
# entry <registry>: of a Secret on stdin (plain or base64), the login for this registry: user:password.
entry() {
  jq -r --arg r "$1" '(.stringData[".dockerconfigjson"] // (.data[".dockerconfigjson"] | @base64d))
    | fromjson | .auths[$r] // empty
    | if .password then "\(.username):\(.password)" else (.auth | @base64d) end' 2>/dev/null
}

# marked: true if the Secret on stdin (plain or base64) has the check's entry.
marked() {
  jq -e --arg r "$MARK" '(.stringData[".dockerconfigjson"] // (.data[".dockerconfigjson"] | @base64d))
    | fromjson | .auths | has($r)' >/dev/null 2>&1
}
# put_back: what the Secret in the cluster (on stdin, with the check's entry) has to become. If it is what the
# check has brought there, the one from before the check; otherwise the same without the check's entry, and
# so also when $MINE is missing. Its resourceVersion stays: kubectl replace then refuses if somebody
# changes the Secret at the same moment.
put_back() {
  cat - "$RESTORE" "$MINE" 2>/dev/null | jq -s --arg r "$MARK" '
    ".dockerconfigjson" as $key
    | def values: (.data // {}) + ((.stringData // {}) | map_values(@base64));
      def login: values[$key] | @base64d | fromjson;
      def notes: .metadata.annotations // {} | del(.["kubectl.kubernetes.io/last-applied-configuration"]);
      # Every value is one of the check or from before, and none of the check is missing.
      def only($before; $mine): . as $now
        | all(to_entries[]; .value == $mine[.key] or .value == $before[.key])
          and all($mine | keys[]; . as $k | $now | has($k));
      .[0] as $now | .[1] as $before | .[2] as $mine
    | if $mine != null and $now.type == $before.type and ($now | login) == ($mine | login)
        and ($now.immutable // false) == ($before.immutable // false)
        # The login is compared above, as JSON: its text may differ.
        and ($now | values | del(.[$key]) | only($before | values; $mine | values | del(.[$key])))
        and ($now.metadata.labels // {} | only($before.metadata.labels // {}; $mine.metadata.labels // {}))
        and ($now | notes | only($before | notes; $mine | notes))
      then $before | .metadata.resourceVersion = $now.metadata.resourceVersion
      else $now | .data[$key] |= (@base64d | fromjson | del(.auths[$r]) | tojson | @base64) end'
}
secret_restore() {
  local now error
  [ -s "$RESTORE" ] || return 0
  devlab_k8s_wait 60 >/dev/null 2>&1 || return 1
  for _ in 1 2 3; do
    now=$(cluster_secret) || return 1
    # Without the check's entry (or without the Secret), it is the learner's: that stays.
    marked <<<"$now" || return 0
    if error=$(put_back <<<"$now" | kubectl replace -f - 2>&1 >/dev/null); then return 0; fi
    if [[ "$error" == *"field is immutable"* ]]; then
      info "The Secret registry in the cluster can't be changed any more (immutable), so the entry $MARK of an interrupted check stays in it."
      return 0
    fi
  done
  return 1
}
cleanup() {
  local status=0
  devlab_k8s_check_cleanup
  # First the runs end and main goes back, or a run could still apply the check's value.
  devlab_hello_check_cleanup || status=$?
  # With 1, a run may still be going on: both files stay for the next check then. With 2 too, because the
  # check's commit is still on main, and the next run brings its value again.
  if [ "$status" != 1 ]; then
    if ! secret_restore; then
      if [ "$status" = 0 ]; then status=1; fi
    elif [ "$status" = 0 ]; then
      rm -f "$RESTORE" "$MINE"
    fi
  fi
  return "$status"
}
# Right after a boot, the server needs a moment.
if ! devlab_gitea_wait 60 >/dev/null 2>&1; then
  check "the Git server answers" 'false'
  info "Gitea doesn't answer on port 3000: sudo systemctl status gitea"
  finish
fi
devlab_hello_check_trap cleanup

# with_sops <key file or ""> <sops args...>: SOPS in the current folder, with this private key only.
with_sops() {
  local key=$1
  shift
  env -i PATH="$PATH" HOME="$DEVLAB_CHECK_DIR/home" SOPS_DISABLE_VERSION_CHECK=true \
    ${key:+SOPS_AGE_KEY_FILE="$key"} timeout 20 sops "$@" 2>/dev/null
}

# facts <file>: three lines: "yes" if it is a Secret and every value of data and stringData is
# encrypted (SOPS leaves an empty one as it is); "yes" if nothing else is; and the age keys it is
# encrypted for. Three empty lines if it isn't one YAML document.
facts() {
  python3 -I - "$1" <<'PY' 2>/dev/null
import re, sys, yaml

def leaves(node):
    if isinstance(node, dict):
        for value in node.values():
            yield from leaves(value)
    elif isinstance(node, list):
        for value in node:
            yield from leaves(value)
    else:
        yield node

def encrypted(value):
    return isinstance(value, str) and value.startswith("ENC[")

with open(sys.argv[1], encoding="utf-8") as file:
    doc = yaml.safe_load(file.read(1 << 20))
sops = doc.pop("sops", None) or {}
values = [v for part in ("data", "stringData") for v in leaves(doc.pop(part, None) or {}) if v not in ("", None)]
kind = doc.get("kind")
print("yes" if values and all(map(encrypted, values)) and (kind == "Secret" or encrypted(kind)) else "no")
print("no" if any(map(encrypted, leaves(doc))) else "yes")
keys = {str(entry.get("recipient")) for entry in sops.get("age") or []}
print(",".join(sorted(k for k in keys if re.fullmatch(r"age1[0-9a-z]+", k))))
PY
}

if ! devlab_hello_clone 2>/dev/null; then
  check "the repository acme/hello can be cloned" 'false'
  info "The Git server didn't give out acme/hello. If the VM has just started, check again in a moment."
  finish
fi
export REPO=$DEVLAB_CHECK_DIR/hello
install -d -m 700 "$DEVLAB_CHECK_DIR/home"
EXPECTED=puller:$(cat "$STATE/token")
NODIRA=$(age-keygen -y "$STATE/nodira.key")
HEAD_SHA=$(git -C "$REPO" rev-parse HEAD)
HEAD_RUN=$(devlab_hello_run "$HEAD_SHA" 120 push)
export EXPECTED NODIRA HEAD_RUN
check "the newest run on main is green" 'test "$HEAD_RUN" = success'
if [ "$HEAD_RUN" != success ]; then
  case $HEAD_RUN in
    none) info "The newest commit on main has started no run. Is [skip ci] in its message, or does ci.yml not run on a push to main?" ;;
    running) info "The run of the newest commit on main isn't finished. Look at it on the page Actions, and check again when it is." ;;
    *) info "The run of the newest commit on main: $HEAD_RUN. Open it on the page Actions and look at the red job. A job that reads a file of the repository needs actions/checkout as its first step." ;;
  esac
fi

# --- The file ---
VALUES=no NAMES=no KEYS="" PLAIN="" LOGIN="" NAME=""
if [ -f "$REPO/$FILE" ]; then
  { read -r VALUES; read -r NAMES; read -r KEYS; } < <(facts "$REPO/$FILE")
  if PLAIN=$(cd "$DEVLAB_CHECK_DIR" && with_sops "$STATE/nodira.key" decrypt --input-type yaml \
    --output-type json "$REPO/$FILE"); then
    LOGIN=$(entry ci:3000 <<<"$PLAIN")
    NAME=$(jq -r '"\(.kind) \(.metadata.name)"' <<<"$PLAIN" 2>/dev/null)
  else
    PLAIN=""
  fi
fi
export VALUES NAMES KEYS PLAIN LOGIN NAME
check "$FILE is on main, and the values of the Secret are encrypted, the names are not" \
  'test "$VALUES" = yes && test "$NAMES" = yes && test -n "$KEYS"'
check "Nodira can decrypt it with her private key" 'test -n "$PLAIN"'
check "it is the Secret registry with the login of registry.env" \
  'test "$NAME" = "Secret registry" && test "$LOGIN" = "$EXPECTED"'
if [ ! -f "$REPO/$FILE" ]; then
  info "There is no $FILE on main yet."
elif [ -z "$VALUES" ]; then
  info "The check can't read $FILE as one YAML document with a Secret in it. SOPS encrypts only the values, so the file stays YAML; and put other objects into files of their own."
elif [ "$VALUES" != yes ]; then
  info "It isn't a Secret with values, or at least one value under data or stringData can be read by everybody. If it was the real login: see the last line of this check."
elif [ "$NAMES" != yes ]; then
  info "More than the values of data and stringData is encrypted in $FILE. encrypted_regex in .sops.yaml says which parts to encrypt. It needs ^ at the start and \$ at the end: data alone also fits metadata."
elif [ -z "$KEYS" ]; then
  info "The file has no list of age keys. Are the keys in .sops.yaml under one age:, not in two key groups? The file that exists has to be encrypted again after that."
elif [[ ",$KEYS," != *",$NODIRA,"* ]]; then
  info "The file isn't encrypted for the key in keys/nodira.pub. After a change in .sops.yaml, the files that exist need: sops updatekeys"
elif [ -z "$PLAIN" ]; then
  info "SOPS can't decrypt the file, although it names her key. Was it changed by hand after the encryption?"
elif [ "$NAME" = "Secret registry" ] && [ "$LOGIN" != "$EXPECTED" ]; then
  info "The Secret needs the key .dockerconfigjson with the user and the token for the registry ci:3000. kubectl create secret docker-registry makes one."
fi
if marked <<<"$PLAIN"; then
  info "$FILE on main still has the entry $MARK of an interrupted check. Take it out with sops edit, then commit and push. (git revert ends in a conflict if you have changed the file since.)"
fi

# --- The rules: what sops makes of a new Secret in this folder, without any option ---
RULE_VALUES=no RULE_NAMES=no RULE_KEYS=""
echo '{"apiVersion":"v1","kind":"Secret","metadata":{"name":"registry"},"data":{"a":"Yg=="},"stringData":{"c":"d"}}' \
  >"$DEVLAB_CHECK_DIR/new.json"
if [ -f "$REPO/.sops.yaml" ] && (cd "$REPO" && with_sops "" encrypt --filename-override "$FILE" \
  --input-type json --output-type yaml "$DEVLAB_CHECK_DIR/new.json") >"$DEVLAB_CHECK_DIR/new.yaml"; then
  { read -r RULE_VALUES; read -r RULE_NAMES; read -r RULE_KEYS; } < <(facts "$DEVLAB_CHECK_DIR/new.yaml")
fi
export RULE_VALUES RULE_NAMES RULE_KEYS
check "with .sops.yaml, the next version of the file is encrypted the same way, for the same keys" \
  'test "$RULE_VALUES" = yes && test "$RULE_NAMES" = yes && [[ ",$RULE_KEYS," == *",$NODIRA,"* ]] &&
    test "$RULE_KEYS" = "$KEYS"'
if [ ! -f "$REPO/.sops.yaml" ]; then
  info "There is no .sops.yaml in the root of the repository."
elif [ -z "$RULE_KEYS" ]; then
  info "The check called sops encrypt for $FILE without any option, and .sops.yaml gave it no list of age keys. Does its path_regex fit this path? Are both keys under one age:, not in two key groups?"
elif [ "$RULE_NAMES" != yes ]; then
  info "With the rule in .sops.yaml, more than data and stringData would be encrypted. The line encrypted_regex says which parts; it needs ^ at the start and \$ at the end."
elif [ "$RULE_VALUES" != yes ]; then
  info "With the rule in .sops.yaml, a value under data or stringData would stay readable. encrypted_regex has to name both, also if your file has only one of them."
elif [ -n "$KEYS" ] && [ "$RULE_KEYS" != "$KEYS" ]; then
  info "The keys in .sops.yaml and in $FILE are not the same. sops updatekeys brings the file up to date."
fi

# --- The cluster ---
IN_CLUSTER=$(cluster_secret | entry ci:3000)
IMAGE=$(devlab_hello_running production)
PULLED=no
if [ -n "$IMAGE" ]; then
  POD=$(devlab_check_name pull)
  if kubectl create -f - >/dev/null 2>&1 <<YAML; then
apiVersion: v1
kind: Pod
metadata: { name: $POD, namespace: production, labels: { $DEVLAB_K8S_CHECK_LABEL: "1" } }
spec:
  restartPolicy: Never
  imagePullSecrets: [{ name: registry }]
  containers:
    - name: hello
      image: "$IMAGE"
      imagePullPolicy: Always
      resources: { requests: { cpu: 10m, memory: 16Mi }, limits: { memory: 64Mi } }
YAML
    if kubectl -n production wait --for=condition=Ready "pod/$POD" --timeout=45s >/dev/null 2>&1; then PULLED=yes; fi
  fi
fi
# The way of docker pull without a login: first a token for nobody, then the image with it.
NOBODY=$(curl -s -m 10 "$DEVLAB_GITEA_URL/v2/token?service=container_registry&scope=repository:$DEVLAB_HELLO:pull" |
  jq -r '.token // empty' 2>/dev/null)
STRANGER=$(curl -s -m 10 -o /dev/null -w '%{http_code}' -H "Authorization: Bearer $NOBODY" \
  -H 'Accept: application/vnd.oci.image.index.v1+json' -H 'Accept: application/vnd.oci.image.manifest.v1+json' \
  -H 'Accept: application/vnd.docker.distribution.manifest.v2+json' \
  "$DEVLAB_GITEA_URL/v2/$DEVLAB_HELLO/manifests/${IMAGE##*:}")
export IN_CLUSTER PULLED STRANGER
check "the Secret registry in the cluster holds this login" 'test "$IN_CLUSTER" = "$EXPECTED"'
check "a new pod gets the image with it, and the registry is still private" \
  'test "$PULLED" = yes && [[ "$STRANGER" == 40[134] ]]'
if [ "$STRANGER" = 200 ]; then
  info "Everybody can read the image without a login. Set the organization acme to private again (its Settings page)."
fi

# --- The road from Git to the cluster ---
MAIN_RUN=none ARRIVED=no
if [ "$HEAD_RUN" = success ] && [ -n "$PLAIN" ] && [ -n "$KEYS" ] && [ "$VALUES" = yes ]; then
  VALUE=check:$(openssl rand -hex 16)
  jq --arg r "$MARK" --arg v "$VALUE" '
    def add: fromjson | .auths[$r] = {auth: ($v | @base64)} | tojson;
    if .stringData[".dockerconfigjson"] then .stringData[".dockerconfigjson"] |= add
    else .data[".dockerconfigjson"] |= (@base64d | add | @base64) end' <<<"$PLAIN" >"$DEVLAB_CHECK_DIR/next.json"
  # On disk before anything changes; each whole or not at all.
  rm -f "$MINE"
  (umask 077 && jq -e 'select(.kind == "Secret")' "$DEVLAB_CHECK_DIR/next.json" >"$MINE.new") &&
    mv "$MINE.new" "$MINE"
  (umask 077 && cluster_secret | jq -e 'select(.kind == "Secret") | del(.metadata.resourceVersion,
    .metadata.uid, .metadata.creationTimestamp, .metadata.managedFields)' >"$RESTORE.new") &&
    mv "$RESTORE.new" "$RESTORE"
  if [ -s "$RESTORE" ] && [ -s "$MINE" ] && (cd "$DEVLAB_CHECK_DIR" && with_sops "" encrypt --age "$KEYS" \
    --encrypted-regex '^(data|stringData)$' --input-type json --output-type yaml next.json) >"$DEVLAB_CHECK_DIR/next.yaml"; then
    cp "$DEVLAB_CHECK_DIR/next.yaml" "$REPO/$FILE"
    devlab_hello_main_push "a new value" 180
    if [ "$MAIN_RUN" = success ]; then
      for _ in $(seq 5); do
        if [ "$(cluster_secret | entry "$MARK")" = "$VALUE" ]; then
          ARRIVED=yes
          break
        fi
        sleep 1
      done
    fi
  fi
  export ARRIVED
  check "a newly encrypted value gets to the cluster through the pipeline within 3 minutes" 'test "$ARRIVED" = yes'
  case "$ARRIVED $MAIN_RUN" in
  "no success") info "The run of the check's commit was green, but the Secret in the cluster didn't change. The job deploy has to decrypt $FILE and give it to kubectl apply." ;;
  "no failure") info "The run of the check's commit was red. The check had encrypted the file again for the same keys. Does SOPS_AGE_KEY hold the private half of a key in .sops.yaml?" ;;
  "no running") info "The run of the check's commit didn't finish within 3 minutes." ;;
  esac
else
  export ARRIVED
  check "a newly encrypted value gets to the cluster through the pipeline within 3 minutes (needs a green run and a file that Nodira can decrypt first)" 'false'
fi

# --- What anybody could read ---
# Every object of every branch, tag and pull request, also of commits that a force push has hidden (the
# server still shows them to whoever knows the number, and each has a run), and the log of every job of
# every attempt, also of the run above.
SCANNED=yes
LOGS=$DEVLAB_CHECK_DIR/logs
install -d "$LOGS"
devlab_gitea_git "$DEVLAB_CHECK_DIR" clone -q --mirror "$DEVLAB_GITEA_URL/$DEVLAB_HELLO" history 2>/dev/null || SCANNED=no
for page in $(seq 10); do
  RUNS=$(devlab_gitea_api GET "/repos/$DEVLAB_HELLO/actions/runs?limit=50&page=$page" 2>/dev/null) || SCANNED=no
  RUNS=$(jq -r '.workflow_runs[]? | "\(.id) \(.run_attempt // 1) \(.head_sha) \(if (.display_title // "" |
    startswith("devlab check")) then "the check\u0027s own run" else "run \(.run_number)" end)"' <<<"$RUNS")
  [ -n "$RUNS" ] || break
  while read -r run attempts sha name; do
    if ! git -C "$DEVLAB_CHECK_DIR/history" cat-file -e "$sha" 2>/dev/null; then
      devlab_gitea_git "$DEVLAB_CHECK_DIR/history" fetch -q "$DEVLAB_GITEA_URL/$DEVLAB_HELLO" \
        "$sha:refs/devlab/$sha" 2>/dev/null ||
        # One that the server has really deleted can't be read by anybody.
        ! devlab_gitea_api GET "/repos/$DEVLAB_HELLO/git/commits/$sha" >/dev/null 2>&1 || SCANNED=no
    fi
    for attempt in $(seq "$attempts"); do
      if ! JOBS=$(devlab_gitea_api GET "/repos/$DEVLAB_HELLO/actions/runs/$run/attempts/$attempt/jobs" 2>/dev/null); then
        SCANNED=no
        continue
      fi
      while read -r job result; do
        [ -n "$job" ] || continue
        # A job that was skipped, or stopped before it began, has no log.
        devlab_gitea_api GET "/repos/$DEVLAB_HELLO/actions/jobs/$job/logs" >"$LOGS/$name, job $job" 2>/dev/null ||
          [[ "$result" != success && "$result" != failure ]] || SCANNED=no
      done < <(jq -r '.jobs[]? | "\(.id) \(.conclusion)"' <<<"$JOBS")
    done
  done <<<"$RUNS"
done
# leaks: "<what> in <where>" per find. A secret counts as it is and in base64, up to three times over
# (a Secret of Kubernetes has the token twice in base64) and broken into lines.
leaks() {
  python3 -I - "$STATE/token" "$DEVLAB_CHECK_DIR/history" "$LOGS" <<'PY'
import base64, os, re, subprocess, sys

def forms(word, depth=3):
    yield word
    if depth == 0:
        return
    for shift in range(3):
        # Only the characters that don't depend on what stands before and after the word.
        code = base64.b64encode(b"\0" * shift + word)
        yield from forms(code[(0, 2, 3)[shift]:(shift + len(word)) * 8 // 6], depth - 1)

with open(sys.argv[1], "rb") as file:
    token = file.read().strip()
secrets = {"the registry token": set(forms(token)), "a private age key": set(forms(b"AGE-SECRET-KEY-"))}

def search(text, where):
    joined = re.sub(rb"\s+", b"", text)
    for name, words in secrets.items():
        if any(word in text or word in joined for word in words):
            print(f"{name} in {where}")

def git(*args, data=None):
    return subprocess.run(["git", "-C", sys.argv[2], *args], input=data, stdout=subprocess.PIPE, check=True).stdout

names = {}
for line in git("rev-list", "--all", "--objects").splitlines():
    sha, _, path = line.partition(b" ")
    names[sha] = "".join(c if c.isprintable() else "?" for c in path.decode("utf-8", "replace"))[:80]
out = git("cat-file", "--batch", data=b"\n".join(names) + b"\n") if names else b""
at = 0
while at < len(out):
    end = out.index(b"\n", at)
    sha, kind, size = out[at:end].split()
    at = end + 1 + int(size) + 1
    if kind == b"commit":
        where = f"the commit {sha[:8].decode()}"
    elif kind == b"blob":
        where = f"the history of {names[sha]}"
    else:
        where = f"a name in the history ({kind.decode()} {sha[:8].decode()})"
    search(out[end + 1:at - 1], where)
for log in sorted(os.listdir(sys.argv[3])):
    with open(os.path.join(sys.argv[3], log), "rb") as file:
        # Every line begins with its time.
        search(re.sub(rb"(?m)^\d{4}-\d\d-\d\dT[\d:.]+Z ", b"", file.read()), f"the log of {log}")
PY
}
LEAKS=$(leaks 2>/dev/null) || SCANNED=no
export LEAKS SCANNED
check "the token and private age keys (AGE-SECRET-KEY-) are in no commit and in no log of a run, also not in base64" \
  'test "$SCANNED" = yes && test -z "$LEAKS"'
if [ -n "$LEAKS" ]; then
  while IFS= read -r line; do info "Found: $line"; done < <(sort -u <<<"$LEAKS" | head -n 5)
  info "In real life that secret is burned: make a new one, as in lab 8.6. Here, click Reset and start again."
elif [ "$SCANNED" != yes ]; then
  info "The Git server didn't give all of its history, runs and logs. Try again in a moment."
fi
finish
