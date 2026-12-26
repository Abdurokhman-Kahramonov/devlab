#!/usr/bin/env bash
# Lab 9.3 check. Commands are single-quoted on purpose (they run later, in check()).
# The walls are judged by who reaches whom, not by what the policies say (devlab_cap_probes): from pods of
# the check, and from the networks of the real pods. "Blocked" counts only when the node itself got an answer
# at the same moment. Then the check deletes all NetworkPolicies and lets the learner's code bring them back:
# they are kept in $KEEP until they are back. A unit of systemd puts them back after three minutes when the
# check is killed, and so does the next check.
# HTTPS is judged as a customer sees it, who knows nothing but ~/ca/ca.crt.
#
# Nothing here prints a private key or has one in a command line. What needs one reads it from a file that
# only root can read.
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/capstone.sh
devlab_cap_shop_settings
cd / || exit 1

STATE=/var/lib/devlab/9.3-lock-it-down
KEEP=$STATE/before
export PRIVATE=$DEVLAB_CAP_PRIVATE
SITE=$DEVLAB_CAP_SHOP_NAME
BEGIN=$(devlab_cap_uptime)

passed() { echo $(($(devlab_cap_uptime) - BEGIN)); }
kube() { timeout 30 kubectl --request-timeout=15s "$@" 9>&-; }
later() { info "Not tested yet: $1"; }
# printable: without control characters and without the learner's secrets, not too long.
printable() {
  python3 -I -c '
import sys
text = sys.stdin.buffer.read(1 << 20).decode("utf-8", "replace")
try:
    with open(sys.argv[1], encoding="utf-8", errors="replace") as secrets:
        for secret in secrets.read().splitlines():
            if len(secret) > 7:
                text = text.replace(secret, "***")
except OSError:
    pass
print("".join(c if c.isprintable() else " " for c in text).strip()[:300])' "$PRIVATE/secrets"
}

# --- Taking everything back ---

