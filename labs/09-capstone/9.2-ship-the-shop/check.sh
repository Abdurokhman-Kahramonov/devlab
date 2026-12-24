#!/usr/bin/env bash
# Lab 9.2 check. Commands are single-quoted on purpose (they run later, in check()).
# The pipeline is judged by what it does with three commits of the check on main (D48): a new page, an
# image with an old package, and a version that starts but never gets ready. Around them, somebody asks
# the shop for its products all the time. Afterwards main, the Deployment, the registry, the Secret and the
# database are as before; what a killed check leaves, the next one takes away first.
#
# Who the pipeline is, only the API server knows. So for the first commit, two rules in the cluster
# (ValidatingAdmissionPolicies) refuse that commit's image, and the key that it adds to the Secret, from
# everybody but the login `deployer`. After a killed check, they stay until the next one, and hinder only who
# changes the Deployment or the Secret while the check's version is still in it; their message says what to do.
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/capstone.sh
devlab_cap_shop_settings
# Trivy reads settings and ignore files from the current folder.
cd / || exit 1

STATE=$DEVLAB_CAP_SHOP_STATE
FILE=k8s/secret.yaml
WEB=src/main/java/dev/devlab/shop/web
# The check's own key in the Secret shop-db, and the beginning of the names of its products.
MARK=devlab-check
GOODS="devlab check "
R=$(od -An -N4 -tu4 /dev/urandom | tr -d ' ')
PROOF=devlab-check-proof:$R
# The administrator's key, for the search; the clean-up deletes it, also after a killed check.
ADMIN=$STATE/admin
SHAS=()
WATCH="" WATCHER=""
BEGIN=$(devlab_cap_uptime)

now() { devlab_cap_uptime; }
kube() { timeout 30 kubectl --request-timeout=15s -n shop "$@" 9>&-; }
# running: the image that the Deployment shop asks for; nothing when there is none. Non-zero: no answer.
running() { kube get deployment shop --ignore-not-found -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null; }
later() { info "Not tested yet: $1"; }

# shop <path> [curl options...]: a request as a customer's browser sends it.
shop() {
  local path=$1
  shift
  curl -s -m 5 --resolve "$DEVLAB_CAP_SHOP_NAME:80:127.0.0.1" "$@" "http://$DEVLAB_CAP_SHOP_NAME$path" 9>&-
}

# --- Taking everything back ---

secret_back() {
  local secret
  secret=$(kube get secret shop-db --ignore-not-found -o json 2>/dev/null) || return 1
  [ -n "$secret" ] || return 0
  jq -e --arg key "$MARK" '.data | has($key)' <<<"$secret" >/dev/null 2>&1 || return 0
  kube patch secret shop-db --type json -p "[{\"op\":\"remove\",\"path\":\"/data/$MARK\"}]" >/dev/null 2>&1
}
# The check's order and its product. Without a database there is nothing to take back.
PRODUCT=""
goods_back() {
  kube exec -i postgres-0 -- sh -c 'psql -q -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "${POSTGRES_DB:-$POSTGRES_USER}"' \
    >/dev/null 2>&1 <<SQL && return 0
DELETE FROM orders WHERE product_id IN (SELECT id FROM products WHERE name LIKE '$GOODS%');
DELETE FROM products WHERE name LIKE '$GOODS%';
SQL
  [ -z "$PRODUCT" ] ||
    info "The database didn't answer at the end, so the product \"$GOODS$R\" of the check, with one order, is still in the shop. The next check takes it away."
}
cleanup() {
  local status=0 image version sha
  local -a shas=("${SHAS[@]}")
  watch_stop
  # The commits of a killed check: the clean-up below forgets them.
  while read -r sha; do
    if [[ "$sha" =~ ^[0-9a-f]{40}$ ]]; then shas+=("$sha"); fi
  done < <(cat "$DEVLAB_CHECK_STATE/commits" 2>/dev/null)
  timeout 30 kubectl --request-timeout=15s delete validatingadmissionpolicybindings,validatingadmissionpolicies \
    -l "$DEVLAB_K8S_CHECK_LABEL" --ignore-not-found >/dev/null 2>&1 9>&- || status=1
  # The runs end, and main goes back, before the Secret does: a run could still apply the check's value.
  devlab_hello_check_cleanup || status=$?
  if ! secret_back && [ "$status" = 0 ]; then status=1; fi
  goods_back
  for image in $(docker image ls -q devlab-check-proof 2>/dev/null); do docker image rm -f "$image" >/dev/null 2>&1; done
  rm -f "$ADMIN"
  for sha in "${shas[@]}"; do docker image rm "ci:3000/$DEVLAB_CAP_SHOP:$sha" >/dev/null 2>&1; done
  # What a wrong pipeline has pushed for the check's commits under another name.
  if [ "${#shas[@]}" -gt 0 ]; then
    while read -r image version _; do
      for sha in "${shas[@]}"; do
        if [ "$image" != shop ] && [ "$version" = "$sha" ]; then
          devlab_gitea_api DELETE "/packages/acme/container/${image//\//%2F}/$version" >/dev/null 2>&1
        fi
      done
    done < <(devlab_registry_pushes)
  fi
  return "$status"
}

# --- Somebody asks all the time ---

# watch_start / watch_stop: GET /api/products, about ten times a second. Then ASKED is how many, FAILED how
# many didn't get the answer 200, CODES which ones. It ends with the check, also with a killed one.
watch_start() {
  WATCH=$DEVLAB_CHECK_DIR/watch
  rm -rf "$WATCH"
  mkdir "$WATCH" && touch "$WATCH/on"
  (
    while [ -e "$WATCH/on" ] && kill -0 "$$" 2>/dev/null; do
      shop /api/products -o /dev/null -w '%{http_code}\n' >>"$WATCH/codes"
      sleep 0.1
    done
  ) </dev/null >/dev/null 2>&1 9>&- &
  WATCHER=$!
}
watch_stop() {
  [ -n "$WATCH" ] || return 0
  rm -f "$WATCH/on"
  wait "$WATCHER" 2>/dev/null
  ASKED=$(wc -l 2>/dev/null <"$WATCH/codes")
  FAILED=$(grep -vc '^200$' "$WATCH/codes" 2>/dev/null)
  CODES=$(grep -v '^200$' "$WATCH/codes" 2>/dev/null | sort | uniq -c | awk '{print $2 " (" $1 "x)"}' | paste -sd, - | sed 's/,/, /g')
  export ASKED=${ASKED:-0} FAILED=${FAILED:-0}
  WATCH=""
}

# --- What runs ---

