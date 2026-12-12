#!/usr/bin/env bash
# Lab 3.8 check (boss). Commands are single-quoted on purpose (they run later, in check()).
# Install: dpkg and apt-cache policy for where docker-ce came from; the apt sources (one-line
# .list or deb822 .sources) parsed for Docker's repository, and the keyring each one names is
# read with gpg for Docker's fingerprint. Stack: Compose labels and docker inspect (D31), then a
# persistence test: an order is created, the stack goes `down` (no -v) and `up` again, and the
# order must still be there. The EXIT trap brings the stack back up if the check stopped it.
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/docker.sh

P=/home/learner/shopstack
A=/var/lib/devlab/3.8-fresh-server
FPR=$DEVLAB_DOCKER_KEY_FPR
OLD_PASSWORD=$(cat "$A/old-password" 2>/dev/null || true)
VM_IP=$(devlab_vm_address || true)
HAVE_DOCKER=
if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
  HAVE_DOCKER=1
fi
STOPPED=
on_exit() {
  if [ -n "$STOPPED" ]; then
    (cd "$P" && docker compose up -d >/dev/null 2>&1) || true
  fi
  if [ -n "$HAVE_DOCKER" ]; then
    devlab_check_cleanup
  fi
  rm -rf "$DEVLAB_CHECK_TMP"
}
[ -n "$HAVE_DOCKER" ] && devlab_check_cleanup
trap on_exit EXIT
T=$(devlab_check_tmpdir)

# --- Where docker-ce came from: the installed version's lines in `apt-cache policy`.
FROM_DOCKER=
if [ "$(dpkg-query -W -f='${db:Status-Abbrev}' docker-ce 2>/dev/null)" = "ii " ] &&
  apt-cache policy docker-ce 2>/dev/null | awk '
    /^ \*\*\* / { mine = 1; next }
    /^     [^ ]/ { mine = 0 }
    mine && /download\.docker\.com/ { found = 1 }
    END { exit !found }'; then
  FROM_DOCKER=1
fi
OTHER_DOCKER=
[ "$(dpkg-query -W -f='${db:Status-Abbrev}' docker.io 2>/dev/null)" = "ii " ] && OTHER_DOCKER="Ubuntu's docker.io package"
if command -v snap >/dev/null 2>&1 && snap list docker >/dev/null 2>&1; then
  OTHER_DOCKER="the docker snap"
fi

# --- Docker's apt sources: one JSON line per entry {file, keyrings[], trusted}.
python3 -I - "$T" >"$T/sources.json" <<'PY'
import glob, json, os, re, sys
tmp = sys.argv[1]
entries, n = [], 0
files = ["/etc/apt/sources.list"] + sorted(glob.glob("/etc/apt/sources.list.d/*.list")) \
    + sorted(glob.glob("/etc/apt/sources.list.d/*.sources"))
def keyrings(value):
    """Paths in signed-by; an inline key block (deb822) is written to a file first."""
    global n
    value = value.strip()
    if "BEGIN PGP PUBLIC KEY BLOCK" in value:
        n += 1
        path = os.path.join(tmp, "inline-%d.asc" % n)
        lines = [("" if l.strip() == "." else l.strip()) for l in value.splitlines()]
        open(path, "w").write("\n".join(lines) + "\n")
        return [path]
    return [p for p in re.split(r"[,\s]+", value) if p.startswith("/")]
for f in files:
    try:
        text = open(f, encoding="utf-8", errors="replace").read()
    except OSError:
        continue
    if f.endswith(".sources"):
        for stanza in re.split(r"\n[ \t]*\n", text):
            fields, key = {}, None
            for line in stanza.splitlines():
                if line.startswith("#"):
                    continue
                if line[:1] in (" ", "\t") and key:
                    fields[key] += "\n" + line
                    continue
                m = re.match(r"([A-Za-z0-9-]+):[ \t]*(.*)", line)
                if m:
                    key = m.group(1).lower()
                    fields[key] = m.group(2)
            if "download.docker.com" in fields.get("uris", "") and fields.get("enabled", "yes").strip().lower() != "no":
                entries.append({"file": f, "keyrings": keyrings(fields.get("signed-by", "")),
                                "trusted": fields.get("trusted", "").strip().lower() == "yes"})
    else:
        for line in text.splitlines():
            line = line.split("#", 1)[0].strip()
            if not re.match(r"deb\s", line) or "download.docker.com" not in line:
                continue
            m = re.search(r"\[([^\]]*)\]", line)
            opts = dict(re.findall(r"([\w-]+)=(\S+)", m.group(1) if m else ""))
            entries.append({"file": f, "keyrings": keyrings(opts.get("signed-by", "").replace(",", " ")),
                            "trusted": opts.get("trusted", "").lower() == "yes"})
