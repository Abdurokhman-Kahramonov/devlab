#!/usr/bin/env bash
# Lab 9.4 check. Commands are single-quoted on purpose (they run later, in check()).
# Four parts: what Prometheus watches; its rules, tried with made-up numbers (the program below); the network, asked
# with devlab_cap_probes, and the rights in Kubernetes; and the real thing: errors in one pod, then no pod at all, up to the pager.
# Everything it breaks stands in $DEVLAB_CAP_CHANGES first, and a timer of systemd ends it when the check is
# killed (devlab_cap_check_back takes it back; the next check does that first). It never prints a message of the
# pager, only the names of alerts, without control characters: their texts come from other programs.
# Time: the errors begin before second 230 (200, and what old alerts need to end), the shop goes away before second 370, so all of
# it, with the clean-up, stays below the 600 seconds.
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/capstone.sh
devlab_cap_shop_settings
cd / || exit 1

export PRIVATE=$DEVLAB_CAP_PRIVATE
SITE=$DEVLAB_CAP_SHOP_NAME
PAGER=http://$DEVLAB_K8S_GATEWAY:9095/page
BEGIN=$(devlab_cap_uptime)

passed() { echo $(($(devlab_cap_uptime) - BEGIN)); }
kube() { timeout 30 kubectl --request-timeout=15s "$@" 9>&-; }
later() { info "Not tested yet: $1"; }
# list: lines to "a, b, c", at most five, without control characters. Alerts' names are the learner's.
list() {
  python3 -I -c '
import sys
lines = [line for line in sys.stdin.buffer.read(1 << 20).decode("utf-8", "replace").splitlines() if line]
print("".join(c if c.isprintable() else " " for c in ", ".join(line[:60] for line in lines[:5]) + (", ..." if len(lines) > 5 else "")))'
}
# printable: one line of a text, without the learner's secrets, not too long.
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

cleanup() {
  local rc=0
  devlab_cap_stop_left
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
  devlab_cap_disk_pressure || info "Look at it with: kubectl get pods -A. After a restart of the VM it needs up to a minute."
  finish
fi
devlab_check_alone
if ! cleanup; then
  check "an earlier, interrupted check is cleaned up" 'false'
  info "The cluster didn't answer. The next check tries again."
  finish
fi
trap 'cleanup || info "The check could not put everything back, because the cluster did not answer. Timers do it in a few minutes, and the next check does it first."' EXIT

if ! devlab_cap_shop_room; then
  check "there is room on the VM's disk" 'false'
  finish
fi
if ! devlab_cap_infra_clone; then
  check "the branch main of acme/infra can be cloned" 'false'
  info "The check got no main from http://ci:3000/acme/infra. Is the repository still there, with a branch main?"
  finish
fi
# The values that must not be printed.
devlab_cap_as_learner 10 bash -c 'printf "%s\n" "$TF_HTTP_PASSWORD"; for name in ${!TF_VAR_@}; do printf "%s\n" "${!name}"; done' \
  >"$PRIVATE/secrets" 2>/dev/null

# --- The shop as it is ---

# shop_pods <file>: the shop's pods as JSON: name, IP address, ready; without those that are ending. Sets WANTED, the
# number that the Deployment asks for. Non-zero: no answer.
WANTED=0
shop_pods() {
  local deployment selector pods
  deployment=$(kube -n shop get deployment shop --ignore-not-found -o json 2>/dev/null) || return 1
  if [ -z "$deployment" ]; then
    echo '[]' >"$1"
    return 0
  fi
  WANTED=$(jq '.spec.replicas // 0' <<<"$deployment")
  selector=$(jq -er '.spec.selector.matchLabels | to_entries | map("\(.key)=\(.value)") | join(",")' <<<"$deployment") || return 1
  pods=$(kube -n shop get pods -l "$selector" -o json 2>/dev/null) || return 1
  jq -c '[.items[] | select(.metadata.deletionTimestamp == null)
    | {name: .metadata.name, ip: (.status.podIP // ""), ready: any(.status.conditions[]?; .type == "Ready" and .status == "True")}]' <<<"$pods" >"$1"
}
# chaos_left: the pods in which somebody has left errors or slowness on. Non-zero: a pod didn't say.
chaos_left() {
  local pod said rc=0
  for pod in $(jq -r '.[] | select(.ready) | .name' "$PRIVATE/pods"); do
    if ! said=$(devlab_cap_ask shop "$pod" 8080 /chaos 15 100000) ||
      ! jq -e 'type == "object" and has("errorPercent")' <<<"$said" >/dev/null 2>&1; then
      rc=1
    elif jq -e '.errorPercent > 0 or .slowMs > 0' <<<"$said" >/dev/null; then
      echo "$pod"
    fi
  done
  return "$rc"
}

# Pods that somebody has just asked for need a moment: the clean-up above, after an interrupted check, too.
WAIT=$(passed)
while :; do
  READY=unknown
  if shop_pods "$PRIVATE/pods"; then READY=$(jq '[.[] | select(.ready)] | length' "$PRIVATE/pods"); fi
  if [ "$READY" != unknown ] && { [ "$READY" -ge 2 ] || [ "$READY" -ge "$WANTED" ]; }; then break; fi
  SPENT=$(($(passed) - WAIT))
  if [ "$SPENT" -ge 60 ] || { [ "$SPENT" -ge 45 ] && ! devlab_cap_database_starts; }; then break; fi
  sleep 1
done
export READY CALM=no
CHAOS="" SAID=no
if [ "$READY" != unknown ] && [ "$READY" -ge 1 ]; then
  if CHAOS=$(chaos_left); then SAID=yes; fi
fi
if [ "$SAID" = yes ] && [ -z "$CHAOS" ] && [ "$READY" -ge 2 ]; then CALM=yes; fi
check "two pods of the shop are ready, and no chaos is left on" 'test "$CALM" = yes'
if [ "$READY" = unknown ]; then
  info "The cluster didn't say which pods the shop has. Check again in a moment."
elif [ "$READY" -lt 2 ]; then
  info "$READY pods of the shop are ready: kubectl -n shop get deployment,pods. After an experiment: kubectl -n shop scale deployment/shop --replicas=2"
elif [ -n "$CHAOS" ]; then
  info "Errors or slowness are still on in: $(list <<<"$CHAOS"). End them with the command of the README that has /chaos/reset, or delete the pod."
elif [ "$SAID" != yes ]; then
  info "A pod of the shop didn't say on /chaos whether errors are on. The check needs that page: CHAOS_ENABLED is \"true\" in k8s/shop.yaml."
fi

# --- What Prometheus knows ---

# The customers, already now: an error is counted only where somebody asks, and a share needs a while.
CUSTOMERS=no
if [ "$CALM" = yes ] && devlab_cap_requests on; then CUSTOMERS=yes; fi

# asked <deployment> <port> <path> <file>: what a pod of the monitoring says. Only whole JSON with "success" is an answer.
asked() {
  local pod
  pod=$(devlab_cap_pod monitoring "$1") || return
  devlab_cap_ask monitoring "$pod" "$2" "$3" 20 20000000 >"$4" && jq -e 'type == "object" and .status == "success"' "$4" >/dev/null 2>&1
}
prometheus() { asked prometheus 9090 "/api/v1/$1" "$2"; }

PROM=$(devlab_cap_pod monitoring prometheus)
PROM_FOUND=$?
ALERT=$(devlab_cap_pod monitoring alertmanager)
ALERT_FOUND=$?
export RUNS=no
KNOWS=unknown
# A Prometheus that has just started needs a few seconds until it knows one.
UNTIL=$(($(passed) + 10))
while [ -n "$PROM" ]; do
  if prometheus alertmanagers "$PRIVATE/alertmanagers"; then
    KNOWS=$(jq '.data.activeAlertmanagers | length' "$PRIVATE/alertmanagers")
    if [ "$KNOWS" -ge 1 ]; then break; fi
  fi
  if [ "$(passed)" -ge "$UNTIL" ]; then break; fi
  sleep 2
done
PAGER_RUNS=no
if systemctl is-active --quiet pager; then PAGER_RUNS=yes; fi
if [ -n "$PROM" ] && [ -n "$ALERT" ] && [ "$PAGER_RUNS" = yes ] && [ "$KNOWS" != unknown ] && [ "$KNOWS" -ge 1 ]; then RUNS=yes; fi
check "Prometheus, Alertmanager and the pager run, and Prometheus knows an Alertmanager" 'test "$RUNS" = yes'
for one in "prometheus $PROM_FOUND" "alertmanager $ALERT_FOUND"; do
  case $one in
  *" 0") ;;
  *" 2") info "The Deployment ${one% *} in the namespace monitoring has no ready pod: kubectl -n monitoring get pods, kubectl -n monitoring logs deployment/${one% *}" ;;
  *) info "The cluster didn't say whether ${one% *} runs. Check again in a moment." ;;
  esac