# Only the API server has to answer for this: devlab_k8s_wait also waits for Traefik, and when port 80 is silent, the
# walls would stay down.
put_back() {
  local until=$(($(passed) + 60))
  until devlab_cap_policies_back "$KEEP"; do
    if [ "$(passed)" -ge "$until" ]; then return 1; fi
    sleep 2
  done
}
# What did not come back, because the learner has built other walls meanwhile (devlab_cap_policies_put).
tell_left() {
  local left now
  if [ ! -s "$DEVLAB_CAP_WALLS_LEFT" ]; then return; fi
  # Without an answer, the note stays for the next check. Some may be there again since: made by the learner's own apply.
  now=$(kube get networkpolicies -A -o json 2>/dev/null) || return
  left=$(sort -u "$DEVLAB_CAP_WALLS_LEFT" | grep -vxFf <(jq -r '.items[].metadata | "\(.namespace)/\(.name)"' <<<"$now"; echo /) | paste -sd ' ' -)
  if [ -n "$left" ]; then
    info "The check had deleted these NetworkPolicies and has not put them back, because it found new ones beside them that it doesn't know: $(printable <<<"$left"). If you still need them, make them again, best in ~/infra."
  fi
  rm -f "$DEVLAB_CAP_WALLS_LEFT"
}
cleanup() {
  local rc=0
  devlab_cap_stop_left
  devlab_cap_state_unlock || rc=1
  put_back || rc=1
  devlab_cap_check_back || rc=1
  rm -rf "$DEVLAB_CAP_DIR"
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
  if ! devlab_cap_disk_pressure; then
    if curl -s -m 5 -o /dev/null http://127.0.0.1/ || [ $? = 7 ]; then
      info "Look at it with: kubectl get pods -A. After a restart of the VM it needs up to a minute."
    else
      info "Port 80 of this VM gives no answer. Traefik always has to answer there, also when the shop gives out nothing (404 is fine). Is there a firewall rule, or a route for plain TCP? If not: kubectl -n kube-system get pods"
    fi
  fi
  finish
fi
devlab_check_alone
if ! cleanup; then
  check "an earlier, interrupted check is cleaned up" 'false'
  info "The Git server or the cluster didn't answer. The next check tries again."
  finish
fi
trap 'cleanup || info "The check could not put everything back, because the Git server or the cluster did not answer. The next check does it first."; tell_left' EXIT
tell_left

if ! devlab_cap_shop_room; then
  check "there is room on the VM's disk" 'false'
  finish
fi
if ! devlab_cap_infra_clone; then
  check "the branch main of acme/infra can be cloned" 'false'
  info "The check got no main from http://ci:3000/acme/infra. Is the repository still there, with a branch main?"
  finish
fi
if ! devlab_gitea_git "$PRIVATE" clone -q --mirror "$DEVLAB_GITEA_URL/$DEVLAB_CAP_SHOP" shop 2>/dev/null; then
  check "the repository acme/shop can be cloned" 'false'
  info "The Git server didn't give out acme/shop. If the VM has just started, check again in a moment."
  finish
fi
# The values that must not be printed.
devlab_cap_as_learner 10 bash -c 'printf "%s\n" "$TF_HTTP_PASSWORD"; for name in ${!TF_VAR_@}; do printf "%s\n" "${!name}"; done' \
  >"$PRIVATE/secrets" 2>/dev/null

# --- The shop as it is ---

HEAD_SHA=$(git -C "$PRIVATE/shop" rev-parse main 2>/dev/null)
HEAD_RUN=$(devlab_hello_run "$HEAD_SHA" 60 push)
# After a restart of the VM, or after a check that was stopped, a pod may still be on its way.
WAIT=$(passed)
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
  SPENT=$(($(passed) - WAIT))
  if [ "$SPENT" -ge 60 ] || { [ "$SPENT" -ge 30 ] && ! devlab_cap_database_starts; }; then break; fi
  sleep 1
done
export HEAD_RUN READY NEWEST=no
if [ "${IMAGE%@sha256:*}" = "ci:3000/$DEVLAB_CAP_SHOP:$HEAD_SHA" ]; then NEWEST=yes; fi
check "the newest run on main of acme/shop is green, and two pods of the shop run its image" \
  'test "$HEAD_RUN" = success && test "$NEWEST" = yes && test "$READY" -ge 2'
if [ "$ANSWERED" != yes ]; then
  info "The cluster didn't say what runs in shop. Check again in a moment."
elif [ "$HEAD_RUN" = running ]; then
  info "The run of the newest commit isn't finished. Look at it on the page Actions, and check again when it is."
elif [ "$HEAD_RUN" = none ]; then
  info "The newest commit on main has started no run. Is [skip ci] in its message, or does ci.yml not run on every push?"
elif [ "$HEAD_RUN" != success ]; then
  info "The run of the newest commit: $HEAD_RUN. The page Actions shows the step that is red."
elif [ "$NEWEST" != yes ]; then
  info "The Deployment shop has the image $(printable <<<"$IMAGE"), and the newest commit is $HEAD_SHA."
elif [ "$READY" -lt 2 ]; then
  info "$READY pods of the newest version are ready: kubectl -n shop get pods, kubectl -n shop logs deployment/shop"
fi

# --- Who reaches whom ---

SHOP=$(devlab_cap_pod shop shop)
SHOP_FOUND=$?
LISTED=yes COUNT=0
for ns in shop monitoring; do
  if LIST=$(devlab_cap_policies "$ns"); then
    COUNT=$((COUNT + $(jq '.items | length' <<<"$LIST")))
  else
    LISTED=no
  fi
done
PLACES=yes
devlab_cap_outside on || PLACES="the check could not build its own \"internet\""
declare -A REFUSED=()
place() { # place <namespace> <name> [label=value]: a pod of the check, or why not
  local why
  if ! why=$(devlab_cap_probe_pod "$@"); then
    REFUSED[$1/devlab-$2]="the cluster did not start the check's pod in $1: ${why:-no answer}"
  fi
}
place default probe
place shop probe
place shop free dev.devlab/free=1
place monitoring probe
devlab_cap_free_out shop || REFUSED[shop/devlab-free]="the check could not make its own NetworkPolicy in shop"

# A line per probe: name (its first letter is the line of the check), from, to, port, expected, and in words.
cat >"$PRIVATE/ways" <<WAYS
a-default-shop|default/devlab-probe|shop/$SHOP|8080|blocked|a pod in the namespace default -> the shop
a-default-data|default/devlab-probe|shop/postgres-0|5432|blocked|a pod in the namespace default -> the database
a-shop-shop|shop/devlab-free|shop/$SHOP|8080|blocked|another pod in the namespace shop -> the shop
a-shop-data|shop/devlab-free|shop/postgres-0|5432|blocked|another pod in the namespace shop -> the database
a-mon-shop|monitoring/devlab-probe|shop/$SHOP|8080|blocked|a pod in monitoring -> the shop
b-data|shop/$SHOP|shop/postgres-0|5432|open|the shop -> the database, port 5432
b-names|shop/$SHOP|dns|53|open|the shop -> the cluster's DNS, port 53
b-out|shop/$SHOP|outside|443|blocked|the shop -> the internet, port 443
b-dnsout|shop/$SHOP|outside|53|blocked|the shop -> the internet, port 53 (DNS is only the cluster's own)
b-dataport|shop/$SHOP|outside|5432|blocked|the shop -> the internet, port 5432 (the way to the database needs a target, not only a port)
b-gitea|shop/$SHOP|gateway|3000|blocked|the shop -> Gitea on the VM, port 3000
b-api|shop/$SHOP|api|443|blocked|the shop -> the API of Kubernetes (its Service)
b-node|shop/$SHOP|api-node|6443|blocked|the shop -> the API of Kubernetes (the node, port 6443)
b-mon|shop/$SHOP|monitoring/devlab-probe|8000|blocked|the shop -> a pod in monitoring
b-dataout|shop/postgres-0|outside|443|blocked|the database -> the internet, port 443
b-datagit|shop/postgres-0|gateway|3000|blocked|the database -> Gitea on the VM, port 3000
b-dataapi|shop/postgres-0|api|443|blocked|the database -> the API of Kubernetes
b-anyout|shop/devlab-probe|outside|443|blocked|any other pod in shop -> the internet, port 443
b-anygit|shop/devlab-probe|gateway|3000|blocked|any other pod in shop -> Gitea on the VM, port 3000
c-in|default/devlab-probe|monitoring/devlab-probe|8000|blocked|a pod in default -> a pod in monitoring
c-shopin|shop/devlab-free|monitoring/devlab-probe|8000|blocked|a pod in shop -> a pod in monitoring
c-out|monitoring/devlab-probe|outside|443|blocked|a pod in monitoring -> the internet, port 443
c-gitea|monitoring/devlab-probe|gateway|3000|blocked|a pod in monitoring -> Gitea on the VM, port 3000
c-api|monitoring/devlab-probe|api|443|blocked|a pod in monitoring -> the API of Kubernetes
c-data|monitoring/devlab-probe|shop/postgres-0|5432|blocked|a pod in monitoring -> the database
WAYS

# probe <seconds> <name of the result>: all of them at the same moment. Without a ready pod of the shop there
# is nothing to ask from: then the result is empty, so everything is unknown.
probe() {
  : >"$PRIVATE/$2"
  [ -n "$SHOP" ] || return 1
  sed "s#shop/$SHOP|#shop/${3:-$SHOP}|#g" "$PRIVATE/ways" | awk -F'|' '{ print $1, $2, $3, $4, $5 }' |
    devlab_cap_probes "$1" >"$PRIVATE/$2"
}
# walls <letter> <name of the result>: are all probes of this line as they should be? Sets TOO_OPEN, TOO_CLOSED and UNSURE.
walls() {
  local name from to want text got why
  TOO_OPEN="" TOO_CLOSED="" UNSURE="" UNSURE_WHY=""
  while IFS='|' read -r name from to _ want text; do
    [ "${name%%-*}" = "$1" ] || continue
    read -r _ got why < <(grep "^$name " "$PRIVATE/$2")
    case ${got:-unknown} in
    "$want") ;;
    open) TOO_OPEN="$TOO_OPEN${TOO_OPEN:+; }$text" ;;
    blocked) TOO_CLOSED="$TOO_CLOSED${TOO_CLOSED:+; }$text" ;;
    *)
      # Why the check's own pod or its "internet" is missing says more than that it is.
      if [ -n "${REFUSED[$from]:-}" ]; then
        why=${REFUSED[$from]}
      elif [ -n "${REFUSED[$to]:-}" ]; then
        why=${REFUSED[$to]}
      elif [ "$to" = outside ] && [ "$PLACES" != yes ]; then
        why=$PLACES
      fi
      UNSURE="$UNSURE${UNSURE:+; }$text" UNSURE_WHY=${UNSURE_WHY:-$why}
      ;;
    esac
  done <"$PRIVATE/ways"
  [ -z "$TOO_OPEN$TOO_CLOSED$UNSURE" ]
}
# again: is the second round right? Every way as it should be, or at least as it was in the first one: then it
# has its FAIL already. No answer is never right. Sets DIFFERENT and UNSURE.
again() {
  local name want text first now
  DIFFERENT="" UNSURE=""
  while IFS='|' read -r name _ _ _ want text; do
    read -r _ first _ < <(grep "^$name " "$PRIVATE/first")
    read -r _ now _ < <(grep "^$name " "$PRIVATE/again")
    case ${now:-unknown} in
    unknown) UNSURE="$UNSURE${UNSURE:+; }$text" ;;
    "$want" | "$first") ;;
    *) DIFFERENT="$DIFFERENT${DIFFERENT:+; }$text (now $now)" ;;
    esac
  done <"$PRIVATE/ways"
  [ -z "$DIFFERENT$UNSURE" ]
}
tell_walls() {
  if [ -n "$TOO_CLOSED" ]; then info "Closed, but the shop needs it: $TOO_CLOSED."; fi
  if [ -n "$TOO_OPEN" ]; then info "Open, and must be closed: $TOO_OPEN."; fi
  if [ -n "$UNSURE" ]; then
    if [ -z "$SHOP" ] && [ "$SHOP_FOUND" = 2 ]; then
      UNSURE_WHY="there is no ready pod of the shop"
    elif [ -z "$SHOP" ]; then
      UNSURE_WHY="the cluster didn't answer"
    fi
    info "Could not be tested ($(printable <<<"${UNSURE_WHY:-the probe gave no answer; check again in a moment}")): $UNSURE."
  fi
}

