#!/usr/bin/env bash
# Lab 9.5 check. Commands are single-quoted on purpose (they run later, in check()).
# What is there again (the state, the code, the orders, the secrets), then the walls: deleted, made again from a fresh clone,
# and probed. At last the whole way: a commit of the check goes live, it makes errors, and the pager rings. ("Resolved" is
# 9.4's part.)
# One clean-up for everything (devlab_hello_check_trap takes the lock itself, and there is only one EXIT trap). What a killed
# check leaves: main and the Deployment are noted on disk; errors, the customers and the check's open policy end by a timer, the
# deleted walls come back by one; and the next check does all of it first.
# Time: devlab stops a script 600 seconds after its start, and gives it 10 more for the clean-up. So everything counts from
# the start, also the waits after a boot: the walls go before second 110, the commit before 190 (and has its full 3
# minutes), the errors begin before 405. The last wait ends before 500, and the clean-up has the rest.
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/capstone.sh
devlab_cap_shop_settings
# This check waits for the pods at its beginning, so its clean-up doesn't.
export DEVLAB_HELLO_BACK_WAIT=0
# Tools read settings from the current folder.
cd / || exit 1

export PRIVATE=$DEVLAB_CAP_PRIVATE
STATE=$DEVLAB_CAP_SHOP_STATE
SITE=$DEVLAB_CAP_SHOP_NAME
PAGER=http://$DEVLAB_K8S_GATEWAY:9095/page
KEEP=/var/lib/devlab/9.5-rebuild-from-git
WEB=src/main/java/dev/devlab/shop/web
R=$(od -An -N4 -tu4 /dev/urandom | tr -d ' ')
BEGIN=$(devlab_cap_uptime)

passed() { echo $(($(devlab_cap_uptime) - BEGIN)); }
# left <seconds>: how long a wait of the first part may take. After second 240, nothing waits there any more.
left() {
  local rest=$((240 - $(passed)))
  if [ "$rest" -gt "$1" ]; then rest=$1; fi
  if [ "$rest" -lt 0 ]; then rest=0; fi
  echo "$rest"
}
kube() { timeout 30 kubectl --request-timeout=15s "$@" 9>&-; }
# later <what>: a line that can't be tested now. If nothing else fails, the end says so: what wasn't tested doesn't pass.
SKIPPED=no
later() {
  SKIPPED=yes
  info "Not tested yet: $1"
}
# slow <what the check didn't do>: why a step doesn't begin any more.
slow() { info "$(passed) seconds are gone already, so the check $1. After a restart of the VM, or after a check that was stopped, the first minutes go into waiting and cleaning up: check again. If that doesn't help, is something else running on the VM?"; }
printable() { devlab_cap_printable "$PRIVATE/secrets"; }
# list: lines to "a; b; c", at most five.
list() {
  local lines
  lines=$(cat)
  printf '%s%s' "$(head -n 5 <<<"$lines" | paste -sd '|' - | sed 's/|/; /g' | printable)" \
    "$([ "$(grep -c . <<<"$lines")" -le 5 ] || echo "; and more")"
}

cleanup() {
  local rc=0 status=0
  devlab_cap_stop_left
  # First what hurts most: the walls, the errors. Then main and the Deployment, which take longest.
  if [ -e "$KEEP" ]; then devlab_cap_policies_back "$KEEP" || rc=1; fi
  devlab_cap_check_back || rc=1
  devlab_cap_state_unlock || rc=1
  devlab_cap_login_rule_off || rc=1
  devlab_hello_check_cleanup || status=$?
  rm -rf "$DEVLAB_CAP_DIR"
  # 2 has a message of its own: main is protected.
  [ "$status" = 0 ] || return "$status"
  return "$rc"
}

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

if ! devlab_cap_infra_clone; then
  check "the branch main of acme/infra can be cloned" 'false'
  info "The check got no main from http://ci:3000/acme/infra. Is the repository still there, with a branch main?"
  finish
fi
if ! devlab_hello_clone 2>/dev/null ||
  ! devlab_gitea_git "$PRIVATE" clone -q --mirror "$DEVLAB_GITEA_URL/$DEVLAB_CAP_SHOP" shop 2>/dev/null; then
  check "the repository acme/shop can be cloned" 'false'
  info "The Git server didn't give out acme/shop. If the VM has just started, check again in a moment."
  finish
