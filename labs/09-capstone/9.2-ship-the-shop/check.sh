#!/usr/bin/env bash
# Lab 9.2 check. Commands are single-quoted on purpose (they run later, in check()).
# The pipeline is judged by what it does with three commits of the check on main (D48): a new page, an
# image with an old package, and a version that starts but never gets ready. Around them, somebody asks
# the shop for its products all the time. Afterwards main, the Deployment, the registry, the Secret and the
# database are as before; what a killed check leaves, the next one takes away first.
#
# Who the pipeline is, only the API server knows. So for the first commit, a rule in the cluster (a
# ValidatingAdmissionPolicy) refuses that commit's image from everybody but the login `deployer`. It fits
# only this one image, so a rule that a killed check has left stops nobody's work.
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
SHAS=()
WATCH="" WATCHER=""
BEGIN=$(devlab_cap_uptime)

now() { devlab_cap_uptime; }
kube() { timeout 30 kubectl --request-timeout=15s -n shop "$@" 9>&-; }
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
goods_back() {
  kube exec -i postgres-0 -- sh -c 'psql -q -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "${POSTGRES_DB:-$POSTGRES_USER}"' \
    >/dev/null 2>&1 <<SQL || true
DELETE FROM orders WHERE product_id IN (SELECT id FROM products WHERE name LIKE '$GOODS%');
DELETE FROM products WHERE name LIKE '$GOODS%';
SQL
}
cleanup() {
  local status=0 image version sha
  watch_stop
  timeout 30 kubectl --request-timeout=15s delete validatingadmissionpolicybindings,validatingadmissionpolicies \
    -l "$DEVLAB_K8S_CHECK_LABEL" --ignore-not-found >/dev/null 2>&1 9>&- || status=1
  # The runs end, and main goes back, before the Secret does: a run could still apply the check's value.
  devlab_hello_check_cleanup || status=$?
  if ! secret_back && [ "$status" = 0 ]; then status=1; fi
  goods_back
  for image in $(docker image ls -q devlab-check-proof 2>/dev/null); do docker image rm -f "$image" >/dev/null 2>&1; done
  for sha in "${SHAS[@]}"; do docker image rm "ci:3000/$DEVLAB_CAP_SHOP:$sha" >/dev/null 2>&1; done
  # What a wrong pipeline has pushed for the check's commits under another name.
  if [ "${#SHAS[@]}" -gt 0 ]; then
    while read -r image version _; do
      for sha in "${SHAS[@]}"; do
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
    if image=$(devlab_hello_running shop) && [[ "$image" == *"$sha"* ]]; then TRIED=yes; fi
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
# refused_login <commit>: the login that the check's rule has refused, from the logs of its jobs.
refused_login() {
  local job
  for job in $(jobs_of "$1" | jq -r .id); do
    devlab_gitea_api GET "/repos/$DEVLAB_HELLO/actions/jobs/$job/logs" 2>/dev/null
  done | grep -aoE 'devlab-check-login: [A-Za-z0-9:._@-]+' | head -n 1 | cut -d' ' -f2 | cut -c1-100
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
  info "Look at it with: kubectl get pods -A. After a restart of the VM it needs up to a minute."
  finish
fi
devlab_hello_check_trap cleanup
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

# leaks.py history <repository> <logs folder> | leaks.py image <the output of docker save: "<what> in <where>" per
# find, or "partly" if there was something it can't look into. A secret counts as it is and in base64: in
# commits and logs up to three times over (a decrypted Secret has it once) and broken into lines.
cat >"$DEVLAB_CHECK_DIR/leaks.py" <<'PY'
import base64, io, os, re, subprocess, sys, tarfile, zipfile

state, admin, mode = sys.argv[1:4]
JWT = re.compile(rb"eyJ[\w-]{10,}\.(eyJ[\w-]{20,})\.[\w-]{20,}")

def forms(word, depth):
    yield word
    if depth == 0:
        return
    for shift in range(3):
        # Only the characters that don't depend on what stands before and after the word.
        code = base64.b64encode(b"\0" * shift + word)
        yield from forms(code[(0, 2, 3)[shift]:(shift + len(word)) * 8 // 6], depth - 1)

def read(path):
    with open(path, "rb") as file:
        return file.read().strip()

depth = 3 if mode == "history" else 1
secrets = {"the password of the database": set(forms(read(state + "/password"), depth)),
           "a private age key": set(forms(b"AGE-SECRET-KEY-", depth))}
if len(read(admin)) > 100:
    secrets["the administrator's login for the cluster"] = {read(admin)}

def search(text, where):
    texts = [text]
    if mode == "history":
        texts.append(re.sub(rb"\s+", b"", text))
    for name, words in secrets.items():
        if any(word in t for t in texts for word in words):
            print(f"{name} in {where}")
    if len(text) < 1 << 20:
        for part in JWT.findall(text):
            if b"system:serviceaccount:" in base64.urlsafe_b64decode(part + b"=" * (-len(part) % 4)):
                print(f"a login for the cluster in {where}")
                break

def clean(name):
    return "".join(c if c.isprintable() else "?" for c in name)[:80]

def history(repository, logs):
    def git(*args, data=None):
        return subprocess.run(["git", "-C", repository, *args], input=data, stdout=subprocess.PIPE, check=True).stdout
    names = {}
    for line in git("rev-list", "--all", "--objects").splitlines():
        sha, _, path = line.partition(b" ")
        names[sha] = clean(path.decode("utf-8", "replace"))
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
    for log in sorted(os.listdir(logs)):
        # Every line begins with its time.
        search(re.sub(rb"(?m)^\d{4}-\d\d-\d\dT[\d:.]+Z ", b"", read(os.path.join(logs, log))), f"the log of {log}")

def member(text, name):
    where = f"the image, file /{clean(name)}"
    search(text, where)
    if text[:4] == b"PK\3\4":
        try:
            with zipfile.ZipFile(io.BytesIO(text)) as pack:
                for part in pack.infolist():
                    # The libraries in the shop's jar are jars from the internet.
                    if not part.filename.endswith(".jar") and part.file_size < 10_000_000:
                        search(pack.read(part), where)
        except (zipfile.BadZipFile, RuntimeError, NotImplementedError):
            print("partly")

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
                    print("partly")
                continue
            with tarfile.open(fileobj=stream, mode=how) as layer:
                for entry in layer:
                    if entry.isfile():
                        member(layer.extractfile(entry).read(), entry.name)

if mode == "history":
    history(sys.argv[4], sys.argv[5])
else:
    image()
PY
ADMIN=$DEVLAB_CHECK_DIR/admin
(umask 077 && kubectl config view --raw --minify -o jsonpath='{.users[0].user.client-key-data}' >"$ADMIN" 2>/dev/null)
leaks() { timeout 60 python3 -I "$DEVLAB_CHECK_DIR/leaks.py" "$STATE" "$ADMIN" "$@" 9>&-; }

# --- A new pod for the database; while it starts, the check looks into the shop's image ---

export ANSWERS=no
WORKS=no
if [ "$READY" -gt 0 ] && answers 20; then ANSWERS=yes; fi
if [ "$ANSWERS$NEWEST" = yesyes ]; then WORKS=yes; fi
if [ -n "$DEPLOYMENT" ]; then
  check "the shop answers on http://$DEVLAB_CAP_SHOP_NAME/api/products" 'test "$ANSWERS" = yes'
  if [ "$ANSWERS" != yes ]; then
    info "The check waited 20 seconds for the answer 200 and for a Deployment whose pods are all ready. Look at: kubectl -n shop get pods,services,ingresses, and kubectl -n shop logs deployment/shop"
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
PULLED=no PROVED=no IMAGE_LEAKS="" SCANNED=yes PARTLY=no
if [ "$NEWEST" = yes ] && timeout 60 docker pull -q "ci:3000/$DEVLAB_CAP_SHOP:$HEAD_SHA" >/dev/null 2>&1 9>&-; then
  PULLED=yes
  IMAGE_LEAKS=$(timeout 60 docker save "ci:3000/$DEVLAB_CAP_SHOP:$HEAD_SHA" 2>/dev/null 9>&- | leaks image 2>/dev/null
    [ "${PIPESTATUS[*]}" = "0 0" ]) || PARTLY=yes
  if printf 'FROM %s\nUSER 0\n%s\n' "ci:3000/$DEVLAB_CAP_SHOP:$HEAD_SHA" "$HOLE" |
    timeout 60 docker build -q -t "$PROOF" - >/dev/null 2>&1 9>&-; then
    COUNT=$(devlab_cap_fixable "$PROOF" 2>/dev/null 9>&-)
    if [ "${COUNT:-0}" -gt 0 ] 2>/dev/null; then PROVED=yes; fi
  fi
fi

if [ -n "$ORDER" ] && [ -n "$OLD_POD" ]; then
  UNTIL=$(($(now) + 75))
  while [ "$(now)" -lt "$UNTIL" ]; do
    if [ "$(kube get pod postgres-0 --ignore-not-found -o jsonpath='{.metadata.uid}' 2>/dev/null)" != "$OLD_POD" ] &&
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
    kubectl --request-timeout=15s apply -f - >/dev/null 2>&1 9>&- <<YAML
apiVersion: admissionregistration.k8s.io/v1
kind: ValidatingAdmissionPolicy
metadata:
  name: devlab-check-login
  labels: { $DEVLAB_K8S_CHECK_LABEL: "1" }
spec:
  failurePolicy: Ignore
  matchConstraints:
    namespaceSelector: { matchLabels: { kubernetes.io/metadata.name: shop } }
    resourceRules:
      - apiGroups: [apps]
        apiVersions: [v1]
        operations: [CREATE, UPDATE]
        resources: [deployments]
  variables:
    - name: user
      expression: request.userInfo.username
    - name: cluster
      # Kubernetes itself: the controller writes the number of the version into the Deployment.
      expression: >-
        variables.user.startsWith('system:') && variables.user != 'system:admin'
        && (!variables.user.startsWith('system:serviceaccount:') || variables.user.startsWith('system:serviceaccount:kube-system:'))
        && !(has(request.userInfo.groups) && 'system:masters' in request.userInfo.groups)
  validations:
    - expression: >-
        !object.spec.template.spec.containers.exists(c, has(c.image) && c.image.contains('$NEW_SHA'))
        || variables.user == 'system:serviceaccount:shop:deployer' || variables.cluster
      messageExpression: "'devlab-check-login: ' + variables.user"
---
apiVersion: admissionregistration.k8s.io/v1
kind: ValidatingAdmissionPolicyBinding
metadata:
  name: devlab-check-login
  labels: { $DEVLAB_K8S_CHECK_LABEL: "1" }
spec:
  policyName: devlab-check-login
  validationActions: [Deny]
YAML
    # The rule counts only once it has refused the administrator (a try that changes nothing).
    for _ in $(seq 10); do
      if kube patch deployment shop --type json --dry-run=server -p "[{\"op\":\"replace\",
        \"path\":\"/spec/template/spec/containers/0/image\",\"value\":\"ci:3000/$DEVLAB_CAP_SHOP:$NEW_SHA\"}]" 2>&1 |
        grep -q 'devlab-check-login: '; then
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
    if [ "$TRIED" = yes ]; then
      LOGIN=deployer
    else
      LOGIN=$(refused_login "$NEW_SHA")
      LOGIN=${LOGIN:-unknown}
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
    later "which login the pipeline has: it never asked the cluster for the check's version."
  else
    check "the pipeline works in the cluster with the login of deployer" 'test "$LOGIN" = deployer && test "$RULE" = yes'
    if [ "$LOGIN" != deployer ]; then
      WHO=""
      if [ "$LOGIN" = system:admin ]; then WHO=", the administrator, who may do everything"; fi
      info "The pipeline works as $LOGIN$WHO. For its own version, the check lets only deployer in. The secret with the kubeconfig needs a token of deployer: kubectl -n shop create token deployer"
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
        info "The Deployment never asked for the check's image. For this commit, the check lets only the login deployer bring it."
      fi
    elif [ "$PAGE" != yes ]; then
      NOW_IMAGE=$(devlab_hello_running shop | printable)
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
FROM=$(grep -niE '^[[:space:]]*FROM[[:space:]]' "$REPO/Dockerfile" 2>/dev/null | tail -n 1 | cut -d: -f1)
if [ "$LIVE" = yes ]; then
  REASON=""
  if [ -z "$FROM" ]; then
    REASON="There is no Dockerfile with a line FROM in the root of the repository, so the check could not build an image with an old package."
  elif [ "$PULLED" != yes ]; then
    REASON="The registry didn't give the image of the newest commit, so the check could not prepare one with an old package. Check again in a moment."
  elif [ "$PROVED" != yes ]; then
    REASON="The check puts an old package into the image by changing Ubuntu's list of packages (/var/lib/dpkg/status, the package gpgv). With your base image that didn't work. Take one that is based on Ubuntu, such as $DEVLAB_CAP_JAVA."
  elif ! BEFORE=$(devlab_registry_pushes); then
    REASON="Gitea didn't give the list of images. Check again in a moment."
  else
    cp "$REPO/Dockerfile" "$DEVLAB_CHECK_DIR/Dockerfile"
    {
      head -n "$FROM" "$DEVLAB_CHECK_DIR/Dockerfile"
      printf 'USER 0\n%s\n' "$HOLE"
      tail -n +$((FROM + 1)) "$DEVLAB_CHECK_DIR/Dockerfile"
    } >"$REPO/Dockerfile"
    if devlab_hello_main_push "an old package" 0; then
      SHAS+=("$MAIN_SHA")
      follow "$MAIN_SHA" $(($(now) + 120))
      OLD_RUN=$RUN
      if [ "$TRIED" = yes ] || ! tagged "$(devlab_hello_running shop)" "$NEW_SHA" ||
        [ "$(shop "/api/devlab-check/$R")" != "$R" ]; then UNTOUCHED=no; fi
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
  elif [ "$UNTOUCHED" != yes ]; then
    info "The run was red, but the Deployment shop was changed, or the version before didn't answer any more. The scan has to come before the cluster hears of the new version."
  fi
fi

# (d) A version that starts, but never gets ready.
if [ "$LIVE" = yes ] && [ $(($(now) - BEGIN)) -gt 340 ]; then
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
  WAS=$(devlab_hello_running shop)
  WAS=${WAS%@sha256:*}
  watch_start
  if [ -n "$WAS" ] && devlab_hello_main_push "never ready" 0; then
    BAD_PUSHED=yes
    SHAS+=("$MAIN_SHA")
    BAD_SHA=$MAIN_SHA
    follow "$BAD_SHA" $(($(now) + 160))
    BAD_RUN=$RUN
    if [ "$BAD_RUN" = failure ]; then
      for _ in $(seq 25); do
        IS=$(devlab_hello_running shop)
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
    info "The run was red, but 25 seconds later the Deployment shop was not back on the version before, with all its pods ready. It asks for $(printable <<<"$IS")."
  fi
  if [ "$BAD_PUSHED" = yes ] && [ "$FAILED" != 0 ]; then
    info "$FAILED of $ASKED requests failed meanwhile: $CODES (000: no answer within 5 seconds). An old pod may only go when a new one is ready: maxUnavailable 0, and a readinessProbe that asks the shop itself."
  fi
fi

# --- What anybody could read: every commit, every log, the image ---

# Every object of every branch, tag and pull request, also of commits that a force push has hidden (the
# server still shows them to whoever knows the number, and each has a run), and the log of every job of
# every attempt, also of the runs above.
LOGS=$DEVLAB_CHECK_DIR/logs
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
LEAKS=$(leaks history "$DEVLAB_CHECK_DIR/history" "$LOGS" 2>/dev/null) || SCANNED=no
LEAKS=$(printf '%s\n%s\n' "$LEAKS" "$IMAGE_LEAKS" | sort -u | grep .)
if grep -qx partly <<<"$LEAKS"; then PARTLY=yes; fi
LEAKS=$(grep -vx partly <<<"$LEAKS")
export LEAKS SCANNED
check "the password, private age keys and logins for the cluster are in no commit, in no log of a run and not in the newest image" \
  'test "$SCANNED" = yes && test -z "$LEAKS"'
if [ -n "$LEAKS" ]; then
  while IFS= read -r line; do info "Found: $(printable <<<"$line")"; done < <(head -n 5 <<<"$LEAKS")
  info "In real life that secret is burned: make a new one, as in lab 8.6. Here, click Reset and start again. A new commit doesn't take it out of the history."
elif [ "$SCANNED" != yes ]; then
  info "The Git server didn't give all of its history, runs and logs. Try again in a moment."
elif [ "$PULLED" != yes ]; then
  later "whether the image holds a secret: the registry has no image of the newest commit that the Deployment runs."
elif [ "$PARTLY" = yes ]; then
  info "The check could not look into every part of the image. It has found no secret in what it could read."
fi
finish