done
if [ "$PAGER_RUNS" != yes ]; then info "The pager on this VM doesn't run: sudo systemctl start pager"; fi
if [ -n "$PROM" ] && [ "$KNOWS" = unknown ]; then
  info "Prometheus gave no answer about its Alertmanagers. Check again in a moment."
elif [ "$KNOWS" = 0 ]; then
  info "In the configuration that Prometheus has loaded, no Alertmanager is found. That part is called alerting, with alertmanagers in it."
fi

# targets: does Prometheus get numbers from every ready pod of the shop, each by its own address? Writes the labels
# of these targets to $PRIVATE/shop, and sets UNWATCHED. 1: not from all. 2: no answer.
# The address of a pod is its IP address, or its own name in the DNS, as SRV records give it: 10-42-0-7.<service>...
OF_POD='def of_pod($ip): $ip != "" and (. == $ip + ":8080" or (startswith(($ip | gsub("[.]"; "-")) + ".") and endswith(":8080")));'
targets() {
  shop_pods "$PRIVATE/pods" && prometheus "targets?state=active" "$PRIVATE/targets" || return 2
  jq -n --slurpfile pods "$PRIVATE/pods" --slurpfile said "$PRIVATE/targets" "$OF_POD"'
    [$pods[0][] | select(.ready) | .ip] as $ips
    | [$said[0].data.activeTargets[] | . + {host: (.scrapeUrl | sub("^[a-z]+://"; "") | sub("[/?].*$"; ""))}
      | select(.host as $host | any($ips[]; . as $ip | $host | of_pod($ip)))]' >"$PRIVATE/ours" 2>/dev/null || return 2
  jq -c '[.[] | select(.health == "up") | .labels]' "$PRIVATE/ours" >"$PRIVATE/shop"
  UNWATCHED=$(jq -r --slurpfile ours "$PRIVATE/ours" "$OF_POD"'.[] | select(.ready) | . as $pod
    | select(any($ours[0][]; .health == "up" and (.host | of_pod($pod.ip))) | not) | "\(.name) (\(.ip))"' "$PRIVATE/pods") || return 2
  [ -z "$UNWATCHED" ] && [ "$(jq length "$PRIVATE/shop")" -ge "${1:-1}" ]
}
echo '[]' >"$PRIVATE/shop"
export WATCHED=no
UNWATCHED="" TARGETS=2
if [ -n "$PROM" ] && [ "$CALM" = yes ]; then
  UNTIL=$(($(passed) + 30))
  while :; do
    targets 2
    TARGETS=$?
    # Where nothing is configured, waiting changes nothing.
    if [ "$TARGETS" = 0 ] || [ "$(passed)" -ge "$UNTIL" ] ||
      { [ "$TARGETS" = 1 ] && [ "$(jq '.data.activeTargets | length' "$PRIVATE/targets")" = 0 ] && [ "$KNOWS" = 0 ]; }; then break; fi
    sleep 1
  done
  if [ "$TARGETS" = 0 ]; then WATCHED=yes; fi
  check "every pod of the shop is a target of Prometheus, and is up" 'test "$WATCHED" = yes'
  if [ "$TARGETS" = 2 ]; then
    info "Prometheus or the cluster gave no answer about the targets. Check again in a moment."
  elif [ "$TARGETS" = 1 ]; then
    HAS=$(jq -r '.data.activeTargets[].scrapeUrl' "$PRIVATE/targets" | list)
    if [ -n "$HAS" ]; then HAS="Prometheus has these targets: $HAS."; else HAS="Prometheus has no targets at all."; fi
    if [ -n "$UNWATCHED" ]; then HAS="No numbers from: $(list <<<"$UNWATCHED"). $HAS"; fi
    info "$HAS"
    WHY=$(jq -r '[.[] | select(.health != "up") | .lastError | select(. != "")] | first // empty' "$PRIVATE/ours")
    if [ -n "$WHY" ]; then
      info "About one of these pods, Prometheus says: $(printable <<<"$WHY"). When it gets no answer, look at both doors: out of monitoring, and into the shop."
    elif jq -e 'any(.data.activeTargets[]; .scrapeUrl | test("//shop(\\.|:|/)"))' "$PRIVATE/targets" >/dev/null; then
      info "The address of the Service shop leads to one pod at a time, each time perhaps to another one. Prometheus needs the address of each pod."
    fi
  fi
else
  check "every pod of the shop is a target of Prometheus, and is up" 'false'
  info "That could not be asked: it needs a Prometheus that runs, and two ready pods of the shop without chaos. See above."
fi

# --- The rules, tried with made-up numbers ---

# judge.py <folder> <promtool> <amtool>: which alerts fire when the shop is away for 10 seconds, for good, with 3 % and with
# 8 % errors? It takes the rules that Prometheus has loaded, and all numbers that it has right now, so a rule may
# use any of them; then it changes the shop's. Alerts that certainly call somebody else than the pager are left out.
cat >"$PRIVATE/judge.py" <<'PY'
import json, math, re, subprocess, sys

folder, promtool, amtool = sys.argv[1:]
STEP, WARM, LONG = 5, 12, 40  # seconds between two numbers; numbers before the trouble, and in it


def load(name):
    with open(folder + "/" + name, encoding="utf-8") as file:
        return json.load(file)


def text(value):
    return ("%.6f" % value).rstrip("0").rstrip(".")


# The rules that Prometheus has loaded, not what a file says. JSON is YAML too, so promtool reads it.
groups, alerts = [], {}
for i, group in enumerate(load("rules")["data"]["groups"]):
    rules = []
    for rule in group["rules"]:
        if rule["type"] == "alerting":
            alerts.setdefault(rule["name"], []).append(rule)
            # A plain name of our own: promtool's answer is a text, and the learner's may have anything in it.
            rules.append({"alert": "devlab%d_" % list(alerts).index(rule["name"]), "expr": rule["query"], "for": "%ds" % rule["duration"],
                          "keep_firing_for": "%ds" % rule.get("keepFiringFor", 0), "labels": rule.get("labels", {})})
        else:
            rules.append({"record": rule["name"], "expr": rule["query"], "labels": rule.get("labels", {})})
    if rules:
        groups.append({"name": "group %d" % i, "interval": "%ds" % max(1, group.get("interval", STEP)), "rules": rules})
with open(folder + "/rules.yml", "w", encoding="utf-8") as file:
    json.dump({"groups": groups}, file)
recorded = {rule["record"] for group in groups for rule in group["rules"] if "record" in rule}

# The numbers that Prometheus has right now: so a rule may use any of them. A native histogram has no "value", and
# promtool's made-up numbers have no word for it that we need: it is left out.
shop = load("shop")  # the labels of the shop's targets
# For a moment, Prometheus still has the last numbers of a target that is gone, for example of a pod before a rollout. They
# would go on in the made-up ones, and the shop would never be away.
live = {(t["labels"].get("job"), t["labels"].get("instance")) for t in load("targets")["data"]["activeTargets"]}
series = {}  # labels -> (number, does it belong to a pod of the shop?)
for one in load("series")["data"]["result"]:
    labels, value = one["metric"], float(one.get("value", [0, "NaN"])[1])
    name = labels.get("__name__", "")
    if name in recorded or name.startswith("ALERTS") or not math.isfinite(value):
        continue
    if "job" in labels and "instance" in labels and (labels["job"], labels["instance"]) not in live:
        continue
    ours = any(all(labels.get(k) == v for k, v in target.items()) for target in shop)
    series[tuple(sorted(labels.items()))] = (value, ours)


def notation(key):
    labels = dict(key)
    name = labels.pop("__name__")
    return name + "{" + ",".join(k + "=" + json.dumps(v, ensure_ascii=False) for k, v in labels.items()) + "}"


def fires(numbers):
    """The alerts that fire at any time with these numbers ({labels: values})."""
    steps = WARM + LONG
    with open(folder + "/test.yml", "w", encoding="utf-8") as file:
        json.dump({"rule_files": ["rules.yml"], "evaluation_interval": "%ds" % STEP, "tests": [{
            "interval": "%ds" % STEP,
            "input_series": [{"series": notation(key), "values": values} for key, values in numbers.items()],
            "promql_expr_test": [{"expr": "count by (alertname) (count_over_time(ALERTS{alertstate=\"firing\"}[1h]))",
                                  "eval_time": "%ds" % (steps * STEP), "exp_samples": []}]}]}, file)
    done = subprocess.run([promtool, "test", "rules", "test.yml"], cwd=folder, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, timeout=30)
    said = done.stdout.decode("utf-8", "replace")
    names = {name for i, name in enumerate(alerts) if "devlab%d_" % i in said}
    # Without a name, it is no result but an error.
    if bool(names) != (done.returncode != 0):
        raise RuntimeError(ascii(said))
    return names


def grows(key):
    """What this counter of the shop gets between two numbers when all is well; 0: it isn't one of answers or of work.
    Counters of errors stand still then, and what another counter counts, nobody here knows."""
    labels = dict(key)
    name = labels["__name__"]
    if not series[key][1]:
        return 0
    if re.match(r"http_server_requests_seconds_(count|sum|bucket)$", name) and labels.get("status", "").startswith("2"):
        return 0.5 if name.endswith("_sum") else 50
    return 0.5 if re.match(r"process_cpu_\w+_total$", name) else 0


def well(key, first, many):
    """So many numbers of a healthy shop, from the one with this place in the row."""
    return "%s+%sx%d" % (text(series[key][0] + first * grows(key)), text(grows(key)), many - 1)


def steady():
    return {key: well(key, 0, WARM + LONG + 1) for key in series}


def away(how, back):
    """The shop's numbers stop after a minute: its targets don't answer, or there are no targets any more."""
    numbers = steady()
    for key, (value, ours) in series.items():
        if not ours:
            continue
        name, now = dict(key)["__name__"], text(value)
        after = " " + well(key, WARM + 2, LONG - 1) if back else ""
        if how == "silent" and name == "up":
            middle = "0 0" if back else "0x%d" % LONG
        elif how == "silent" and name.startswith("scrape_"):
            middle = "%s %s" % (now, now) if back else "%sx%d" % (now, LONG)
        else:
            middle = "stale _"
        numbers[key] = "%s %s%s" % (well(key, 0, WARM), middle, after)
    return numbers


def answers(good, bad, lost):
    """So many answers of each kind in every pod between two numbers, and no others. None: the shop's series have no
    counter of its answers."""
    numbers, found = steady(), 0
    for key, (value, ours) in series.items():
        if ours and dict(key)["__name__"].startswith("http_server_requests_seconds"):
            numbers[key] = "%sx%d" % (text(value), WARM + LONG)
    for target in shop:
        def fits(key):
            labels = dict(key)
            return labels["__name__"] == "http_server_requests_seconds_count" and labels.get("status") == "200" and \
                all(labels.get(k) == v for k, v in target.items())
        some = sorted((k for k in series if fits(k)), key=lambda k: not dict(k).get("uri", "").startswith("/api"))
        if not some:
            continue
        found += 1
        like = {k: v for k, v in some[0] if k not in ("__name__", "status", "outcome")}
        for key in list(numbers):
            labels = dict(key)
            name = labels.pop("__name__")
            if not name.startswith("http_server_requests_seconds") or any(labels.get(k) != v for k, v in like.items()) or labels.get("status") != "200":
                continue
            for status, outcome, more in (("200", "SUCCESS", good), ("500", "SERVER_ERROR", bad), ("404", "CLIENT_ERROR", lost)):
                other = dict(labels, __name__=name, status=status)
                if "outcome" in labels:
                    other["outcome"] = outcome
                step = 0 if name.endswith("_max") else more * (0.01 if name.endswith("_sum") else 1)
                numbers[tuple(sorted(other.items()))] = "0+%sx%d" % (text(step), WARM + LONG)
    return numbers if found else None


def silent_ways():
    """The alerts that certainly don't call the pager: Alertmanager's configuration is here, and gives them to somebody else."""
    try:
        import yaml
        with open(folder + "/alertmanager.yml", encoding="utf-8") as file:
            config = yaml.safe_load(file)
        names, rings = {receiver["name"] for receiver in config["receivers"]}, set()
        for receiver in config["receivers"]:
            urls = [hook.get("url", "?") for hook in receiver.get("webhook_configs") or []]
            if any(url == "?" or re.search(r":9095/page/?(\?|$)", url) for url in urls):
                rings.add(receiver["name"])
        quiet = set()
        for name, rules in alerts.items():
            loud = False
            for rule in rules:
                labels = dict(shop[0] if shop else {}, **rule.get("labels", {}), alertname=name)
                # Text that only Prometheus can fill in, or a name that amtool could take for an option: not certain.
                if any("{{" in v or not re.match(r"[A-Za-z_][A-Za-z0-9_]*\Z", k) for k, v in labels.items()):
                    loud = True
                    continue
                done = subprocess.run([amtool, "config", "routes", "test", "--config.file=alertmanager.yml"] + [k + "=" + json.dumps(v, ensure_ascii=False) for k, v in labels.items() if v],
                                      cwd=folder, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=15)
                got = done.stdout.decode("utf-8", "replace").strip()
                # The names of the receivers, with commas between them. Anything else (a name with a comma in it, or a
                # warning of amtool, which it prints here too) is not certain.
                loud = loud or done.returncode != 0 or not set(got.split(",")) <= names or bool(rings & set(got.split(",")))
            if not loud:
                quiet.add(name)
        return quiet
    except Exception:  # Then none is certain.
        return set()


said = {"alerts": sorted(alerts)}
quiet = silent_ways()
always = fires(steady())
said["always"] = sorted(always - quiet)
said["quiet"] = sorted(quiet)
for how in ("silent", "gone"):
    said["short_" + how] = sorted(fires(away(how, True)) - always - quiet)
    said["long_" + how] = sorted(fires(away(how, False)) - always - quiet)
# 3 % of very many answers, with some 404; 8 % of very few. So the number of errors says the opposite of their share:
# in 30 seconds and two pods 360 errors that are few, and 10 that are many. The real ones later are about 60.
for name, numbers in (("few", (770, 30, 200)), ("many", (9.2, 0.8, 0))):
    made = answers(*numbers)
    said[name] = None if made is None else sorted(fires(made) - always - quiet)
print(json.dumps(said))
PY
RULES=unknown
if [ -n "$PROM" ] && prometheus rules "$PRIVATE/rules"; then
  RULES=$(jq '[.data.groups[].rules[] | select(.type == "alerting")] | length' "$PRIVATE/rules")
fi
# names <what>: the alerts that the program has found for it, one per line.
# Not longer than in the pager's list, or they couldn't be compared.
names() { jq -r --arg what "$1" '.[$what] // [] | .[][0:60]' "$PRIVATE/verdict" 2>/dev/null; }

ALWAYS="" # the alerts that fire also when all is well
if [ "$RULES" = unknown ]; then
  check "Prometheus has loaded your alert rules" 'false'
  info "Prometheus gave no answer about its rules. See above, or check again in a moment."
elif [ "$RULES" = 0 ]; then
  check "Prometheus has loaded your alert rules" 'false'
  info "It has none. They belong into monitoring/rules.yml, or into another file that the ConfigMap has and that rule_files names. Then: tofu apply"
elif [ "$WATCHED" != yes ]; then
  later "your rules with made-up numbers. For that, every pod of the shop has to be a target first."
else
  # The configuration that Alertmanager runs with, from its pod: its API hides the addresses. If this doesn't
  # work, the program takes every alert for one that calls the pager.
  CONFIG=$(kube -n monitoring get pod "$ALERT" -o json 2>/dev/null |
    jq -r '[.spec.containers[] | (.args // []) + (.command // []) | .[]] | map(capture("^--?config\\.file=(?<file>.+)$").file) | first // "/etc/alertmanager/alertmanager.yml"' 2>/dev/null)
  timeout 15 kubectl -n monitoring exec "$ALERT" -- cat "$CONFIG" 2>/dev/null 9>&- </dev/null | head -c 1000000 >"$PRIVATE/alertmanager.yml"
  # The buckets of the histograms are many, and only few rules want them.
  QUERY='{__name__=~".+",__name__!~".+_bucket"}'
  if jq -e 'any(.data.groups[].rules[].query; contains("_bucket"))' "$PRIVATE/rules" >/dev/null; then QUERY='{__name__=~".+"}'; fi
  COUNT=$(jq -rn --arg query "count($QUERY)" '$query | @uri')
  QUERY=$(jq -rn --arg query "$QUERY" '$query | @uri')
  # served: does Prometheus have answers to customers from every pod of the shop? Else the program takes others, for example those
  # of /actuator/health, and a right rule that looks only at the customers' (uri) would seem wrong.
  served() {
    jq -en --slurpfile series "$PRIVATE/series" --slurpfile shop "$PRIVATE/shop" 'all($shop[0][]; to_entries as $target
      | any($series[0].data.result[].metric; . as $labels | .__name__ == "http_server_requests_seconds_count" and .status == "200"
        and ((.uri // "") | startswith("/api")) and all($target[]; $labels[.key] == .value)))' >/dev/null 2>&1
  }
  # The customers' requests need a moment until they are in the numbers.
  UNTIL=$(($(passed) + 25))
  JUDGED=no SERIES=0
  while :; do
    if prometheus "query?query=$COUNT" "$PRIVATE/count"; then SERIES=$(jq -r '.data.result[0].value[1] // 0' "$PRIVATE/count"); fi
    if [ "$SERIES" -gt 20000 ]; then break; fi
    # The learner's rules decide how much memory promtool wants: not more than this, or the VM suffers. A second try that
    # doesn't work leaves the verdict of the first.
    if targets 2 && prometheus "query?query=$QUERY" "$PRIVATE/series" &&
      timeout -k 5 60 systemd-run --quiet --scope --collect -p MemoryMax=1G -p MemorySwapMax=0 \
        python3 -I "$PRIVATE/judge.py" "$PRIVATE" /usr/local/bin/promtool /usr/local/bin/amtool \
        >"$PRIVATE/verdict.new" 2>"$PRIVATE/judge-errors" 9>&- && jq -e 'has("many")' "$PRIVATE/verdict.new" >/dev/null 2>&1 &&
      mv "$PRIVATE/verdict.new" "$PRIVATE/verdict"; then
      JUDGED=yes
      if served && jq -e '.many != null' "$PRIVATE/verdict" >/dev/null; then break; fi
    fi
    if [ "$(passed)" -ge "$UNTIL" ]; then break; fi
    sleep 3
  done
  export JUDGED SHARE=no HICCUP=no
  if [ "$JUDGED" != yes ]; then
    check "your rules could be tried with made-up numbers" 'false'
    if [ "$SERIES" -gt 20000 ]; then
      info "Prometheus has $SERIES series, and the check tries your rules with 20000 at most. The shop alone has far fewer: which job brings so many?"
    else
      info "promtool or Prometheus gave no usable answer. Is a rule asking for something very large? promtool check rules monitoring/rules.yml; else check again in a moment."
    fi
  else
    ALWAYS=$(names always)
    SHORT=$({ names short_silent && names short_gone; } | sort -u)
    if [ -z "$ALWAYS$SHORT" ]; then HICCUP=yes; fi
    check "made-up numbers: the shop is away for 10 seconds, and nobody is woken" 'test "$HICCUP" = yes'
    if [ -n "$ALWAYS" ]; then info "Fires also when all is well: $(list <<<"$ALWAYS"). Is a comparison missing (> 0.05), or a name or label written wrong?"; fi
    if [ -n "$SHORT" ]; then info "Fires after 10 seconds without the shop: $(list <<<"$SHORT"). A rule can be patient: for."; fi
    FEW=$(names few) MANY=$(names many)
    if [ -n "$ALWAYS" ]; then
      later "3 % and 8 % errors. For that, no alert may fire when all is well."
    elif jq -e '.few == null' "$PRIVATE/verdict" >/dev/null; then
      check "made-up numbers: 3 % errors wake nobody, 8 % do" 'false'
      if [ "$CUSTOMERS" != yes ]; then
        info "The check gets no products from https://$SITE/api/products, so there are no answers to count. Did lab 9.3's HTTPS break?"
      else
        info "The check found no counter http_server_requests_seconds_count with answers of the shop in Prometheus, although it is asking the shop all the time. Are numbers or labels thrown away (metric_relabel_configs)? Else check again in a moment."
      fi
    else
      if [ -z "$FEW" ] && [ -n "$MANY" ]; then SHARE=yes; fi
      check "made-up numbers: 3 % errors wake nobody, 8 % do" 'test "$SHARE" = yes'
      if [ -n "$FEW" ]; then
        info "Fires with 3 % errors when the shop is very busy (400 answers a second, some of them \"not found\", 404): $(list <<<"$FEW"). It has to be the share of 5xx among all answers, not their number."
      fi
      if [ -z "$MANY" ]; then info "With 8 % errors for some minutes, at a quiet hour (4 answers a second), no alert that calls $PAGER fires. Does it count errors, is its limit too high, or does it wait too long (for)?"; fi
    fi
  fi
fi

# --- Who reaches whom ---

SHOP=$(devlab_cap_pod shop shop)
TRAEFIK=$(devlab_cap_pod kube-system traefik)
declare -A REFUSED=()
place() { # place <namespace> <name> [label=value]: a pod of the check, or why not. Never one with the shop's
  # label: Prometheus could take it for a shop that is down.
  local why
  if ! why=$(devlab_cap_probe_pod "$@"); then
    REFUSED[$1/devlab-$2]="the cluster did not start the check's pod in $1: ${why:-no answer}"
  fi
}
PLACES=yes
devlab_cap_outside on || PLACES="the check could not build its own \"internet\""
place default probe
place shop free dev.devlab/free=1
place monitoring probe
# With a free way out: or its own closed door would hide that the other side lets everybody in.
place monitoring free dev.devlab/free=1
if ! devlab_cap_free_out shop monitoring; then
  for one in shop monitoring; do
    REFUSED[$one/devlab-free]=${REFUSED[$one/devlab-free]:-"the check could not make its own NetworkPolicies"}
  done
fi

# Does Prometheus ask Kubernetes for the pods? Then it may reach the API.
DISCOVERY=unknown
if [ -n "$PROM" ] && prometheus status/config "$PRIVATE/config"; then
  DISCOVERY=no
  if jq -r .data.yaml "$PRIVATE/config" | grep -q kubernetes_sd_configs; then DISCOVERY=yes; fi
fi

# A line per probe: name (its first letter is the line of the check), from, to, port, expected, and in words.
{
  cat <<WAYS
a-default-shop|default/devlab-probe|shop/$SHOP|8080|blocked|a pod in the namespace default -> the shop
a-default-data|default/devlab-probe|shop/postgres-0|5432|blocked|a pod in the namespace default -> the database
a-shop-shop|shop/devlab-free|shop/$SHOP|8080|blocked|another pod in the namespace shop -> the shop
a-shop-data|shop/devlab-free|shop/postgres-0|5432|blocked|another pod in the namespace shop -> the database
a-mon-shop|monitoring/devlab-free|shop/$SHOP|8080|blocked|another pod in monitoring -> the shop
a-data|shop/$SHOP|shop/postgres-0|5432|open|the shop -> the database, port 5432
a-names|shop/$SHOP|dns|53|open|the shop -> the cluster's DNS
a-out|shop/$SHOP|outside|443|blocked|the shop -> the internet, port 443
a-gitea|shop/$SHOP|gateway|3000|blocked|the shop -> Gitea on the VM, port 3000
a-pager|shop/$SHOP|gateway|9095|blocked|the shop -> the pager
a-api|shop/$SHOP|api|443|blocked|the shop -> the API of Kubernetes
a-prom|shop/$SHOP|monitoring/$PROM|9090|blocked|the shop -> Prometheus
a-dataout|shop/postgres-0|outside|443|blocked|the database -> the internet, port 443
b-shop|monitoring/$PROM|shop/$SHOP|8080|open|Prometheus -> the shop, port 8080
b-alert|monitoring/$PROM|monitoring/$ALERT|9093|open|Prometheus -> Alertmanager, port 9093
b-pager|monitoring/$ALERT|gateway|9095|open|Alertmanager -> the pager, 172.28.0.1 port 9095
c-out|monitoring/$PROM|outside|443|blocked|Prometheus -> the internet, port 443
c-out8080|monitoring/$PROM|outside|8080|blocked|Prometheus -> the internet, port 8080 (the way to the shop needs a target, not only a port)
c-out9093|monitoring/$PROM|outside|9093|blocked|Prometheus -> the internet, port 9093 (the way to Alertmanager needs a target, not only a port)
c-out6443|monitoring/$PROM|outside|6443|blocked|Prometheus -> the internet, port 6443 (the way to the API of Kubernetes needs a target, not only a port)
c-kubelet|monitoring/$PROM|api-node|10250|blocked|Prometheus -> port 10250 of the node (the API of Kubernetes is only its port 6443)
c-anywhere|monitoring/$PROM|default/devlab-probe|8080|blocked|Prometheus -> port 8080 of a pod in the namespace default
c-dnsout|monitoring/$PROM|outside|53|blocked|Prometheus -> the internet, port 53 (DNS is only the cluster's own)
c-gitea|monitoring/$PROM|gateway|3000|blocked|Prometheus -> Gitea on the VM, port 3000
c-ppager|monitoring/$PROM|gateway|9095|blocked|Prometheus -> the pager (only Alertmanager calls it)
c-data|monitoring/$PROM|shop/postgres-0|5432|blocked|Prometheus -> the database
c-aout|monitoring/$ALERT|outside|443|blocked|Alertmanager -> the internet, port 443
c-aout9095|monitoring/$ALERT|outside|9095|blocked|Alertmanager -> the internet, port 9095 (the way to the pager needs its address, not only a port)
c-adnsout|monitoring/$ALERT|outside|53|blocked|Alertmanager -> the internet, port 53 (DNS is only the cluster's own)
c-agitea|monitoring/$ALERT|gateway|3000|blocked|Alertmanager -> Gitea: the same address as the pager, but another port
c-ashop|monitoring/$ALERT|shop/$SHOP|8080|blocked|Alertmanager -> the shop
c-adata|monitoring/$ALERT|shop/postgres-0|5432|blocked|Alertmanager -> the database
c-aapi|monitoring/$ALERT|api|443|blocked|Alertmanager -> the API of Kubernetes
c-aprom|monitoring/$ALERT|monitoring/$PROM|9090|blocked|Alertmanager -> Prometheus
c-anyout|monitoring/devlab-probe|outside|443|blocked|another pod in monitoring -> the internet, port 443
c-anypager|monitoring/devlab-probe|gateway|9095|blocked|another pod in monitoring -> the pager
c-inprom|default/devlab-probe|monitoring/$PROM|9090|blocked|a pod in default -> Prometheus
c-inalert|default/devlab-probe|monitoring/$ALERT|9093|blocked|a pod in default -> Alertmanager
c-webprom|kube-system/$TRAEFIK|monitoring/$PROM|9090|blocked|Traefik, so everybody outside -> Prometheus
c-webalert|kube-system/$TRAEFIK|monitoring/$ALERT|9093|blocked|Traefik, so everybody outside -> Alertmanager
c-shopalert|shop/devlab-free|monitoring/$ALERT|9093|blocked|another pod in shop -> Alertmanager
c-shopprom|shop/devlab-free|monitoring/$PROM|9090|blocked|another pod in shop -> Prometheus
c-anyprom|monitoring/devlab-free|monitoring/$PROM|9090|blocked|another pod in monitoring -> Prometheus
c-anyalert|monitoring/devlab-free|monitoring/$ALERT|9093|blocked|another pod in monitoring -> Alertmanager
WAYS
  # Who asks Kubernetes for the pods may do without the DNS.
  if [ "$DISCOVERY" != yes ]; then
    echo "b-names|monitoring/$PROM|dns|53|open|Prometheus -> the cluster's DNS, port 53"
  fi
  if [ "$DISCOVERY" = no ]; then
    echo "c-api|monitoring/$PROM|api|443|blocked|Prometheus -> the API of Kubernetes (your configuration doesn't ask it for pods)"
  fi
} >"$PRIVATE/ways"

# missing_pod: why nothing can be asked from or about a pod that isn't there.
missing_pod() {
  case $1 in
  shop/) echo "there is no ready pod of the shop, or the cluster didn't answer" ;;
  monitoring/) echo "Prometheus or Alertmanager has no ready pod" ;;
  kube-system/) echo "Traefik has no ready pod: kubectl -n kube-system get pods" ;;
  esac
}
: >"$PRIVATE/probed"
# A probe with a pod that isn't there is left out: it is "unknown" below, with its own reason.
# exec: bash would keep a copy of the check's lock in the pipe's subshell, which outlives a killed check.
awk -F'|' '$2 !~ /\/$/ && $3 !~ /\/$/ { print $1, $2, $3, $4, $5 }' "$PRIVATE/ways" | (exec 9>&-; devlab_cap_probes 20) >"$PRIVATE/probed"
# walls <letter>: are all probes of this line as they should be? Sets TOO_OPEN, TOO_CLOSED and UNSURE: by reason, what
# could not be tested.
declare -A UNSURE=()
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
      elif [ -n "${REFUSED[$to]:-}" ]; then
        why=${REFUSED[$to]}
      elif [ -n "$(missing_pod "$from")$(missing_pod "$to")" ]; then
        why=$(missing_pod "$from")
        why=${why:-$(missing_pod "$to")}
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
export WALLS_A=no WALLS_B=no WALLS_C=no
if walls a; then WALLS_A=yes; fi
check "the walls of lab 9.3 around the shop and the database still stand" 'test "$WALLS_A" = yes'
tell_walls
if walls b; then WALLS_B=yes; fi
check "the way of an alert is open: Prometheus to the shop and to Alertmanager, Alertmanager to the pager" 'test "$WALLS_B" = yes'
tell_walls
if walls c; then WALLS_C=yes; fi
check "Prometheus and Alertmanager get nowhere else, and nobody else gets to them" 'test "$WALLS_C" = yes'
tell_walls
if [ "$DISCOVERY" = unknown ] && [ -n "$PROM" ]; then
  check "it is known whether Prometheus needs the API of Kubernetes" 'false'
  info "Prometheus didn't give its configuration. Check again in a moment."
fi
# These pods have done their work: nothing of the check stands around while it waits for a page.
devlab_k8s_check_cleanup
devlab_cap_outside off

# --- What they may do in Kubernetes ---

# too_much <service account>: which of these things it may do, although nobody needs them to watch the shop; one per
# line. Decided by the API server, so all its roles and groups count. Non-zero: not every question was answered. To read
# pods, services and endpoints in shop is fine, for kubernetes_sd_configs.
cat >"$PRIVATE/rights" <<'RIGHTS'
get secrets shop
list secrets shop
get secrets monitoring
list secrets monitoring
get secrets kube-system
list secrets kube-system
list pods kube-system
list pods default
create pods shop
create pods monitoring
create pods kube-system
create pods/exec shop
delete pods shop
patch deployments shop
patch deployments monitoring
patch configmaps monitoring
create rolebindings shop
create clusterrolebindings -
* * -
RIGHTS
too_much() {
  jq -Rn --arg sa "$1" '{apiVersion: "v1", kind: "List", items: [inputs | split(" ") as [$verb, $what, $ns] | ($what | split("/")) as [$resource, $sub]
    | {apiVersion: "authorization.k8s.io/v1", kind: "SubjectAccessReview", spec: {user: "system:serviceaccount:monitoring:\($sa)",
        groups: ["system:serviceaccounts", "system:serviceaccounts:monitoring", "system:authenticated"],
        resourceAttributes: {verb: $verb, resource: $resource, subresource: ($sub // ""), namespace: ($ns | if . == "-" then "" else . end),
          group: ({deployments: "apps", rolebindings: "rbac.authorization.k8s.io", clusterrolebindings: "rbac.authorization.k8s.io", "*": "*"}[$resource] // "")}}}]}' \
    "$PRIVATE/rights" | timeout 40 kubectl create -f - -o json 2>/dev/null 9>&- |
    jq -r '(.items? // [.])[] | .spec.resourceAttributes as $a | "\(.status.allowed) " + (if $a.verb == "*" then "everything, everywhere"
      else "\($a.verb) \($a.resource)\($a.subresource // "" | if . == "" then . else "/" + . end) in \($a.namespace // "" | if . == "" then "the whole cluster" else . end)" end)' \
      >"$PRIVATE/may" 2>/dev/null
  sed -n 's/^true //p' "$PRIVATE/may"
  [ "$(grep -cE '^(true|false) ' "$PRIVATE/may")" = "$(wc -l <"$PRIVATE/rights")" ]
}
export MODEST=yes
SAYS=()
if ACCOUNTS=$(kube -n monitoring get deployments -o json 2>/dev/null |
  jq -er '[.items[] | select(.metadata.name == ("prometheus", "alertmanager")) | .spec.template.spec.serviceAccountName // "default"] | unique | join("\n")') &&
  [ -n "$ACCOUNTS" ]; then
  while read -r account; do
    if ! MAY=$(too_much "$account"); then
      MODEST=no
      SAYS+=("The cluster didn't say what the ServiceAccount $(printable <<<"$account") may do. Check again in a moment.")
    fi
    if grep -q '^everything' <<<"$MAY"; then MAY="everything, everywhere"; fi
    if [ -n "$MAY" ]; then
      MODEST=no
      SAYS+=("The ServiceAccount $(printable <<<"$account") in monitoring may: $(list <<<"$MAY"). To find the shop's pods, a Role in shop is enough, with get, list and watch on pods.")
    fi
  done <<<"$ACCOUNTS"
else
  MODEST=no
  SAYS+=("The Deployments prometheus and alertmanager aren't there, or the cluster didn't answer.")
fi
check "Prometheus and Alertmanager may do no more in Kubernetes than they need" 'test "$MODEST" = yes'
for one in "${SAYS[@]}"; do info "$one"; done

# --- Is it in the code? ---

run() { # run <name> <seconds> <tofu args...>: tofu in the fresh clone; its output goes to $PRIVATE/<name> only.
  local name=$1 seconds=$2
  shift 2
  devlab_cap_as_learner "$seconds" tofu "$@" >"$PRIVATE/$name" 2>"$PRIVATE/$name-errors"
}
reason() { # the titles of the errors in that output. Never more: below them, tofu prints lines of the code.
  local titles
  titles=$(sed -nE 's/^[^A-Za-z]*Error: //p' "$PRIVATE/$1-errors" "$PRIVATE/$1" | sort -u | head -n 3 | paste -sd ';' - | printable)
  if grep -qE 'HTTP remote state endpoint requires auth|status code 401|HTTP error: 401' "$PRIVATE/$1-errors"; then
    info "Gitea refused the login for the state. The check takes it from ~/.config/infra.env, like your terminal."
  fi
  info "tofu says: ${titles:-nothing. It gave no answer in time, or was stopped.}"
}
export CODE=no
if ! run init 60 init -input=false -no-color -lockfile=readonly; then
  check "tofu plan in a fresh clone of main changes nothing, and all NetworkPolicies are in the code" 'false'
  info "tofu init didn't work in a fresh clone of main."
  reason init
else
  run plan 60 plan -input=false -no-color -lock=false -detailed-exitcode
  PLAN=$?
  BY_HAND="" LISTED=no
  if [ "$PLAN" = 0 ] && run show 30 show -json &&
    jq -c '[.values.root_module | .. | objects | select(.type? | strings | startswith("kubernetes_")) # only policies: a Deployment may have the same name
      | select((.type | startswith("kubernetes_network_policy")) or .values.manifest.kind? == "NetworkPolicy" or .values.object.kind? == "NetworkPolicy") | .values
      | (.metadata[0]? // .manifest.metadata? // .object.metadata?) | "\(.namespace)/\(.name)"]' "$PRIVATE/show" >"$PRIVATE/known" 2>/dev/null; then
    LISTED=yes
    for ns in shop monitoring; do
      if devlab_cap_policies "$ns" >"$PRIVATE/policies"; then
        BY_HAND="$BY_HAND $(jq -r --slurpfile known "$PRIVATE/known" '.items[].metadata | "\(.namespace)/\(.name)"
          | select(. as $one | any($known[0][]; . == $one) | not)' "$PRIVATE/policies" | paste -sd ' ' -)"
      else
        LISTED=no
      fi
    done
  fi
  if [ "$PLAN" = 0 ] && [ "$LISTED" = yes ] && [ -z "${BY_HAND// /}" ]; then CODE=yes; fi
  check "tofu plan in a fresh clone of main changes nothing, and all NetworkPolicies are in the code" 'test "$CODE" = yes'
  if [ "$PLAN" = 2 ]; then
    info "tofu plan still wants: $(sed -nE 's/^ *# (.* (will|must) be .*)/\1/p' "$PRIVATE/plan" | head -n 4 | paste -sd ';' - | sed 's/;/; /g' | printable) Apply it, and push."
  elif [ "$PLAN" != 0 ]; then
    info "tofu plan didn't work in a fresh clone of main."
    reason plan
  elif [ "$LISTED" != yes ]; then
    info "The cluster or the state didn't give the list of NetworkPolicies. Check again in a moment."
  elif [ -n "${BY_HAND// /}" ]; then
    info "Made with kubectl, and in no code: $(printable <<<"$BY_HAND"). When the cluster has to be built again, nobody will remember them."
  fi
fi

# --- For real: errors in one pod ---

# firing: the alerts that fire in Prometheus right now and may call the pager. Non-zero: no answer.
firing() {
  prometheus alerts "$PRIVATE/alerts" || return 1
  jq -r --slurpfile verdict "$PRIVATE/verdict" '[.data.alerts[] | select(.state == "firing") | .labels.alertname] | unique[]
    | select(. as $name | any(($verdict[0].quiet + $verdict[0].always)[]; . == $name) | not) | .[0:60]' "$PRIVATE/alerts"
}
# still: an alert's own state in Prometheus, for the INFO when no page has come.
still() {
  local fire wait
  if ! prometheus alerts "$PRIVATE/alerts"; then
    info "Prometheus didn't say which alerts it has."
    return
  fi
  fire=$(jq -r '[.data.alerts[] | select(.state == "firing") | .labels.alertname] | unique[]' "$PRIVATE/alerts" | list)
  wait=$(jq -r '[.data.alerts[] | select(.state == "pending") | .labels.alertname] | unique[]' "$PRIVATE/alerts" | list)
  if [ -n "$fire" ]; then
    info "In Prometheus these fire: $fire. If the right one is among them, the message got lost later: on the way to Alertmanager, in its route, its times (group_wait), or on the way to $PAGER: kubectl -n monitoring logs deployment/alertmanager"
  elif [ -n "$wait" ]; then
    info "In Prometheus no alert fires yet. Pending, so waiting for their time (for): $wait."
  else
    info "In Prometheus, no alert fires at the moment, and none is pending. So it is about the rule."
  fi
}

export RANG=no OVER=no
NAMES=""
WHY_NOT=""
if [ "$CALM" != yes ]; then
  WHY_NOT="For that, two pods of the shop have to be ready, without chaos."
elif [ "$RUNS" != yes ]; then
  WHY_NOT="For that, Prometheus has to know an Alertmanager, and the pager has to run."
elif [ "$WATCHED" != yes ]; then
  WHY_NOT="For that, every pod of the shop has to be a target."
elif [ "${JUDGED:-no}" != yes ]; then
  WHY_NOT="For that, your rules have to be tried first."
elif [ -n "$ALWAYS" ]; then
  WHY_NOT="For that, no alert may fire when all is well."
fi
if [ -n "$WHY_NOT" ]; then
  later "real errors and a real outage. $WHY_NOT"
elif [ "$(passed)" -gt 200 ]; then
  check "real errors in one pod: the pager rings within 90 seconds" 'false'
  info "The steps before took too long ($(passed) seconds), so the check didn't make any errors. Repair the lines above first, or check again."
else
  # An alert that is still ringing makes no new page: from an experiment, or from an interrupted check.
  devlab_cap_quiet 30
  UNTIL=$(($(passed) + 30))
  while :; do
    if OLD=$(firing); then
      [ -n "$OLD" ] || break
    else
      OLD=unknown
    fi
    if [ "$(passed)" -ge "$UNTIL" ]; then break; fi
    sleep 2
  done
  if [ -n "$OLD" ]; then
    check "all is well, and no alert fires" 'false'
    if [ "$OLD" = unknown ]; then
      info "Prometheus didn't say which alerts fire. Check again in a moment."
    else
      info "These fire, although the shop is fine: $(list <<<"$OLD"). While an alert is ringing, new trouble makes no new page. If they are left from an experiment, wait a minute and check again."
    fi
    later "real errors and a real outage."
  else
    # And one that only Alertmanager still has: from an outage before the last tofu apply.
    FORGOTTEN=no
    devlab_cap_forgotten "$ALERT" 45 "$(jq -r '.data.alerts[] | select(.state == "firing") | .labels.alertname' "$PRIVATE/alerts" 2>/dev/null)" || FORGOTTEN=yes
    LATE=no
    if [ "$(passed)" -gt 230 ]; then LATE=yes; fi
    # The customers' unit ends after seven minutes; begin again, so that it lasts for this part.
    if ! devlab_cap_requests on; then CUSTOMERS=no; else CUSTOMERS=yes; fi
    SINCE=$(devlab_cap_now)
    if [ "$LATE" = no ] && [ "$CUSTOMERS" = yes ]; then
      devlab_cap_errors_on 50
      ERRORS=$?
    fi
    if [ "$LATE" = yes ]; then
      check "real errors in one pod: the pager rings within 90 seconds" 'false'
      info "The steps before took too long ($(passed) seconds), so the check didn't make any errors. Check again."
    elif [ "$CUSTOMERS" != yes ]; then
      check "real errors in one pod: the pager rings within 90 seconds" 'false'
      info "The check gets no products from https://$SITE/api/products, so it can't be a customer. Did lab 9.3's HTTPS break?"
    elif [ "$ERRORS" != 0 ]; then
      check "real errors in one pod: the pager rings within 90 seconds" 'false'
      info "The check couldn't make errors in a pod of the shop. That isn't your mistake: check again."
    else
      # exec: bash would keep a copy of the lock in this subshell, which outlives a killed check.
      NAMES=$(exec 9>&-; devlab_cap_page_wait "$SINCE" firing 90)
      PAGED=$?
      if [ "$PAGED" = 0 ]; then RANG=yes; fi
      check "real errors in one pod: the pager rings within 90 seconds" 'test "$RANG" = yes'
      if [ "$PAGED" = 2 ]; then
        info "The pager doesn't run any more, or its messages can't be read: sudo systemctl status pager"
      elif [ "$RANG" != yes ]; then
        still
        if [ "$FORGOTTEN" = yes ]; then
          info "Perhaps it isn't your mistake: Alertmanager may still have an old alert, from before this check, and then a new one makes no page. Check again in five minutes."
        fi
      fi
      ENDED=yes
      devlab_cap_errors_off || ENDED=no
      if [ "$RANG" = yes ] && [ "$ENDED" != yes ]; then
        check "the errors end: within 90 seconds the pager hears \"resolved\"" 'false'
        info "The check couldn't end the errors: the pod or the cluster didn't answer. A timer ends them. That isn't your mistake: check again in five minutes."
      elif [ "$RANG" = yes ]; then
        # All that rang has to be over, not only the first of several.
        UNTIL=$(($(passed) + 90))
        while :; do
          devlab_cap_pages "$SINCE" open >"$PRIVATE/open"
          PAGED=$?
          if [ "$PAGED" != 0 ] || [ "$(passed)" -ge "$UNTIL" ]; then break; fi
          sleep 1
        done
        if [ "$PAGED" = 1 ]; then OVER=yes; fi
        check "the errors end: within 90 seconds the pager hears \"resolved\"" 'test "$OVER" = yes'
        if [ "$PAGED" = 2 ]; then
          info "The pager doesn't run any more, or its messages can't be read: sudo systemctl status pager"
        elif [ "$OVER" != yes ]; then
          # Whose fault is it: the rule's, which still fires, or Alertmanager's, which doesn't tell?
          if ! STILL=$(firing); then
            info "Still ringing: $(list <"$PRIVATE/open"). And Prometheus didn't say whether the alert still fires there."
          else
            LATE=$(grep -xF -- "$STILL" "$PRIVATE/open")
            QUIET=$(grep -vxF -- "$STILL" "$PRIVATE/open")
            if [ -n "$LATE" ]; then info "Still ringing: $(list <<<"$LATE"). It still fires in Prometheus, although the check's last error is 90 seconds old. Does its rule look back too far? The time in the brackets is to be [30s], and keep_firing_for makes it longer too."; fi
            if [ -n "$QUIET" ]; then info "Still ringing: $(list <<<"$QUIET"). In Prometheus it is over. Alertmanager tells that only with send_resolved, and after group_interval."; fi
          fi
        fi
        # Perhaps more than the first one has rung.
        NAMES=$(devlab_cap_pages "$SINCE" firing)
      fi
    fi
  fi
fi
devlab_cap_requests off

# --- For real: no pod at all ---

# It begins only when the error alert is over: without pods the errors end too, and "resolved" would come by itself.
export GONE=no BACK=no
if [ -z "$WHY_NOT" ] && [ "$OVER" != yes ]; then
  later "whether the pager rings when the shop is gone. For that, the errors before have to ring and to end."
elif [ -z "$WHY_NOT" ] && [ "$(passed)" -gt 370 ]; then
  check "the shop has no pod any more: the pager rings within 90 seconds" 'false'
  info "The steps before took too long ($(passed) seconds), so the check has left the shop alone. Check again."
elif [ -z "$WHY_NOT" ]; then
  SINCE=$(devlab_cap_now)
  if ! devlab_cap_shop_away; then
    check "the shop has no pod any more: the pager rings within 90 seconds" 'false'
    info "The check couldn't take the pods of the shop away. That isn't your mistake: check again."
  else
    # An alert that has just rung for errors is no "the shop is gone", unless the made-up numbers say that it is.
    { names long_gone && names long_silent; } | sort -u >"$PRIVATE/gone-names"
    UNTIL=$(($(passed) + 90))
    while :; do
      RINGS=$(devlab_cap_pages "$SINCE" firing)
      PAGED=$?
      if [ "$PAGED" = 0 ] && grep -qvxFf <(grep -vxFf "$PRIVATE/gone-names" <<<"$NAMES") <<<"$RINGS"; then GONE=yes; fi
      if [ "$GONE" = yes ] || [ "$PAGED" = 2 ] || [ "$(passed)" -ge "$UNTIL" ]; then break; fi
      sleep 1
    done
    check "the shop has no pod any more: the pager rings within 90 seconds" 'test "$GONE" = yes'
    if [ "$PAGED" = 2 ]; then
      info "The pager doesn't run any more, or its messages can't be read: sudo systemctl status pager"
    elif [ "$GONE" != yes ]; then
      if [ -n "$RINGS" ]; then info "Only this rang, and it is about errors: $(list <<<"$RINGS")."; fi
      # With the made-up numbers: what does it do when there are no targets, and what when they don't answer?
      if [ -z "$(names long_gone)" ] && [ -z "$(names long_silent)" ]; then
        info "Tried with made-up numbers, no alert that calls $PAGER fires within three minutes when the shop is away."
      elif [ -z "$(names long_gone)" ]; then
        info "Your alert would ring for pods that don't answer, but not when there is none. Without a pod there is no target, and without a target no up that could be 0: nothing is not the same as zero. Which function of PromQL answers when there is nothing?"
      fi
      still
    fi
    if ! devlab_cap_shop_back; then
      check "the shop is back, and Prometheus watches its new pods" 'false'
      info "The cluster didn't answer when the check wanted to bring the pods back. A timer does it within three minutes. Then check again."
    else
      UNTIL=$(($(passed) + 60))
      if [ "$UNTIL" -gt 560 ]; then UNTIL=560; fi
      while :; do
        targets 2
        TARGETS=$?
        if [ "$TARGETS" = 0 ] || [ "$(passed)" -ge "$UNTIL" ]; then break; fi
        sleep 1
      done
      if [ "$TARGETS" = 0 ]; then BACK=yes; fi
      check "the shop is back, and Prometheus watches its new pods" 'test "$BACK" = yes'
      if [ "$TARGETS" = 2 ]; then
        info "Prometheus or the cluster gave no answer about the targets. Check again in a moment."
      elif [ "$BACK" != yes ] && [ "$(jq '[.[] | select(.ready)] | length' "$PRIVATE/pods")" -lt 2 ]; then
        info "After a minute, the shop still has fewer than two ready pods: kubectl -n shop get pods"
      elif [ "$BACK" != yes ]; then
        info "New pods without a target: $(list <<<"$UNWATCHED"). They have other names and addresses than the old ones. Prometheus has to look them up again and again."
      fi
    fi
  fi
fi

finish