fi
REPO=$DEVLAB_CHECK_DIR/shop
# The values that must not be printed, and must be in no commit, one per line: the token and the passphrase of the state, the
# database's password, the administrator's key. Other variables of the learner count only if they look like a secret: a
# short word or an address may stand anywhere.
{
  devlab_cap_as_learner 10 bash -c 'printf "%s\n" "$TF_HTTP_PASSWORD"
    for name in ${!TF_VAR_@} TF_ENCRYPTION; do
      value=${!name}
      # Inside a value with blocks, as TF_ENCRYPTION: only the passphrases.
      if [[ $value == *[{]* ]]; then
        grep -oE "passphrase\"?[[:space:]]*[=:][[:space:]]*\"[^\"]+\"" <<<"$value" | sed -E "s/^passphrase[^=:]*[=:][[:space:]]*\"(.*)\"$/\1/"
      elif [[ $name == *pass* ]]; then
        printf "%s\n" "$value"
      elif [ "${#value}" -ge 16 ] && [[ $value != *://* && $value != *[[:space:]]* ]]; then
        printf "%s\n" "$value"
      fi
    done' 2>/dev/null
  cat "$STATE/password"
  echo
  echo "$DEVLAB_GITEA_LEARNER_PASSWORD"
  kubectl config view --raw --minify -o jsonpath='{.users[0].user.client-key-data}' 2>/dev/null
  echo
} >"$PRIVATE/secrets"

# --- The state and the code of the platform ---

# run <name> <seconds> <tofu args...>: tofu in the fresh clone; its output goes to $PRIVATE/<name> only.
run() {
  local name=$1 seconds=$2
  shift 2
  devlab_cap_as_learner "$seconds" tofu "$@" >"$PRIVATE/$name" 2>"$PRIVATE/$name-errors"
}
# reason <name>: the titles of the errors in that output. Never more: below them, tofu prints lines of the code.
reason() {
  local titles
  titles=$(sed -nE 's/^[^A-Za-z]*Error: //p' "$PRIVATE/$1-errors" "$PRIVATE/$1" | sort -u | head -n 3 | paste -sd ';' - | printable)
  if grep -qE 'HTTP remote state endpoint requires auth|status code 401|HTTP error: 401' "$PRIVATE/$1-errors"; then
    info "Gitea refused the login for the state. The check takes it from ~/.config/infra.env, like your terminal."
  elif grep -qiE 'decryption failed' "$PRIVATE/$1-errors"; then
    info "tofu can't open the state with the passphrase of ~/.config/infra.env."
  fi
  info "tofu says: ${titles:-nothing. It gave no answer in time, or was stopped.}"
}

# Whoever starts a tofu now would disturb the check; and a lock that is still there is the first broken joint.
export FREE=no
if FOREIGN=$(devlab_cap_state_lock); then FREE=yes; fi
check "the state is free: nobody holds its lock" 'test "$FREE" = yes'
if [ "$FREE" != yes ]; then
  if WHO=$(jq -er '"\(.Who) since \(.Created[0:19]) UTC, ID \(.ID)"' <<<"$FOREIGN" 2>/dev/null); then
    info "The state is locked by $(printable <<<"$WHO"). Does this tofu still run somewhere? Only when you are sure that it doesn't: tofu force-unlock."
  else
    info "Gitea didn't give the lock of the state. Check again in a moment."
  fi
fi

export PLAN="" KNOWN=no
INIT=no
if run init 60 init -input=false -no-color -lockfile=readonly; then
  INIT=yes
  run plan 60 plan -input=false -no-color -lock=false -detailed-exitcode
  PLAN=$?
  if run show 30 show -json; then
    # One line for each object: <kind> <namespace or -> <name>, for every type of resource, also in modules.
    jq -r '[.. | objects | select(.mode? == "managed" and has("values")) |
      if .type == "kubernetes_manifest" then (.values.object // .values.manifest) | [.kind, .metadata.namespace, .metadata.name]
      else [(.type | sub("^kubernetes_"; "") | sub("_v[0-9]+$"; "")), .values.metadata[0]?.namespace, .values.metadata[0]?.name] end]
      | .[] | "\(.[0] | tostring | ascii_downcase | gsub("_"; "")) \(.[1] // "" | if . == "" then "-" else . end) \(.[2])"' \
      "$PRIVATE/show" 2>/dev/null | sort -u >"$PRIVATE/known"
    if grep -q '^namespace - shop$' "$PRIVATE/known" && grep -q '^namespace - monitoring$' "$PRIVATE/known"; then KNOWN=yes; fi
  fi
fi
check "the platform is there: with a fresh clone of main, tofu plan says \"No changes\"" 'test "$PLAN" = 0 && test "$KNOWN" = yes'
if [ "$INIT" != yes ]; then
  info "tofu init didn't work in a fresh clone of main of acme/infra."
  reason init
elif [ "$PLAN" = 2 ]; then
  info "tofu still wants: $(sed -nE 's/^Plan: //p' "$PRIVATE/plan" | head -n 1 | printable) $(sed -nE 's/^ *# (.* (will|must) be .*)/\1/p' "$PRIVATE/plan" | head -n 6 | list)"
elif [ "$PLAN" != 0 ]; then
  info "tofu plan didn't work in a fresh clone of main."
  reason plan
elif [ "$KNOWN" != yes ]; then
  info "The plan is empty, but the state doesn't have both namespaces, shop and monitoring. Is their code still on main?"
fi

# In Gitea, encrypted, and the one that the code uses: an old state or a new one.
export SEALED=no OPEN="" SAME=no
STORED=$(devlab_cap_state GET "")
STORED_CODE=$(tail -n 1 <<<"$STORED")
if [ "$STORED_CODE" = 200 ] && sed '$d' <<<"$STORED" |
  jq -e '(.encrypted_data | type == "string") and (has("resources") | not)' >/dev/null 2>&1; then SEALED=yes; fi
read -r OPEN _ < <(devlab_cap_state_open_versions)
HTTP=no
if jq -e --arg url "$DEVLAB_CAP_STATE_URL" '.backend.type == "http" and .backend.config.address == $url' \
  "$DEVLAB_CAP_DIR/infra/.terraform/terraform.tfstate" >/dev/null 2>&1; then HTTP=yes; fi
if [ "$INIT$HTTP" = yesyes ]; then
  if ! devlab_cap_as_learner 30 tofu state pull >"$PRIVATE/pulled" 2>/dev/null; then
    SAME=unread
  elif [ "$(jq -r '"\(.lineage) \(.serial)"' "$PRIVATE/pulled" 2>/dev/null)" = "$(sed '$d' <<<"$STORED" | jq -r '"\(.lineage) \(.serial)"' 2>/dev/null)" ]; then
    SAME=yes
  fi
fi
rm -f "$PRIVATE/pulled"
check "the state of the code is in Gitea, at its old address, and every stored version is encrypted" \
  'test "$SEALED" = yes && test "$OPEN" = 0 && test "$SAME" = yes'
if [ "$INIT" != yes ]; then
  info "Without tofu init, the check can't tell which state the code uses. See above."
elif [ "$HTTP" != yes ]; then
  info "The code on main doesn't keep its state at $DEVLAB_CAP_STATE_URL. A state on one computer only is lost with that computer."
elif [ "$STORED_CODE" = 404 ]; then
  info "There is no state at $DEVLAB_CAP_STATE_URL."
elif [ "$STORED_CODE" != 200 ] || [ -z "$OPEN" ]; then
  info "Gitea didn't give the state and its versions. Check again in a moment."
elif [ "$SEALED" != yes ]; then
  info "Everybody can read the state at $DEVLAB_CAP_STATE_URL: it isn't encrypted."
elif [ "$OPEN" != 0 ]; then
  info "$OPEN of the stored versions of the state are not encrypted. Delete them on the page Packages of acme (terraform, platform)."
elif [ "$SAME" != yes ]; then
  info "The check could not read the state with the code on main, or something else changed it at the same time. Check again in a moment."
fi

# --- The shop as it is ---

HEAD_SHA=$(git -C "$REPO" rev-parse HEAD)
# exec, here and below: a subshell that waits must not keep the check's lock when only the check is killed.
HEAD_RUN=$(exec 9>&-; devlab_hello_run "$HEAD_SHA" "$(left 60)" push)
# After a restart of the VM, or right after another check, pods need a moment. One limit for all of them.
PODS_UNTIL=$(($(passed) + $(left 45)))
LONGER=no
while :; do
  IMAGE="" READY=0 ANSWERED=no
  if DEPLOYMENT=$(kube -n shop get deployment shop --ignore-not-found -o json 2>/dev/null); then
    ANSWERED=yes
    if [ -n "$DEPLOYMENT" ]; then
      IMAGE=$(jq -r '.spec.template.spec.containers[0].image' <<<"$DEPLOYMENT")
      # Ready and new: as long as old pods are there, some of the ready ones are old.
      READY=$(jq -r 'if (.status.observedGeneration // 0) < .metadata.generation then 0
        else [([.status.readyReplicas // 0, .status.updatedReplicas // 0] | min) - ((.status.replicas // 0) - (.status.updatedReplicas // 0)), 0] | max end' <<<"$DEPLOYMENT")
    fi
  fi
  if [ "$ANSWERED" = yes ] && { [ "${IMAGE%@sha256:*}" != "ci:3000/$DEVLAB_CAP_SHOP:$HEAD_SHA" ] || [ "$READY" -ge 2 ]; }; then break; fi
  if [ "$(passed)" -ge "$PODS_UNTIL" ]; then
    # Once: a new pod of the database costs the shop more time.
    if [ "$LONGER" = yes ] || ! devlab_cap_database_starts; then break; fi
    LONGER=yes
    PODS_UNTIL=$(($(passed) + $(left 15)))
  fi
  sleep 1
done
export HEAD_RUN READY NEWEST=no RUNS=no
if [ "${IMAGE%@sha256:*}" = "ci:3000/$DEVLAB_CAP_SHOP:$HEAD_SHA" ]; then NEWEST=yes; fi
if [ "$HEAD_RUN$NEWEST" = successyes ] && [ "$READY" -ge 2 ]; then RUNS=yes; fi
check "the shop is there: the newest run on main of acme/shop is green, and two pods run its image" 'test "$RUNS" = yes'
if [ "$ANSWERED" != yes ]; then
  info "The cluster didn't say what runs in shop. Check again in a moment."
elif [ "$HEAD_RUN" = running ]; then
  info "The run of the newest commit isn't finished. Look at it on the page Actions, and check again when it is."
elif [ "$HEAD_RUN" = none ]; then
  info "The newest commit on main has started no run. Is [skip ci] in its message?"
elif [ "$HEAD_RUN" != success ]; then
  info "The run of the newest commit: $HEAD_RUN. The page Actions shows the step that is red, and its log says why."
elif [ -z "$DEPLOYMENT" ]; then
  info "The newest run is green, but there is no Deployment shop. Is that run from before the cluster was lost? The pipeline has to work again."
elif [ "$NEWEST" != yes ]; then
  info "The Deployment shop has the image $(printable <<<"$IMAGE"), and the newest commit is $HEAD_SHA."
elif [ "$RUNS" != yes ]; then
  info "$READY pods of the newest version are ready: kubectl -n shop get pods, kubectl -n shop logs deployment/shop"
fi

# In a cluster without the two namespaces, nothing is made by hand and nobody may do anything: that says nothing.
PLACED=no
if [ "$KNOWN" = yes ]; then
  if ! SPACES=$(kube get namespaces shop monitoring --ignore-not-found -o name 2>/dev/null); then
    PLACED=unknown
  elif [ "$(grep -c . <<<"$SPACES")" = 2 ]; then
    PLACED=yes
  fi
fi
export BY_HAND ASKED=no MAY MODEST=no
if [ "$PLACED" = unknown ]; then
  later "whether something was made with kubectl only, and what the logins may do. The cluster didn't answer; check again in a moment."
elif [ "$PLACED" != yes ]; then
  later "whether something was made with kubectl only, and what the logins may do. For that, the platform has to be there first."
else
  if BY_HAND=$(devlab_cap_by_hand "$PRIVATE/known" "$REPO"); then ASKED=yes; fi
  check "nothing in shop and monitoring is there that no code makes" 'test "$ASKED" = yes && test -z "$BY_HAND"'
  if [ "$ASKED" != yes ]; then
    info "The cluster didn't give the list of what is in shop and monitoring. Check again in a moment."
  elif [ -n "$BY_HAND" ]; then
    info "In no code: $(list <<<"$BY_HAND"). When the cluster is lost once more, these are lost too. If you need it, write it into ~/infra or ~/shop; if not, delete it."
  fi

  # Who the pipeline is, the check's commit shows below. What this login may do is asked here, short: lab 9.1 has the whole list.
  # Without this list, nobody knows whom to ask about.
  ACCOUNTS=""
  if WORKERS=$(kube -n monitoring get deployments -o json 2>/dev/null); then
    ACCOUNTS=$(jq -r '[.items[] | .spec.template.spec.serviceAccountName // "default"] | unique | .[]' <<<"$WORKERS" | head -n 5)
  fi
  {
    sed 's/^/shop\/deployer /' <<'RIGHTS'
* * -
create roles shop
create rolebindings shop
create clusterrolebindings -
patch networkpolicies shop
delete networkpolicies shop
patch resourcequotas shop
patch namespaces -
create pods/exec shop
get secrets monitoring
patch deployments monitoring
get secrets kube-system
create pods kube-system
RIGHTS
    for account in $ACCOUNTS; do
      sed "s/^/monitoring\/$account /" <<'RIGHTS'
* * -
get secrets shop
get secrets monitoring
get secrets kube-system
create pods shop
create pods monitoring
create pods/exec shop
patch deployments shop
patch configmaps monitoring
create rolebindings shop
create clusterrolebindings -
RIGHTS
    done
  } >"$PRIVATE/rights"
  if [ -n "$ACCOUNTS" ] && MAY=$(devlab_cap_may <"$PRIVATE/rights"); then MODEST=yes; fi
  check "the logins of the pipeline and of the monitoring may do no more than in lab 9.1 and 9.4" 'test "$MODEST" = yes && test -z "$MAY"'
  if [ "$MODEST" != yes ]; then
    info "The cluster didn't say what the logins may do. Check again in a moment."
  elif [ -n "$MAY" ]; then
    # Whoever may do everything, may do each of the others too.
    if grep -q ': everything' <<<"$MAY"; then MAY=$(grep ': everything' <<<"$MAY"); fi
    info "Allowed, and nobody needs it: $(list <<<"$MAY"). Look for the Role, RoleBinding or ClusterRoleBinding: kubectl get rolebindings,clusterrolebindings -A -o wide"
  fi
fi

# --- HTTPS, the orders, the secrets, the runbook ---

# The CA, read as the learner.
as_learner() { timeout 15 runuser -u learner -- env -i HOME=/home/learner PATH=/usr/bin:/bin "$@" </dev/null 9>&-; }
as_learner head -c 100000 /home/learner/ca/ca.crt >"$PRIVATE/ca.crt" 2>/dev/null
# site <path> [curl options...]: a request over HTTPS as somebody who trusts only the learner's CA.
site() {
  local path=$1
  shift
  curl -s -m 5 --cacert "$PRIVATE/ca.crt" --capath /dev/null --resolve "$SITE:443:127.0.0.1" "$@" "https://$SITE$path" 9>&-
}
export HTTPS=no
UNTIL=$(($(passed) + $(left 25)))
while [ "$RUNS" = yes ]; do
  site /api/products >"$PRIVATE/answer" 2>/dev/null
  CURL=$?
  if [ "$CURL" = 0 ] && grep -q priceCents "$PRIVATE/answer"; then HTTPS=yes; fi
  if [ "$HTTPS" = yes ] || [ "$(passed)" -ge "$UNTIL" ]; then break; fi
  sleep 1
done
if [ "$RUNS" != yes ]; then
  later "HTTPS, what is open to the outside, and the orders of the backup. For these, the shop has to run first."
else
  # outside <http|https> <path>: "<status> <curl's exit code>", without a look at the certificate.
  outside() {
    local port=443 code
    if [ "$1" = http ]; then port=80; fi
    code=$(curl -sk -m 5 --path-as-is -o "$PRIVATE/answer" -w '%{http_code}' --resolve "$SITE:$port:127.0.0.1" "$1://$SITE$2" 2>/dev/null 9>&-)
    echo "${code:-000} $?"
  }
  SHUT=yes DOORS="" SILENT=""
  if [ "$HTTPS" = yes ]; then
    for one in "http /api/products" "http /" "https /actuator/prometheus" "https /chaos" "https //chaos"; do
      read -r CODE CURL < <(outside "${one% *}" "${one#* }")
      case $CODE in
      2*) DOORS="$DOORS ${one/ /://$SITE}" ;;
      # Refused is closed. Everything else without an answer proves nothing.
      000) if [ "$CURL" != 7 ]; then SILENT="$SILENT ${one/ /://$SITE}"; fi ;;
      esac
    done
  fi
  if [ -n "$DOORS$SILENT" ]; then SHUT=no; fi
  export SHUT
  check "https://$SITE shows the products with a certificate of the CA in ~/ca, plain HTTP gives out nothing, /actuator and /chaos are closed" \
    'test "$HTTPS" = yes && test "$SHUT" = yes'
  if [ "$HTTPS" != yes ]; then
    case $CURL in
    7 | 28 | 35) info "On port 443, nobody answered in time (curl ends with $CURL). A new route needs a moment. Look at: kubectl -n shop get ingress" ;;
    51 | 60 | 77) info "With ~/ca/ca.crt alone, the server's certificate can't be checked. The server shows: $(echo | timeout 10 openssl s_client -connect 127.0.0.1:443 -servername "$SITE" 2>/dev/null 9>&- | openssl x509 -noout -issuer 2>/dev/null | printable). It has to be the one of k8s/tls.yaml, of the CA in ~/ca." ;;
    *) info "The certificate is right, but https://$SITE/api/products doesn't give the products: kubectl -n shop logs deployment/shop" ;;
    esac
  fi
  if [ -n "$DOORS" ]; then info "Open to everybody:$DOORS. Lab 9.3 had closed that."; fi
  if [ -n "$SILENT" ]; then info "Could not be tested, because there was no answer in time:$SILENT. Check again in a moment."; fi

  if [ "$HTTPS" != yes ]; then
    later "whether the orders of the backup are there. The check asks for them over HTTPS."
  else
    export ORDERS=unknown
    if site /api/orders >"$PRIVATE/orders" 2>/dev/null && jq -e 'type == "array"' "$PRIVATE/orders" >/dev/null 2>&1; then
      ORDERS=$(jq --slurpfile saved "$STATE/orders.json" '[.[] | {id, productId, quantity, totalCents}] as $now
        | [$saved[0][] | select(. as $one | any($now[]; . == $one))] | length' "$PRIVATE/orders" 2>/dev/null)
    fi
    export ORDERS=${ORDERS:-unknown} WANT
    WANT=$(jq length "$STATE/orders.json")
    check "the orders of last night's backup are in the shop" 'test "$ORDERS" = "$WANT"'
    if [ "$ORDERS" = unknown ]; then
      info "The shop didn't give its orders at https://$SITE/api/orders: kubectl -n shop logs deployment/shop"
    elif [ "$ORDERS" != "$WANT" ]; then
      info "$ORDERS of the $WANT orders from the file in ~/backup are there, with the same numbers. The shop has $(jq length "$PRIVATE/orders") orders. The file is SQL, and psql is in the pod postgres-0."
    fi
  fi
fi

# with_key <key file> <file>: does this private key alone open it?
with_key() {
  env -i PATH="$PATH" HOME="$PRIVATE" SOPS_DISABLE_VERSION_CHECK=true SOPS_AGE_KEY_FILE="$1" \
    timeout 20 sops decrypt --input-type yaml --output-type json "$2" 2>/dev/null 9>&-
}
export CLOSED_WHY=""
for one in "secret.yaml shop-db password" "tls.yaml shop-tls tls.key"; do
  read -r file name key <<<"$one"
  if [ ! -f "$REPO/k8s/$file" ]; then
    CLOSED_WHY="$CLOSED_WHY There is no k8s/$file on main."
  elif ! grep -qE "^ *\"?${key/./\\.}\"?: *\"?ENC\[" "$REPO/k8s/$file"; then
    CLOSED_WHY="$CLOSED_WHY In k8s/$file, the value of $key is not encrypted."
  else
    for who in "pipeline.key the pipeline" "nodira.key Nodira"; do
      with_key "$STATE/${who%% *}" "$REPO/k8s/$file" |
        jq -e --arg name "$name" '.kind == "Secret" and .metadata.name == $name' >/dev/null 2>&1 ||
        CLOSED_WHY="$CLOSED_WHY The key of ${who#* } doesn't open k8s/$file as the Secret $name."
    done
  fi
done
check "the secrets in acme/shop are encrypted, and the pipeline's key and Nodira's both open them" 'test -z "$CLOSED_WHY"'
if [ -n "$CLOSED_WHY" ]; then info "${CLOSED_WHY# }"; fi

# find.py <secrets> <runbook> <repository>...: where one of these values, or a private key, stands: "<what> in <where>". In every
# object of the repositories, as it is or in base64 (once or twice). And "maybe <word> <where>": 40 characters that look like a
# token of Gitea and are no object of these repositories. Whether they are one, only the server knows.
cat >"$PRIVATE/find.py" <<'PY'
import base64, os, re, subprocess, sys

KEY = re.compile(rb"-----BEGIN[A-Z]*PRIVATEKEY-----(?:\\n|\\r)*(?:[A-Za-z0-9+/]{40}|Proc-Type:)|AGE-SECRET-KEY-1[0-9A-Z]{58}")
KINDS = (b"", b"RSA ", b"EC ", b"ENCRYPTED ", b"OPENSSH ")
MOST = 50_000_000


def forms(word, depth):
    if depth == 0:
        return
    for shift in range(3):
        # Only the characters that don't depend on what stands before and after the word.
        code = base64.b64encode(b"\0" * shift + word)[(0, 2, 3)[shift]:(shift + len(word)) * 8 // 6]
        yield code
        yield from forms(code, depth - 1)


keys = {form for word in [b"-----BEGIN " + kind + b"PRIVATE KEY-----" for kind in KINDS] + [b"AGE-SECRET-KEY-1"] for form in forms(word, 2)}
with open(sys.argv[1], "rb") as file:
    values = [line.strip() for line in file.read().splitlines() if len(line.strip()) > 7]
values = {form for word in values for form in [re.sub(rb"\s+", b"", word), *forms(word, 2)]}


JWT = re.compile(rb"eyJ[\w-]{10,}\.(eyJ[\w-]{20,})\.[\w-]{20,}")
CODED = re.compile(rb"[A-Za-z0-9+/]{100,}")
HEX = re.compile(rb"(?<![0-9A-Za-z])[0-9a-f]{40}(?![0-9A-Za-z])")
words, known = {}, set()


def login(part):
    try:
        return b"system:serviceaccount:" in base64.urlsafe_b64decode(part + b"=" * (-len(part) % 4))
    except ValueError:
        return False  # only looks like a token


def logins(text):
    """Is a ServiceAccount's token in it, as it is or in base64 (also broken into lines), as in a Secret or a kubeconfig?"""
    if any(login(part) for part in JWT.findall(text)):
        return True
    for code in CODED.findall(re.sub(rb"\s+", b"", text)):
        for shift in range(4):
            part = code[shift:]
            try:
                plain = base64.b64decode(part[:len(part) // 4 * 4])
            except ValueError:
                continue
            if any(login(one) for one in JWT.findall(plain)):
                return True
    return False


def search(text, where):
    token = len(text) < 1 << 20 and logins(text)
    where = "".join(c if c.isprintable() else "?" for c in where)[:100]
    for word in HEX.findall(text):
        words.setdefault(word, where)
    text = re.sub(rb"\s+", b"", text)
    if KEY.search(text) or any(key in text for key in keys):
        print("a private key in " + where, flush=True)
    if any(value in text for value in values):
        print("a password, passphrase or token in " + where, flush=True)
    if token:
        print("a login for the cluster in " + where, flush=True)


try:
    with open(sys.argv[2], "rb") as file:
        search(file.read(MOST), "~/runbook.md")
except FileNotFoundError:
    pass
for repository in sys.argv[3:]:
    git, names = ["git", "-C", repository], {}
    title = {"history": "acme/infra", "shop": "acme/shop"}[os.path.basename(repository)]
    for line in subprocess.run([*git, "rev-list", "--all", "--objects"], stdout=subprocess.PIPE, check=True).stdout.splitlines():
        sha, _, path = line.partition(b" ")
        names[sha] = path.decode("utf-8", "replace")
    known.update(names)
    with subprocess.Popen([*git, "cat-file", "--batch", "--batch-all-objects"], stdout=subprocess.PIPE) as objects:
        for header in objects.stdout:
            sha, kind, size = header.split()
            size = int(size)
            if size > MOST:
                print("partly", flush=True)
                while size > 0:
                    size -= len(objects.stdout.read(min(size, 1 << 20))) or size
                objects.stdout.read(1)
                continue
            text = objects.stdout.read(size)
            objects.stdout.read(1)
            if kind != b"tree":
                search(text, title + ": " + (names.get(sha) or ("the message of " + sha[:8].decode() if kind == b"commit" else "a file")))
    if objects.returncode != 0:
        sys.exit(1)
# The values above are found already. A thousand are more than any repository of these labs has.
for word in [word for word in words if word not in known and word not in values][:1000]:
    print("maybe", word.decode(), words[word], flush=True)
PY
as_learner head -c 1000000 /home/learner/runbook.md >"$PRIVATE/runbook" 2>/dev/null
export BOOK=no SEARCHED=yes FOUND
if grep -q '[^[:space:]]' "$PRIVATE/runbook"; then BOOK=yes; fi
check "there is a runbook in ~/runbook.md" 'test "$BOOK" = yes'
if [ "$BOOK" != yes ]; then
  info "The file isn't there, or it is empty. What did you do, in which order, and what would have saved you time? The check doesn't grade the text."
fi
FOUND=$(exec 9>&-; ulimit -v 2000000 && timeout 60 python3 -I "$PRIVATE/find.py" "$PRIVATE/secrets" "$PRIVATE/runbook" "$PRIVATE/history" "$PRIVATE/shop" 2>/dev/null) || SEARCHED=no
PARTLY=$(grep -cx partly <<<"$FOUND")
# 401: no such token (any more). 403: a real one that may not read this page. The word is on no command line.
TOKENS=$(
  exec 9>&-
  while read -r _ word where; do
    case $(curl -s -m 5 -o /dev/null -w '%{http_code}' -H @- "$DEVLAB_GITEA_URL/api/v1/user" <<<"Authorization: token $word") in
    200 | 403) echo "a token of the Git server in $where" ;;
    401) ;;
    *) exit 1 ;;
    esac
  done < <(grep '^maybe ' <<<"$FOUND")
) || SEARCHED=no
FOUND=$(printf '%s\n' "$FOUND" "$TOKENS" | grep -vE '^(partly|maybe .*|)$' | sort -u)
check "no password, token or private key is in a commit or in the runbook" 'test "$SEARCHED" = yes && test -z "$FOUND"'
if [ -n "$FOUND" ]; then
  info "Found: $(list <<<"$FOUND"). Take it out of the runbook, and write there where it is kept. If it is in a commit, a new commit doesn't take it out of the history: in real life you would make a new one; here, click Reset and start again."
elif [ "$SEARCHED" != yes ]; then
  info "The check's own search ended too early. Until then it has found nothing, but that proves nothing. Check again in a moment."
fi
if [ "$PARTLY" != 0 ]; then info "$PARTLY very large files in the history were not searched."; fi

# --- The walls: deleted, made again from the code, and then asked ---

line() { jq -cS '[.metadata.namespace, .metadata.name, .spec]'; }
kept() { find "$KEEP" -name '*.json' -exec cat {} + | line | LC_ALL=C sort; }
live() {
  local list
  list=$(devlab_cap_policies "$1") || return 1
  jq -c '.items[]' <<<"$list" | line
}
export CODE=no
CODE_WHY=""
if [ "$PLAN" != 0 ] || [ "$KNOWN" != yes ]; then
  later "whether tofu apply brings the walls back. For that, tofu plan has to say \"No changes\" first."
elif [ "$FREE" != yes ]; then
  later "whether tofu apply brings the walls back. For that, the state must not be locked."
elif [ "$(passed)" -gt 110 ]; then
  check "the NetworkPolicies are in the code: deleted by hand, tofu apply brings all of them back" 'false'
  slow "didn't begin with this one"
else
  # All is noted before anything goes.
  if ! devlab_cap_policies_keep "$KEEP" shop monitoring; then
    rm -rf "$KEEP"
    CODE_WHY="The cluster didn't give the NetworkPolicies, so the check has deleted nothing. Check again in a moment."
  else
    kept >"$PRIVATE/before"
    AWAY=yes
    devlab_cap_policies_away "$KEEP" shop monitoring || AWAY=no
    # A state that is locked takes no new version.
    devlab_cap_state_unlock
    if [ "$AWAY" != yes ]; then
      CODE_WHY="The check could not delete all NetworkPolicies, or not make sure that they come back. Check again in a moment."
    elif ! run apply 90 apply -input=false -no-color -auto-approve -lock=false; then
      CODE_WHY=apply
    elif ! live shop >"$PRIVATE/live" || ! live monitoring >>"$PRIVATE/live"; then
      CODE_WHY="After tofu apply, the cluster didn't give the NetworkPolicies. Check again in a moment."
    else
      GONE=$(LC_ALL=C comm -23 "$PRIVATE/before" <(LC_ALL=C sort "$PRIVATE/live") | jq -r '"\(.[1]) in \(.[0])"')
      if [ -n "$GONE" ]; then
        CODE_WHY="The check deleted all NetworkPolicies, and tofu apply didn't bring back these as they were: $(list <<<"$GONE"). Made with kubectl, they were lost with the old cluster once already."
      fi
    fi
    # What is still missing comes back now, so what follows tests the walls as the learner has them.
    devlab_cap_policies_back "$KEEP" || CODE_WHY=${CODE_WHY:-"The cluster didn't say whether all NetworkPolicies are back. Check again in a moment."}
  fi
  if [ -z "$CODE_WHY" ]; then CODE=yes; fi
  check "the NetworkPolicies are in the code: deleted by hand, tofu apply brings all of them back" 'test "$CODE" = yes'
  if [ "$CODE_WHY" = apply ]; then
    info "The check deleted all NetworkPolicies, and tofu apply from a fresh clone of main failed. The check puts them back itself."
    reason apply
  elif [ -n "$CODE_WHY" ]; then
    info "$CODE_WHY"
  fi
fi

# ready_pod <namespace> <Deployment>: a ready pod of it. As long as the Deployment is there, pods have until PODS_UNTIL.
ready_pod() { # always in $(...): the subshell doesn't keep the check's lock
  local pod
  exec 9>&-
  while :; do
    if pod=$(devlab_cap_pod "$1" "$2") && [ -n "$pod" ]; then
      echo "$pod"
      return
    fi
    if [ "$(passed)" -ge "$PODS_UNTIL" ] || [ -z "$(kube -n "$1" get deployment "$2" --ignore-not-found -o name 2>&1)" ]; then return 1; fi
    sleep 1
  done
}
SHOP=$(ready_pod shop shop)
PROM=$(ready_pod monitoring prometheus)
ALERT=$(ready_pod monitoring alertmanager)
TRAEFIK=$(ready_pod kube-system traefik)
declare -A REFUSED=() UNSURE=()
place() { # place <namespace> <name> [label=value]: a pod of the check, or why not
  local why
  if ! why=$(devlab_cap_probe_pod "$@"); then
    REFUSED[$1/devlab-$2]="the cluster did not start the check's pod in $1: ${why:-no answer}"
  fi
}
# probe_walls: asks all ways at the same moment. The answers are in $PRIVATE/probed.
probe_walls() {
  REFUSED=()
  PLACES=yes
  devlab_cap_outside on || PLACES="the check could not build its own \"internet\""
  place default probe
  place monitoring probe
  # With a free way out: or its own closed door would hide that the other side lets everybody in.
  place shop free dev.devlab/free=1
  place monitoring free dev.devlab/free=1
  if ! devlab_cap_free_out shop monitoring; then
    for one in shop monitoring; do
      REFUSED[$one/devlab-free]=${REFUSED[$one/devlab-free]:-"the check could not make its own NetworkPolicies"}
    done
  fi
  # The short version of the probes of 9.3 and 9.4: name (its first letter is the line of the check), from, to, port, expected, in words.
  cat >"$PRIVATE/ways" <<WAYS
a-default-shop|default/devlab-probe|shop/$SHOP|8080|blocked|a pod in default -> the shop
a-default-data|default/devlab-probe|shop/postgres-0|5432|blocked|a pod in default -> the database
a-shop-shop|shop/devlab-free|shop/$SHOP|8080|blocked|another pod in shop -> the shop
a-shop-data|shop/devlab-free|shop/postgres-0|5432|blocked|another pod in shop -> the database
a-mon-shop|monitoring/devlab-free|shop/$SHOP|8080|blocked|another pod in monitoring -> the shop
a-mon-data|monitoring/devlab-free|shop/postgres-0|5432|blocked|a pod in monitoring -> the database
a-data|shop/$SHOP|shop/postgres-0|5432|open|the shop -> the database
a-names|shop/$SHOP|dns|53|open|the shop -> the cluster's DNS
a-out|shop/$SHOP|outside|443|blocked|the shop -> the internet, port 443
a-dataport|shop/$SHOP|outside|5432|blocked|the shop -> the internet, port 5432
a-gitea|shop/$SHOP|gateway|3000|blocked|the shop -> Gitea on the VM
a-pager|shop/$SHOP|gateway|9095|blocked|the shop -> the pager
a-api|shop/$SHOP|api|443|blocked|the shop -> the API of Kubernetes
a-dataout|shop/postgres-0|outside|443|blocked|the database -> the internet, port 443
a-prom-out|monitoring/$PROM|outside|443|blocked|Prometheus -> the internet, port 443
a-prom-port|monitoring/$PROM|outside|8080|blocked|Prometheus -> the internet, port 8080
a-prom-port2|monitoring/$PROM|outside|9093|blocked|Prometheus -> the internet, port 9093
a-prom-port3|monitoring/$PROM|outside|6443|blocked|Prometheus -> the internet, port 6443
a-prom-gitea|monitoring/$PROM|gateway|3000|blocked|Prometheus -> Gitea on the VM
a-prom-data|monitoring/$PROM|shop/postgres-0|5432|blocked|Prometheus -> the database
a-alert-out|monitoring/$ALERT|outside|443|blocked|Alertmanager -> the internet, port 443
a-alert-port|monitoring/$ALERT|outside|9095|blocked|Alertmanager -> the internet, port 9095
a-alert-gitea|monitoring/$ALERT|gateway|3000|blocked|Alertmanager -> Gitea on the VM
a-to-prom|default/devlab-probe|monitoring/$PROM|9090|blocked|a pod in default -> Prometheus
a-to-alert|default/devlab-probe|monitoring/$ALERT|9093|blocked|a pod in default -> Alertmanager
a-web-prom|kube-system/$TRAEFIK|monitoring/$PROM|9090|blocked|Traefik, so everybody outside -> Prometheus
a-web-alert|kube-system/$TRAEFIK|monitoring/$ALERT|9093|blocked|Traefik, so everybody outside -> Alertmanager
a-shop-prom|shop/devlab-free|monitoring/$PROM|9090|blocked|a pod in shop -> Prometheus
a-mon-prom|monitoring/devlab-free|monitoring/$PROM|9090|blocked|another pod in monitoring -> Prometheus
a-prom-pager|monitoring/$PROM|gateway|9095|blocked|Prometheus -> the pager
a-mon-pager|monitoring/devlab-probe|gateway|9095|blocked|another pod in monitoring -> the pager
a-mon-alert|monitoring/devlab-free|monitoring/$ALERT|9093|blocked|another pod in monitoring -> Alertmanager
b-shop|monitoring/$PROM|shop/$SHOP|8080|open|Prometheus -> the shop, port 8080
b-alert|monitoring/$PROM|monitoring/$ALERT|9093|open|Prometheus -> Alertmanager, port 9093
b-pager|monitoring/$ALERT|gateway|9095|open|Alertmanager -> the pager, 172.28.0.1 port 9095
WAYS
  # exec: bash would keep a copy of the check's lock in the pipe's subshell, which outlives a killed check.
  awk -F'|' '{ print $1, $2, $3, $4, $5 }' "$PRIVATE/ways" | (exec 9>&-; devlab_cap_probes 25) >"$PRIVATE/probed"
  # They go at once: a rollout needs the pods' share of the quota, and a second round makes its own.
  devlab_k8s_check_cleanup
  timeout 15 kubectl delete networkpolicies -A -l "$DEVLAB_K8S_CHECK_LABEL" >/dev/null 2>&1 9>&-
  devlab_cap_outside off
}
# walls <letter>: are all probes of this line as they should be? Sets TOO_OPEN, TOO_CLOSED and UNSURE: by reason, what
# could not be tested.
walls() {
  local name from to want text got why
  TOO_OPEN="" TOO_CLOSED="" UNSURE=()
  while IFS='|' read -r name from to _ want text; do
    [ "${name%%-*}" = "$1" ] || continue
    read -r _ got why < <(grep "^$name " "$PRIVATE/probed")
    case ${got:-unknown} in
    "$want") ;;
    open) TOO_OPEN="$TOO_OPEN${TOO_OPEN:+; }$text" ;;
    blocked) TOO_CLOSED="$TOO_CLOSED${TOO_CLOSED:+; }$text" ;;
    *)
      # Why the check's own pod or its "internet" is missing says more than that it is.
      if [ -n "${REFUSED[$from]:-}" ]; then
        why=${REFUSED[$from]}
      elif [ "$to" = outside ] && [ "$PLACES" != yes ]; then
        why=$PLACES
      fi
      why=${why:-the probe gave no answer; check again in a moment}
      UNSURE[$why]="${UNSURE[$why]:-}${UNSURE[$why]:+; }$text"
      ;;
    esac
  done <"$PRIVATE/ways"
  [ -z "$TOO_OPEN$TOO_CLOSED" ] && [ "${#UNSURE[@]}" = 0 ]
}
tell_walls() {
  local why
  if [ -n "$TOO_CLOSED" ]; then info "Closed, and has to be open: $TOO_CLOSED."; fi
  if [ -n "$TOO_OPEN" ]; then info "Open, and must be closed: $TOO_OPEN."; fi
  for why in "${!UNSURE[@]}"; do
    info "Could not be tested ($(printable <<<"$why")): ${UNSURE[$why]}."
  done
}
report_walls() {
  export WALLS_A=no WALLS_B=no
  if walls a; then WALLS_A=yes; fi
  check "the walls stand as before: in shop and monitoring, nobody reaches more than the drawing shows" 'test "$WALLS_A" = yes'
  tell_walls
  if walls b; then WALLS_B=yes; fi
  check "the way of an alert is open: Prometheus to the shop and to Alertmanager, Alertmanager to the pager" 'test "$WALLS_B" = yes'
  tell_walls
  if [[ "$TOO_CLOSED" == *"Prometheus -> the shop"* ]] && [ "$CODE" = yes ]; then
    info "Your code makes exactly these walls. So the way into the shop was never in the code: in the old cluster, somebody had opened it with kubectl."
  fi
}
# The probes work while the tests of the check's commit run, or right now if there will be no commit.
WALLS=todo
if [ -z "$SHOP" ] || [ -z "$PROM" ] || [ -z "$ALERT" ]; then
  WALLS=no
  MISSING=""
  if [ -z "$SHOP" ]; then MISSING="$MISSING shop"; fi
  if [ -z "$PROM" ]; then MISSING="$MISSING prometheus"; fi
  if [ -z "$ALERT" ]; then MISSING="$MISSING alertmanager"; fi
  later "who reaches whom. For that, these Deployments need a ready pod:$MISSING."