# A new policy needs a moment. Where there is none, waiting changes nothing.
WAIT=30
if [ "$LISTED" = yes ] && [ "$COUNT" = 0 ]; then WAIT=0; fi
probe "$WAIT" first
export WALLS_A=no WALLS_B=no WALLS_C=no
if walls a first; then WALLS_A=yes; fi
check "only Traefik reaches the shop, and only the shop reaches the database" 'test "$WALLS_A" = yes'
tell_walls
if [ "$LISTED" = yes ] && [ "$COUNT" = 0 ]; then
  info "There is no NetworkPolicy yet, neither in shop nor in monitoring. Without one, everything is allowed."
fi
if walls b first; then WALLS_B=yes; fi
check "from the namespace shop, there are only two ways out: the shop to its database and to the cluster's DNS" 'test "$WALLS_B" = yes'
tell_walls
if walls c first; then WALLS_C=yes; fi
check "nobody gets into the namespace monitoring, and its pods get nowhere" 'test "$WALLS_C" = yes'
tell_walls

# --- A new pod behind the walls: the running ones may still live on old connections ---

# shop_pods: the shop's pods that are ready and stay, one name per line, the oldest first. Non-zero: no answer.
shop_pods() {
  local list
  list=$(kube -n shop get pods -l "$SELECTOR" -o json 2>/dev/null) || return 1
  jq -r '[.items[] | select(.metadata.deletionTimestamp == null and .metadata.labels["dev.devlab/check"] == null
    and any(.status.conditions[]?; .type == "Ready" and .status == "True"))] | sort_by(.metadata.creationTimestamp)[].metadata.name' <<<"$list"
}
SELECTOR=$(jq -r '.spec.selector.matchLabels // {} | to_entries | map("\(.key)=\(.value)") | join(",")' <<<"${DEPLOYMENT:-{\}}")
export FRESH=no
FRESH_WHY=""
if [ "$COUNT" = 0 ] && [ "$LISTED" = yes ]; then
  later "whether a new pod of the shop gets ready behind the walls. There are no walls yet."
elif [ "$ANSWERED" = yes ] && [ "$READY" -lt 2 ]; then
  later "whether a new pod of the shop gets ready behind the walls. For that, the check deletes one pod, and two have to be ready first."
else
  # Without its database, for example after a new pod of it, the shop isn't ready for a moment.
  UNTIL=$(($(passed) + 45))
  while [ -n "$SELECTOR" ]; do
    if OLD=$(shop_pods) && [ "$(grep -c . <<<"$OLD")" -ge 2 ]; then break; fi
    if [ "$(passed)" -ge "$UNTIL" ]; then break; fi
    sleep 1
  done
  if [ -z "$SELECTOR" ] || ! OLD=$(shop_pods); then
    FRESH_WHY="The cluster didn't say which pods the shop has, so the check has deleted none. Check again in a moment."
  elif [ "$(grep -c . <<<"$OLD")" -lt 2 ]; then
    FRESH_WHY="For this, the check deletes one pod, and two have to be ready first. Now it is $(grep -c . <<<"$OLD"): kubectl -n shop get pods"
  elif ! kube -n shop delete pod "$(head -n 1 <<<"$OLD")" --wait=false >/dev/null 2>&1; then
    FRESH_WHY="The cluster didn't delete a pod of the shop for the check. Check again in a moment."
  else
    FRESH_WHY="The check deleted one pod of the shop, and within a minute no new one was ready. At its start, the shop looks up the name postgres and opens a new connection to the database: kubectl -n shop get pods, kubectl -n shop logs <the new pod>"
    UNTIL=$(($(passed) + 60))
    while [ "$(passed)" -lt "$UNTIL" ]; do
      if NOW=$(shop_pods) && grep . <<<"$NOW" | grep -qvxFf <(printf '%s\n' "$OLD"); then
        FRESH=yes
        break
      fi
      sleep 1
    done
  fi
  check "a new pod of the shop gets ready behind the walls" 'test "$FRESH" = yes'
  if [ "$FRESH" != yes ]; then info "$FRESH_WHY"; fi
fi

# --- HTTPS, as a customer sees it ---

# The two files of the CA, read as the learner. Of the key, only its public half goes on.
as_learner() { timeout 15 runuser -u learner -- env -i HOME=/home/learner PATH=/usr/bin:/bin "$@" </dev/null 9>&-; }
as_learner head -c 100000 /home/learner/ca/ca.crt >"$PRIVATE/ca.crt" 2>/dev/null

