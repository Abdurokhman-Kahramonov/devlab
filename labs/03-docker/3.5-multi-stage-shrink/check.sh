#!/usr/bin/env bash
# Lab 3.5 check. Commands are single-quoted on purpose (they run later, in check()).
# Size is the compressed size, `docker save | wc -c`, which is the CONTENT SIZE column of
# `docker image ls` under the containerd image store (D31, spike: within 0.1 %). Files in the
# image come from an export listing; "built from this source" from setup's random build ID.
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/docker.sh
devlab_check_trap

FAT=shop:fat
SLIM=shop:slim
MAVEN=maven:3.9-eclipse-temurin-21-noble
A=/var/lib/devlab/3.5-multi-stage-shrink
SIZES=/home/learner/answers/sizes.txt
BUILD_ID=$(cat "$A/build-id" 2>/dev/null || true)

# Compressed size in bytes, empty if the image is missing.
saved_bytes() {
  local n
  docker image inspect "$1" >/dev/null 2>&1 || return 0
  n=$(docker save "$1" 2>/dev/null | wc -c)
  [ "${n:-0}" -gt 0 ] && echo "$n"
}
FAT_B=$(saved_bytes "$FAT")
SLIM_B=$(saved_bytes "$SLIM")
mb() { awk -v b="$1" 'BEGIN { printf "%.0f", b / 1000000 }'; }

# What of the build is still in the slim image (empty: nothing, or no listing).
LEFT=
if [ -n "$SLIM_B" ] && LIST=$(devlab_image_files "$SLIM"); then
  grep -qE '(^|/)bin/javac$' <<<"$LIST" && LEFT="$LEFT javac (a JDK),"
  grep -qE '(^|/)usr/share/maven(/|$)|(^|/)bin/mvn$' <<<"$LIST" && LEFT="$LEFT Maven,"
  grep -qE '^(\./)?root/\.m2(/|$)' <<<"$LIST" && LEFT="$LEFT /root/.m2 (downloaded libraries),"
  grep -qE '(^|/)src/main/java(/|$)' <<<"$LIST" && LEFT="$LEFT the Java source,"
else
  LEFT=unknown
fi
LEFT=${LEFT%,}
export FAT SLIM MAVEN SIZES BUILD_ID FAT_B SLIM_B LEFT
export -f devlab_image_has_base

check "the images shop:fat and shop:slim exist" 'test -n "$FAT_B" && test -n "$SLIM_B"'
check "shop:fat is built from Dockerfile.fat (on the Maven image)" 'devlab_image_has_base "$FAT" "$MAVEN"'
check "shop:slim is at most half the size of shop:fat and at most 250 MB" '
  test -n "$FAT_B" && test -n "$SLIM_B" || exit 1
  test $((SLIM_B * 2)) -le "$FAT_B" && test "$SLIM_B" -le 250000000'
if [ -n "$FAT_B" ] && [ -n "$SLIM_B" ]; then
  info "Measured: shop:fat $(mb "$FAT_B") MB, shop:slim $(mb "$SLIM_B") MB (CONTENT SIZE in docker image ls)."
fi
check "shop:slim holds no build tools or source (no javac, Maven, /root/.m2, src/main/java)" \
  'test -z "$LEFT"'
if [ -n "$LEFT" ] && [ "$LEFT" != unknown ]; then
  info "Found in shop:slim:$LEFT. The last stage should start FROM the JRE image and COPY --from the build stage only the jar."
fi
check "shop:slim runs as a user other than root" '
  u=$(docker image inspect -f "{{.Config.User}}" "$SLIM" 2>/dev/null) || exit 1
  u=${u%%:*}
  test -n "$u" && test "$u" != root && test "$u" != 0'

# The check's own container from shop:slim (no published port, reached at its bridge address).
C=$(devlab_check_name 3.5)
CIP=
if [ -n "$SLIM_B" ] && devlab_check_container "$C" "$SLIM" 2>/dev/null; then
  CIP=$(devlab_container_ip "$C" || true)
  [ -n "$CIP" ] && devlab_wait_http "http://$CIP:8080/actuator/health" 90 || true
fi
export C CIP
check "a container from shop:slim is healthy within 90 s (/actuator/health is UP)" \
  'test -n "$CIP" && curl -fs -m 5 "http://$CIP:8080/actuator/health" | jq -e ".status == \"UP\""'
check "shop:slim is built from the source in ~/shop-src (it serves /build-id.txt)" \
  'test -n "$CIP" && test -n "$BUILD_ID" && test "$(curl -fs -m 5 "http://$CIP:8080/build-id.txt")" = "$BUILD_ID"'
if [ -n "$CIP" ] && curl -fs -m 5 -o /dev/null "http://$CIP:8080/actuator/health" &&
  ! curl -fs -m 5 -o /dev/null "http://$CIP:8080/build-id.txt"; then
  info "shop:slim has no /build-id.txt: is it built from the released jar instead of ~/shop-src? The build stage must run Maven on this source."
fi

# sizes.txt: fat=<MB> and slim=<MB>, each within 10 % of what the check measured. "432", "432MB",
# "432 MB" and "431.8" are all read as 432 MB.
size_ok() { # size_ok <key> <measured bytes>
  local v
  v=$(sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*\([0-9][0-9.]*\)[[:space:]]*\(MB\)\{0,1\}[[:space:]]*$/\1/p" \
    "$SIZES" 2>/dev/null | head -n 1)
  [ -n "$v" ] && [ -n "$2" ] || return 1
  awk -v v="$v" -v b="$2" 'BEGIN { m = b / 1000000; exit !(v >= m * 0.9 && v <= m * 1.1) }'
}
export -f size_ok
check "answers/sizes.txt in your home folder has fat=<MB> and slim=<MB> (within 10 %)" \
  'size_ok fat "$FAT_B" && size_ok slim "$SLIM_B"'
finish
