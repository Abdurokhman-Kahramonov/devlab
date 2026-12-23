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

# touched <kind>: the objects of shop that the check deletes: every LimitRange, or every RoleBinding for
# deployer.
touched() {
  kubectl -n shop get "$1" -o json 2>/dev/null | jq -r '.items[]
    | select(.kind == "LimitRange" or any(.subjects[]?; .kind == "ServiceAccount" and .name == "deployer")) | .metadata.name'
}
put_back() {
  local file kind name now other
  # Without "changed", nothing has been touched yet.
  if [ ! -e "$KEEP/changed" ]; then
    rm -rf "$KEEP"
    return 0
  fi
  devlab_k8s_wait 60 >/dev/null 2>&1 || return 1
  if [ "$(kubectl get namespace shop --ignore-not-found -o jsonpath='{.metadata.uid}{.status.phase}')" = "$(cat "$STATE/uid")Active" ]; then
    for file in "$KEEP"/*.json; do
      read -r kind name < <(jq -r '"\(.kind) \(.metadata.name)"' "$file")
      now=$(kubectl -n shop get "$kind" "$name" --ignore-not-found -o json) || return 1
      if [ "$kind" = ResourceQuota ]; then
        # Only the check's own number goes; another one is the learner's.
        [ "$(jq -r '.spec.hard.pods' <<<"${now:-{\}}")" = "$(cat "$KEEP/changed")" ] || continue
      elif [ -n "$now" ]; then
        continue
      else
        # One that the check didn't save: the learner has put something else in its place since.
        other=$(touched "$kind" | while read -r now; do [ -e "$KEEP/${kind,,}-$now.json" ] || echo "$now"; done)
        [ -z "$other" ] || continue
      fi
      devlab_cap_put "$file" || return 1
    done
  fi
  rm -rf "$KEEP"
}
cleanup() {
  local rc=0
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
  elif grep -q 'No value for required variable' "$PRIVATE/$1"; then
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
# unpushed: a hint when ~/infra has something that main doesn't have.
unpushed() {
  local state
  state=$(timeout 10 runuser -u learner -- env -i HOME=/home/learner PATH=/usr/bin:/bin bash -c '
    cd ~/infra 2>/dev/null && git status --porcelain | head -n 1 && git log --format=%h "$0..HEAD" 2>/dev/null | head -n 1
  ' "$(git -C "$PRIVATE/history" rev-parse main)" 2>/dev/null)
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
  else
    info "Gitea didn't give the lock of the state. Check again in a moment."
  fi
fi
REFUSED=""
if [ "$INIT$HTTP$LOCKED" = yesyesyes ]; then
  REFUSED=no
  # Not refused: then it is a normal plan, or it fails for another reason.
  if ! run locked 40 plan -input=false -no-color -lock-timeout=0s && grep -q 'Error acquiring the state lock' "$PRIVATE/locked"; then
    REFUSED=yes
  fi
fi

# --- The plan and the state ---

if [ "$INIT" = yes ]; then
  run plan 60 plan -input=false -no-color -lock=false -detailed-exitcode
  PLAN=$?
  devlab_cap_as_learner 30 tofu show -json >"$PRIVATE/show" 2>"$PRIVATE/show-errors" &&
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
  if [ "$HTTP" != yes ]; then info "The code on main has no backend \"http\": every clone starts with an empty state of its own."; fi
  unpushed
elif [ "$PLAN" != 0 ]; then
  reason plan
  unpushed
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
check "the state is in Gitea, and every stored version of it is encrypted" 'test "$ENCRYPTED" = yes && test "$OPEN" = 0'
case $(tail -n 1 <<<"$STORED") in
200)
  if [ "$ENCRYPTED" != yes ]; then
    info "Everybody can read the state at $DEVLAB_CAP_STATE_URL. It needs an encryption block."
  elif [ "${OPEN:-0}" != 0 ]; then
    info "$OPEN of the $ALL stored versions of the state are not encrypted, and Gitea still gives them to everybody. Delete them on the page Packages of acme (terraform, platform)."
  elif [ -z "$OPEN" ]; then
    info "Gitea didn't give the list of the stored versions. Check again in a moment."
  fi
  ;;
404) info "There is no state at $DEVLAB_CAP_STATE_URL yet. The backend in your code says where it goes." ;;
*) info "Gitea didn't give the state. Check again in a moment." ;;
esac

# A plan that doesn't work without the lock either says nothing about the lock.
if [ -n "$REFUSED" ] && { [ "$REFUSED" = yes ] || [[ "$PLAN" = [02] ]]; }; then
  export REFUSED
  check "while somebody else holds the lock of the state, tofu plan is refused" 'test "$REFUSED" = yes'
  if [ "$REFUSED" != yes ]; then
    info "The check took the lock in Gitea and started your code. The backend needs lock_address, unlock_address, lock_method and unlock_method."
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
{
  while read -r group what; do
    for verb in create update patch delete; do echo "$verb $group $what shop"; done
  done <<'NOT'
- resourcequotas
- limitranges
- serviceaccounts
- pods
apps daemonsets
apps replicasets
batch jobs
rbac.authorization.k8s.io roles
rbac.authorization.k8s.io rolebindings
networking.k8s.io networkpolicies
NOT
  for verb in update patch delete; do echo "$verb - namespaces shop shop"; done
  for verb in bind escalate; do echo "$verb rbac.authorization.k8s.io roles shop"; done
  echo "create - serviceaccounts/token shop"
  echo "patch - pods/ephemeralcontainers shop"
  for what in pods/exec pods/attach pods/portforward; do
    echo "get - $what shop"
    echo "create - $what shop"
  done
  for ns in kube-system monitoring default; do
    printf '%s\n' "patch apps deployments $ns" "create apps deployments $ns" "get - secrets $ns" "create - pods $ns" "create - configmaps $ns"
  done
  printf '%s\n' "list - secrets -" "create - namespaces -" "create - persistentvolumes -" "get - nodes/proxy -" \
    "create rbac.authorization.k8s.io clusterrolebindings -" "impersonate - users -" "* * * -"
} >"$PRIVATE/not"

if kubectl -n shop get serviceaccount deployer >/dev/null 2>&1; then
  ask deployer "$PRIVATE/job" >"$PRIVATE/job-answers"
  export MISSING TOO_MUCH="" ASKED=yes
  MISSING=$(grep '^no ' "$PRIVATE/job-answers" | rights 4)
  [ "$(wc -l <"$PRIVATE/job-answers")" = "$(wc -l <"$PRIVATE/job")" ] || ASKED=no
  for account in $(kubectl -n shop get serviceaccounts -o jsonpath='{.items[*].metadata.name}' | tr ' ' '\n' | head -n 20); do
    ask "$account" "$PRIVATE/not" >"$PRIVATE/not-answers"
    [ "$(wc -l <"$PRIVATE/not-answers")" = "$(wc -l <"$PRIVATE/not")" ] || ASKED=no
    more=$(grep '^yes ' "$PRIVATE/not-answers" | rights 4)
    if [ -n "$more" ]; then TOO_MUCH="$TOO_MUCH$account may: $more. "; fi
  done
  check "deployer can do its job in shop" 'test "$ASKED" = yes && test -z "$MISSING"'
  if [ -n "$MISSING" ]; then
    info "deployer may not: $MISSING. kubectl api-resources shows the API group of each kind."
  fi
  check "deployer can do nothing else, and no other ServiceAccount in shop can do more" 'test "$ASKED" = yes && test -z "$TOO_MUCH"'
  if [ -n "$TOO_MUCH" ]; then
    info "Too much: ${TOO_MUCH}The table in the task is the whole list. Is there a ready-made role such as edit, a *, or a second RoleBinding?"
  fi
  if [ "$ASKED" != yes ]; then info "The cluster didn't answer all questions about the rights. Check again in a moment."; fi
else
  check "deployer can do its job in shop" 'false'
  info "There is no ServiceAccount deployer in the namespace shop."
fi

# --- What the namespace lets in: dry runs, so the API server decides and nothing is created ---

# dry_pod <resources, JSON> [more of the container, JSON] [more of the pod's spec, JSON]
dry_pod() {
  jq -n --argjson r "$1" --argjson c "${2:-{\}}" --argjson s "${3:-{\}}" '{apiVersion: "v1", kind: "Pod",
    metadata: {name: "devlab-check"}, spec: ({containers: [{name: "c", image: "alpine:3.25", resources: $r} + $c]} + $s)}' |
    timeout 15 kubectl -n shop create --dry-run=server -o json -f - 2>&1
}
memory() { printf '{"requests":{"memory":"%s"},"limits":{"memory":"%s"}}' "$1" "$2"; }
# shellcheck disable=SC2089,SC2090 # a program for jq
BYTES='def bytes: capture("^(?<n>[0-9.]+)(?<u>[A-Za-z]*)$") | (.n | tonumber) *
  ({"": 1, "k": 1e3, "M": 1e6, "G": 1e9, "Ki": 1024, "Mi": 1048576, "Gi": 1073741824}[.u]);'
# shellcheck disable=SC2090
export BYTES PLAIN SHOP_SIZE TOO_BIG PRIVILEGED HOSTPATH QUOTA
PLAIN=$(dry_pod '{}')
SHOP_SIZE=$(dry_pod "$(memory 256Mi 512Mi)")
check "a container in shop without values gets the limit 128Mi and the request 64Mi, and the shop itself still fits" '
  jq -e "$BYTES .spec.containers[0].resources | (.limits.memory | bytes) == 134217728 and (.requests.memory | bytes) == 67108864" <<<"$PLAIN" &&
  jq -e "$BYTES .spec.containers[0].resources.limits.memory | bytes == 536870912" <<<"$SHOP_SIZE"'
if ! GOT=$(jq -er '.spec.containers[0].resources | "limit \(.limits.memory // "none"), request \(.requests.memory // "none")"' <<<"$PLAIN" 2>/dev/null); then
  info "The cluster refuses a pod without values: $(printable <<<"${PLAIN##*forbidden: }")"
elif ! jq -e "$BYTES"' .spec.containers[0].resources | (.limits.memory | bytes) == 134217728 and (.requests.memory | bytes) == 67108864' <<<"$PLAIN" >/dev/null 2>&1; then
  info "A container without values gets: $GOT. Defaults for containers are the job of a LimitRange (default, default_request)."
elif ! jq -e .spec <<<"$SHOP_SIZE" >/dev/null 2>&1; then
  info "The shop's own pod (request 256Mi, limit 512Mi) is refused: $(printable <<<"${SHOP_SIZE##*forbidden: }")"
fi

QUOTA=$(kubectl -n shop get resourcequotas -o json 2>/dev/null | jq -c "$BYTES"' [.items[].spec.hard] as $all
  | {limits: "limits.memory", requests: "requests.memory", pods: "pods", loadbalancers: "services.loadbalancers", nodeports: "services.nodeports"}
  | map_values(. as $key | [$all[][$key] // empty | bytes] | min)')
TOO_BIG=$(dry_pod "$(memory 64Mi 2561Mi)")
check "the quota of shop: 2560Mi of limits, 2560Mi of requests, 10 pods, no LoadBalancer or NodePort; a pod over it is refused" '
  jq -e ".limits == 2684354560 and .requests == 2684354560 and .pods == 10 and .loadbalancers == 0 and .nodeports == 0" <<<"$QUOTA" &&
  grep -q "exceeded quota" <<<"$TOO_BIG"'
if [ "$(jq -r '.limits' <<<"${QUOTA:-null}")" = null ] && [ "$(jq -r '.pods' <<<"${QUOTA:-null}")" = null ]; then
  info "There is no ResourceQuota in shop with limits.memory or pods."
else
  WRONG=$(jq -r '. as $q | {limits: ["limits.memory", 2684354560, "2560Mi"], requests: ["requests.memory", 2684354560, "2560Mi"], pods: ["pods", 10, "10"],
    loadbalancers: ["services.loadbalancers", 0, "0"], nodeports: ["services.nodeports", 0, "0"]} | to_entries
    | map(select($q[.key] != .value[1]) | "\(.value[0]) should be \(.value[2])") | join(", ")' <<<"$QUOTA" 2>/dev/null)
  if [ -n "$WRONG" ]; then info "In the quota: $WRONG."; fi
fi

PRIVILEGED=$(dry_pod "$(memory 16Mi 16Mi)" '{"securityContext":{"privileged":true}}')
HOSTPATH=$(dry_pod "$(memory 16Mi 16Mi)" '{"volumeMounts":[{"name":"h","mountPath":"/h"}]}' '{"volumes":[{"name":"h","hostPath":{"path":"/"}}]}')
export LEVEL
LEVEL=$(kubectl get namespace monitoring --ignore-not-found -o json 2>/dev/null | jq -r '.metadata.labels["pod-security.kubernetes.io/enforce"] // empty')
check "shop refuses a privileged pod and one with a folder of the node; monitoring has the same rule" '
  grep -q "violates PodSecurity" <<<"$PRIVILEGED" && grep -q "violates PodSecurity" <<<"$HOSTPATH" &&
  { test "$LEVEL" = baseline || test "$LEVEL" = restricted; }'
if ! grep -q "violates PodSecurity" <<<"$PRIVILEGED" || ! grep -q "violates PodSecurity" <<<"$HOSTPATH"; then
  info "In shop, such a pod would start. Pod security is a label of the namespace: pod-security.kubernetes.io/enforce with the value baseline."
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
content() { kubectl -n shop get "$1" "$2" -o json 2>/dev/null | jq -cS '[.spec, .roleRef, .subjects, .metadata.labels]'; }

REPAIRED="" PROBLEM=""
if [ "$PLAN" = 0 ] && [ "$CODE$LOCKED" = yesyes ]; then
  rm -rf "$KEEP"
  install -d -m 700 "$KEEP"
  BINDINGS=$(touched rolebindings) RANGES=$(touched limitranges)
  QUOTA_NAME=$(kubectl -n shop get resourcequotas -o jsonpath='{.items[0].metadata.name}')
  # shellcheck disable=SC2086 # one word for each name
  for what in "resourcequota/$QUOTA_NAME" $(printf 'limitrange/%s ' $RANGES) $(printf 'rolebinding/%s ' $BINDINGS); do
    kubectl -n shop get "$what" -o json --show-managed-fields >"$KEEP/${what/\//-}.json" 2>/dev/null &&
      content "${what%%/*}" "${what#*/}" >"$PRIVATE/before-${what/\//-}" || PROBLEM=save
  done
  PODS=7
  if [ "$(jq -r '.spec.hard.pods' "$KEEP/resourcequota-$QUOTA_NAME.json")" = 7 ]; then PODS=8; fi
  if [ -z "$PROBLEM" ]; then
    echo "$PODS" >"$KEEP/changed"
    jq --arg pods "$PODS" '.spec.hard.pods = $pods' "$KEEP/resourcequota-$QUOTA_NAME.json" >"$PRIVATE/quota.json"
    devlab_cap_put "$PRIVATE/quota.json" || PROBLEM=change
    # shellcheck disable=SC2086 # one word for each name
    kubectl -n shop delete limitranges $RANGES --timeout=20s >/dev/null 2>&1 || PROBLEM=change
    # shellcheck disable=SC2086
    kubectl -n shop delete rolebindings $BINDINGS --timeout=20s >/dev/null 2>&1 || PROBLEM=change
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
    if [ "$SEEN" != 2 ]; then
      info "tofu plan didn't see it."
      [ "$SEEN" = 0 ] || reason drift
    elif [ "$APPLIED" != 0 ]; then
      info "tofu apply failed."
      reason apply
    elif [ -n "$LEFT" ]; then
      info "After tofu apply, this was not as before:${LEFT%,}. Does your code tell tofu to ignore changes (ignore_changes)?"
    else
      info "After tofu apply, tofu plan still wants changes."
    fi
  fi
elif [ -n "$PROBLEM" ]; then
  check "a change by hand is found by tofu plan and repaired by tofu apply" 'false'
  info "The check could not make its change in the cluster. Check again in a moment."
else
  info "Not tested yet: whether your code repairs a change by hand. That needs \"No changes\" first, everything in the code, and a free state."
fi

# --- Secrets ---

LEAK=""
for what in tokens passphrases; do
  [ -s "$PRIVATE/$what" ] || continue
  if git -C "$PRIVATE/history" cat-file --batch --batch-all-objects 2>/dev/null | grep -qaFf "$PRIVATE/$what"; then
    where=$(git -C "$PRIVATE/history" rev-list --all 2>/dev/null | head -n 500 | xargs -r git -C "$PRIVATE/history" grep -lFf "$PRIVATE/$what" 2>/dev/null |
      tail -n 1 | sed -E 's/^([0-9a-f]{8})[0-9a-f]*:(.*)/\2 in the commit \1/' | printable)
    LEAK="$LEAK the ${what%s} (${where:-in a commit}),"
  fi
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

if grep -rqE '^[[:space:]]*import[[:space:]]*\{' --include='*.tf' "$DEVLAB_CAP_DIR/infra" 2>/dev/null; then
  info "There is still an import block in your code. It has done its work; take it out: on a new, empty cluster, tofu apply would fail because of it."
fi
finish