for e in entries:
    print(json.dumps(e))
PY
SOURCES=$(grep -c . "$T/sources.json" 2>/dev/null || true)
SIGNED=
TRUSTED_OFF=
if [ "${SOURCES:-0}" -gt 0 ]; then
  SIGNED=1
  install -d -m 700 "$T/gnupg"
  while read -r e; do
    ok=
    for k in $(jq -r '.keyrings[]' <<<"$e"); do
      # Primary keys only (an "fpr" right after a "pub"), and Docker's must be the only one: a
      # keyring with another key in it would let that key sign "Docker's" packages too.
      [ -f "$k" ] || continue
      prim=$(GNUPGHOME=$T/gnupg gpg --batch --show-keys --with-colons "$k" 2>/dev/null |
        awk -F: '$1 == "pub" { p = 1; next } p && $1 == "fpr" { print $10; p = 0 }')
      [ "$prim" = "$FPR" ] && ok=1
    done
    [ -n "$ok" ] || SIGNED=
    jq -e '.trusted' <<<"$e" >/dev/null && TRUSTED_OFF=1
  done <"$T/sources.json"
fi
DOCKER_ENABLED=
if systemctl is-enabled -q docker.service 2>/dev/null && systemctl is-enabled -q containerd.service 2>/dev/null &&
  systemctl is-active -q docker.service && systemctl is-active -q containerd.service; then
  DOCKER_ENABLED=1
fi
export FROM_DOCKER SOURCES SIGNED TRUSTED_OFF DOCKER_ENABLED

check "docker-ce is installed from Docker's repository (download.docker.com)" 'test -n "$FROM_DOCKER"'
if [ -n "$OTHER_DOCKER" ]; then
  info "Found $OTHER_DOCKER. The task is Docker Engine from Docker's own repository (docker-ce); remove the other one first."
fi
check "Docker's apt source names a keyring holding only Docker's key (signed-by= or Signed-By:, fingerprint $FPR)" \
  'test -n "$SIGNED"'
check "no Docker apt source switches off signature checks (trusted=yes / Trusted: yes)" \
  'test -z "$TRUSTED_OFF"'
check "docker and containerd are running and start at boot (enabled)" 'test -n "$DOCKER_ENABLED"'
if ! id -nG learner 2>/dev/null | tr ' ' '\n' | grep -qx docker; then
  info "learner is not in the docker group, so every docker command needs sudo. sudo usermod -aG docker learner, then open a new terminal."
fi

# --- The stack.
service_json() {
  local id
  [ -n "$HAVE_DOCKER" ] || { echo null; return; }
  id=$(docker ps -aq --filter label=com.docker.compose.project=shopstack \
    --filter "label=com.docker.compose.service=$1" | head -n 1)
  if [ -n "$id" ]; then docker container inspect "$id" | jq '.[0]'; else echo null; fi
}
PROXY=$(service_json proxy)
SHOP=$(service_json shop)
DB=$(service_json db)
CACHE=$(service_json cache)
ENV_MODE=$(stat -c %a "$P/.env" 2>/dev/null || true)
NEW_PASSWORD=$(sed -n 's/^[[:space:]]*\(DB_PASSWORD\|POSTGRES_PASSWORD\)[[:space:]]*=[[:space:]]*//p' "$P/.env" 2>/dev/null |
  head -n 1 | tr -d "\"'")
export P VM_IP PROXY SHOP DB CACHE OLD_PASSWORD NEW_PASSWORD ENV_MODE

check "the containers belong to the Compose project shopstack, started in $P" '
  for s in "$PROXY" "$SHOP" "$DB" "$CACHE"; do
    jq -e ".Config.Labels[\"com.docker.compose.project.working_dir\"] == \"$P\"" <<<"$s" || exit 1
  done'
check "the four services proxy, shop, db and cache are running" '
  for s in "$PROXY" "$SHOP" "$DB" "$CACHE"; do jq -e ".State.Running == true" <<<"$s" || exit 1; done'