fi

# --- The whole way: a commit goes live ---

export LOGIN=unknown RULE=no LIVE=no NEW_RUN=none
if [ "$RUNS$HTTPS" != yesyes ]; then
  later "the whole way: a commit that goes live, errors, and the pager. For that, the shop has to run and to answer over HTTPS."
elif [ "$(passed)" -gt 190 ]; then
  check "a commit is live over HTTPS within 3 minutes" 'false'
  slow "sent no commit"
else
  install -d "$REPO/$WEB"
  cat >"$REPO/$WEB/DevlabCheck$R.java" <<JAVA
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
  START=$(passed)
  if ! devlab_hello_main_push "a new page" 0; then
    check "a commit is live over HTTPS within 3 minutes" 'false'
    info "The check could not push to main. If there is no reason above, check again in a moment."
  else
    if devlab_cap_login_rule "$MAIN_SHA"; then RULE=yes; fi
    if [ "$WALLS" = todo ]; then
      probe_walls
      # Did the new version begin before the probes ended? Then a pod may have gone away under them: what isn't right is asked once more.
      if [[ "$(devlab_hello_running shop)" != *"$MAIN_SHA"* ]] || { walls a && walls b; }; then
        WALLS=told
        report_walls
      fi
    fi
    UNTIL=$((START + 180))
    TRIED=no
    while :; do
      NEW_RUN=$(devlab_hello_run "$MAIN_SHA" 0 push)
      if [[ "$(devlab_hello_running shop)" == *"$MAIN_SHA"* ]]; then TRIED=yes; fi
      # Five times in a row: while the pods change, an old one may answer too.
      if [ "$TRIED" = yes ] && [ "$NEW_RUN" = success ]; then
        LIVE=yes
        for _ in 1 2 3 4 5; do
          if [ "$(site "/api/devlab-check/$R" 2>/dev/null)" != "$R" ]; then LIVE=no; fi
        done
      fi
      case $LIVE$NEW_RUN in
      yes*) break ;;
      nonone) if [ "$(passed)" -gt $((START + 25)) ]; then break; fi ;;
      norunning | nosuccess) ;;
      *) break ;;
      esac
      if [ "$(passed)" -ge "$UNTIL" ]; then break; fi
      sleep 1
    done
    # With the rule on, only deployer can have brought this version. A line in a log is no proof of that: a job can print any.
    if [ "$TRIED" = yes ]; then
      LOGIN=deployer
    else
      LOGIN=$(devlab_cap_login_refused "$MAIN_SHA")
      LOGIN=${LOGIN:-unknown}
    fi
    if [ "$LOGIN" = unknown ]; then
      later "which login the pipeline has: the Deployment never asked for the check's version, and no log shows a refused login."
    else
      check "the pipeline works in the new cluster with the login of deployer" 'test "$LOGIN" = deployer && test "$RULE" = yes'
      if [ "$LOGIN" != deployer ]; then
        info "The pipeline works as $LOGIN$([ "$LOGIN" != system:admin ] || echo ", the administrator, who may do everything"). The secret KUBECONFIG needs a token of deployer, as in lab 9.2."
      elif [ "$RULE" != yes ]; then
        info "The cluster didn't take the check's rule in time, so the check can't tell which login it was. Check again in a moment."
      fi
    fi
    if [ "$LOGIN" != deployer ] && [ "$LOGIN" != unknown ]; then
      later "how fast a commit is live. The pipeline needs the right login first: the check lets only deployer deploy its commit."
    else
      check "a commit is live over HTTPS within 3 minutes" 'test "$LIVE" = yes'
      if [ "$LIVE" = yes ]; then
        :
      elif [ "$NEW_RUN" = none ]; then
        info "The check's commit has started no run. Is a workflow switched off, or does ci.yml not run on every push to main?"
      elif [ "$NEW_RUN" = running ]; then
        info "The run of the check's commit was not finished after $(($(passed) - START)) seconds."
      elif [ "$NEW_RUN" != success ]; then
        info "The run of the check's commit, a new page: $NEW_RUN. Does a push of your own work? The page Actions shows your runs."
      else
        info "The run was green, but the new page didn't answer. The Deployment shop asks for $(devlab_hello_running shop | printable)."
      fi
    fi
  fi
