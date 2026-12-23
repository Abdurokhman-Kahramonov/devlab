#!/usr/bin/env bash
# Lab 9.1 check. Commands are single-quoted on purpose (they run later, in check()).
# The learner's code is judged by what it does from a fresh clone of main, as the learner (D78). An empty
# plan alone proves little: it is also empty for code that knows nothing of the quota. So the check also
# looks for every object in the state, and then changes the quota and deletes the LimitRange and the
# deployer's RoleBinding: only the learner's code may bring them back. They are kept in $KEEP until they
# are back, so the next check repairs a killed one.
#
# While the check works, it holds the lock of the state, and its own tofu runs go without one: a killed
# check then leaves no lock but its own, which the next one knows.
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/capstone.sh

STATE=/var/lib/devlab/9.1-platform-as-code
KEEP=$STATE/before
export PRIVATE=$DEVLAB_CAP_PRIVATE

# --- Taking everything back ---

# touched <kind>: the objects of shop that the check deletes: every LimitRange, or every RoleBinding that
# names deployer, as a ServiceAccount or by its user name.
touched() {
  kubectl -n shop get "$1" -o json 2>/dev/null | jq -r '.items[]
    | select(.kind == "LimitRange" or any(.subjects[]?; (.kind == "ServiceAccount" and .name == "deployer" and (.namespace // "shop") == "shop")
      or (.kind == "User" and .name == "system:serviceaccount:shop:deployer"))) | .metadata.name'
}
put_back() {
  local file kind name now other
  local -a found
  # Without "changed", nothing has been touched yet.
  if [ ! -e "$KEEP/changed" ]; then
    rm -rf "$KEEP"
    return 0
  fi
  devlab_k8s_wait 60 >/dev/null 2>&1 || return 1
  # Only an answer counts: without one, the next check must still find what is kept here.
  now=$(kubectl get namespace shop --ignore-not-found -o jsonpath='{.metadata.uid}{.status.phase}') || return 1
  if [ "$now" = "$(cat "$KEEP/uid")Active" ]; then
    for file in "$KEEP"/*.json; do
      read -r kind name < <(jq -r '"\(.kind) \(.metadata.name)"' "$file")
      now=$(kubectl -n shop get "$kind/$name" --ignore-not-found -o json) || return 1
      if [ "$kind" = ResourceQuota ]; then
        # Only the check's own number goes; another one is the learner's.
        [ "$(jq -r '.spec.hard.pods' <<<"${now:-{\}}")" = "$(cat "$KEEP/changed")" ] || continue
      elif [ -n "$now" ]; then
        continue
      else
        # One that the check didn't save: the learner has put something else in its place since.
        mapfile -t found < <(touched "$kind")
        other=$(for now in "${found[@]}"; do [ -e "$KEEP/${kind,,}-$now.json" ] || echo "$now"; done)
        [ -z "$other" ] || continue
      fi
      devlab_cap_put "$file" || return 1
    done
  fi
  rm -rf "$KEEP"
}
cleanup() {
  local rc=0
  devlab_cap_stop_left
  devlab_cap_state_unlock || rc=1
  put_back || rc=1
  rm -rf "$DEVLAB_CAP_DIR"
  return "$rc"
}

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
devlab_check_alone
if ! cleanup; then
  check "an earlier, interrupted check is cleaned up" 'false'
  info "The Git server or the cluster didn't answer. The next check tries again."
  finish
fi
trap 'cleanup || info "The check could not put everything back, because the Git server or the cluster did not answer. The next check does it first."' EXIT

# --- What tofu says ---

# run <name> <seconds> <tofu args...>: tofu in the fresh clone; its output goes to $PRIVATE/<name> only.
run() {
  local name=$1 seconds=$2
  shift 2
  devlab_cap_as_learner "$seconds" tofu "$@" >"$PRIVATE/$name" 2>&1
}
# printable: without colours and control characters, no secret of the learner's in it, not too long.
printable() {
  python3 -I -c '
import re, sys
text = sys.stdin.buffer.read(1 << 20).decode("utf-8", "replace")
for file in sys.argv[1:]:
    with open(file, encoding="utf-8", errors="replace") as secrets:
        for secret in secrets.read().splitlines():
            if len(secret) > 7:
                text = text.replace(secret, "***")
print("".join(c if c.isprintable() else " " for c in text).strip()[:300])' "$PRIVATE/tokens" "$PRIVATE/passphrases"
}
# reason <name>: the titles of the errors in that output. Never more: below them, tofu prints lines of the
# code, and there could be a password.
reason() {
  local titles
  titles=$(sed -nE 's/^[^A-Za-z]*Error: //p' "$PRIVATE/$1" | sort -u | head -n 3 | paste -sd ';' - | printable)
  if grep -qE 'HTTP remote state endpoint requires auth|status code 401|HTTP error: 401' "$PRIVATE/$1"; then
    info "Gitea refused the login for the state. The check takes it from ~/.config/infra.env, like your terminal."
  elif grep -q 'remote state endpoint invalid auth' "$PRIVATE/$1"; then
    info "Gitea answers 403 to the request for the state. Is the address the one of the task, with the name ci? The login is the one of ~/.config/infra.env, like in your terminal."
  elif grep -q 'unencrypted payload' "$PRIVATE/$1"; then
    info "The state in Gitea is an open one: tofu apply ran before the encryption was in the code. Hint 2 says how tofu can read it once more and close it. Or click Reset and start again."
  elif grep -qE 'No value for required variable|Unable to compute static value' "$PRIVATE/$1"; then
    info "A variable has no value. The check knows only defaults in the code and what is in ~/.config/infra.env (TF_VAR_...)."
  elif grep -qiE 'decryption failed|encrypted.*without|state is (not )?encrypted' "$PRIVATE/$1"; then
    info "tofu can't open the state with the passphrase of ~/.config/infra.env and the encryption in your code."
  elif grep -q 'dependency lock file' "$PRIVATE/$1"; then
    info "The file .terraform.lock.hcl on main is missing or doesn't fit. tofu init writes it; it belongs in Git."
  elif [ -z "$titles" ]; then
    info "tofu gave no answer in time, or ended without a message."
  fi
  if [ -n "$titles" ]; then info "tofu says: $titles"; fi
}
# backend <name>: a setting of the backend of the code on main, or from ~/.config/infra.env.
backend() {
  local value
  value=$(jq -r --arg name "$1" '.backend.config[$name] // empty' "$DEVLAB_CAP_DIR/infra/.terraform/terraform.tfstate" 2>/dev/null)
  [ -n "$value" ] || value=$(devlab_cap_as_learner 10 printenv "TF_HTTP_${1^^}" 2>/dev/null)
  printf '%s' "$value"
}
# unpushed: a hint when ~/infra has something that main doesn't have.
unpushed() {
  local state
  state=$(timeout 10 runuser -u learner -- env -i HOME=/home/learner PATH=/usr/bin:/bin bash -c '
    cd ~/infra 2>/dev/null && git status --porcelain | head -n 1 && git log --format=%h "$0..HEAD" 2>/dev/null | head -n 1
  ' "$(git -C "$PRIVATE/history" rev-parse main)" 2>/dev/null 9>&-)
  if [ -n "$state" ]; then
    info "Your folder ~/infra has changes that are not on main yet: git status, git add, git commit, git push."
  fi
}

# --- A fresh clone ---

if ! devlab_cap_infra_clone; then
  check "the branch main of acme/infra can be cloned" 'false'
  info "The check got no main from http://ci:3000/acme/infra. Is the repository still there, with a branch main?"
  finish
fi
# Everything that must never be printed or be in Git: what setup made, and what is in the file now.
cat "$STATE/tokens" >"$PRIVATE/tokens"
cat "$STATE/passphrases" >"$PRIVATE/passphrases"
devlab_cap_as_learner 10 bash -c 'echo "$TF_HTTP_PASSWORD"' >>"$PRIVATE/tokens" 2>/dev/null
devlab_cap_as_learner 10 bash -c 'for name in ${!TF_VAR_@}; do case $name in *pass* | *phrase* | *key* | *secret*) echo "${!name}" ;; esac; done
  grep -oE "passphrase\"?[[:space:]]*[=:][[:space:]]*\"[^\"]+" <<<"$TF_ENCRYPTION" | sed "s/.*\"//"' >>"$PRIVATE/passphrases" 2>/dev/null
sed -i -E '/^.{0,7}$/d' "$PRIVATE/tokens" "$PRIVATE/passphrases"

INIT=no HTTP=no LOCKED="" PLAN="" KNOWN=no
if run init 60 init -input=false -no-color -lockfile=readonly; then
  INIT=yes
  if jq -e '.backend.type == "http"' "$DEVLAB_CAP_DIR/infra/.terraform/terraform.tfstate" >/dev/null 2>&1; then HTTP=yes; fi
fi

# --- The lock ---

FOREIGN=$(devlab_cap_state_lock) && LOCKED=yes
if [ -z "$LOCKED" ]; then
  check "nobody else is working with the state" 'false'
  if WHO=$(jq -er '"\(.Who) since \(.Created[0:19]) UTC, ID \(.ID)"' <<<"$FOREIGN" 2>/dev/null); then
    info "The state is locked by $(printable <<<"$WHO"). Is a tofu still waiting for your answer in another terminal? If no tofu runs any more: tofu force-unlock <ID>, in ~/infra."
    if [ "$HTTP" = yes ] && { [ "$(backend unlock_method)" != DELETE ] || [ -z "$(backend unlock_address)" ]; }; then
      info "The code on main can't give a lock back: its backend needs unlock_address, and unlock_method = \"DELETE\". Write them, then: tofu init -reconfigure, tofu force-unlock <ID>, and push."
    fi
  else
    info "Gitea didn't give the lock of the state. Check again in a moment."
  fi
fi
REFUSED=""
if [ "$INIT$LOCKED" = yesyes ]; then
  REFUSED=no
  # Refused because of this lock, not because Gitea doesn't know the request: tofu names the lock's ID. A
  # plan that isn't refused is a normal one, or it fails for another reason.
  if [ "$HTTP" = yes ]; then
    run locked 40 plan -input=false -no-color -lock-timeout=0s
    WITH_LOCK=$?
    if [ "$WITH_LOCK" != 0 ] && grep -q 'Error acquiring the state lock' "$PRIVATE/locked" && grep -q devlab-check "$PRIVATE/locked"; then REFUSED=yes; fi
  fi
fi

# --- The plan and the state ---

if [ "$INIT" = yes ]; then
  run plan 60 plan -input=false -no-color -lock=false -detailed-exitcode
  PLAN=$?
  devlab_cap_as_learner 30 tofu show -json >"$PRIVATE/show" 2>"$PRIVATE/show-errors"
  SHOWN=$?
  [ "$SHOWN" = 0 ] &&
    # One line for each object: <kind> <namespace> <name>, for every type of resource, also in modules.
    jq -r '[.. | objects | select(.mode? == "managed" and has("values")) |
      if .type == "kubernetes_manifest" then (.values.object // .values.manifest) | [.kind, .metadata.namespace, .metadata.name]
      else [(.type | sub("^kubernetes_"; "") | sub("_v[0-9]+$"; "")), .values.metadata[0]?.namespace, .values.metadata[0]?.name] end]
      | .[] | "\(.[0] | tostring | ascii_downcase | gsub("_"; "")) \(.[1] // "" | if . == "" then "-" else . end) \(.[2])"' \
      "$PRIVATE/show" 2>/dev/null | sort -u >"$PRIVATE/known"
  if [ -s "$PRIVATE/known" ]; then KNOWN=yes; fi
fi
export PLAN KNOWN
check "with a fresh clone of main, tofu plan finds the state and says \"No changes\"" 'test "$PLAN" = 0 && test "$KNOWN" = yes'
if [ "$INIT" != yes ]; then
  info "tofu init didn't work in the clone."
  reason init
elif [ "$PLAN" = 2 ]; then
  info "In the clone, tofu wants: $(sed -nE 's/^Plan: //p' "$PRIVATE/plan" | head -n 1 | printable) $(sed -nE 's/^ *# (.* (will|must) be .*)/\1/p' "$PRIVATE/plan" | head -n 4 | paste -sd ';' - | sed 's/;/; /g' | printable)"
  if [ "$HTTP" = yes ] && [ -n "$(kubectl get namespace shop --ignore-not-found -o name 2>/dev/null)" ] && ! grep -q '^namespace - shop$' "$PRIVATE/known" 2>/dev/null &&
    grep -qE '^ *# .*kubernetes_namespace.* will be created' "$PRIVATE/plan"; then
    info "The namespace shop is already in the cluster, but your state doesn't know it. That is what the import is for."
  fi
  if [ "$HTTP" != yes ]; then info "The code on main has no backend \"http\": every clone starts with an empty state of its own."; fi
  unpushed
elif [ "$PLAN" != 0 ]; then
  reason plan
  unpushed
elif [ "$SHOWN" != 0 ]; then
  info "tofu plan worked, but tofu show, which lists what is in the state, didn't."
  reason show-errors
elif [ "$KNOWN" != yes ]; then
  info "The plan is empty because the clone knows nothing: there are no resources on main."
  unpushed
fi

export UID_NOW UID_THEN PRICE PRICE_THEN
UID_THEN=$(cat "$STATE/uid") PRICE_THEN=$(cat "$STATE/price-list-id")
UID_NOW=$(kubectl get namespace shop --ignore-not-found -o jsonpath='{.metadata.uid}' 2>/dev/null)
PRICE=$(kubectl -n shop get configmap price-list --ignore-not-found -o jsonpath='{.data.price-list-id}' 2>/dev/null)
check "the namespace shop is still the old admin's, with the price list in it" \
  'test "$UID_NOW" = "$UID_THEN" && test "$PRICE" = "$PRICE_THEN"'
if [ "$UID_NOW" != "$UID_THEN" ]; then
  info "The namespace shop was deleted and made again, or it is gone. What was in it can't come back: click Reset and start again. import takes a namespace as it is."
elif [ "$PRICE" != "$PRICE_THEN" ]; then
  info "The ConfigMap price-list in shop is gone or has another price-list-id. Nobody has a copy: click Reset and start again."
fi

STORED=$(devlab_cap_state GET "")
OPEN="" ALL=""
read -r OPEN ALL < <(devlab_cap_state_open_versions)
export ENCRYPTED=no OPEN
if [ "$(tail -n 1 <<<"$STORED")" = 200 ] && sed '$d' <<<"$STORED" |
  jq -e '(.encrypted_data | type == "string") and (has("resources") | not)' >/dev/null 2>&1; then ENCRYPTED=yes; fi
# Is that the state of the code on main? One that was copied to another address has the same lineage and
# number, but it was closed anew, so its text is another one.
export SAME=""
ADDRESS=$(backend address)
if [ "$INIT$LOCKED$ENCRYPTED" = yesyesyes ]; then
  SAME=no
  if ! devlab_cap_as_learner 30 tofu state pull >"$PRIVATE/pulled" 2>/dev/null; then
    SAME=unread
  elif [ "$HTTP" = yes ] && [ "$(jq -r '"\(.lineage) \(.serial)"' "$PRIVATE/pulled" 2>/dev/null)" = "$(sed '$d' <<<"$STORED" | jq -r '"\(.lineage) \(.serial)"')" ]; then
    SAME=yes
    # shellcheck disable=SC2016 # expands as the learner
    THERE=$(devlab_cap_as_learner 15 bash -c 'curl -sfg -m 10 -K <(printf "user = \"%s:%s\"\n" "${TF_HTTP_USERNAME:-learner}" "$TF_HTTP_PASSWORD") --url "$1"' _ "$ADDRESS" 2>/dev/null |
      head -c 50000000 | jq -r '.encrypted_data // empty' 2>/dev/null)
    if [ -n "$THERE" ] && [ "$THERE" != "$(sed '$d' <<<"$STORED" | jq -r .encrypted_data)" ]; then SAME=no; fi
  fi
fi
check "the state is in Gitea, and every stored version of it is encrypted" 'test "$ENCRYPTED" = yes && test "$OPEN" = 0 && [[ $SAME != @(no|unread) ]]'
case $(tail -n 1 <<<"$STORED") in
200)
  if [ "$ENCRYPTED" != yes ]; then
    info "Everybody can read the state at $DEVLAB_CAP_STATE_URL. It needs the encryption block in your code, and a tofu apply that writes it anew."
  elif [ "${OPEN:-0}" != 0 ]; then
    info "$OPEN of the $ALL stored versions of the state are not encrypted, and Gitea still gives them to everybody. Delete them on the page Packages of acme (terraform, platform)."
  elif [ -z "$OPEN" ]; then
    info "Gitea didn't give the list of the stored versions. Check again in a moment."
  elif [ "$SAME" = unread ]; then
    info "The state is there, but tofu state pull couldn't read it with the code on main. If a line above names a reason, begin there; else check again in a moment."
  elif [ "$SAME" = no ] && [ "$HTTP" = yes ]; then
    info "At $DEVLAB_CAP_STATE_URL there is a state, but it isn't the one of the code on main. The address in your backend is: $(printable <<<"$ADDRESS")"
  elif [ "$SAME" = no ]; then
    info "At $DEVLAB_CAP_STATE_URL there is a state, but the code on main doesn't use it: it has no backend \"http\"."
  fi
  ;;
404) info "There is no state at $DEVLAB_CAP_STATE_URL yet. The backend in your code says where it goes." ;;
*) info "Gitea didn't give the state. Check again in a moment." ;;
esac

# A plan that doesn't work without the lock either says nothing about the lock.
if [ -n "$REFUSED" ] && { [ "$REFUSED" = yes ] || [[ "$PLAN" = [02] ]]; }; then
  export REFUSED
  check "while somebody else holds the lock of the state, tofu plan is refused" 'test "$REFUSED" = yes'
  if [ "$REFUSED" = yes ]; then
    :
  elif [ "$HTTP" != yes ]; then
    info "The code on main has no backend \"http\", so it knows nothing of the lock in Gitea."
  elif grep -q 'Error acquiring the state lock' "$PRIVATE/locked"; then
    info "tofu asked for a lock, but not in the way or at the place that Gitea knows, so it could never get one. The backend needs lock_address (the address of the state with /lock), and lock_method = \"POST\"."
  elif [ "$WITH_LOCK" != 0 ]; then
    info "The check took the lock in Gitea and started your code. It was not refused, but it didn't work either."
    reason locked
  else
    info "The check took the lock in Gitea, and your code started all the same. Either the backend's addresses belong to another state, or a setting is missing. It needs lock_address and unlock_address (both: the address of the state with /lock), lock_method and unlock_method."
  fi
elif [ -n "$LOCKED" ]; then
  info "Not tested yet: the lock. That needs a clone in which tofu init and tofu plan work, with the state in Gitea."
fi

# --- What the login may do ---

# ask <service account> <file with lines "<verb> <group or -> <resource[/subresource]> <namespace or -> [name]">:
# the same lines, with yes or no in front, as the API server decides it.
ask() {
  jq -Rn --arg sa "$1" '{apiVersion: "v1", kind: "List", items: [inputs | select(. != "") | split(" ") as [$verb, $group, $what, $ns, $name]
    | ($what | split("/")) as [$resource, $sub] | {apiVersion: "authorization.k8s.io/v1", kind: "SubjectAccessReview", spec: {
      user: "system:serviceaccount:shop:\($sa)", groups: ["system:serviceaccounts", "system:serviceaccounts:shop", "system:authenticated"],
      resourceAttributes: ({verb: $verb, group: ($group | if . == "-" then "" else . end), resource: $resource, subresource: ($sub // ""),
        namespace: ($ns | if . == "-" then "" else . end), name: ($name // "")})}}]}' "$2" |
    timeout 40 kubectl create -f - -o json 2>/dev/null |
    jq -r '(.items? // [.])[] | .spec.resourceAttributes as $a
      | "\(if .status.allowed then "yes" else "no" end) \($a.verb) \($a.resource)\(if ($a.subresource // "") != "" then "/" + $a.subresource else "" end) \($a.namespace // "all namespaces")"'
}
# rights <number>: from such answers, one part for each kind: "services in shop (get, list)"; <number> of
# them at most.
rights() {
  awk '{ key = $3 " in " substr($0, length($1 $2 $3) + 4); if (!(key in verbs)) order[++n] = key
      verbs[key] = verbs[key] (verbs[key] ? ", " : "") $2 }
    END { for (i = 1; i <= n && i <= max; i++) printf "%s%s (%s)", (i > 1 ? "; " : ""), order[i], verbs[order[i]]
      if (n > max) printf "; and %d more", n - max }' max="$1" -
}
{
  while read -r group what; do
    for verb in get list watch create update patch delete; do echo "$verb $group $what shop"; done
  done <<'WRITE'
apps deployments
apps statefulsets
- services
- configmaps
- secrets
- persistentvolumeclaims
networking.k8s.io ingresses
traefik.io ingressroutes
traefik.io middlewares
gateway.networking.k8s.io httproutes
WRITE
  for verb in get list watch; do
    for what in "- pods" "- events" "apps replicasets"; do echo "$verb $what shop"; done
  done
  echo "get - pods/log shop"
} >"$PRIVATE/job"
# too_much <service account>: what it may do beyond the table in shop and what every login may, in words;
# nothing if there is no more. From the complete list of its rights in every namespace, which the API
# server makes from all bindings, also those of its groups and of the whole cluster. 1: no answer.
# A right to something that doesn't exist is none: with one rule for all API groups and all kinds, there
# are many of these ("apps" has no services).
too_much() {
  kubectl get namespaces -o json 2>/dev/null | jq -c '{apiVersion: "v1", kind: "List", items: [.items[].metadata.name
    | {apiVersion: "authorization.k8s.io/v1", kind: "SelfSubjectRulesReview", spec: {namespace: .}}]}' >"$PRIVATE/questions" || return 1
  timeout 40 kubectl create --as="system:serviceaccount:shop:$1" -f "$PRIVATE/questions" -o json 2>/dev/null | jq -sc . >"$PRIVATE/rules" || return 1
  python3 -I - "$PRIVATE/questions" "$PRIVATE/rules" "$PRIVATE/kinds" <<'PY' 2>/dev/null
import fnmatch, json, sys
questions, rules, kinds = (open(name, encoding="utf-8") for name in sys.argv[1:])
spaces = [item["spec"]["namespace"] for item in json.load(questions)["items"]]
answers = json.load(rules)
served = {}  # (API group, kind) -> is it in a namespace?
for line in kinds:
    group, name, inside = line.rstrip("\n").split(" ")
    served[group, name] = inside == "true"
if len(answers) != len(spaces) or any(a["status"].get("incomplete") for a in answers) or ("", "pods") not in served:
    sys.exit(1)

READ = ["get", "list", "watch"]
ALL = READ + ["create", "update", "patch", "delete"]
TABLE = {("", k): ALL for k in ("services", "configmaps", "secrets", "persistentvolumeclaims")}
TABLE.update({("apps", k): ALL for k in ("deployments", "statefulsets")})
TABLE.update({("traefik.io", k): ALL for k in ("ingressroutes", "middlewares")})
TABLE.update({("networking.k8s.io", "ingresses"): ALL, ("gateway.networking.k8s.io", "httproutes"): ALL})
TABLE.update({("", k): READ for k in ("pods", "pods/log", "events")})
# events and pods (their use of memory) are in a second API group too.
TABLE.update({(g, k): READ for g, k in (("apps", "replicasets"), ("events.k8s.io", "events"), ("metrics.k8s.io", "pods"))})
EVERYBODY = {("authorization.k8s.io", "selfsubjectaccessreviews"): ["create"], ("authorization.k8s.io", "selfsubjectrulesreviews"): ["create"],
             ("authentication.k8s.io", "selfsubjectreviews"): ["create"], ("certificates.k8s.io", "clustertrustbundles"): READ}
PLACES = ["/", "/healthz", "/livez", "/readyz", "/version", "/version/", "/api", "/api/*", "/apis", "/apis/*", "/openapi", "/openapi/*",
          "/.well-known/openid-configuration", "/.well-known/openid-configuration/", "/openid/v1/jwks", "/openid/v1/jwks/"]
# In no list of kinds, but rights to them count: to act as somebody else, to sign certificates, the kubelet's own (nodes/log).
def special(group, name):
    return (group, name) in (("", "users"), ("", "groups"), ("certificates.k8s.io", "signers")) or \
        (group == "authentication.k8s.io" and name.split("/")[0] in ("uids", "userextras")) or (group == "" and name.startswith("nodes/"))

found = {}  # (what, verb) -> the namespaces
def add(what, verb, space):
    found.setdefault((what, verb), set()).add(space)

for answer, space in zip(answers, spaces):
    for rule in answer["status"].get("resourceRules") or []:
        for group in rule.get("apiGroups") or []:
            for name in rule.get("resources") or []:
                if name.startswith("*"):
                    if group == "*" or any(g == group for g, _ in served):
                        what = "every kind" + (name[1:] and " (" + name + ")") + ("" if group == "*" else ' of the API group "%s"' % group)
                        for verb in rule["verbs"]:
                            add((what, True), verb, space)
                    continue
                for g in sorted({g for g, k in served if k == name} or {""}) if group == "*" else [group]:
                    if (g, name) not in served and not special(g, name):
                        continue
                    allowed = EVERYBODY.get((g, name), []) + (TABLE.get((g, name), []) if space == "shop" else [])
                    for verb in rule["verbs"]:
                        if verb not in allowed:
                            add((name, served.get((g, name), False)), verb, space)
    for rule in answer["status"].get("nonResourceRules") or []:
        for place in rule.get("nonResourceURLs") or []:
            if not any(fnmatch.fnmatchcase(place, known) for known in PLACES):
                for verb in rule["verbs"]:
                    add(("every address" if place == "*" else "the address " + place, False), verb, space)

order = ALL + ["deletecollection", "*"]
rank = lambda verb: (order.index(verb) if verb in order else 99, verb)
parts = {}  # (verbs, where) -> what
for what, inside in sorted({w for w, _ in found}):
    by_place = {}
    for (w, verb), where in found.items():
        if w == (what, inside):
            everywhere = len(where) == len(spaces)
            # A Role can't give rights to a kind of the whole cluster, except to its own namespace.
            if not inside and not everywhere and verb in order[:-1] and what.split("/")[0] != "namespaces":
                continue
            if everywhere:
                place = "in all namespaces" if inside else "in the whole cluster"
            elif where == set(spaces) - {"shop"} and len(where) > 1:
                place = "in all other namespaces"
            else:
                place = "in " + ", ".join(sorted(where)[:3]) + (" and more" if len(where) > 3 else "")
            by_place.setdefault(place, []).append(verb)
    for place, verbs in by_place.items():
        parts.setdefault((", ".join(sorted(verbs, key=rank)), place), []).append(what)
texts = ["%s%s %s (%s)" % (", ".join(names[:3]), " and %d more kinds" % (len(names) - 3) if len(names) > 3 else "", place, verbs)
         for (verbs, place), names in parts.items()]
shown = texts[:1]
for text in texts[1:]:
    if len("; ".join(shown + [text])) > 260:
        shown.append("and more")
        break
    shown.append(text)
print("; ".join(shown))
PY
}

if kubectl -n shop get serviceaccount deployer >/dev/null 2>&1; then
  ask deployer "$PRIVATE/job" >"$PRIVATE/job-answers"
  export MISSING TOO_MUCH="" ASKED=yes LISTED=yes
  MISSING=$(grep '^no ' "$PRIVATE/job-answers" | rights 4)
  [ "$(wc -l <"$PRIVATE/job-answers")" = "$(wc -l <"$PRIVATE/job")" ] || ASKED=no
  # What there is in this cluster: every kind with its subresources, "<API group> <kind> <in a namespace?>".
  # kubectl asks for all of it and keeps it in files.
  timeout 30 kubectl --cache-dir="$PRIVATE/kubectl" api-resources >/dev/null 2>&1
  find "$PRIVATE/kubectl" -name serverresources.json -exec cat {} + 2>/dev/null |
    jq -r '(.groupVersion | if contains("/") then split("/")[0] else "" end) as $group | .resources[]? | "\($group) \(.name) \(.namespaced)"' |
    sort -u >"$PRIVATE/kinds"
  mapfile -t ACCOUNTS < <(kubectl -n shop get serviceaccounts -o name 2>/dev/null | sed 's#.*/##' | head -n 50)
  [ "${#ACCOUNTS[@]}" -gt 0 ] || LISTED=no
  for account in "${ACCOUNTS[@]}"; do
    more=$(too_much "$account") || LISTED=no
    if [ -n "$more" ]; then TOO_MUCH="$TOO_MUCH$account may: $(printable <<<"$more"). "; fi
  done
  check "deployer can do its job in shop" 'test "$ASKED" = yes && test -z "$MISSING"'
  if [ -n "$MISSING" ]; then
    info "deployer may not: $MISSING. kubectl api-resources shows the API group of each kind."
  fi
  check "deployer can do nothing else, and no other ServiceAccount in shop can do more" 'test "$LISTED" = yes && test -z "$TOO_MUCH"'
  if [ -n "$TOO_MUCH" ]; then
    info "Too much: ${TOO_MUCH}The table in the task is the whole list, and only in shop. Is there a ready-made role such as edit or view, a *, or a second binding?"
  fi
  if [ "$ASKED$LISTED" != yesyes ]; then info "The cluster didn't answer all questions about the rights. Check again in a moment."; fi
else
  check "deployer can do its job in shop" 'false'
  info "There is no ServiceAccount deployer in the namespace shop."
fi

# --- What the namespace lets in: dry runs, so the API server decides and nothing is created ---

# dry_pod <name of the result> <pod's spec, JSON>: the pod as the cluster would take it, in $PRIVATE/<name>;
# if it is refused, why, in $PRIVATE/<name>-no. kubectl's warnings are neither.
dry_pod() {
  jq -n --argjson s "$2" '{apiVersion: "v1", kind: "Pod", metadata: {name: "devlab-check"}, spec: $s}' |
    timeout 15 kubectl -n shop create --dry-run=server -o json -f - >"$PRIVATE/$1" 2>"$PRIVATE/$1-all"
  grep -v '^Warning:' "$PRIVATE/$1-all" >"$PRIVATE/$1-no"
}
taken() { jq -e .spec "$PRIVATE/$1" >/dev/null 2>&1; }
# why <name>: the reason of the refusal, in the words of the cluster.
why() {
  if [ -s "$PRIVATE/$1-no" ]; then devlab_cap_refusal "$PRIVATE/$1-no" | printable; else echo "the cluster gave no answer in time; check again"; fi
}
container() { printf '{"name":"%s","image":"alpine:3.25","resources":%s}' "$1" "$2"; }
memory() { printf '{"requests":{"memory":"%s"},"limits":{"memory":"%s"}}' "$1" "$2"; }
# shellcheck disable=SC2089,SC2090 # a program for jq
BYTES='def bytes: capture("^(?<n>[0-9.]+)(?<u>[A-Za-z]*)$") | (.n | tonumber) *
  ({"": 1, "k": 1e3, "M": 1e6, "G": 1e9, "Ki": 1024, "Mi": 1048576, "Gi": 1073741824}[.u]);'
# shellcheck disable=SC2090
export BYTES QUOTA
dry_pod plain "{\"containers\":[$(container c '{}')]}"
dry_pod shop-size "{\"containers\":[$(container c "$(memory 256Mi 512Mi)")]}"
check "a container in shop without values gets the limit 128Mi and the request 64Mi, and the shop itself still fits" '
  jq -e "$BYTES .spec.containers[0].resources | (.limits.memory | bytes) == 134217728 and (.requests.memory | bytes) == 67108864" "$PRIVATE/plain" &&
  jq -e "$BYTES .spec.containers[0].resources.limits.memory | bytes == 536870912" "$PRIVATE/shop-size"'
if ! taken plain; then
  info "The cluster refuses a pod without values: $(why plain)"
elif ! jq -e "$BYTES"' .spec.containers[0].resources | (.limits.memory | bytes) == 134217728 and (.requests.memory | bytes) == 67108864' "$PRIVATE/plain" >/dev/null 2>&1; then
  info "A container without values gets: $(jq -r '.spec.containers[0].resources | "limit \(.limits.memory // "none"), request \(.requests.memory // "none")"' "$PRIVATE/plain"). Defaults for containers are the job of a LimitRange (default, default_request)."
elif ! taken shop-size; then
  info "The shop's own pod (request 256Mi, limit 512Mi) is refused: $(why shop-size)"
fi

QUOTA=$(kubectl -n shop get resourcequotas -o json 2>/dev/null | jq -c "$BYTES"' [.items[].spec.hard] as $all
  | {limits: "limits.memory", requests: "requests.memory", pods: "pods", loadbalancers: "services.loadbalancers", nodeports: "services.nodeports"}
  | map_values(. as $key | [$all[] | (.[$key], if $key == "requests.memory" then .memory else empty end) // empty | bytes] | min)')
# A pod over the quota: more than 2560Mi together, in as many containers as a LimitRange with a max asks
# for (none is too small for its min: each has the limit 512Mi, the shop's own size, or the max).
EACH=$(kubectl -n shop get limitranges -o json 2>/dev/null | jq -r "$BYTES"' [536870912, (.items[].spec.limits[] | select(.type == "Container") | .max.memory // empty | bytes)] | min | floor')
[[ $EACH =~ ^[0-9]+$ ]] && [ "$EACH" -ge 33554432 ] || EACH=536870912
dry_pod too-big "$(jq -n --argjson each "$EACH" '{containers: [range(2684354560 / $each | floor + 1) | {name: "c\(.)", image: "alpine:3.25",
  resources: {requests: {memory: "\($each / 2 | floor)"}, limits: {memory: "\($each)"}}}]}')"
# A LimitRange for whole pods stops it before the quota is asked.
export STOPPED=no
if ! taken too-big && grep -qE 'exceeded quota|memory usage per Pod' "$PRIVATE/too-big-no"; then STOPPED=yes; fi
check "the quota of shop: 2560Mi of limits, 2560Mi of requests, 10 pods, no LoadBalancer or NodePort; a pod over it is refused" '
  jq -e ".limits == 2684354560 and .requests == 2684354560 and .pods == 10 and .loadbalancers == 0 and .nodeports == 0" <<<"$QUOTA" &&
  test "$STOPPED" = yes'
if [ "$(jq -r '.limits' <<<"${QUOTA:-null}")" = null ] && [ "$(jq -r '.pods' <<<"${QUOTA:-null}")" = null ]; then
  info "There is no ResourceQuota in shop with limits.memory or pods."
else
  WRONG=$(jq -r '. as $q | {limits: ["limits.memory", 2684354560, "2560Mi"], requests: ["requests.memory", 2684354560, "2560Mi"], pods: ["pods", 10, "10"],
    loadbalancers: ["services.loadbalancers", 0, "0"], nodeports: ["services.nodeports", 0, "0"]} | to_entries
    | map(select($q[.key] != .value[1]) | "\(.value[0]) should be \(.value[2])") | join(", ")' <<<"$QUOTA" 2>/dev/null)
  if [ -n "$WRONG" ]; then
    info "In the quota: $WRONG."
  elif taken too-big; then
    info "The numbers are right, but a pod with more than 2560Mi would start. Does the quota have scopes, which make it count only some pods?"
  elif [ "$STOPPED" != yes ]; then
    info "The numbers are right, but the check couldn't try the quota with a pod: $(why too-big)"
  fi
fi

# Without values, so they get those of the LimitRange, whatever else it asks for.
dry_pod privileged "{\"containers\":[$(container c '{}' | jq -c '. + {securityContext: {privileged: true}}')]}"
dry_pod host-path "{\"containers\":[$(container c '{}' | jq -c '. + {volumeMounts: [{name: "h", mountPath: "/h"}]}')],\"volumes\":[{\"name\":\"h\",\"hostPath\":{\"path\":\"/\"}}]}"
export LEVEL
LEVEL=$(kubectl get namespace monitoring --ignore-not-found -o json 2>/dev/null | jq -r '.metadata.labels["pod-security.kubernetes.io/enforce"] // empty')
check "shop refuses a privileged pod and one with a folder of the node; monitoring has the same rule" '
  grep -q "violates PodSecurity" "$PRIVATE/privileged-no" && grep -q "violates PodSecurity" "$PRIVATE/host-path-no" &&
  { test "$LEVEL" = baseline || test "$LEVEL" = restricted; }'
if taken privileged || taken host-path; then
  info "In shop, such a pod would start. Pod security is a label of the namespace: pod-security.kubernetes.io/enforce with the value baseline."
elif ! grep -q "violates PodSecurity" "$PRIVATE/privileged-no"; then
  info "In shop, a privileged pod is refused, but not by pod security: $(why privileged)"
elif ! grep -q "violates PodSecurity" "$PRIVATE/host-path-no"; then
  info "In shop, a pod with a folder of the node is refused, but not by pod security: $(why host-path)"
elif [ -z "$LEVEL" ]; then
  info "The namespace monitoring is missing, or it has no label pod-security.kubernetes.io/enforce."
elif [ "$LEVEL" = privileged ]; then
  info "The namespace monitoring has the level privileged, which allows everything."
fi

# --- Is it all in the code? ---

CODE=""
if [ "$KNOWN" = yes ]; then
  # What there must be, and everything of these kinds that is in shop, with the role a binding points to.
  {
    printf '%s\n' "namespace - shop" "namespace - monitoring" "serviceaccount shop deployer"
    # Not the ready-made ClusterRoles of Kubernetes: they are nobody's code.
    kubectl -n shop get resourcequotas,limitranges,roles,rolebindings,serviceaccounts -o json 2>/dev/null | jq -r '.items[]
      | select(.kind != "ServiceAccount" or .metadata.name != "default") | "\(.kind | ascii_downcase) shop \(.metadata.name)",
      (select(.kind == "RoleBinding") | .roleRef | if .kind == "ClusterRole" then "clusterrole - \(.name)" else "role shop \(.name)" end)' |
      grep -vxFf <(kubectl get clusterroles -l kubernetes.io/bootstrapping -o jsonpath='{range .items[*]}clusterrole - {.metadata.name}{"\n"}{end}' 2>/dev/null)
  } | sort -u >"$PRIVATE/needed"
  for kind in resourcequota limitrange rolebinding; do
    grep -q "^$kind " "$PRIVATE/needed" || echo "$kind shop ?" >>"$PRIVATE/needed"
  done
  UNKNOWN=$(grep -vxFf "$PRIVATE/known" "$PRIVATE/needed" | sed -E 's/ (-|shop) / /' | paste -sd ',' - | sed 's/,/, /g' | printable)
  CODE=no
  if [ -z "$UNKNOWN" ]; then CODE=yes; fi
  export CODE
  check "all of it is in your code: both namespaces, the quota, the limits, deployer and its rights" 'test "$CODE" = yes'
  if [ "$CODE" != yes ]; then
    info "Not in the state (kind and name; ? means there is none in the cluster either): $UNKNOWN. What was made with kubectl needs a resource in the code, and an import."
  fi
else
  info "Not tested yet: whether everything is in your code. That needs a clone that finds your state."
fi

# --- A change by hand ---

# content <kind> <name>: what of an object counts, to compare.
content() { kubectl -n shop get "$1/$2" -o json 2>/dev/null | jq -cS '[.spec, .roleRef, .subjects, .metadata.labels]'; }

REPAIRED="" PROBLEM=""
if [ "$PLAN" = 0 ] && [ "$CODE$LOCKED" = yesyes ]; then
  rm -rf "$KEEP"
  install -d -m 700 "$KEEP"
  mapfile -t BINDINGS < <(touched rolebindings)
  mapfile -t RANGES < <(touched limitranges)
  QUOTA_NAME=$(kubectl -n shop get resourcequotas -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)
  kubectl get namespace shop -o jsonpath='{.metadata.uid}' >"$KEEP/uid" 2>/dev/null || PROBLEM=save
  for what in "resourcequota/$QUOTA_NAME" "${RANGES[@]/#/limitrange/}" "${BINDINGS[@]/#/rolebinding/}"; do
    kubectl -n shop get "$what" -o json --show-managed-fields >"$KEEP/${what/\//-}.json" 2>/dev/null &&
      content "${what%%/*}" "${what#*/}" >"$PRIVATE/before-${what/\//-}" || PROBLEM=save
  done
  if [ "${#BINDINGS[@]}" = 0 ]; then PROBLEM=unnamed; fi
  PODS=7
  if [ "$(jq -r '.spec.hard.pods' "$KEEP/resourcequota-$QUOTA_NAME.json")" = 7 ]; then PODS=8; fi
  if [ -z "$PROBLEM" ]; then
    echo "$PODS" >"$KEEP/changed"
    jq --arg pods "$PODS" '.spec.hard.pods = $pods' "$KEEP/resourcequota-$QUOTA_NAME.json" >"$PRIVATE/quota.json"
    devlab_cap_put "$PRIVATE/quota.json" || PROBLEM=change
    kubectl -n shop delete --timeout=20s limitranges -- "${RANGES[@]}" >/dev/null 2>&1 || PROBLEM=change
    kubectl -n shop delete --timeout=20s rolebindings -- "${BINDINGS[@]}" >/dev/null 2>&1 || PROBLEM=change
  fi
  if [ -z "$PROBLEM" ]; then
    REPAIRED=no
    run drift 60 plan -input=false -no-color -lock=false -detailed-exitcode
    SEEN=$?
    # A state that is locked takes no new version.
    devlab_cap_state_unlock
    run apply 90 apply -input=false -no-color -auto-approve -lock=false
    APPLIED=$?
    LEFT=""
    for file in "$PRIVATE"/before-*; do
      what=${file#*/before-}
      [ "$(content "${what%%-*}" "${what#*-}")" = "$(cat "$file")" ] || LEFT="$LEFT ${what/-/ },"
    done
    run after 60 plan -input=false -no-color -lock=false -detailed-exitcode
    AFTER=$?
    if [ "$SEEN$APPLIED$AFTER" = 200 ] && [ -z "$LEFT" ]; then REPAIRED=yes; fi
  fi
fi
if [ -n "$REPAIRED" ]; then
  export REPAIRED
  check "a change by hand is found by tofu plan and repaired by tofu apply" 'test "$REPAIRED" = yes'
  if [ "$REPAIRED" != yes ]; then
    info "The check changed the number of pods in the quota and deleted the LimitRange and the RoleBinding of deployer. Then it ran your code."
    if [ "$SEEN" = 0 ]; then
      info "tofu plan didn't see it."
    elif [ "$SEEN" != 2 ]; then
      info "After this change, tofu plan failed."
      reason drift
    elif [ "$APPLIED" != 0 ]; then
      info "tofu apply failed."
      reason apply
      if grep -qE '409|already exists|Failed to (save|persist) state|has been modified' "$PRIVATE/apply"; then
        info "Was another tofu running at the same time, in ~/infra? The check needs the state for itself: wait until it has finished, then check again."
      fi
    elif [ -n "$LEFT" ]; then
      info "After tofu apply, this was not as before:${LEFT%,}. Does your code tell tofu to ignore changes (ignore_changes)?"
    elif [ "$AFTER" = 2 ]; then
      info "After tofu apply, tofu plan still wants changes: $(sed -nE 's/^ *# (.* (will|must) be .*)/\1/p' "$PRIVATE/after" | head -n 4 | paste -sd ';' - | sed 's/;/; /g' | printable)"
    else
      info "After tofu apply, the next tofu plan failed."
      reason after
    fi
  fi
elif [ "$PROBLEM" = unnamed ]; then
  check "a change by hand is found by tofu plan and repaired by tofu apply" 'false'
  if [ -n "$MISSING" ]; then
    info "No RoleBinding in shop has the ServiceAccount deployer of the namespace shop as its subject. Look at name and namespace in the subject block: without a namespace, it is default."
  else
    info "No RoleBinding in shop names deployer, so there is none that the check could delete. Its rights come from somewhere else, perhaps through a group, and then every pod in shop has them too. Name the ServiceAccount deployer as the subject."
  fi
elif [ -n "$PROBLEM" ]; then
  check "a change by hand is found by tofu plan and repaired by tofu apply" 'false'
  info "The check could not make its change in the cluster. Check again in a moment."
else
  info "Not tested yet: whether your code repairs a change by hand. That needs \"No changes\" first, everything in the code, and a free state."
fi

# --- Secrets ---

# where <blob>: "<file> in the commit <number>".
where() {
  echo "$(git -C "$PRIVATE/history" rev-list --all --objects | sed -n "s/^$1 //p" | head -n 1) in the commit $(git -C "$PRIVATE/history" log --all --format=%h --find-object="$1" | tail -n 1)" | printable
}
# A saved plan (tofu plan -out) is a zip, with the variables and the state in it. Lines "<what is in it:
# tokens, passphrases or plan> <blob>" for every zip in the history. It is only read, never unpacked to files:
# 50 MB of a saved plan, 200 MB of all others. The last line is "partly" if something was left out.
timeout 60 python3 -I - "$PRIVATE" >"$PRIVATE/zips" 2>/dev/null <<'PY'
import io, subprocess, sys, zipfile
private = sys.argv[1]
secrets = {what: [line for line in open(private + "/" + what, "rb").read().splitlines() if line] for what in ("tokens", "passphrases")}
git = subprocess.Popen(["git", "-C", private + "/history", "cat-file", "--batch", "--batch-all-objects"], stdout=subprocess.PIPE)
left = 200_000_000
everything = True
while header := git.stdout.readline().split():
    blob, kind, size = header[0].decode(), header[1], int(header[2])
    if kind != b"blob" or size > 50_000_000:
        if kind == b"blob":
            start = git.stdout.read(2)
            size -= 2
            everything = everything and start != b"PK"
        while size >= 0:
            size -= len(git.stdout.read(min(size + 1, 1 << 20))) or size + 1
        continue
    content = git.stdout.read(size + 1)[:-1]
    if not content.startswith(b"PK"):
        continue
    found = set()
    try:
        with zipfile.ZipFile(io.BytesIO(content)) as pack:
            plan = "tfplan" in pack.namelist()
            if plan:
                found.add("plan")
            here = 50_000_000 if plan else left
            for part in pack.infolist():
                try:
                    with pack.open(part) as file:
                        text = file.read(max(here, 0))
                except Exception:
                    continue
                everything = everything and part.file_size <= max(here, 0)
                here -= len(text)
                found.update(what for what, words in secrets.items() if any(word in text for word in words))
            if not plan:
                left = here
    except Exception:
        pass
    for what in sorted(found):
        print(what, blob, flush=True)
if not everything:
    print("partly")
PY
if [ $? = 124 ]; then echo partly >>"$PRIVATE/zips"; fi

LEAK=""
for what in tokens passphrases; do
  [ -s "$PRIVATE/$what" ] || continue
  place=""
  if git -C "$PRIVATE/history" cat-file --batch --batch-all-objects 2>/dev/null | grep -qaFf "$PRIVATE/$what"; then
    place=$(git -C "$PRIVATE/history" rev-list --all 2>/dev/null | head -n 500 | xargs -r git -C "$PRIVATE/history" grep -lFf "$PRIVATE/$what" 2>/dev/null |
      tail -n 1 | sed -E 's/^([0-9a-f]{8})[0-9a-f]*:(.*)/\2 in the commit \1/' | printable)
    place=${place:-in a commit}
  elif blob=$(sed -n "s/^$what //p" "$PRIVATE/zips" | head -n 1) && [ -n "$blob" ]; then
    place="inside the packed file $(where "$blob")"
    if grep -qx "plan $blob" "$PRIVATE/zips"; then place="inside the saved plan $(where "$blob")"; fi
  fi
  if [ -n "$place" ]; then LEAK="$LEAK the ${what%s} ($place),"; fi
done
# The other way round: with another passphrase, the code must not open the state.
export OPENS=no
if [ "$KNOWN$ENCRYPTED" = yesyes ] && DEVLAB_CAP_KEY=wrong devlab_cap_as_learner 30 tofu show -json >"$PRIVATE/show-wrong" 2>&1; then OPENS=yes; fi
export LEAK
check "the token and the passphrase are in no commit" 'test -z "$LEAK" && test "$OPENS" = no'
if [ -n "$LEAK" ]; then
  info "Found:${LEAK%,}. A new commit doesn't take it out of the history. In real life you would make a new one; here, click Reset and start again."
elif [ "$OPENS" = yes ]; then
  info "The check gave tofu a wrong passphrase, and it could still open the state: so the real one is written in the code on main."
fi
if grep -qx partly "$PRIVATE/zips"; then
  info "The check could not look into every packed file of the history: they are too large or too many. Provider packages don't belong into the repository: .terraform/ in .gitignore keeps them out."
fi

if grep -rqE '^[[:space:]]*import[[:space:]]*\{' --include='*.tf' --include='*.tofu' "$DEVLAB_CAP_DIR/infra" 2>/dev/null; then
  info "There is still an import block in your code. It has done its work; take it out: on a new, empty cluster, tofu apply would fail because of it."
fi
if grep -rqE '^[[:space:]]*method[[:space:]]+"unencrypted"' --include='*.tf' --include='*.tofu' "$DEVLAB_CAP_DIR/infra" 2>/dev/null; then
  info "Your code can still read an open state (method \"unencrypted\"). If tofu apply has closed the state, take that out again."
fi
OPENLY=$(git -C "$PRIVATE/history" ls-tree -r main 2>/dev/null | while IFS=$'\t' read -r entry name; do
  if [[ $name =~ \.tfstate(\.|$) ]] || grep -qx "plan ${entry##* }" "$PRIVATE/zips"; then printf '%s, ' "$name"; fi
done | printable)
if [ -n "$OPENLY" ]; then
  info "On main there is a state or a saved plan: ${OPENLY%,}. What tofu knows doesn't belong into the repository: git rm --cached <file>, and a line in .gitignore."
fi
finish