check "db and shop are healthy" '
  for s in "$DB" "$SHOP"; do jq -e ".State.Health.Status == \"healthy\"" <<<"$s" || exit 1; done'
if [ -n "$VM_IP" ]; then
  check "http://$VM_IP/api/products (through proxy) lists the shop's products" \
    'curl -fs -m 10 "http://$VM_IP/api/products" | jq -e "length >= 5"'
else
  check "the shop answers on the VM's address, port 80 (devlab could not find the address)" 'false'
fi
check "only proxy publishes a port: 80, on every VM address" '
  jq -e "(.HostConfig.PortBindings[\"80/tcp\"] // []) as \$b | (\$b | length) > 0
    and all(\$b[]; .HostPort == \"80\") and any(\$b[]; .HostIp == \"\" or .HostIp == \"0.0.0.0\")
    and (.HostConfig.PortBindings | keys == [\"80/tcp\"])" <<<"$PROXY" || exit 1
  for s in "$SHOP" "$DB" "$CACHE"; do
    jq -e ". != null and ((.HostConfig.PortBindings // {}) | length == 0)" <<<"$s" || exit 1
  done'
if jq -e '(.HostConfig.PortBindings // {}) | length > 0' <<<"$CACHE" >/dev/null 2>&1; then
  info "cache publishes Redis to every address: Redis has no password by default, so anyone who reaches the VM can read and change it. The shop reaches it as cache:6379 inside the stack; remove its ports."
fi
check "every service restarts by itself (restart: unless-stopped, or always)" '
  for s in "$PROXY" "$SHOP" "$DB" "$CACHE"; do
    jq -e ".HostConfig.RestartPolicy.Name | . == \"unless-stopped\" or . == \"always\"" <<<"$s" || exit 1
  done'
# A named volume (an anonymous one has a 64-hex name and is lost when the container is recreated).
check "db keeps its data in a named volume at /var/lib/postgresql/data (where PostgreSQL writes it)" \
  'jq -e "any(.Mounts[]?; .Type == \"volume\" and .Destination == \"/var/lib/postgresql/data\" and (.Name | test(\"^[0-9a-f]{64}$\") | not))" <<<"$DB"'
check "the database password is not written in compose.yaml" '
  test -f "$P/compose.yaml" || exit 1
  # The new password is searched only if it is long enough not to match ordinary words ("shop").
  for p in "$OLD_PASSWORD" "$NEW_PASSWORD"; do
    if [ "${#p}" -ge 8 ] && grep -qF -- "$p" "$P/compose.yaml"; then exit 1; fi
  done
  ! grep -v "^[[:space:]]*#" "$P/compose.yaml" | grep -Eq "(POSTGRES_PASSWORD|DB_PASSWORD)[\"'"'"']?[[:space:]]*[:=][[:space:]]*[\"'"'"']?[^\$[:space:]\"'"'"']"'
check ".env in ~/shopstack holds the password and only its owner can read it (mode 600)" '
  test -n "$NEW_PASSWORD" && test -n "$ENV_MODE" && test $((8#$ENV_MODE & 8#077)) = 0'

# --- Persistence: an order must survive `docker compose down` and `up`.
KEPT=
ORDER=
if [ -n "$HAVE_DOCKER" ] && [ -n "$VM_IP" ] && curl -fs -m 10 -o /dev/null "http://$VM_IP/api/products"; then
  ORDER=$(curl -fs -m 10 -H 'Content-Type: application/json' -d '{"productId": 1, "quantity": 3}' \
    "http://$VM_IP/api/orders" | jq -r '.id // empty' 2>/dev/null || true)
fi
if [ -n "$ORDER" ]; then
  STOPPED=1
  if (cd "$P" && docker compose down >"$T/down.log" 2>&1 && docker compose up -d --wait --wait-timeout 240 >"$T/up.log" 2>&1); then
    STOPPED=
    for _ in $(seq 30); do
      if curl -fs -m 5 "http://$VM_IP/api/orders/$ORDER" | jq -e ".id == $ORDER" >/dev/null 2>&1; then
        KEPT=1
        break
      fi
      sleep 1
    done
  fi
fi
export KEPT
check "an order survives docker compose down and up (the data is on the volume)" 'test -n "$KEPT"'
finish