# look: what the server shows, as JSON, to somebody who trusts only the CA in the file.
look() {
  timeout 25 python3 -I - "$SITE" "$PRIVATE/ca.crt" "$PRIVATE/server.pem" 9>&- <<'PY' 2>/dev/null
import http.client, json, re, socket, ssl, sys, time

site, ca, server = sys.argv[1:]
said = {"reached": False, "trusted": False, "why": "", "code": 0, "status": 0, "products": False, "days": 0, "itself": False}


def connect(context):
    return context.wrap_socket(socket.create_connection(("127.0.0.1", 443), 8), server_hostname=site)


# First with no question asked, to see the certificate also when it is a wrong one.
blind = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
blind.check_hostname = False
blind.verify_mode = ssl.CERT_NONE
try:
    with connect(blind) as line:
        shown = line.getpeercert(binary_form=True)
    said["reached"] = True
    with open(server, "w", encoding="ascii") as file:
        file.write(ssl.DER_cert_to_PEM_cert(shown))
except OSError as error:
    said["why"] = str(error)
if said["reached"]:
    try:
        # Only this file: what the VM trusts elsewhere doesn't count.
        strict = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
        # As browsers: a name that stands only in the CN is no name.
        strict.hostname_checks_common_name = False
        with open(ca, encoding="utf-8", errors="replace") as file:
            text = file.read()
        strict.load_verify_locations(cadata=text)
        cas = re.findall("-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----", text, re.S)
        said["itself"] = shown in [ssl.PEM_cert_to_DER_cert(one) for one in cas]
        with connect(strict) as line:
            said["trusted"] = True
            said["days"] = int((ssl.cert_time_to_seconds(line.getpeercert()["notAfter"]) - time.time()) // 86400)
            line.settimeout(8)
            line.sendall(("GET /api/products HTTP/1.1\r\nHost: %s\r\nConnection: close\r\n\r\n" % site).encode())
            answer = http.client.HTTPResponse(line)
            answer.begin()
            said["status"] = answer.status
            said["products"] = b"priceCents" in answer.read(1 << 20)
    except ssl.SSLCertVerificationError as error:
        said["why"], said["code"] = error.verify_message, error.verify_code
    except (OSError, ValueError, http.client.HTTPException) as error:
        said["why"] = said["why"] or str(error)
print(json.dumps(said))
PY
}
# A new route or certificate needs a moment at Traefik.
UNTIL=$(($(passed) + 25))
while :; do
  SAID=$(look)
  if [ "$(jq -r '.trusted and .products' <<<"${SAID:-{\}}")" = true ] || [ "$(passed)" -ge "$UNTIL" ]; then break; fi
  sleep 1
done
# About a certificate that the check has in a file: only what everybody may see.
about() { openssl x509 -in "$1" -noout "${@:2}" 2>/dev/null; }
CA_DAYS=no
if about "$PRIVATE/ca.crt" -checkend 2592000 >/dev/null; then CA_DAYS=yes; fi
# The server's key lies in the cluster. When it is the CA's own, the CA's key does too.
SAME_KEY=no
if [ -n "$(about "$PRIVATE/server.pem" -pubkey)" ] &&
  [ "$(about "$PRIVATE/server.pem" -pubkey)" = "$(about "$PRIVATE/ca.crt" -pubkey)" ]; then SAME_KEY=yes; fi
export HTTPS=no
if [ "$CA_DAYS" = yes ] && [ "$SAME_KEY" = no ] && jq -e '.trusted and .products and .status == 200 and .days >= 30 and (.itself | not)' <<<"$SAID" >/dev/null 2>&1; then HTTPS=yes; fi
check "https://$SITE shows the products, with a certificate of your CA for this name that is good for 30 more days" 'test "$HTTPS" = yes'
if [ "$HTTPS" != yes ]; then
  SHOWN=$(about "$PRIVATE/server.pem" -subject -issuer | paste -sd ',' - | sed 's/,/, /g' | printable)
  CODE=$(jq -r '.code // 0' <<<"${SAID:-{\}}")
  if [ -z "$SAID" ] || [ "$(jq -r .reached <<<"$SAID")" != true ]; then
    info "Nobody answers with HTTPS on port 443 of this VM: kubectl -n kube-system get pods"
  elif ! about "$PRIVATE/ca.crt" -subject >/dev/null; then
    info "The certificate of your CA is not at ~/ca/ca.crt, or it is no certificate. The server shows: $SHOWN"
  elif [ "$(jq -r .trusted <<<"$SAID")" != true ]; then
    case $CODE in
    10) info "A certificate has expired. The server shows: $SHOWN" ;;
    62) info "The certificate is of your CA, but not for the name $SITE. The name has to stand in subjectAltName: DNS:$SITE. Browsers don't look at the CN any more, and neither does the check." ;;
    *) info "With ~/ca/ca.crt alone, the certificate can't be checked: $(jq -r .why <<<"$SAID" | printable). The server shows: $SHOWN" ;;
    esac
    if grep -q 'TRAEFIK DEFAULT CERT' <<<"$SHOWN"; then
      info "That is Traefik's own certificate for emergencies. It means: Traefik has no route for $SITE with your certificate, or didn't find the Secret shop-tls in the namespace of the route."
    fi
  elif [ "$(jq -r .itself <<<"$SAID")" = true ]; then
    info "The server shows the certificate ~/ca/ca.crt itself. Then the key of your CA would lie in the cluster. Make a second certificate for $SITE, and sign it with the CA."
  elif [ "$SAME_KEY" = yes ]; then
    info "The server's certificate is for the same key as the one of your CA. Then the key of your CA lies in the cluster. Make a key of its own for $SITE, and sign a certificate for that one."
  elif [ "$(jq -r .status <<<"$SAID")" != 200 ] || [ "$(jq -r .products <<<"$SAID")" != true ]; then
    info "The certificate is right, but /api/products doesn't give the products: status $(jq -r .status <<<"$SAID")."
  elif [ "$CA_DAYS" != yes ]; then
    info "The certificate of the CA itself is good for less than 30 more days."
  else
    info "The certificate is good for $(jq -r .days <<<"$SAID") more days only."
  fi
fi

export CA_KEY=no
MODE=$(stat -c '%a %U' /home/learner/ca/ca.key 2>/dev/null)
KEY_WHY=""
if [ -z "$MODE" ]; then
  KEY_WHY="There is no file ~/ca/ca.key."