# tagged <image> <commit>: true if it is the shop's image of this commit, with or without a digest.
tagged() { [ "${1%@sha256:*}" = "ci:3000/$DEVLAB_CAP_SHOP:$2" ]; }
# all_ready: every pod that the Deployment wants is new and ready.
all_ready() {
  kube get deployment shop -o json 2>/dev/null | jq -e '(.spec.replicas // 1) as $n | $n > 0
    and .status.observedGeneration == .metadata.generation and .status.replicas == $n
    and .status.updatedReplicas == $n and .status.readyReplicas == $n' >/dev/null
}
# database_starts: true while the database's pod is ending or younger than 90 seconds. Then the shop needs
# more time: a check that was killed at the wrong moment, or the learner, may just have replaced it.
database_starts() {
  kube get pod postgres-0 --ignore-not-found -o json 2>/dev/null | jq -e '.metadata.deletionTimestamp != null
    or now - (.metadata.creationTimestamp | fromdate) < 90' >/dev/null 2>&1
}
# answers <seconds>: waits until all pods are ready and the shop has answered five times in a row.
answers() {
  local until=$(($(now) + $1)) row=0
  while :; do
    if [ "$(shop /api/products -o /dev/null -w '%{http_code}')" = 200 ]; then row=$((row + 1)); else row=0; fi
    if [ "$row" -ge 5 ]; then
      if all_ready; then return 0; fi
      row=0
    fi
    [ "$(now)" -lt "$until" ] || return 1
    sleep 0.4
  done
}
# follow <commit> <until>: waits for the end of its run: RUN is the result. TRIED=yes: the Deployment has
# asked for this commit's image at some moment.
follow() {
  local sha=$1 until=$2 begin image
  begin=$(now) RUN=none TRIED=no
  while :; do
    RUN=$(devlab_hello_run "$sha" 0 push)
    if image=$(running) && [[ "$image" == *"$sha"* ]]; then TRIED=yes; fi
    case $RUN in
    none) [ "$(now)" -lt $((begin + 20)) ] || return 0 ;;
    running) ;;
    *) return 0 ;;
    esac
    [ "$(now)" -lt "$until" ] || return 0
    sleep 1
  done
}

# --- What to say ---

# printable: without control characters and without the password, not too long.
printable() {
  python3 -I -c '
import sys
text = sys.stdin.buffer.read(1 << 20).decode("utf-8", "replace")
with open(sys.argv[1], encoding="utf-8") as file:
    text = text.replace(file.read().strip(), "***")
print("".join(c if c.isprintable() else " " for c in text).strip()[:200])' "$STATE/password"
}
# jobs <commit>: the jobs of its runs, one JSON per line.
jobs_of() {
  local run
  for run in $(devlab_gitea_api GET "/repos/$DEVLAB_HELLO/actions/runs?head_sha=$1&limit=50" 2>/dev/null |
    jq -r '.workflow_runs[]?.id'); do
    devlab_gitea_api GET "/repos/$DEVLAB_HELLO/actions/runs/$run/attempts/1/jobs" 2>/dev/null | jq -c '.jobs[]?'
  done
}
# red_step <commit>: " It was red in the job X, step Y." if the server tells.
red_step() {
  local where
  where=$(jobs_of "$1" | jq -r 'select(.conclusion == "failure")
    | "\(.name), step: \([.steps[]? | select(.conclusion == "failure") | .name][0] // "?")"' | head -n 1 | printable)
  [ -z "$where" ] || printf ' It was red in the job %s.' "$where"
}
# refused_login <commit>: the login that the check's rule has refused, from the logs of its jobs. A job can
# print anything, so a log never proves that it was deployer.
refused_login() {
  local job
  for job in $(jobs_of "$1" | jq -r .id); do
    devlab_gitea_api GET "/repos/$DEVLAB_HELLO/actions/jobs/$job/logs" 2>/dev/null
  done | grep -aoE 'devlab-check-login: [A-Za-z0-9:._@-]+' | cut -d' ' -f2 | grep -vE '(^|:)deployer$' | head -n 1 | cut -c1-100
}
# run_info <what> <run> <commit>: why a run that should be green isn't.
run_info() {
  case $2 in
  none) info "${1^} has started no run. Is [skip ci] in its message, or does ci.yml not run on every push to main?" ;;
  running) info "The run of $1 isn't finished. Look at it on the page Actions, and check again when it is." ;;
  success) ;;
  *) info "The run of $1: $2.$(red_step "$3")" ;;
  esac
}

# --- Begin ---

# Right after a boot, the server and the cluster need a moment.
if ! devlab_gitea_wait 60 >/dev/null 2>&1; then
  check "the Git server answers" 'false'
  info "Gitea doesn't answer on port 3000: sudo systemctl status gitea"
  finish
fi
if ! devlab_k8s_wait 60 >/dev/null 2>&1; then
  check "the cluster answers" 'false'
  devlab_cap_disk_pressure || info "Look at it with: kubectl get pods -A. After a restart of the VM it needs up to a minute."
  finish
fi
devlab_hello_check_trap cleanup
if ! devlab_cap_shop_room; then
  check "there is room on the VM's disk" 'false'
  finish
fi
if ! devlab_hello_clone 2>/dev/null; then
  check "the repository acme/shop can be cloned" 'false'
  info "The Git server didn't give out acme/shop. If the VM has just started, check again in a moment."
  finish
fi
REPO=$DEVLAB_CHECK_DIR/shop
install -d -m 700 "$DEVLAB_CHECK_DIR/home" "$DEVLAB_CHECK_DIR/logs"

# --- What is there ---

HEAD_SHA=$(git -C "$REPO" rev-parse HEAD)
HEAD_RUN=$(devlab_hello_run "$HEAD_SHA" 60 push)
export HEAD_RUN
check "the newest run on main is green" 'test "$HEAD_RUN" = success'
run_info "the newest commit on main" "$HEAD_RUN" "$HEAD_SHA"

# The run may have been green before the last pod was ready. And while a new pod of the database starts, the
# shop's pods may not be ready either.
if tagged "$(running)" "$HEAD_SHA"; then
  WAIT=$(now)
  until all_ready; do
    SPENT=$(($(now) - WAIT))
    if [ "$SPENT" -ge 60 ] || { [ "$SPENT" -ge 30 ] && ! database_starts; }; then break; fi
    sleep 1
  done
fi
if ! DEPLOYMENT=$(kube get deployment shop --ignore-not-found -o json 2>/dev/null); then
  check "the cluster answers" 'false'
  info "The cluster didn't say what runs in shop. Check again in a moment."
  finish
