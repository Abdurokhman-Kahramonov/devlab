#!/usr/bin/env bash
# devlab helpers for the `sec` VM (Module 8, labs 8.3 and 8.4), installed at /opt/devlab/lib/sec.sh:
# OWASP Juice Shop (D59) as a container with no way out, behind the guard of D51, and the shop's
# source with every Maven dependency its build needs (D62). vms/sec-cloud-init.yaml runs
# devlab_sec_provision once; everything is part of `clean`, installed but stopped, and pinned by digest
# or SHA-256, except Ubuntu's packages (signed by Ubuntu) and Maven's (Maven Central's own checksums). Lab setups call devlab_sec_reset and then start what the lab needs. Every step returns
# on failure by itself, so the helpers are safe in `if` / `||`.

# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/docker.sh"
# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/guard.sh"
# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/apps.sh"
# For 8.4, which runs the shop it builds here with PostgreSQL: devlab_pg_* and devlab_wait_shop,
# devlab_port_8080_is_service.
# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/postgres.sh"
# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/shop.sh"

# OWASP Juice Shop v20.5.0 (MIT licence), the multi-arch index (linux/amd64 and linux/arm64). Read on
# 2026-12-17 from Docker Hub's registry: the header Docker-Content-Digest of
# registry-1.docker.io/v2/bkimminich/juice-shop/manifests/v20.5.0 (the same as hub.docker.com's tag
# list). Bump by PR (D67): read the new digest from Docker Hub, never from the mirror below, and
# compare it with the image named in Juice Shop's GitHub release where it names one.
DEVLAB_JUICE_IMAGE=bkimminich/juice-shop:v20.5.0
DEVLAB_JUICE_DIGEST=sha256:c9fee339f833aafdcd7da115c9b99409f2766de5e2882f0267838efafbfedd09
# Where it comes from, in order (D67): Docker Hub, then Google's public mirror of Docker Hub (the project
# publishes no copy of its own elsewhere). Pulled by digest, so the content is the same from either.
# Seen in the spike: Docker Hub's blobs at 17 KB/s for an hour while mirror.gcr.io ran at 3 MB/s.
DEVLAB_JUICE_REPOS=(docker.io/bkimminich/juice-shop mirror.gcr.io/bkimminich/juice-shop)

# Juice Shop's own Docker network (also the name of its bridge on the VM): `internal`, so it has no
# route out and can't publish ports; the guard reaches the container at its fixed address.
DEVLAB_JUICE_NET=devlab-juice
DEVLAB_JUICE_SUBNET=10.250.250.0/24
DEVLAB_JUICE_GATEWAY=10.250.250.1
DEVLAB_JUICE_IP=10.250.250.2
# Inside the VM; the browser uses the VM's address, port 3000 (the guard).
DEVLAB_JUICE_URL=http://sec:3000
export DEVLAB_JUICE_URL
# This setup's CTF key (and Juice Shop's settings). The file is root's only, but the key is also in
# the container's settings, which `docker inspect` shows to the docker group (learner) and to sudo:
# accepted (the plan's risk 1), a learner who reads it only spoils their own exercise.
DEVLAB_JUICE_ENV=/etc/devlab/juice-shop.env
# Default settings, and the flag of a solved challenge in its message (CTF mode, D59).
DEVLAB_JUICE_CONFIG='{"ctf":{"showFlagsInNotifications":true}}'
# The image is distroless: no shell, only Node.js.
DEVLAB_JUICE_NODE=/nodejs/bin/node

# The shop's source of this module (D62): pom.xml and src/main of apps-v0.6.0, and a copy of the
# Maven repository its build needs, so 8.4 builds without the internet.
DEVLAB_SEC_SHOP_VERSION=apps-v0.6.0
DEVLAB_SEC_SHOP_SRC_SHA256=7c834597696819a66550a4a852bfc814b9d38994e0734e17472c9674fbd9f330
DEVLAB_SEC_M2=/var/cache/devlab/sec-m2
DEVLAB_SEC_MAVEN_LOG=/var/log/devlab-sec-maven.log
# Maven waits 30 minutes for a server that stopped answering, longer than devlab waits for the whole
# VM (seen once: one dead connection to Maven Central). After this many milliseconds it is an error,
# and the build is tried again.
DEVLAB_SEC_MAVEN_TIMEOUT=60000
# `yes` (capstone.sh, D73): the downloading build also runs a small test, so the cache has what Maven
# needs to run tests (JUnit's provider); the source of 8.4 has none.
DEVLAB_SEC_MAVEN_TESTS=no