elif [ "${MODE#* }" != learner ] || [ $((8#${MODE%% *} & 8#77)) != 0 ]; then
  KEY_WHY="The file ~/ca/ca.key has the mode ${MODE%% *} and belongs to ${MODE#* }. Only you may read it: chmod 600"
elif as_learner grep -q ENCRYPTED /home/learner/ca/ca.key; then
  # With a passphrase, only the learner can open it. Better than asked for.
  CA_KEY=yes
elif ! as_learner openssl pkey -in /home/learner/ca/ca.key -passin pass: -pubout >"$PRIVATE/ca.pub" 2>/dev/null; then
  KEY_WHY="The file ~/ca/ca.key is not a private key that openssl can read."
elif [ "$(cat "$PRIVATE/ca.pub")" != "$(about "$PRIVATE/ca.crt" -pubkey)" ]; then
  KEY_WHY="The file ~/ca/ca.key and ~/ca/ca.crt do not belong together."
else
  CA_KEY=yes
fi
check "the key of your CA is ~/ca/ca.key, and only you can read it" 'test "$CA_KEY" = yes'
if [ -n "$KEY_WHY" ]; then info "$KEY_WHY"; fi

# --- The certificate in Git ---

FILE=k8s/tls.yaml
# opens <key file>: the Secret as JSON on stdout, opened with this private key only.
opens() {
  env -i PATH="$PATH" HOME="$PRIVATE" SOPS_DISABLE_VERSION_CHECK=true SOPS_AGE_KEY_FILE="$1" \
    timeout 20 sops decrypt --input-type yaml --output-type json "$PRIVATE/tls.yaml" 2>/dev/null 9>&-
}
export IN_GIT=no
GIT_WHY=""
if ! git -C "$PRIVATE/shop" show "main:$FILE" >"$PRIVATE/tls.yaml" 2>/dev/null; then
  GIT_WHY="There is no $FILE on main of acme/shop yet."
elif ! grep -qE '^sops:|"sops":' "$PRIVATE/tls.yaml"; then
  GIT_WHY="$FILE isn't encrypted with SOPS."
elif ! opens "$DEVLAB_CAP_SHOP_STATE/pipeline.key" >"$PRIVATE/tls.json"; then
  GIT_WHY="The key of the pipeline doesn't open $FILE. A file that was changed after the encryption doesn't open either."
elif ! opens "$DEVLAB_CAP_SHOP_STATE/nodira.key" >/dev/null; then
  GIT_WHY="Nodira's key (keys/nodira.pub) doesn't open $FILE. After a change in .sops.yaml, a file that exists needs: sops updatekeys"
elif ! jq -e '.kind == "Secret" and .metadata.name == "shop-tls" and .type == "kubernetes.io/tls"' "$PRIVATE/tls.json" >/dev/null 2>&1; then
  GIT_WHY="$FILE opens, but it has to be one Secret with the name shop-tls and the type kubernetes.io/tls."
elif ! grep -q '"tls\.key": *"ENC\[\|tls\.key: *ENC\[' "$PRIVATE/tls.yaml"; then
  GIT_WHY="In $FILE, the value of tls.key itself is not encrypted. Look at encrypted_regex in .sops.yaml. This key has to be replaced: it is in the history now."
else
  jq -r '.stringData["tls.crt"] // (.data["tls.crt"] | @base64d)' "$PRIVATE/tls.json" >"$PRIVATE/git.pem" 2>/dev/null
  GIT_PRINT=$(about "$PRIVATE/git.pem" -fingerprint -sha256)
  if [ -z "$GIT_PRINT" ]; then
    GIT_WHY="In $FILE, tls.crt is no certificate."
  elif [ -z "$(about "$PRIVATE/server.pem" -fingerprint -sha256)" ]; then
    GIT_WHY="The one in $FILE can't be compared: on port 443, the server shows no certificate at the moment."
  elif [ "$GIT_PRINT" != "$(about "$PRIVATE/server.pem" -fingerprint -sha256)" ]; then
    GIT_WHY="The server shows another certificate than the one in $FILE. Does the pipeline bring this file to the cluster, and does the route name the Secret shop-tls?"
  else
    IN_GIT=yes
  fi
fi
rm -f "$PRIVATE/tls.json"
check "the server's certificate is the one in $FILE, encrypted for the pipeline and for Nodira" 'test "$IN_GIT" = yes'
if [ -n "$GIT_WHY" ]; then info "$GIT_WHY"; fi

# --- What is open to the outside ---

# from_outside <http|https> <host> <path> [curl options...]: sets SEEN to "<status> <kind>" of the answer. Kind:
# products, shop (another answer that only the shop gives), or other. Without an answer: "closed" when the
# connection was refused, or the server ended it over the certificate (it has none for this name); else "unknown", for
# example when time was up. After three of those, or at $UNTIL, nothing more is asked. The path goes out as it is.
# Of an endless answer, curl takes 2 MB: that is an answer too.
SLOW=0
from_outside() {
  local scheme=$1 host=$2 path=$3 port=443 code rc kind=other
  shift 3
  if [ "$scheme" = http ]; then port=80; fi
  SEEN="unknown"
  if [ "$SLOW" -ge 3 ] || [ "$(passed)" -ge "$UNTIL" ]; then return; fi
  # --connect-to and not --resolve: that one has no effect for a name that curl reads as a number (2130706434), and curl
  # would leave the VM.
  code=$(curl -gsk -m 5 --max-filesize 2000000 --path-as-is -o "$PRIVATE/answer" -w '%{http_code}' \
    --connect-to "::127.0.0.1:$port" "$@" "$scheme://$host$path" 2>/dev/null 9>&-)
  rc=$?
  if [ -n "$code" ] && [ "$code" != 000 ]; then
    if grep -q priceCents "$PRIVATE/answer" 2>/dev/null; then
      kind=products
    # The shop's own "not found" is JSON; Traefik's is a plain text.
    elif grep -qE '"status":[0-9]{3}|"(slowMs|errorPercent)"|^jvm_|^shop .* on ' "$PRIVATE/answer" 2>/dev/null; then
      kind=shop
    fi
    SEEN="$code $kind"
  elif [ "$rc" = 7 ] || [ "$rc" = 35 ]; then
    SEEN="closed"
  else
    SLOW=$((SLOW + 1))
  fi
  rm -f "$PRIVATE/answer"
}
# Does the shop itself answer on these pages right now? Asked at the pod, past Traefik.
INSIDE=no
POD=$(devlab_cap_pod shop shop)
if [ -n "$POD" ] && kube get --raw "/api/v1/namespaces/shop/pods/$POD:8080/proxy/actuator/health" >/dev/null 2>&1 &&
  kube get --raw "/api/v1/namespaces/shop/pods/$POD:8080/proxy/api/products" >/dev/null 2>&1; then INSIDE=yes; fi
UNTIL=$(($(passed) + 60))

# All routes of Traefik, but not what Kubernetes' own Traefik chart has brought. Only kinds that this cluster knows: kubectl
# gives nothing at all when one of them doesn't exist.
ROUTED=no ROUTE_LIST=""
if CRDS=$(kube get crd -o name 2>/dev/null); then
  KINDS=ingresses.networking.k8s.io
  for kind in ingressroutes.traefik.io ingressroutetcps.traefik.io ingressrouteudps.traefik.io middlewares.traefik.io \
    traefikservices.traefik.io httproutes.gateway.networking.k8s.io tcproutes.gateway.networking.k8s.io \
    tlsroutes.gateway.networking.k8s.io udproutes.gateway.networking.k8s.io; do
    if grep -qxF "customresourcedefinition.apiextensions.k8s.io/$kind" <<<"$CRDS"; then KINDS="$KINDS,$kind"; fi
  done
  # Two steps: when one kind gets no answer, kubectl still gives the others, and only its status says so.
  ROUTE_LIST=$(kube get "$KINDS" -A -o json 2>/dev/null) &&
    ROUTE_LIST=$(jq -c '[.items[] | select(.metadata.namespace != "kube-system" or .metadata.labels["app.kubernetes.io/managed-by"] != "Helm")]' <<<"$ROUTE_LIST" 2>/dev/null) &&
    [ -n "$ROUTE_LIST" ] && ROUTED=yes
fi
# The names and paths in them, one "<ours|far> <host> <path>" per line: ours are the routes in shop and monitoring. A "*" at
# the beginning of a name becomes a made-up one; a rule without a name is asked as devlab-check.test. "?": a name or
# path that the check can't read, for example a real pattern in HostRegexp, a rule with more than Host, HostRegexp, Path and
# PathPrefix, or a name that curl reads as an address. No more than 2000 lines: hosts times paths can be millions.
NAMED="" MANY=no
if [ "$ROUTED" = yes ]; then
  NAMED=$( (ulimit -v 1000000 && timeout 20 jq -r '
    def hosts: if length == 0 then ["devlab-check.test"] else map(ascii_downcase | sub("^\\*"; "devlab-check")) end;
    def calls($name): [scan("(?:^|[^A-Za-z])" + $name + "\\s*\\(([^)]*)\\)"; "i")[0] | scan("[`\"]([^`\"]*)[`\"]")[0]];
    def readable: (contains("!") | not) and ([scan("([A-Za-z]+)\\s*\\(")[0] | ascii_downcase] - ["host", "hostregexp", "path", "pathprefix"] == []);
    def pattern: [scan("HostRegexp\\s*\\(\\s*[`\"]([^`\"]*)[`\"]"; "i")[0] | sub("^\\^"; "") | sub("\\$$"; "") | gsub("\\\\\\."; ".")];
    limit(2000; .[] | (if .metadata.namespace == "shop" or .metadata.namespace == "monitoring" then "ours" else "far" end) as $where
    | (if .kind == "Ingress" then .spec.rules[]? | {hosts: [.host // empty], paths: [.http.paths[]?.path // "/"]}
       elif .kind == "IngressRoute" then .spec.routes[]?.match // "" | {hosts: (calls("Host") + pattern), paths: (if readable then calls("PathPrefix") + calls("Path") else ["?"] end)}
       elif .kind == "HTTPRoute" then {hosts: (.spec.hostnames // []), paths: [.spec.rules[]?.matches[]?.path.value // "/"]}
       else empty end)
    | .paths as $paths | .hosts | hosts[] as $host | ($paths + ["/"] | unique[]) as $path
    | if ($host | test("\\A[a-z0-9][a-z0-9.-]*\\z") and (test("(\\A|[.])([0-9]+|0x[0-9a-f]*)[.]?\\z") | not))
        and ($path | test("\\A/[A-Za-z0-9/._~%-]*\\z")) then "\($where) \($host) \($path)" else "?" end)' \
    <<<"$ROUTE_LIST" 2>/dev/null)) || ROUTED=no
  if [ "$(wc -l <<<"$NAMED")" -ge 2000 ]; then MANY=yes; fi
  NAMED=$(LC_ALL=C sort -u <<<"$NAMED")
fi

# Plain HTTP. That it is closed counts only when the way through Traefik to the shop is there, over HTTPS.
HTTP_OPEN="" HTTP_UNSURE=""
for path in /api/products /; do
  from_outside http "$SITE" "$path"
  case $SEEN in
  unknown) HTTP_UNSURE="$HTTP_UNSURE $path" ;;
  2* | *" products" | *" shop") HTTP_OPEN="$HTTP_OPEN $path (${SEEN%% *})" ;;
  esac
done
from_outside https "$SITE" /api/products
export PLAIN=no
if [ -n "$HTTP_OPEN" ] || [ "$SEEN" = "200 products" ]; then
  if [ -z "$HTTP_OPEN$HTTP_UNSURE" ]; then PLAIN=yes; fi
  check "over plain HTTP, the shop gives out nothing" 'test "$PLAIN" = yes'
  if [ -n "$HTTP_OPEN" ]; then
    info "http://$SITE still answers:$HTTP_OPEN. With tls in an Ingress, Traefik gets a second entrance, but the first one stays open. Which entrances (entryPoints) does your route have?"
  elif [ -n "$HTTP_UNSURE" ]; then
    info "Could not be tested: on port 80, there was no answer in time to:$HTTP_UNSURE. Check again in a moment."
  fi
else
  later "whether the shop is closed over plain HTTP. For that, https://$SITE/api/products has to give the products: otherwise a closed door proves nothing."
fi

export ONLY=no
OPEN="" MISSING="" STRANGE="" UNSEEN="" NAMES="" ASK_WHY=""
if [ "$INSIDE" = yes ]; then
  for path in / /api/products; do
    from_outside https "$SITE" "$path"
    case $SEEN in 200*) ;; unknown) UNSEEN="$UNSEEN https://$SITE$path" ;; *) MISSING="$MISSING $path" ;; esac
  done
  # A page that doesn't exist: the shop has to say so, not Traefik.
  from_outside https "$SITE" /api/devlab-check/nothing
  case $SEEN in *" shop") ;; unknown) UNSEEN="$UNSEEN https://$SITE/api/devlab-check/nothing" ;; *) MISSING="$MISSING /api/<any other page>" ;; esac
  for scheme in https http; do
    for path in /actuator /actuator/health /actuator/prometheus /chaos //actuator/prometheus //chaos \
      /api/../actuator/prometheus /api/../chaos /api/%2e%2e/actuator/prometheus /api/..%2factuator/prometheus \
      '/api/..;/actuator/prometheus' /%61ctuator/prometheus /%63haos /devlab-check-nothing; do
      from_outside "$scheme" "$SITE" "$path"
      # Under /api, "not found" of the shop itself is fine.
      if [ "$SEEN" = unknown ]; then
        UNSEEN="$UNSEEN $scheme://$SITE$path"
      elif [[ "$SEEN" == 2* ]] || { [[ "$SEEN" == *" shop" ]] && [[ "$path" != /api/* ]]; }; then
        OPEN="$OPEN $scheme://$SITE$path"
      fi
    done
    # Harmless: it switches off what is off.
    from_outside "$scheme" "$SITE" /chaos/reset -X POST
    case $SEEN in 2*) OPEN="$OPEN $scheme://$SITE/chaos/reset" ;; unknown) UNSEEN="$UNSEEN $scheme://$SITE/chaos/reset" ;; esac
    for path in / /api/products /actuator/prometheus /chaos /dashboard/ /api/rawdata; do
      from_outside "$scheme" devlab-check.test "$path"
      case $SEEN in 2* | *" shop") STRANGE="$STRANGE $path" ;; unknown) UNSEEN="$UNSEEN $scheme://devlab-check.test$path" ;; esac
    done
  done
  # The names and paths of all other routes. $SITE itself: only paths that are not a customer's.
  ASK=$(while read -r where host path; do
    if [ -z "$path" ]; then continue; fi
    if [ "$host" != "$SITE" ]; then
      printf "%s\n" "$where $host $path" "$where $host /api/products" "$where $host /actuator/prometheus" "$where $host /chaos"
    elif [[ "$path" != / && "$path" != /api && "$path" != /api/* ]]; then
      echo "$where $host $path"
    fi
  done <<<"$NAMED" | LC_ALL=C sort -u)
  while read -r where host path; do
    if [ -z "$path" ]; then continue; fi
    for scheme in https http; do
      from_outside "$scheme" "$host" "$path"
      case "$where $SEEN" in
      "ours 2"* | *" shop" | *" products") NAMES="$NAMES $scheme://$host$path" ;;
      *" unknown") UNSEEN="$UNSEEN $scheme://$host$path" ;;
      esac
    done
  done < <(head -n 80 <<<"$ASK")
  if [ "$ROUTED" != yes ]; then
    ASK_WHY="The cluster didn't give the list of Traefik's routes. Check again in a moment."
  elif [ "$MANY" = yes ] || [ "$(wc -l <<<"$ASK")" -gt 80 ]; then
    ASK_WHY="There are more names and paths in Traefik's routes than the check can ask. Delete the routes that the shop doesn't need."
  elif grep -qxF '?' <<<"$NAMED"; then
    ASK_WHY="A route has a pattern, a rule or a name that the check can't ask for. Use only Host and Path or PathPrefix (or an Ingress), name the host itself, $SITE, and write the path without a pattern."
  fi
  if [ -z "$OPEN$MISSING$STRANGE$UNSEEN$NAMES$ASK_WHY" ]; then ONLY=yes; fi
fi
check "from outside there is only the page / and what is under /api, and only for the name $SITE" 'test "$ONLY" = yes'
if [ "$INSIDE" != yes ]; then
  info "The shop's own pods don't answer at the moment, so a closed door proves nothing. Look at: kubectl -n shop get pods"
else
  if [ -n "$MISSING" ]; then info "These pages should be there over HTTPS, and are not:$MISSING"; fi
  if [ -n "$OPEN" ]; then
    info "The shop answers here, and shouldn't: $(tr ' ' '\n' <<<"$OPEN" | grep . | head -n 4 | paste -sd ' ' -). A path / of the type Prefix means every page. Exact means this one."
  fi
  if [ -n "$STRANGE" ]; then
    info "Asked for the name devlab-check.test, the VM answers too, on: $(tr ' ' '\n' <<<"$STRANGE" | grep . | sort -u | head -n 4 | paste -sd ' ' -). Every route has to name its host."
  fi
  if [ -n "$NAMES" ]; then
    info "Another route opens a door: $(tr ' ' '\n' <<<"$NAMES" | grep . | head -n 4 | paste -sd ' ' -). See: kubectl get ingress,ingressroute,httproute -A"
  fi
  if [ -n "$ASK_WHY" ]; then info "$ASK_WHY"; fi
  if [ -n "$UNSEEN" ]; then
    info "Could not be tested, because there was no answer in time: $(tr ' ' '\n' <<<"$UNSEEN" | grep . | head -n 4 | paste -sd ' ' -)$([ "$(wc -w <<<"$UNSEEN")" -le 4 ] || echo " and more"). Check again in a moment."
  fi
fi

# Traefik stands outside the walls, and may go everywhere. So a route can be a way around them. This finds three kinds of
# them. Not looked for: endpoints of a Service that an administrator wrote by hand (`deployer` may not).
# Plain TCP and UDP are never needed here, and there Traefik sees no names, paths or certificates: so none at all.
export AROUND=no
ROUTES=""
if [ "$ROUTED" = yes ]; then
  ROUTES=$(jq -r '.[] | select(.kind != "Ingress" and .kind != "HTTPRoute")
    | "\(.kind) \(.metadata.name) in \(.metadata.namespace)" as $what
    | if .kind == "Middleware" and .spec.forwardAuth then "\($what) (forwardAuth)"
      elif .kind | test("(TCP|UDP|TCPRoute|UDPRoute|TLSRoute)$") then "\($what) (plain TCP or UDP)"
      else select(any(.spec | .. | objects | .name? | strings; endswith("@internal"))) | "\($what) (a page of Traefik itself)" end' <<<"$ROUTE_LIST" 2>/dev/null) || ROUTED=no
  if [ "$ROUTED" = yes ] && [ -z "$ROUTES" ]; then AROUND=yes; fi
fi
check "no route opens Traefik's own pages, uses forwardAuth, or passes on plain TCP or UDP" 'test "$AROUND" = yes'
if [ "$ROUTED" != yes ]; then
  info "The cluster didn't give the list of Traefik's routes. Check again in a moment."
elif [ -n "$ROUTES" ]; then
  info "Not allowed here: $(paste -sd ';' - <<<"$ROUTES" | sed 's/;/; /g' | printable). Traefik's own pages show the routes of the whole cluster, and with forwardAuth, Traefik asks any address for whoever wrote the route. A route for plain TCP or UDP leads past HTTPS, straight to a pod."
fi

# --- Is it in the code? ---

# run <name> <seconds> <tofu args...>: tofu in the fresh clone; its output goes to $PRIVATE/<name> only.
run() {
  local name=$1 seconds=$2
  shift 2
  devlab_cap_as_learner "$seconds" tofu "$@" >"$PRIVATE/$name" 2>&1
}
# reason <name>: the titles of the errors in that output. Never more: below them, tofu prints lines of the code.
reason() {
  local titles
  titles=$(sed -nE 's/^[^A-Za-z]*Error: //p' "$PRIVATE/$1" | sort -u | head -n 3 | paste -sd ';' - | printable)
  if grep -qE 'HTTP remote state endpoint requires auth|status code 401|HTTP error: 401' "$PRIVATE/$1"; then
    info "Gitea refused the login for the state. The check takes it from ~/.config/infra.env, like your terminal."
  elif grep -qE 'No value for required variable|Unable to compute static value' "$PRIVATE/$1"; then
    info "A variable has no value. The check knows only defaults in the code and what is in ~/.config/infra.env (TF_VAR_...)."
  fi
  info "tofu says: ${titles:-nothing. It gave no answer in time, or was stopped.}"
}
# line: a policy per line, as [namespace, name, content]; what the API server adds is left out.
line() { jq -cS '[.metadata.namespace, .metadata.name, .spec]'; }
kept() { find "$KEEP" -name '*.json' -exec cat {} + | line | LC_ALL=C sort; }
live() {
  local list
  list=$(devlab_cap_policies "$1") || return 1
  jq -c '.items[]' <<<"$list" | line
}

export CODE=no
CODE_WHY=""
if ! run init 60 init -input=false -no-color -lockfile=readonly; then
  check "all walls are in the code on main of acme/infra: deleted by hand, tofu apply brings them back" 'false'
  info "tofu init didn't work in a fresh clone of main."
  reason init
elif [ "$COUNT" = 0 ] && [ "$LISTED" = yes ]; then
  later "whether tofu apply brings the walls back. There are none yet."
elif [ "$(passed)" -gt 270 ]; then
  check "all walls are in the code on main of acme/infra: deleted by hand, tofu apply brings them back" 'false'
  info "The steps before took too long ($(passed) seconds), so the check didn't begin with this one. Is something hanging? Repair the lines above first, then check again."
elif ! FOREIGN=$(devlab_cap_state_lock); then
  check "all walls are in the code on main of acme/infra: deleted by hand, tofu apply brings them back" 'false'
  if WHO=$(jq -er '"\(.Who) since \(.Created[0:19]) UTC, ID \(.ID)"' <<<"$FOREIGN" 2>/dev/null); then
    info "The state is locked by $(printable <<<"$WHO"). Is a tofu still waiting for your answer in another terminal? If no tofu runs any more: tofu force-unlock <ID>, in ~/infra."
  else
    info "Gitea didn't give the lock of the state. Check again in a moment."
  fi
else
  run plan 60 plan -input=false -no-color -lock=false -detailed-exitcode
  PLAN=$?
  if [ "$PLAN" = 2 ]; then
    CODE_WHY="In a fresh clone of main, tofu plan still wants: $(sed -nE 's/^ *# (.* (will|must) be .*)/\1/p' "$PRIVATE/plan" | head -n 4 | paste -sd ';' - | sed 's/;/; /g' | printable) Apply it, and push."
  elif [ "$PLAN" != 0 ]; then
    CODE_WHY=plan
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
        GONE=$(LC_ALL=C comm -23 "$PRIVATE/before" <(LC_ALL=C sort "$PRIVATE/live") | jq -r '"\(.[0])/\(.[1])"' | paste -sd ' ' -)
        if [ -n "$GONE" ]; then
          CODE_WHY="The check deleted all NetworkPolicies, and tofu apply didn't bring back these as they were: $(printable <<<"$GONE"). What was made or changed with kubectl needs a resource in ~/infra."
        fi
      fi
      # What is still missing comes back now, not only at the end.
      put_back || CODE_WHY=${CODE_WHY:-"The cluster didn't say whether all NetworkPolicies are back. Check again in a moment."}
      if [ -z "$CODE_WHY" ]; then
        # The same walls again, asked in the same way.
        SHOP_NOW=$(devlab_cap_pod shop shop)
        if [ -z "$SHOP_NOW" ]; then
          CODE_WHY="After tofu apply, there was no ready pod of the shop to test from. Check again in a moment."
        elif [ "$(passed)" -gt 420 ]; then
          CODE_WHY="The policies are back, but everything took too long ($(passed) seconds) to test the ways again. Is something hanging?"
        else
          probe 30 again "$SHOP_NOW"
          if again; then
            CODE=yes
          elif [ -n "$DIFFERENT" ]; then
            CODE_WHY="The policies are back, but not every way is as before: $DIFFERENT. Check again in a moment."
          else
            CODE_WHY="The policies are back, but these ways could not be tested again: $UNSURE. Check again in a moment."
          fi
        fi
      fi
    fi
  fi
  check "all walls are in the code on main of acme/infra: deleted by hand, tofu apply brings them back" 'test "$CODE" = yes'
  case $CODE_WHY in
  "") ;;
  plan)
    info "tofu plan didn't work in a fresh clone of main."
    reason plan
    ;;
  apply)
    info "The check deleted all NetworkPolicies, and tofu apply from a fresh clone of main failed. The check puts them back itself."
    reason apply
    info "Was another tofu running at the same time, in ~/infra? The check needs the state for itself."
    ;;
  *) info "$CODE_WHY" ;;
  esac
fi

# --- Private keys that everybody could read ---

# keys.py <folder with logs> <repository>...: prints "<repository or log>: <file>" for every private key in a commit
# or a log, as it is or in base64 (once or twice: a Secret has it once).
cat >"$PRIVATE/keys.py" <<'PY'
import base64, os, re, subprocess, sys

# After the white space is gone. Without some of the key behind it, it is only a text about keys.
KEY = re.compile(rb"-----BEGIN[A-Z]*PRIVATEKEY-----(?:\\n|\\r)*(?:[A-Za-z0-9+/]{40}|Proc-Type:)|AGE-SECRET-KEY-1[0-9A-Z]{58}")
MOST = 50_000_000


def forms(word, depth):
    if depth == 0:
        return
    for shift in range(3):
        # Only the characters that don't depend on what stands before and after the word.
        code = base64.b64encode(b"\0" * shift + word)[(0, 2, 3)[shift]:(shift + len(word)) * 8 // 6]
        yield code
        yield from forms(code, depth - 1)


KINDS = (b"", b"RSA ", b"EC ", b"ENCRYPTED ", b"OPENSSH ")
WORDS = {form for word in [b"-----BEGIN " + kind + b"PRIVATE KEY-----" for kind in KINDS] + [b"AGE-SECRET-KEY-1"] for form in forms(word, 2)}


def search(text, where):
    text = re.sub(rb"\s+", b"", text)
    if KEY.search(text) or any(word in text for word in WORDS):
        print("".join(c if c.isprintable() else "?" for c in where)[:100], flush=True)


for repository in sys.argv[2:]:
    git, names = ["git", "-C", repository], {}
    title = {"history": "acme/infra", "shop": "acme/shop"}[os.path.basename(repository)]
    for line in subprocess.run([*git, "rev-list", "--all", "--objects"], stdout=subprocess.PIPE, check=True).stdout.splitlines():
        sha, _, path = line.partition(b" ")
        names[sha] = path.decode("utf-8", "replace")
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
for log in sorted(os.listdir(sys.argv[1])):
    with open(os.path.join(sys.argv[1], log), "rb") as file:
        # Every line begins with its time.
        search(re.sub(rb"(?m)^\d{4}-\d\d-\d\dT[\d:.]+Z ", b"", file.read(20_000_000)), "acme/shop: the log of " + log)
PY
export SEARCHED=yes FOUND=""
install -d -m 700 "$PRIVATE/logs"
# from_gitea <path> <file> [most bytes]: 1: no answer, or only a part of it. 2: there is no such thing any more.
# 3: it is longer than that; the file has its beginning.
from_gitea() {
  local most=${3:-20000000} rc
  devlab_gitea_api GET "/repos/$DEVLAB_CAP_SHOP/$1" 2>"$PRIVATE/why" | head -c $((most + 1)) >"$2"
  rc=${PIPESTATUS[0]}
  if [ "$(stat -c %s "$2")" -gt "$most" ]; then return 3; fi
  if [ "$rc" = 0 ]; then return 0; fi
  if grep -q 'error: 404' "$PRIVATE/why"; then return 2; fi
  return 1
}
LOGS_BEGIN=$(passed) CUT=""
for page in $(seq 11); do
  if ! from_gitea "actions/runs?limit=50&page=$page" "$PRIVATE/runs" ||
    ! RUNS=$(jq -r '.workflow_runs[]? | "\(.id) \(.run_attempt // 1) \(.head_sha) \(.run_number)"' "$PRIVATE/runs" 2>/dev/null); then
    SEARCHED=no
    break
  fi
  [ -n "$RUNS" ] || break
  # Ten pages are 500 runs. There are more.
  if [ "$page" = 11 ]; then
    SEARCHED=late
    break
  fi
  while read -r id attempts sha number; do
    if [ $(($(passed) - LOGS_BEGIN)) -gt 60 ] || [ "$(passed)" -gt 480 ]; then
      SEARCHED=late
      break 2
    fi
    # After a force push, the old commits are in no branch, but the server still gives them to everybody.
    if ! git -C "$PRIVATE/shop" cat-file -e "$sha" 2>/dev/null &&
      ! devlab_gitea_git "$PRIVATE/shop" fetch -q "$DEVLAB_GITEA_URL/$DEVLAB_CAP_SHOP" "$sha:refs/devlab/$sha" 2>/dev/null; then
      from_gitea "git/commits/$sha" "$PRIVATE/commit"
      [ $? = 2 ] || SEARCHED=no
    fi
    for attempt in $(seq "$attempts"); do
      devlab_hello_jobs "$id" "$attempt" >"$PRIVATE/jobs"
      case $? in 0) ;; 2) continue ;; *)
        SEARCHED=no
        continue
        ;;
      esac
      if ! JOBS=$(jq -r '.jobs[]? | .id' "$PRIVATE/jobs" 2>/dev/null); then SEARCHED=no; fi
      for job in $JOBS; do
        # Together no more than 500 MB: the disk isn't the check's alone.
        if [ $(($(passed) - LOGS_BEGIN)) -gt 60 ] || [ "$(du -sm "$PRIVATE/logs" | cut -f 1)" -gt 500 ]; then
          SEARCHED=late
          break 4
        fi
        # A job that was skipped, or stopped before it began, has no log.
        from_gitea "actions/jobs/$job/logs" "$PRIVATE/logs/run $number, job $job"
        case $? in 1) SEARCHED=no ;; 3) CUT="$CUT $number" ;; esac
      done
    done
  done <<<"$RUNS"
done
if [ -n "$CUT" ] && [ "$SEARCHED" = yes ]; then SEARCHED="cut"; fi
if [ "$(passed)" -gt 500 ]; then SEARCHED=late; fi
FOUND=$( (ulimit -v 2000000 && timeout 60 python3 -I "$PRIVATE/keys.py" "$PRIVATE/logs" "$PRIVATE/history" "$PRIVATE/shop" 2>/dev/null 9>&-)) || SEARCHED=no
PARTLY=$(grep -cx partly <<<"$FOUND")
FOUND=$(grep -vx partly <<<"$FOUND" | sort -u)
check "there is no private key in a commit of acme/infra or acme/shop, or in a log of the pipeline" 'test -z "$FOUND" && test "$SEARCHED" = yes'
if [ -n "$FOUND" ]; then
  info "Everybody who may read the repository can read a private key: $(head -n 4 <<<"$FOUND" | paste -sd ';' - | sed 's/;/; /g' | printable). A new commit doesn't take it out of the history. In real life you would make new keys; here, click Reset and start again."
elif [ "$SEARCHED" = late ]; then
  info "There are too many runs, their logs are too long, or the check had no time left, so not all logs were read. If it stays like this, delete old runs on the page Actions."
elif [ "$SEARCHED" = cut ]; then
  info "The logs of these runs are longer than 20 MB, and the check read only their beginning:$CUT. Delete these runs on the page Actions, and check again."
elif [ "$SEARCHED" != yes ]; then
  info "The check could not read all commits and logs. Check again in a moment."
fi
if [ "$PARTLY" != 0 ]; then info "$PARTLY very large files in the history were not searched."; fi

finish