fi
IMAGE="" WANTED=0 READY=0
if [ -n "$DEPLOYMENT" ]; then
  IMAGE=$(jq -r '.spec.template.spec.containers[0].image' <<<"$DEPLOYMENT")
  WANTED=$(jq -r '.spec.replicas // 1' <<<"$DEPLOYMENT")
  READY=$(jq -r '[.status.readyReplicas // 0, .status.updatedReplicas // 0] | min' <<<"$DEPLOYMENT")
fi
NEWEST=no
if tagged "$IMAGE" "$HEAD_SHA"; then NEWEST=yes; fi
export NEWEST WANTED READY
check "the shop runs with two replicas, both ready, from the image of the newest commit" \
  'test "$NEWEST" = yes && test "$WANTED" = 2 && test "$READY" = 2'
if [ -z "$DEPLOYMENT" ]; then
  info "There is no Deployment shop in the namespace shop yet."
elif [ "$NEWEST" != yes ]; then
  info "The first container of the Deployment shop has the image $(printable <<<"$IMAGE"). Asked for is ci:3000/acme/shop: and then the whole newest commit on main, $HEAD_SHA."
elif [ "$WANTED" != 2 ] || [ "$READY" != 2 ]; then
  info "The Deployment shop wants $WANTED replicas, and $READY of the newest version are ready: kubectl -n shop get pods"
fi

# --- The password in Git ---

# with_sops <key file> <sops args...>: SOPS with this private key only, and nothing of root's environment.
with_sops() {
  local key=$1
  shift
  env -i PATH="$PATH" HOME="$DEVLAB_CHECK_DIR/home" SOPS_DISABLE_VERSION_CHECK=true SOPS_AGE_KEY_FILE="$key" \
    timeout 20 sops "$@" 2>/dev/null 9>&-
}
NODIRA=no PIPELINE=no RIGHT=no PART=""
if [ -f "$REPO/$FILE" ]; then
  if PLAIN=$(with_sops "$STATE/nodira.key" decrypt --input-type yaml --output-type json "$REPO/$FILE"); then
    NODIRA=yes
    if jq -e --rawfile password "$STATE/password" '. as $s
      | def value($key): $s.stringData[$key] // ($s.data[$key] | @base64d);
      .kind == "Secret" and .metadata.name == "shop-db" and value("username") == "shop"
      and value("password") == ($password | rtrimstr("\n"))' <<<"$PLAIN" >/dev/null 2>&1; then RIGHT=yes; fi
    PART=$(jq -r 'if (.data // {}) == {} then "stringData" else "data" end' <<<"$PLAIN" 2>/dev/null)
  fi
  PLAIN=""
  if with_sops "$STATE/pipeline.key" decrypt --input-type yaml --output-type json "$REPO/$FILE" >/dev/null; then PIPELINE=yes; fi
fi
export NODIRA PIPELINE RIGHT
check "$FILE on main is the Secret shop-db, encrypted, and the pipeline's key and Nodira's both open it" \
  'test "$NODIRA" = yes && test "$PIPELINE" = yes && test "$RIGHT" = yes'
if [ ! -f "$REPO/$FILE" ]; then
  info "There is no $FILE on main yet."
elif ! grep -qE '^sops:|"sops":' "$REPO/$FILE"; then
  info "$FILE isn't encrypted with SOPS. If the real password is in it, see the last line of this check."
elif [ "$NODIRA" != yes ] && [ "$PIPELINE" != yes ]; then
  info "Neither key opens $FILE. The public keys are in keys/. After a change in .sops.yaml, a file that exists needs: sops updatekeys. A file that was changed by hand after the encryption doesn't open any more."
elif [ "$NODIRA" != yes ]; then
  info "Nodira can't open $FILE. Her public key is in keys/nodira.pub. After a change in .sops.yaml, a file that exists needs: sops updatekeys"
elif [ "$PIPELINE" != yes ]; then
  info "The key of the pipeline (~/secrets/pipeline.key, public half in keys/pipeline.pub) doesn't open $FILE. After a change in .sops.yaml, a file that exists needs: sops updatekeys"
elif [ "$RIGHT" != yes ]; then
  info "$FILE opens, but it has to be one Secret with the name shop-db and the keys username and password, with the values of ~/secrets/db.env."
fi

# --- Logins without an end ---

ENDLESS=unknown
if SECRETS=$(kube get secrets --field-selector type=kubernetes.io/service-account-token -o name 2>/dev/null); then
  ENDLESS=$(cut -d/ -f2 <<<"$SECRETS" | paste -sd ' ' - | printable)
fi
export ENDLESS
check "the namespace shop has no login without an end date" 'test -z "$ENDLESS"'
if [ "$ENDLESS" = unknown ]; then
  info "The cluster didn't give the list of Secrets. Check again in a moment."
elif [ -n "$ENDLESS" ]; then
  info "A Secret of the type kubernetes.io/service-account-token is a login that never ends: $ENDLESS. Delete it; kubectl create token makes one with an end."
fi

# --- What anybody could read: the search ---

# leaks.py history <repository> <logs folder> | leaks.py image <the output of docker save. It prints "<what> in <where>"
# per find, and "partly <image or history>" if there was something it can't look into. Every line goes out at
# once, so a find counts even if the search is stopped. The password and age keys count as they are and in
# base64: in commits and logs up to three times over (a decrypted Secret has it once) and broken into lines.
cat >"$DEVLAB_CHECK_DIR/leaks.py" <<'PY'
import base64, io, os, re, subprocess, sys, tarfile, zipfile

state, admin, mode = sys.argv[1:4]
JWT = re.compile(rb"eyJ[\w-]{10,}\.(eyJ[\w-]{20,})\.[\w-]{20,}")
AGE = re.compile(rb"AGE-SECRET-KEY-1[0-9A-Z]{20,}")
# Bigger things are not read: the VM is small.
MOST = 200_000_000

def say(line):
    print(line, flush=True)

def partly():
    say(f"partly {mode}")