# ---------------------------------------------------------------------------------------------
# Juice Shop

# devlab_juice_network: Juice Shop's internal network, made again if it is missing or not as here
# (not internal, another subnet or gateway, or a bridge with another name, which the firewall rules
# would not match).
devlab_juice_network() {
  devlab_juice_network_ok && return 0
  docker rm -f juice-shop >/dev/null 2>&1 || true
  docker network rm "$DEVLAB_JUICE_NET" >/dev/null 2>&1 || true
  docker network create --driver bridge --internal --subnet "$DEVLAB_JUICE_SUBNET" \
    --gateway "$DEVLAB_JUICE_GATEWAY" -o "com.docker.network.bridge.name=$DEVLAB_JUICE_NET" \
    "$DEVLAB_JUICE_NET" >/dev/null
}

# devlab_juice_network_ok: true if Juice Shop's network is as here.
devlab_juice_network_ok() {
  local have
  local format='{{.Internal}} {{range .IPAM.Config}}{{.Subnet}} {{.Gateway}}{{end}}'
  format+=' {{index .Options "com.docker.network.bridge.name"}}'
  have=$(docker network inspect -f "$format" "$DEVLAB_JUICE_NET" 2>/dev/null)
  [ "$have" = "true $DEVLAB_JUICE_SUBNET $DEVLAB_JUICE_GATEWAY $DEVLAB_JUICE_NET" ]
}

# devlab_juice_tables: the firewall tools whose rules count: iptables, and ip6tables where it is
# installed and IPv6 is on. The same test as in the firewall script below.
devlab_juice_tables() {
  echo iptables
  if command -v ip6tables >/dev/null 2>&1 && [ -e /proc/net/if_inet6 ] &&
    ip6tables -w -S INPUT >/dev/null 2>&1; then
    echo ip6tables
  fi
}