fi

# Not asked yet, or disturbed by the new version. Its pods are other ones.
if [ "$WALLS" = todo ]; then
  PODS_UNTIL=$(($(passed) + 5))
  SHOP=$(ready_pod shop shop)
  if [ -z "$SHOP" ]; then
    later "who reaches whom. For that, the shop needs a ready pod."
  else
    probe_walls
    report_walls
  fi
fi

# --- And when it breaks, the pager rings ---

# prometheus <path> <file>: what Prometheus says, asked through the API server. Non-zero: no answer.
prometheus() {
  local pod
  pod=$(devlab_cap_pod monitoring prometheus) || return 1
  devlab_cap_ask monitoring "$pod" 9090 "/api/v1/$1" 20 20000000 >"$2" && jq -e 'type == "object" and .status == "success"' "$2" >/dev/null 2>&1
}
# watched <commit>: does Prometheus get numbers from two pods of the shop with this commit's image? 1: no. 2: no answer.
watched() {
  kube -n shop get pods -o json 2>/dev/null >"$PRIVATE/pods" && prometheus "targets?state=active" "$PRIVATE/targets" || return 2
  # The address of a pod is its IP address, or its own name in the DNS, as SRV records give it: 10-42-0-7.<service>...
  jq -e --arg sha "$1" --slurpfile said "$PRIVATE/targets" '
    def of_pod($ip): $ip != "" and (. == $ip + ":8080" or (startswith(($ip | gsub("[.]"; "-")) + ".") and endswith(":8080")));
    [$said[0].data.activeTargets[] | select(.health == "up") | .scrapeUrl | sub("^[a-z]+://"; "") | sub("[/?].*$"; "")] as $up
    | [.items[] | select(.metadata.deletionTimestamp == null and (.spec.containers[0].image | contains($sha))) | .status.podIP // ""
      | select(. as $ip | any($up[]; of_pod($ip)))] | length >= 2' "$PRIVATE/pods" >/dev/null 2>&1
}
firing() { # the alerts that fire in Prometheus right now. Non-zero: no answer.
  prometheus alerts "$PRIVATE/alerts" || return 1
  jq -r '[.data.alerts[] | select(.state == "firing") | .labels.alertname] | unique[] | .[0:60]' "$PRIVATE/alerts"
}
export RANG=no
if [ "$LIVE" != yes ]; then
  if [ "$RUNS$HTTPS" = yesyes ]; then later "whether the pager rings. For that, the check's commit has to be live: the check makes errors in this version."; fi