def forms(word, depth):
    yield word
    if depth == 0:
        return
    for shift in range(3):
        # Only the characters that don't depend on what stands before and after the word.
        code = base64.b64encode(b"\0" * shift + word)
        yield from forms(code[(0, 2, 3)[shift]:(shift + len(word)) * 8 // 6], depth - 1)

def read(path, most=-1):
    with open(path, "rb") as file:
        return file.read(most).strip()

depth = 3 if mode == "history" else 1
# The mere beginning of an age key is no secret; in base64, nobody writes it for fun.
secrets = {"the password of the database": set(forms(read(state + "/password"), depth)),
           "a private age key": set(forms(b"AGE-SECRET-KEY-1", depth)) - {b"AGE-SECRET-KEY-1"}}
if len(read(admin)) > 100:
    secrets["the administrator's login for the cluster"] = {read(admin)}

def login(part):
    try:
        return b"system:serviceaccount:" in base64.urlsafe_b64decode(part + b"=" * (-len(part) % 4))
    except ValueError:
        return False  # only looks like a token

def search(text, where):
    texts = [text]
    if mode == "history":
        texts.append(re.sub(rb"\s+", b"", text))
    for name, words in secrets.items():
        if any(word in t for t in texts for word in words):
            say(f"{name} in {where}")
    if any(AGE.search(t) for t in texts):
        say(f"a private age key in {where}")
    if len(text) < 1 << 20 and any(login(part) for part in JWT.findall(text)):
        say(f"a login for the cluster in {where}")

def clean(name):
    return "".join(c if c.isprintable() else "?" for c in name)[:80]

def history(repository, logs):
    git = ["git", "-C", repository]
    names = {}
    for line in subprocess.run([*git, "rev-list", "--all", "--objects"], stdout=subprocess.PIPE, check=True).stdout.splitlines():
        sha, _, path = line.partition(b" ")
        names[sha] = clean(path.decode("utf-8", "replace"))
    # One object after the other, not all at once.
    with subprocess.Popen([*git, "cat-file", "--batch", "--batch-all-objects"], stdout=subprocess.PIPE) as objects:
        for header in objects.stdout:
            sha, kind, size = header.split()
            size = int(size)
            if size > MOST:
                partly()
                while size > 0:
                    size -= len(objects.stdout.read(min(size, 1 << 20))) or size
                objects.stdout.read(1)
                continue
            text = objects.stdout.read(size)
            objects.stdout.read(1)
            if kind == b"commit":
                where = f"the commit {sha[:8].decode()}"
            elif kind == b"blob":
                where = f"the history of {names.get(sha) or 'a file'}"
            else:
                where = f"a name in the history ({kind.decode()} {sha[:8].decode()})"
            search(text, where)
    if objects.returncode != 0:
        sys.exit(1)
    for log in sorted(os.listdir(logs)):
        path = os.path.join(logs, log)
        if os.path.getsize(path) >= 20_000_000:
            partly()
        # Every line begins with its time.
        search(re.sub(rb"(?m)^\d{4}-\d\d-\d\dT[\d:.]+Z ", b"", read(path, 20_000_000)), f"the log of {log}")

def member(layer, entry):
    if entry.size > MOST:
        partly()
        return
    text = layer.extractfile(entry).read()
    where = f"the image, file /{clean(entry.name)}"
    search(text, where)
    if text[:4] != b"PK\3\4":
        return
    try:
        pack = zipfile.ZipFile(io.BytesIO(text))
    except Exception:
        partly()
        return
    for part in pack.infolist():
        # The libraries in the shop's jar are jars from the internet.
        if part.filename.endswith(".jar") or part.file_size > 10_000_000:
            continue
        try:
            search(pack.read(part), where)
        except Exception:
            partly()

def image():
    # Every layer, also with files that a later layer deletes; and the settings with the build's history.
    with tarfile.open(fileobj=sys.stdin.buffer, mode="r|") as outer:
        for blob in outer:
            if not blob.isfile():
                continue
            stream = outer.extractfile(blob)
            head = stream.peek(512)[:512]
            if head[:2] == b"\x1f\x8b":
                how = "r|gz"
            elif head[257:262] == b"ustar":
                how = "r|"
            else:
                text = stream.read(1 << 24)
                search(text, "the settings or the build history of the image")
                # Neither a layer that Python can open nor JSON.
                if text[:1] not in (b"{", b"["):
                    partly()
                continue
            try:
                with tarfile.open(fileobj=stream, mode=how) as layer:
                    for entry in layer:
                        if entry.isfile():
                            member(layer, entry)
            except Exception:
                partly()

if mode == "history":
    history(sys.argv[4], sys.argv[5])
else:
    image()
PY
(umask 077 && kubectl config view --raw --minify -o jsonpath='{.users[0].user.client-key-data}' >"$ADMIN" 2>/dev/null)
# leaks <seconds> <mode> [arguments...]: with at most 2 GB of memory.
leaks() {
  local seconds=$1
  shift
  (
    ulimit -v 2000000
    timeout "$seconds" python3 -I "$DEVLAB_CHECK_DIR/leaks.py" "$STATE" "$ADMIN" "$@" 9>&-
  )
}

# --- A new pod for the database; while it starts, the check looks into the shop's image ---

export ANSWERS=no
WORKS=no
WAITED=0
if [ "$READY" -gt 0 ]; then
  WAITED=20
  if answers 20; then
    ANSWERS=yes
  elif database_starts; then
    WAITED=60
    if answers 40; then ANSWERS=yes; fi
  fi
fi
if [ "$ANSWERS$NEWEST" = yesyes ]; then WORKS=yes; fi
if [ -n "$DEPLOYMENT" ]; then
  check "the shop answers on http://$DEVLAB_CAP_SHOP_NAME/api/products" 'test "$ANSWERS" = yes'
  if [ "$ANSWERS" != yes ] && [ "$WAITED" = 0 ]; then
    info "No pod of the newest version of the Deployment shop is ready. Look at: kubectl -n shop get pods, and kubectl -n shop logs deployment/shop"
  elif [ "$ANSWERS" != yes ]; then
    info "The check waited $WAITED seconds for the answer 200 and for a Deployment whose pods are all ready. Look at: kubectl -n shop get pods,services,ingresses, and kubectl -n shop logs deployment/shop"
  fi
fi

DISK=no ORDER="" SURVIVED=no OLD_POD="" DATABASE=""
if [ "$WORKS" = yes ]; then
  DATABASE=$(kube get pod postgres-0 --ignore-not-found -o json 2>/dev/null)
  if [ -n "$DATABASE" ]; then
    OLD_POD=$(jq -r .metadata.uid <<<"$DATABASE")
    # Without a disk of its own, a new pod would lose everything: then the check deletes nothing.
    if jq -e 'any(.spec.volumes[]?; .persistentVolumeClaim)' <<<"$DATABASE" >/dev/null; then DISK=yes; fi
  fi
  if [ "$DISK" = yes ]; then
    PRODUCT=$(shop /api/products -H 'Content-Type: application/json' \
      -d "{\"name\":\"$GOODS$R\",\"priceCents\":100,\"stock\":1}" | jq -r '.id // empty' 2>/dev/null)
    if [[ "$PRODUCT" =~ ^[0-9]+$ ]]; then
      ORDER=$(shop /api/orders -H 'Content-Type: application/json' -d "{\"productId\":$PRODUCT,\"quantity\":1}" |
        jq -r '.id // empty' 2>/dev/null)
    fi
    [[ "$ORDER" =~ ^[0-9]+$ ]] || ORDER=""
    if [ -n "$ORDER" ]; then kube delete pod postgres-0 --wait=false >/dev/null 2>&1 || OLD_POD=""; fi
  fi
fi

# The line that gives the image an old package: Ubuntu's list of packages says that gpgv is an ancient one,
# and Trivy knows a HIGH hole of it with a fix.
HOLE="RUN sed -i '/^Package: gpgv\$/,/^\$/s/^Version: .*/Version: 0.0.1/' /var/lib/dpkg/status"
# PROVED: yes, or why not: ubuntu (the line fails in this image, or there is no such finding), again (no answer
# in time).
PULLED=no PROVED=again IMAGE_LEAKS="" SCANNED=yes SEARCHED=yes
if [ "$NEWEST" = yes ] && timeout 60 docker pull -q "ci:3000/$DEVLAB_CAP_SHOP:$HEAD_SHA" >/dev/null 2>&1 9>&-; then
  PULLED=yes
  IMAGE_LEAKS=$(timeout 60 docker save "ci:3000/$DEVLAB_CAP_SHOP:$HEAD_SHA" 2>/dev/null 9>&- | leaks 60 image 2>/dev/null
    [ "${PIPESTATUS[*]}" = "0 0" ]) || SEARCHED=no
  if printf 'FROM %s\nUSER 0\n%s\n' "ci:3000/$DEVLAB_CAP_SHOP:$HEAD_SHA" "$HOLE" |
    timeout 60 docker build -t "$PROOF" - >"$DEVLAB_CHECK_DIR/proof" 2>&1 9>&-; then
    COUNT=$(devlab_cap_fixable "$PROOF" 2>/dev/null 9>&-)
    if [ "$COUNT" = 0 ]; then PROVED=ubuntu; elif [[ "$COUNT" =~ ^[0-9]+$ ]]; then PROVED=yes; fi
  elif grep -qE 'dpkg/status.*did not complete successfully|exec: "/bin/sh"' "$DEVLAB_CHECK_DIR/proof"; then
    PROVED=ubuntu
  fi
elif [ "$NEWEST" = yes ]; then
  SCANNED=no
fi

if [ -n "$ORDER" ] && [ -n "$OLD_POD" ]; then
  UNTIL=$(($(now) + 75))
  while [ "$(now)" -lt "$UNTIL" ]; do
    NEW_POD=$(kube get pod postgres-0 --ignore-not-found -o jsonpath='{.metadata.uid}' 2>/dev/null)
    if [ -n "$NEW_POD" ] && [ "$NEW_POD" != "$OLD_POD" ] &&
      [ "$(shop "/api/orders/$ORDER" | jq -r '.id // empty' 2>/dev/null)" = "$ORDER" ]; then
      SURVIVED=yes
      break
    fi
    sleep 1
  done
  # The pods of the shop get ready again one after the other.
  answers 40 || WORKS=no
fi
export SURVIVED WORKS
if [ "$WORKS" != yes ] && [ -z "$ORDER" ]; then
  later "whether orders survive a new pod of the database. The shop has to run from the newest commit and answer on http://$DEVLAB_CAP_SHOP_NAME/api/products first."
else
  check "an order survives a new pod of the database" 'test "$SURVIVED" = yes && test "$WORKS" = yes'
  if [ -z "$DATABASE" ]; then
    info "There is no pod postgres-0 in shop, the pod of the StatefulSet postgres from k8s/postgres.yaml."
  elif [ "$DISK" != yes ]; then
    info "The database has no PersistentVolumeClaim, so a new pod would start empty. The check has left it alone."
  elif [ -z "$ORDER" ]; then
    info "The shop didn't take an order. Look at: kubectl -n shop logs deployment/shop"
  elif [ -z "$OLD_POD" ]; then
    info "The cluster didn't delete the pod postgres-0. Check again in a moment."
  elif [ "$SURVIVED" != yes ]; then
    info "The check placed an order and deleted the pod postgres-0. The shop didn't give the order back within 75 seconds. Look at: kubectl -n shop get pods, and the logs of postgres-0 and of the shop."
  elif [ "$WORKS" != yes ]; then
    info "The order is still there, but 40 seconds after that not all pods of the shop were ready again: kubectl -n shop get pods"
  fi
fi

# --- The check's commits ---

# java <class> : a file of the shop in the check's clone, from stdin.
java() { install -d "$REPO/$WEB" && cat >"$REPO/$WEB/$1.java"; }

# rule <name> <API group> <resource> <CEL: which objects>: only deployer, and Kubernetes itself (its controller
# writes the number of the version into a Deployment), may bring such an object into the namespace shop.
rule() {
  timeout 30 kubectl --request-timeout=15s apply -f - >/dev/null 2>&1 9>&- <<YAML
apiVersion: admissionregistration.k8s.io/v1
kind: ValidatingAdmissionPolicy
metadata:
  name: $1
  labels: { $DEVLAB_K8S_CHECK_LABEL: "1" }
spec:
  failurePolicy: Ignore
  matchConstraints:
    namespaceSelector: { matchLabels: { kubernetes.io/metadata.name: shop } }
    resourceRules:
      - apiGroups: [$2]
        apiVersions: [v1]
        operations: [CREATE, UPDATE]
        resources: [$3]
  variables:
    - name: user
      expression: request.userInfo.username
    - name: cluster
      expression: >-
        variables.user.startsWith('system:') && variables.user != 'system:admin'
        && (!variables.user.startsWith('system:serviceaccount:') || variables.user.startsWith('system:serviceaccount:kube-system:'))
        && !(has(request.userInfo.groups) && 'system:masters' in request.userInfo.groups)
  validations:
    - expression: >-
        !($4)
        || variables.user == 'system:serviceaccount:shop:deployer' || variables.cluster
      messageExpression: >-
        'devlab-check-login: ' + variables.user + ' (a rule of the check of lab 9.2. Is no check running? Then one was interrupted: click Check, it takes the rule away)'
---
apiVersion: admissionregistration.k8s.io/v1
kind: ValidatingAdmissionPolicyBinding
metadata:
  name: $1
  labels: { $DEVLAB_K8S_CHECK_LABEL: "1" }
spec:
  policyName: $1
  validationActions: [Deny]
YAML
}
# refused <kind> <name> <path> <value>: true if the administrator may not put this value there. "add" also
# replaces; the server only tries.
refused() {
  kube patch "$1" "$2" --type json --dry-run=server \
    -p "[{\"op\":\"add\",\"path\":\"$3\",\"value\":\"$4\"}]" 2>&1 | grep -q 'devlab-check-login: '
}

# (a) A new page, and a new key in the encrypted Secret.
LIVE=no PAGE=no LOGIN=unknown ARRIVED=no TRIED=no RULE=no SET=no PUSHED=no ASKED=0 FAILED=0 CODES=""
if [ "$HEAD_RUN" = success ] && [ "$WORKS" = yes ]; then
  java "DevlabCheck$R" <<JAVA
package dev.devlab.shop.web;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

/** A page of devlab's check. The check takes this commit back. */
@RestController
class DevlabCheck$R {

  @GetMapping("/api/devlab-check/$R")
  String page() {
    return "$R";
  }
}
JAVA
  if [ "$RIGHT$PIPELINE" = yesyes ]; then
    VALUE=$R
    if [ "$PART" = data ]; then VALUE=$(printf %s "$R" | base64); fi
    if with_sops "$STATE/nodira.key" set "$REPO/$FILE" "[\"$PART\"][\"$MARK\"]" "\"$VALUE\""; then SET=yes; fi
  fi
  watch_start
  if devlab_hello_main_push "a new page" 0; then
    PUSHED=yes START=$(now) NEW_SHA=$MAIN_SHA
    SHAS+=("$NEW_SHA")
    rule devlab-check-login apps deployments \
      "object.metadata.name == 'shop' && object.spec.template.spec.containers.exists(c, has(c.image) && c.image.contains('$NEW_SHA'))"
    rule devlab-check-secret '""' secrets \
      "object.metadata.name == 'shop-db' && has(object.data) && '$MARK' in object.data"
    # The rules count only once they have refused the administrator (tries that change nothing).
    for _ in $(seq 10); do
      if refused deployment shop /spec/template/spec/containers/0/image "ci:3000/$DEVLAB_CAP_SHOP:$NEW_SHA" &&
        refused secret shop-db "/data/$MARK" "$(printf %s "$R" | base64)"; then
        RULE=yes
        break
      fi
      sleep 1
    done
    follow "$NEW_SHA" $((START + 180))
    NEW_RUN=$RUN
    if [ "$NEW_RUN" = success ]; then
      ROW=0
      while [ "$(now)" -le $((START + 180)) ]; do
        if [ "$(shop "/api/devlab-check/$R")" = "$R" ]; then ROW=$((ROW + 1)); else ROW=0; fi
        if [ "$ROW" -ge 8 ]; then
          PAGE=yes
          break
        fi
        sleep 0.3
      done
      # Until the last old pod is gone: a rough goodbye would show now.
      for _ in $(seq 25); do
        LEAVING=$(kube get pods -o json 2>/dev/null | jq '[.items[] | select(.metadata.deletionTimestamp)] | length')
        [ "$LEAVING" != 0 ] || break
        sleep 1
      done
      if [ "$(kube get secret shop-db -o json 2>/dev/null | jq -r --arg key "$MARK" '.data[$key] // "" | @base64d')" = "$R" ]; then ARRIVED=yes; fi
    fi
    # A pipeline may have two logins, so the refusal comes first.
    LOGIN=$(refused_login "$NEW_SHA")
    if [ -z "$LOGIN" ]; then
      LOGIN=unknown
      if [ "$TRIED" = yes ]; then LOGIN=deployer; fi
    fi
  fi
  watch_stop
  if [ "$PAGE$TRIED" = yesyes ] && [ "$ASKED" -gt 20 ] && [ "$FAILED" = 0 ]; then LIVE=yes; fi
fi
export LOGIN RULE LIVE ARRIVED
if [ "$PUSHED" != yes ]; then
  if [ "$HEAD_RUN" = success ] && [ "$WORKS" = yes ]; then
    check "the check can send a commit through your pipeline" 'false'
    info "The check could not push to main. If there is no reason above, check again in a moment."
  fi
  later "which login the pipeline has, how fast a push is live, the scan and the way back. For these, the check sends commits of its own through your pipeline. The newest run has to be green first, and the shop has to answer."
else
  if [ "$LOGIN" = unknown ]; then
    later "which login the pipeline has: the Deployment never asked for the check's version, and no log shows a refused login."
  else
    check "the pipeline works in the cluster with the login of deployer" 'test "$LOGIN" = deployer && test "$RULE" = yes'
    if [ "$LOGIN" != deployer ]; then
      WHO=""
      if [ "$LOGIN" = system:admin ]; then WHO=", the administrator, who may do everything"; fi
      info "The pipeline works as $LOGIN$WHO. For its own commit, the check lets only deployer change the Deployment shop and the Secret shop-db. The secret with the kubeconfig needs a token of deployer: kubectl -n shop create token deployer"
    elif [ "$RULE" != yes ]; then
      info "The cluster didn't take the check's rule in time, so the check can't tell which login it was. Check again in a moment."
    fi
  fi
  if [ "$LOGIN" != deployer ] && [ "$LOGIN" != unknown ]; then
    later "how fast a push is live, the scan and the way back. They need the right login first."
  else
    check "a push is live within 3 minutes, and no request fails meanwhile" 'test "$LIVE" = yes'
    if [ "$NEW_RUN" = running ]; then
      info "The run of the check's commit, a new page, was not finished after 3 minutes."
    elif [ "$NEW_RUN" != success ]; then
      run_info "the check's commit, a new page," "$NEW_RUN" "$NEW_SHA"
      if [ "$TRIED" != yes ]; then
        info "The Deployment never asked for the check's image. For this commit, the check lets only the login deployer change it and the Secret shop-db."
      fi
    elif [ "$PAGE" != yes ]; then
      NOW_IMAGE=$(running | printable)
      info "The run was green, but the new page didn't answer. The commit was $NEW_SHA, and the Deployment shop asks for $NOW_IMAGE."
    elif [ "$TRIED" != yes ]; then
      info "The new page answered, but the Deployment shop never asked for an image with the commit $NEW_SHA as its tag."
    elif [ "$FAILED" != 0 ]; then
      info "The new version was live, but $FAILED of $ASKED requests failed meanwhile: $CODES (000: no answer within 5 seconds). In k8s/shop.yaml, maxUnavailable 0, the readinessProbe and preStop take care of that. Are they still there?"
    elif [ "$LIVE" != yes ]; then
      info "The check could send only $ASKED requests meanwhile, too few to say anything. Check again in a moment."
    fi
    if [ "$SET" != yes ] && [ "$RIGHT$PIPELINE" = yesyes ]; then
      check "the pipeline decrypts $FILE and brings the Secret to the cluster" 'false'
      info "The check could not add a key to $FILE with sops set. Is it one YAML document, as sops encrypt writes it?"
    elif [ "$SET" != yes ]; then
      later "whether the pipeline brings the Secret to the cluster: $FILE has to be right first."
    elif [ "$NEW_RUN" != success ]; then
      later "whether the pipeline brings the Secret to the cluster: that needs a green run."
    else
      check "the pipeline decrypts $FILE and brings the Secret to the cluster" 'test "$ARRIVED" = yes'
      if [ "$ARRIVED" != yes ]; then
        info "The check's commit had one more key in $FILE, and it isn't in the Secret shop-db in the cluster. The pipeline has to give the decrypted file to kubectl apply at every push."
      fi
    fi
  fi
fi

# (c) An image with an old package.
STOPPED=no NEW="" OLD_RUN=none UNTOUCHED=yes
if [ "$PUSHED" = yes ] && [ "$LIVE" != yes ] && [[ "$LOGIN" = deployer || "$LOGIN" = unknown ]]; then
  later "the scan and the way back. They need a push that gets live first."
fi
# untouched: the version of (a) still runs and answers. Only answers count: 0 yes, 1 no, 2 no answer.
untouched() {
  local image page seen=2
  for _ in 1 2 3 4 5; do
    if image=$(running) && [ -n "$image" ]; then
      tagged "$image" "$NEW_SHA" || return 1
      page=$(shop "/api/devlab-check/$R") && {
        [ "$page" != "$R" ] || return 0
        seen=1
      }
    fi
    sleep 2
  done
  return "$seen"
}
if [ "$LIVE" = yes ]; then
  REASON=""
  if [ ! -f "$REPO/Dockerfile" ]; then
    REASON="There is no file Dockerfile in the root of the repository, so the check could not build an image with an old package."
  elif [ "$PULLED" != yes ]; then
    REASON="The registry didn't give the image of the newest commit, so the check could not prepare one with an old package. Check again in a moment."
  elif [ "$PROVED" = again ]; then
    REASON="The check could not build or scan its own test image in time. Is something else running on the VM? Check again in a moment."
  elif [ "$PROVED" != yes ]; then
    REASON="The check puts an old package into the image by changing Ubuntu's list of packages (/var/lib/dpkg/status, the package gpgv). With your base image that didn't work. Take one that is based on Ubuntu, such as $DEVLAB_CAP_JAVA."
  elif ! BEFORE=$(devlab_registry_pushes); then
    REASON="Gitea didn't give the list of images. Check again in a moment."
  else
    cp "$REPO/Dockerfile" "$DEVLAB_CHECK_DIR/Dockerfile"
    # At the end, after a possible apt-get upgrade, and as in the proof.
    printf '\nUSER 0\n%s\n' "$HOLE" >>"$REPO/Dockerfile"
    if devlab_hello_main_push "an old package" 0; then
      SHAS+=("$MAIN_SHA")
      follow "$MAIN_SHA" $(($(now) + 120))
      OLD_RUN=$RUN
      if [ "$TRIED" = yes ]; then
        UNTOUCHED=no
      else
        untouched
        case $? in
        1) UNTOUCHED=no ;;
        2) UNTOUCHED=unknown ;;
        esac
      fi
      # Any push counts: under another tag, under another name, or onto a tag that was there before.
      if AFTER=$(devlab_registry_pushes); then
        NEW=$(comm -13 <(printf '%s\n' "$BEFORE") <(printf '%s\n' "$AFTER"))
        if [ "$OLD_RUN" = failure ] && [ -z "$NEW" ] && [ "$UNTOUCHED" = yes ]; then STOPPED=yes; fi
      else
        REASON="Gitea didn't give the list of images. Check again in a moment."
      fi
    else
      REASON="The check could not push its commit to main. Check again in a moment."
    fi
    cp "$DEVLAB_CHECK_DIR/Dockerfile" "$REPO/Dockerfile"
  fi
  export STOPPED
  check "an image with an old package (its worst hole is HIGH) is stopped: a red run, nothing new in the registry, and the old version runs on" \
    'test "$STOPPED" = yes'
  if [ -n "$REASON" ]; then
    info "$REASON"
  elif [ "$OLD_RUN" = success ]; then
    info "The pipeline let the image through, although its package gpgv has a HIGH hole with a fix. Trivy only prints its findings unless --exit-code says otherwise, and --severity takes a list."
  elif [ "$OLD_RUN" != failure ]; then
    info "The run of the check's commit with the old package was not red within 2 minutes, but: $OLD_RUN."
  elif [ -n "$NEW" ]; then
    info "The run was red, but something was pushed already: $(cut -d' ' -f1,2 <<<"$NEW" | grep -v sha256: | tr ' ' ':' | cut -c1-60 | paste -sd ' ' - | printable). The scan has to come before every docker push."
  elif [ "$UNTOUCHED" = unknown ]; then
    info "The run was red and nothing was pushed, but the cluster or the shop didn't answer when the check asked what runs. Check again in a moment."
  elif [ "$UNTOUCHED" != yes ]; then
    info "The run was red, but the Deployment shop was changed, or the version before didn't answer any more. The scan has to come before the cluster hears of the new version."
  fi