# devlab_juice_units: the firewall rules and the service juice-shop, behind the guard on port 3000.
# The internal network has no route out of the VM; the rules add two more walls: the container may
# answer the guard, but can't start a connection to the VM itself (INPUT), and nothing from it is
# passed on (DOCKER-USER, which Docker reads before its own rules and never empties). Set at every
# boot, before Docker starts, and again at every reset.
devlab_juice_units() {
  local prefix=${DEVLAB_JUICE_SUBNET%0/24}
  {
    printf '#!/bin/sh\nNET=%s\n' "$DEVLAB_JUICE_NET"
    # A rule about Juice Shop: one that names its bridge, or an address of its subnet.
    printf "ABOUT='-[io] %s( |\$)|-[sd] %s'\n" "$DEVLAB_JUICE_NET" "${prefix//./[.]}"
    cat <<'SH'
# devlab (D59): Juice Shop's container answers, but starts no connection to this VM (INPUT) or beyond
# it (DOCKER-USER). Every rule about Juice Shop in INPUT, FORWARD and DOCKER-USER is taken out (Docker
# keeps its own in DOCKER-FORWARD and DOCKER-INTERNAL), then devlab's drops go in first, and Docker's
# jump to DOCKER-USER first in FORWARD, so nothing somebody added comes before them. Safe to run again.
set -e
input="-i $NET -m conntrack ! --ctstate RELATED,ESTABLISHED -j DROP"
forward="-i $NET -j DROP"
for t in iptables ip6tables; do
  if [ "$t" = ip6tables ] && ! { command -v ip6tables >/dev/null 2>&1 &&
    [ -e /proc/net/if_inet6 ] && ip6tables -w -S INPUT >/dev/null 2>&1; }; then
    echo "devlab: no IPv6 rules: no ip6tables or IPv6 is off (the container has no IPv6 either)" >&2
    continue
  fi
  $t -w -N DOCKER-USER 2>/dev/null || true
  # eval: -S prints a rule with its quotes (a comment with spaces); it comes from the kernel's
  # tables, which only root can change. A rule it can't take back ends the script (set -e reaches
  # the loop's subshell), the unit fails and Juice Shop doesn't start.
  for chain in INPUT FORWARD DOCKER-USER; do
    $t -w -S "$chain" | grep -E -- "$ABOUT" | while read -r rule; do
      eval "$t -w -D ${rule#-A }"
    done
  done
  while $t -w -D FORWARD -j DOCKER-USER 2>/dev/null; do :; done
  $t -w -I FORWARD 1 -j DOCKER-USER
  $t -w -I INPUT 1 $input
  $t -w -I DOCKER-USER 1 $forward
done
SH
  } >/usr/local/sbin/devlab-juice-firewall || return 1
  chmod 755 /usr/local/sbin/devlab-juice-firewall || return 1
  cat >/etc/systemd/system/devlab-juice-firewall.service <<'UNIT' || return 1
[Unit]
Description=devlab: Juice Shop's container starts no connection to this VM or beyond
Before=docker.service juice-shop.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/sbin/devlab-juice-firewall

[Install]
WantedBy=multi-user.target
UNIT
  # --pull=never and the image by its digest: Start and Reset never download, and a tag that somebody
  # moved can't change what runs. The limits keep a runaway attack (or Juice Shop itself) from taking
  # the VM's memory and CPUs. Every start (also at boot, and systemd's restarts) first checks the
  # network and that devlab's rules come first.
  cat >/etc/systemd/system/juice-shop.service <<UNIT || return 1
[Unit]
Description=OWASP Juice Shop: a web shop full of security holes, for practice
Requires=docker.service devlab-juice-firewall.service
After=docker.service devlab-juice-firewall.service

[Service]
ExecStartPre=-/usr/bin/docker rm -f juice-shop
ExecStartPre=/bin/bash -c 'source /opt/devlab/lib/sec.sh && devlab_juice_network && devlab_juice_rules'
ExecStart=/usr/bin/docker run --rm --name juice-shop --pull=never \
  --network $DEVLAB_JUICE_NET --ip $DEVLAB_JUICE_IP --env-file $DEVLAB_JUICE_ENV \
  --cap-drop ALL --security-opt no-new-privileges --memory 768m --cpus 1.5 --pids-limit 256 \
  $DEVLAB_JUICE_DIGEST
ExecStop=/usr/bin/docker stop -t 10 juice-shop
Restart=always
RestartSec=2

[Install]
WantedBy=multi-user.target
UNIT
  systemctl daemon-reload || return 1
  systemctl enable --quiet devlab-juice-firewall.service || return 1
  systemctl restart devlab-juice-firewall.service || return 1
  # No requests from other websites either (D59): Juice Shop is open to attacks on purpose.
  devlab_guard juice-shop 3000 3000 "$DEVLAB_JUICE_IP" "$DEVLAB_GUARD_SAME_ORIGIN"
}

# devlab_juice_rules: true if devlab's rules come first, for IPv4 and, where it is on, IPv6: the
# first rule of INPUT and of DOCKER-USER is devlab's drop, and the first of FORWARD is the jump to
# DOCKER-USER. So no rule somebody put in front lets the container through, also one that doesn't
# name the bridge (`-I INPUT 1 -j ACCEPT`). Needs no container. Says what is wrong.
devlab_juice_rules() {
  local t want got
  for t in $(devlab_juice_tables); do
    for want in "-A INPUT -i $DEVLAB_JUICE_NET -m conntrack ! --ctstate RELATED,ESTABLISHED -j DROP" \
      "-A DOCKER-USER -i $DEVLAB_JUICE_NET -j DROP" "-A FORWARD -j DOCKER-USER"; do
      got=$("$t" -w -S "$(cut -d' ' -f2 <<<"$want")" 2>/dev/null | sed -n 2p)
      if [ "$got" != "$want" ]; then
        echo "devlab: $t: the first rule is '${got:-none}', not devlab's '$want'" >&2
        return 1
      fi
    done
  done
}