elif [ "$(passed)" -gt 405 ]; then
  check "errors in the new version: the pager rings within 90 seconds" 'false'
  slow "made no errors"
else
  UNTIL=$(($(passed) + 30))
  while :; do
    watched "$MAIN_SHA"
    WATCHED=$?
    if [ "$WATCHED" = 0 ] || [ "$(passed)" -ge "$UNTIL" ]; then break; fi
    sleep 1
  done
  if [ "$WATCHED" != 0 ]; then
    check "errors in the new version: the pager rings within 90 seconds" 'false'
    if [ "$WATCHED" = 2 ]; then
      info "Prometheus or the cluster gave no answer about the targets, so the check made no errors. Check again in a moment."
    else
      info "Prometheus gets no numbers from the two pods of the shop, so nobody would hear of errors there. The check made none. Prometheus says: $(jq -r '[.data.activeTargets[] | select(.health != "up") | .lastError | select(. != "")] | first // "nothing; it has \(length) targets"' "$PRIVATE/targets" 2>/dev/null | printable)"
      if BEFORE=$(firing) && [ -n "$BEFORE" ]; then
        info "Meanwhile these alerts fire, although the shop is fine: $(list <<<"$BEFORE")."
      fi
    fi
  else
    # An alert that is still ringing makes no new page.
    devlab_cap_quiet 20
    UNTIL=$(($(passed) + 30))
    BEFORE=""
    while BEFORE=$(firing) && [ -n "$BEFORE" ] && [ "$(passed)" -lt "$UNTIL" ]; do sleep 2; done
    # And one that only Alertmanager still has: from an experiment before the last tofu apply.
    FORGOTTEN=no
    devlab_cap_forgotten "$ALERT" 20 "$BEFORE" || FORGOTTEN=yes
    CUSTOMERS=no ERRORS=none
    if devlab_cap_requests on; then CUSTOMERS=yes; fi
    SINCE=$(devlab_cap_now)
    if [ "$(passed)" -gt 405 ]; then
      ERRORS=late
    elif [ "$CUSTOMERS" = yes ]; then
      devlab_cap_errors_on 50
      ERRORS=$?
    fi
    if [ "$ERRORS" != 0 ]; then
      check "errors in the new version: the pager rings within 90 seconds" 'false'
      if [ "$ERRORS" = late ]; then
        info "It took too long until the errors could begin ($(passed) seconds), so the check made none.$([ -z "$BEFORE" ] || echo " It waited for these alerts to end: $(list <<<"$BEFORE").") Check again."
      elif [ "$CUSTOMERS" != yes ]; then
        info "https://$SITE/api/products doesn't answer any more, so the check can't be a customer. Look at: kubectl -n shop get pods"
      elif [ "$ERRORS" = 2 ]; then
        info "The shop has no ready pod with a page /chaos, so the check can't make errors. CHAOS_ENABLED is \"true\" in k8s/shop.yaml."
      else
        info "The cluster didn't answer when the check wanted to make errors in a pod. Check again in a moment."
      fi
    else
      devlab_cap_page_wait "$SINCE" firing 90 >/dev/null
      PAGED=$?
      if [ "$PAGED" = 0 ]; then RANG=yes; fi
      check "errors in the new version: the pager rings within 90 seconds" 'test "$RANG" = yes'
      if [ "$PAGED" = 2 ]; then
        info "The pager doesn't run, or its messages can't be read: sudo systemctl status pager"
      elif [ "$RANG" != yes ]; then
        if [ -n "$BEFORE" ]; then info "Before the errors, these alerts fired already: $(list <<<"$BEFORE"). An alert that is ringing makes no new page."; fi
        if [ "$FORGOTTEN" = yes ]; then
          info "Perhaps it isn't your mistake: Alertmanager may still have an old alert, from before this check, and then a new one makes no page. Check again in five minutes."
        fi
        if NOW=$(firing) && [ -n "$NOW" ]; then
          info "In Prometheus these fire: $(list <<<"$NOW"). The message has to get to Alertmanager and to $PAGER: kubectl -n monitoring logs deployment/alertmanager"
        elif [ -n "$(jq -r '.data.alerts[]?.state' "$PRIVATE/alerts" 2>/dev/null)" ]; then
          info "In Prometheus an alert waits, but none fires yet."
        else
          info "In Prometheus no alert fires and none waits, or it didn't answer. Are the rules of lab 9.4 still in monitoring/rules.yml?"
        fi
      fi
      # A timer ends them too, and the clean-up tries again. That the pager hears of the end is tested in lab 9.4.
      devlab_cap_errors_off || true
    fi
  fi
fi

if [ "$SKIPPED" = yes ] && [ "$DEVLAB_FAILED" = 0 ]; then
  check "everything could be tested" 'false'
  info "What was tested is right, but something was left out: see \"Not tested yet\". Pods may still have been starting. Check again in a moment."
fi
finish