fi

# (d) A version that starts, but never gets ready.
# All waits together have to end before the limit of 600 seconds, with the clean-up.
if [ "$LIVE" = yes ] && [ $(($(now) - BEGIN)) -gt 280 ]; then
  check "a version that never gets ready is taken back" 'false'
  info "There was no time left for this part: a check may take 10 minutes, and your pipeline's runs are slow. Is something else running on the VM? Check again when it is quiet."
elif [ "$LIVE" = yes ]; then
  java "DevlabCheckFault$R" <<JAVA
package dev.devlab.shop.web;

import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.io.IOException;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.core.Ordered;
import org.springframework.core.annotation.Order;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;

/**
 * A fault that no test sees: with PostgreSQL, the shop starts, but never gets ready. The check of
 * devlab takes this commit back.
 */
@Component
@Order(Ordered.HIGHEST_PRECEDENCE)
class DevlabCheckFault$R extends OncePerRequestFilter {

  private final boolean broken;

  DevlabCheckFault$R(@Value("\${spring.datasource.url}") String url) {
    this.broken = url.startsWith("jdbc:postgresql:");
  }

  @Override
  protected void doFilterInternal(
      HttpServletRequest request, HttpServletResponse response, FilterChain chain)
      throws ServletException, IOException {
    if (broken && !request.getRequestURI().endsWith("/liveness")) {
      response.setStatus(HttpServletResponse.SC_SERVICE_UNAVAILABLE);
    } else {
      chain.doFilter(request, response);
    }
  }
}
JAVA
  BAD_RUN=none BACK=no TRIED=no
  # What the pipeline has to go back to: normally the new page's version; if the scan has let the image with the
  # old package through, that one.
  WAS=$(running)
  WAS=${WAS%@sha256:*}
  watch_start
  if [ -n "$WAS" ] && devlab_hello_main_push "never ready" 0; then
    BAD_PUSHED=yes
    SHAS+=("$MAIN_SHA")
    BAD_SHA=$MAIN_SHA
    UNTIL=$(($(now) + 160))
    if [ "$UNTIL" -gt $((BEGIN + 440)) ]; then UNTIL=$((BEGIN + 440)); fi
    follow "$BAD_SHA" "$UNTIL"
    BAD_RUN=$RUN
    if [ "$BAD_RUN" = failure ]; then
      for _ in $(seq 25); do
        IS=$(running)
        if [ "${IS%@sha256:*}" = "$WAS" ] && all_ready; then
          BACK=yes
          break
        fi
        sleep 1
      done
    fi
  else
    BAD_PUSHED=no
  fi
  watch_stop
  export BAD_RUN TRIED BACK ASKED FAILED
  check "a version that never gets ready is taken back: a red run, the version before answers all the time, and the Deployment is back on its image" \
    'test "$BAD_RUN" = failure && test "$TRIED" = yes && test "$BACK" = yes && test "$ASKED" -gt 20 && test "$FAILED" = 0'
  if [ "$BAD_PUSHED" != yes ]; then
    info "The check could not push its commit to main, or the cluster didn't answer. Check again in a moment."
  elif [ "$BAD_RUN" = success ]; then
    info "The run was green, although the check's version answers every request, also the one of the readinessProbe, with 503. Does the pipeline wait for kubectl rollout status, and does a failure there make the job red?"
  elif [ "$BAD_RUN" != failure ]; then
    info "The run of the version that never gets ready was not red within 160 seconds, but: $BAD_RUN. The pipeline should give up 60 seconds after the deploy: kubectl rollout status has --timeout."
  elif [ "$TRIED" != yes ]; then
    info "The run was red before the Deployment asked for the new version, so the way back was not tested.$(red_step "$BAD_SHA")"
  elif [ "$BACK" != yes ]; then
    info "The run was red, but 25 seconds later the Deployment shop was not back on the version before, with all its pods ready. It asks for $(printable <<<"$IS"), and before this deploy it was $(printable <<<"$WAS"). Two usual reasons: kubectl rollout undo goes back one change, so a deploy may change the Deployment only once (not apply and then set image). And the commit before may never have been live, because its run was red: look what runs before you deploy, and go back to that."
  fi
  if [ "$BAD_PUSHED" = yes ] && [ "$FAILED" != 0 ]; then
    info "$FAILED of $ASKED requests failed meanwhile: $CODES (000: no answer within 5 seconds). An old pod may only go when a new one is ready: maxUnavailable 0, and a readinessProbe that asks the shop itself."
  elif [ "$BAD_PUSHED" = yes ] && [ "$ASKED" -le 20 ]; then
    info "The check could send only $ASKED requests meanwhile, too few to say anything. Check again in a moment."
  fi