# devlab_juice_walls: devlab_juice_rules, and Juice Shop runs on its internal network behind the
# bridge that the rules name, at its fixed address. Says what is wrong.
devlab_juice_walls() {
  devlab_juice_rules || return 1
  if ! devlab_juice_network_ok || [ ! -d "/sys/class/net/$DEVLAB_JUICE_NET/bridge" ] ||
    [ "$(devlab_container_ip juice-shop "$DEVLAB_JUICE_NET")" != "$DEVLAB_JUICE_IP" ]; then
    echo "devlab: Juice Shop doesn't run on its own network ($DEVLAB_JUICE_NET, $DEVLAB_JUICE_IP)" >&2
    return 1
  fi
}

# devlab_juice_start [key]: Juice Shop with this CTF key (default: a new random one, 32 hex digits),
# also at boot. Checks devlab's rules before it starts, and when it answers through the guard, the
# rules and its network again (if not, it is stopped again). Its progress starts empty at every start.
devlab_juice_start() {
  local key=${1:-}
  if [ -z "$key" ]; then
    key=$(openssl rand -hex 16) || return 1
  fi
  [[ $key =~ ^[0-9a-f]{32}$ ]] || return 1
  install -d -m 755 /etc/devlab || return 1
  (umask 077 && printf 'CTF_KEY=%s\nNODE_CONFIG=%s\n' "$key" "$DEVLAB_JUICE_CONFIG" \
    >"$DEVLAB_JUICE_ENV") || return 1
  [ -f /etc/systemd/system/juice-shop.service ] || devlab_juice_units || return 1
  devlab_juice_rules || return 1
  systemctl enable --quiet juice-shop || return 1
  systemctl reset-failed juice-shop "devlab-guard@juice-shop" >/dev/null 2>&1 || true
  systemctl restart juice-shop || return 1
  if ! devlab_juice_wait 180; then
    echo "devlab: Juice Shop doesn't answer:" >&2
    journalctl -u juice-shop -u devlab-guard@juice-shop -n 20 --no-pager >&2
    return 1
  fi
  devlab_guard_test "$DEVLAB_JUICE_URL/" || return 1
  if ! devlab_juice_walls; then
    devlab_juice_stop
    return 1
  fi
}

# devlab_juice_wait [seconds]: until Juice Shop answers through the guard (default 120 s).
devlab_juice_wait() {
  local deadline=$((SECONDS + ${1:-120}))
  until curl -fs -m 5 -o /dev/null "$DEVLAB_JUICE_URL/rest/admin/application-version"; do
    [ "$SECONDS" -lt "$deadline" ] || return 1
    sleep 1
  done
}

# devlab_juice_stop: stopped, also at boot; its key is kept until devlab_sec_reset.
devlab_juice_stop() {
  systemctl disable --now juice-shop >/dev/null 2>&1 || true
  systemctl reset-failed juice-shop "devlab-guard@juice-shop" >/dev/null 2>&1 || true
  docker rm -f juice-shop >/dev/null 2>&1 || true
}

# devlab_juice_key: this setup's CTF key.
devlab_juice_key() {
  local key
  key=$(sed -n 's/^CTF_KEY=//p' "$DEVLAB_JUICE_ENV" 2>/dev/null)
  [ -n "$key" ] || return 1
  printf '%s\n' "$key"
}