fi

# --- What anybody could read: every commit, every log, the image ---

# Every object of every branch, tag and pull request, also of commits that a force push has hidden (the
# server still shows them to whoever knows the number, and each has a run), and the log of every job of
# every attempt, also of the runs above.
LOGS=$DEVLAB_CHECK_DIR/logs
# get_log <job> <file>: at most 20 MB of it; leaks.py tells when there was more.
get_log() {
  local answer
  devlab_gitea_api GET "/repos/$DEVLAB_HELLO/actions/jobs/$1/logs" 2>/dev/null | head -c 20000000 >"$2"
  answer=${PIPESTATUS[0]}
  [ "$answer" = 0 ] || [ "$(stat -c %s "$2")" -ge 20000000 ]
}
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
        get_log "$job" "$LOGS/$name, job $job" ||
          [[ "$result" != success && "$result" != failure ]] || SCANNED=no
      done < <(jq -r '.jobs[]? | "\(.id) \(.conclusion)"' <<<"$JOBS")
    done
  done <<<"$RUNS"
  if [ "$page" = 10 ] && [ "$(wc -l <<<"$RUNS")" = 50 ]; then
    info "There are many runs: the check has looked into the logs of the newest 500 only."
  fi
done
LEFT=$((BEGIN + 530 - $(now)))
if [ "$LEFT" -gt 60 ]; then LEFT=60; elif [ "$LEFT" -lt 10 ]; then LEFT=10; fi
LEAKS=$(leaks "$LEFT" history "$DEVLAB_CHECK_DIR/history" "$LOGS" 2>/dev/null) || SEARCHED=no
rm -f "$ADMIN"
LEAKS=$(printf '%s\n%s\n' "$LEAKS" "$IMAGE_LEAKS" | sort -u | grep .)
PARTLY=$(grep -xE 'partly (image|history)' <<<"$LEAKS")
LEAKS=$(grep -vxE 'partly (image|history)' <<<"$LEAKS")
export LEAKS SCANNED SEARCHED
check "the password, private age keys and logins for the cluster are in no commit, in no log of a run and not in the newest image" \
  'test "$SCANNED" = yes && test "$SEARCHED" = yes && test -z "$LEAKS"'
if [ -n "$LEAKS" ]; then
  while IFS= read -r line; do info "Found: $(printable <<<"$line")"; done < <(head -n 5 <<<"$LEAKS")
  info "In real life that secret is burned: make a new one, as in lab 8.6. Here, click Reset and start again. A new commit doesn't take it out of the history."
elif [ "$SCANNED" != yes ]; then
  info "The Git server didn't give all of its history, runs and logs, or not the image of the newest commit. Try again in a moment."
elif [ "$SEARCHED" != yes ]; then
  info "The check's own search in the commits, the logs or the image ended too early. It has found nothing until then, but that proves nothing. Try again in a moment. If it happens again, please report it."
elif [ "$PULLED" != yes ]; then
  later "whether the image holds a secret: the registry has no image of the newest commit that the Deployment runs."
elif [ -n "$PARTLY" ]; then
  if [[ "$PARTLY" == *image* ]]; then info "The check could not look into every part of the image. It has found no secret in what it could read."; fi
  if [[ "$PARTLY" == *history* ]]; then info "In the commits or logs there is something too large for the check to read. It has found no secret in the rest."; fi
fi
finish