# devlab_juice_flag <challenge name> [key]: the flag Juice Shop shows for that challenge, as Juice Shop
# makes it: HMAC-SHA1 of the challenge's name (as in GET /api/Challenges) with the CTF key, in hex.
devlab_juice_flag() {
  local key=${2:-} flag
  [ -n "$key" ] || key=$(devlab_juice_key) || return 1
  flag=$(printf '%s' "$1" | openssl dgst -sha1 -hmac "$key" -r | cut -d' ' -f1) || return 1
  [ ${#flag} = 40 ] || return 1
  printf '%s\n' "$flag"
}

# devlab_juice_probe <host:port...>: from inside Juice Shop's container, tries a TCP connection to
# each one (3 s) and a name lookup of example.com; prints one line per try: "<target> open|refused|
# unreachable|timeout|<error>". Fails if the container doesn't run or doesn't answer within 60 s.
devlab_juice_probe() {
  # shellcheck disable=SC2016 # Node.js code
  timeout 60 docker exec juice-shop "$DEVLAB_JUICE_NODE" -e '
const net = require("net"), dns = require("dns");
const tries = process.argv.slice(1).map(t => new Promise(done => {
  const i = t.lastIndexOf(":");
  const s = net.connect({ host: t.slice(0, i), port: +t.slice(i + 1), timeout: 3000 });
  const end = r => { s.destroy(); done(`${t} ${r}`); };
  s.on("connect", () => end("open"));
  s.on("timeout", () => end("timeout"));
  s.on("error", e => end({ ECONNREFUSED: "refused", ENETUNREACH: "unreachable",
    EHOSTUNREACH: "unreachable" }[e.code] || e.code));
}));
tries.push(new Promise(done => dns.lookup("example.com",
  (e, a) => done(`dns:example.com ${e ? e.code : a}`))));
Promise.all(tries).then(r => console.log(r.join("\n")));
' "$@"
}

# devlab_juice_no_way_out [host:port...]: whether Juice Shop's container reaches nothing: not the
# internet, not the computer (the VM's gateway), not the VM, not the given targets (other lab VMs,
# by IPv4 address: a name would never resolve inside, and so pass for nothing), and resolves no
# names. Every try must end without an answer; "refused" would mean it got there. Prints the tries.
# Returns 0: no way out; 1: it reaches something; 2: it couldn't be tested (a target it can't read,
# no default route or address, no container).
# shellcheck disable=SC2120 # checks pass other lab VMs
devlab_juice_no_way_out() {
  local gw vm out t
  local -a targets
  for t in "$@"; do
    if ! [[ $t =~ ^[0-9]{1,3}([.][0-9]{1,3}){3}:[0-9]{1,5}$ ]]; then
      echo "devlab: can't test '$t': give <IPv4 address>:<port>" >&2
      return 2
    fi
  done
  gw=$(ip -4 route show default | awk '{ print $3; exit }')
  vm=$(devlab_vm_address)
  if [ -z "$gw" ] || [ -z "$vm" ]; then
    echo "devlab: the VM has no default route or no address; Juice Shop's way out can't be tested" >&2
    return 2
  fi
  targets=(1.1.1.1:443 8.8.8.8:53 "$gw:22" "$vm:22" "$DEVLAB_JUICE_GATEWAY:22" "$vm:3000" "$@")
  # One line per target and one for the name lookup.
  if ! out=$(devlab_juice_probe "${targets[@]}") ||
    [ "$(grep -c . <<<"$out")" -ne $((${#targets[@]} + 1)) ]; then
    echo "devlab: could not test from inside Juice Shop's container (does it run?)" >&2
    return 2
  fi
  printf '%s\n' "$out"
  if grep -Evq ' (unreachable|timeout|ENOTFOUND|EAI_AGAIN)$' <<<"$out"; then
    return 1
  fi
}

# ---------------------------------------------------------------------------------------------
# The shop's source and its offline build (8.4, D62)

# devlab_sec_shop_src <dir>: the shop's source of apps-v0.6.0 (pom.xml, src/main) in <dir>, created if
# missing. The tarball stays in /var/cache/devlab (part of `clean`).
devlab_sec_shop_src() {
  devlab_apps_extract shop-src.tar.gz "$DEVLAB_SEC_SHOP_SRC_SHA256" "$1" "$DEVLAB_SEC_SHOP_VERSION"
}

# devlab_sec_maven_cache: once, from cloud-init: a build of the shop's source downloads every plugin
# and library into DEVLAB_SEC_M2 (Maven Central); a second build without the internet (-o) proves it
# has everything. `clean install`: people also type `mvn clean …`, `mvn verify` (which runs the
# format check, Spotless) and `mvn install`, and each needs plugins that `package` doesn't. The shop's
# own jar that `install` puts into the repository is taken out again. Maven's output goes to
# DEVLAB_SEC_MAVEN_LOG; its end is shown when a build fails. -C: a file that doesn't match Maven
# Central's checksum is an error, not a warning.
devlab_sec_maven_cache() {
  local dir attempt rc=1
  dir=$(mktemp -d) || return 1
  : >"$DEVLAB_SEC_MAVEN_LOG" || return 1
  if devlab_sec_shop_src "$dir" &&
    { [ "$DEVLAB_SEC_MAVEN_TESTS" != yes ] || devlab_sec_maven_test "$dir"; }; then
    for attempt in 1 2 3; do
      echo "== devlab: attempt $attempt of 3: mvn clean install" >>"$DEVLAB_SEC_MAVEN_LOG"
      if (cd "$dir" && mvn -B -ntp -C -Dmaven.wagon.rto="$DEVLAB_SEC_MAVEN_TIMEOUT" \
        -Dmaven.repo.local="$DEVLAB_SEC_M2" clean install \
        >>"$DEVLAB_SEC_MAVEN_LOG" 2>&1); then
        rc=0
        break
      fi
      echo "devlab: the shop's Maven build failed (attempt $attempt of 3)." \
        "The end of $DEVLAB_SEC_MAVEN_LOG:" >&2
      tail -n 30 "$DEVLAB_SEC_MAVEN_LOG" >&2
      if [ "$attempt" -lt 3 ]; then
        sleep $((attempt * 20))
      fi
    done
    if [ "$rc" = 0 ]; then
      echo "== devlab: offline: mvn -o clean install" >>"$DEVLAB_SEC_MAVEN_LOG"
      if ! (cd "$dir" && mvn -B -ntp -o -Dmaven.repo.local="$DEVLAB_SEC_M2" clean install \
        >>"$DEVLAB_SEC_MAVEN_LOG" 2>&1) || [ ! -f "$dir/target/shop.jar" ]; then
        echo "devlab: the shop doesn't build offline from the downloaded files." \
          "The end of $DEVLAB_SEC_MAVEN_LOG:" >&2
        tail -n 30 "$DEVLAB_SEC_MAVEN_LOG" >&2
        rc=1
      fi
    fi
  fi
  rm -rf "${dir:?}" "${DEVLAB_SEC_M2:?}/dev/devlab"
  [ "$rc" = 0 ] || return 1
  chmod -R a+rX "$DEVLAB_SEC_M2" && echo "devlab: the shop's Maven dependencies are ready"
}

# devlab_sec_maven_test <dir>: a test in the shop's source that starts the whole shop (with H2) once.
devlab_sec_maven_test() {
  local dir=$1/src/test/java/dev/devlab/shop
  install -d "$dir" && cat >"$dir/StartsTest.java" <<'JAVA'
package dev.devlab.shop;

import org.junit.jupiter.api.Test;
import org.springframework.boot.test.context.SpringBootTest;

@SpringBootTest
class StartsTest {
  @Test
  void starts() {}
}
JAVA
}

# devlab_sec_maven_repo <user>: a fresh copy of the cached Maven repository in ~<user>/.m2, and a
# settings.xml that keeps Maven offline, so a build there never waits for the internet.
devlab_sec_maven_repo() {
  local user=$1 home
  home=$(getent passwd "$user" | cut -d: -f6) && [ -d "$home" ] || return 1
  rm -rf "${home:?}/.m2"
  install -d -o "$user" -g "$user" -m 755 "$home/.m2" || return 1
  cp -a "$DEVLAB_SEC_M2" "$home/.m2/repository" || return 1
  cat >"$home/.m2/settings.xml" <<'XML' || return 1
<settings>
  <!-- devlab: everything the shop's build needs is already in ~/.m2/repository. -->
  <offline>true</offline>
</settings>
XML
  chown -R "$user:$user" "$home/.m2"
}

# devlab_sec_build <dir> <user>: the shop built from <dir> as <user>, offline; the jar is
# <dir>/target/shop.jar.
devlab_sec_build() {
  local dir=$1 user=$2 home
  home=$(getent passwd "$user" | cut -d: -f6) || return 1
  # shellcheck disable=SC2016 # $1 of the inner bash
  (cd / && runuser -u "$user" -- env HOME="$home" \
    bash -c 'cd "$1" && mvn -B -ntp -o -q -DskipTests package' _ "$dir") &&
    [ -f "$dir/target/shop.jar" ]
}

# ---------------------------------------------------------------------------------------------
# Provision, reset

# devlab_sec_provision: everything, once, from cloud-init. Only Docker keeps running in `clean`.
devlab_sec_provision() {
  local rc=0
  grep -qE '[[:space:]]sec$' /etc/hosts || echo '127.0.0.1 sec' >>/etc/hosts
  devlab_apt_keep_debs || return 1
  devlab_apt_install nginx postgresql openjdk-21-jdk-headless maven openssl || return 1
  devlab_docker_install || return 1
  devlab_docker_pull "$DEVLAB_JUICE_IMAGE" "$DEVLAB_JUICE_DIGEST" "${DEVLAB_JUICE_REPOS[@]}" || return 1
  devlab_sec_maven_cache || return 1
  devlab_sec_reset || return 1
  # Once from start to end: Juice Shop starts, answers only through the guard and has no way out.
  devlab_juice_start || return 1
  # shellcheck disable=SC2119 # no other lab VMs here
  devlab_juice_no_way_out >&2 || rc=$?
  case "$rc" in
  0) ;;
  1)
    echo "devlab: Juice Shop's container reaches something outside; refusing to go on" >&2
    return 1
    ;;
  *)
    echo "devlab: Juice Shop's way out could not be tested; refusing to go on" >&2
    return 1
    ;;
  esac
  devlab_sec_reset
}

# devlab_sec_reset: for setup scripts: Juice Shop stopped with no key, its network and firewall as
# here (rules that others added about its bridge removed), no other container, volume, network or
# image (only the pinned Juice Shop), nginx and PostgreSQL stopped, no shop, the learner's folders
# empty and a fresh copy of the Maven repository. PostgreSQL's data is left alone: 8.4's setup makes
# its own database and user. Puts back what the learner may have changed, so setup works on a used VM
# too.
devlab_sec_reset() {
  local name
  devlab_juice_stop
  # One by one: a unit that doesn't exist (shop, before 8.4) makes one call fail for all of them.
  for name in shop nginx postgresql; do
    systemctl disable --now "$name" >/dev/null 2>&1 || true
  done
  for name in shop juice-shop devlab-juice-firewall nginx postgresql docker containerd; do
    # Also a masked unit, a full copy of a package's unit, and drop-ins.
    rm -rf "/etc/systemd/system/${name:?}.service.d"
    if [ -L "/etc/systemd/system/$name.service" ]; then
      rm -f "/etc/systemd/system/$name.service"
    fi
  done
  rm -f /etc/systemd/system/shop.service
  systemctl daemon-reload || return 1
  systemctl enable --now --quiet containerd docker || return 1
  # Juice Shop must be pulled before devlab_docker_reset, which would fetch a missing image from the
  # Docker Official Images' registries (wrong for it). No download when the image is still there.
  devlab_docker_pull "$DEVLAB_JUICE_IMAGE" "$DEVLAB_JUICE_DIGEST" "${DEVLAB_JUICE_REPOS[@]}" || return 1
  # Module 3's reset with Juice Shop as the only pinned image (bash: the local list is the one that
  # devlab_docker_reset reads): every container, volume, network and other image name goes, then it
  # checks that exactly the pinned image is left.
  # shellcheck disable=SC2034 # read by devlab_docker_images
  local -a DEVLAB_DOCKER_IMAGES=("$DEVLAB_JUICE_IMAGE $DEVLAB_JUICE_DIGEST")
  devlab_docker_reset || return 1
  devlab_juice_network || return 1
  rm -f "$DEVLAB_JUICE_ENV"
  devlab_juice_units || return 1
  find /etc/nginx/sites-enabled /etc/nginx/conf.d -mindepth 1 -delete 2>/dev/null || true
  rm -rf /opt/shop /etc/shop
  rm -rf /home/learner/answers /home/learner/shop-src
  install -d -o learner -g learner -m 755 /home/learner/answers || return 1
  devlab_sec_maven_repo learner
}
