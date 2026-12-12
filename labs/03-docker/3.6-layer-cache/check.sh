#!/usr/bin/env bash
# Lab 3.6 check. Commands are single-quoted on purpose (they run later, in check()).
# The check builds a copy of ~/blog itself, twice, and reads BuildKit's plain output (D31): the
# second build after a change to one .py file must take `pip install` from the cache and still
# carry the change. The first build's "transferring context" line gives the context size (a new
# folder, so everything .dockerignore lets through is sent). Build cache is left (D31).
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/docker.sh
devlab_check_trap

IMG=blog:fast
SRC=/home/learner/blog
rand() { tr -dc 'a-z0-9' </dev/urandom | head -c "$1" || true; }

T=$(devlab_check_tmpdir || true)
TAG1=$(devlab_check_name 3.6):1
TAG2=${TAG1%:1}:2
MARK="# devlab check $(rand 12)"
B1=
B2=
PIP_STEP=
PIP_CACHED=
CHANGED=
CONTEXT_B=
# The first build may need PyPI (a Dockerfile changed since blog:fast): one retry for a download
# that fails now and then (spike (g)).
if [ -n "$T" ] && [ -f "$SRC/Dockerfile" ] && mkdir "$T/ctx" && cp -a "$SRC/." "$T/ctx/" 2>/dev/null; then
  for i in 1 2; do
    docker build --progress=plain -t "$TAG1" "$T/ctx" >"$T/build1.$i.log" 2>&1 && B1=1
    cp "$T/build1.$i.log" "$T/build1.log"
    [ -n "$B1" ] && break
  done
fi
if [ -n "$B1" ] && [ -f "$T/ctx/blog/views.py" ]; then
  printf '\n%s\n' "$MARK" >>"$T/ctx/blog/views.py"
  docker build --progress=plain -t "$TAG2" "$T/ctx" >"$T/build2.log" 2>&1 && B2=1
fi
if [ -n "$B2" ]; then
  # A step's header is "#9 [4/6] RUN pip install …" (or "[stage 4/6]"); a cache hit adds "#9 CACHED".
  # Every pip step must be a hit: a cached `pip install --upgrade pip` before the code COPY must
  # not hide a requirements install after it.
  PIP_STEP=$(sed -nE 's/^#([0-9]+) \[[^]]*\] RUN .*pip3? install.*/\1/p' "$T/build2.log" | sort -u)
  if [ -n "$PIP_STEP" ]; then
    PIP_CACHED=1
    for n in $PIP_STEP; do
      grep -qx "#$n CACHED" "$T/build2.log" || PIP_CACHED=
    done
  fi
  # The changed views.py, read from the second image.
  if LIST=$(devlab_image_files "$TAG2"); then
    path=$(grep -E '(^|/)blog/views\.py$' <<<"$LIST" | grep -v 'site-packages' | head -n 1)
    c=$(docker create --pull=never --label "$DEVLAB_CHECK_LABEL=1" "$TAG2" devlab-no-command 2>/dev/null) || c=
    if [ -n "$path" ] && [ -n "$c" ] && docker cp "$c:/${path#./}" - 2>/dev/null | tar -xO | grep -qxF "$MARK"; then
      CHANGED=1
    fi
    [ -n "$c" ] && docker rm -f -v "$c" >/dev/null 2>&1
  fi
fi
if [ -n "$B1" ]; then
  # "#5 transferring context: 2.10MB 0.4s done": the last such line of the first attempt (a retry
  # in the same folder sends only what changed), in bytes.
  CONTEXT_B=$(sed -nE 's/.*transferring context: ([0-9.]+)([kMG]?B).*/\1 \2/p' "$T/build1.1.log" | tail -n 1 |
    awk '{ f = ($2 == "kB") ? 1e3 : ($2 == "MB") ? 1e6 : ($2 == "GB") ? 1e9 : 1; printf "%.0f", $1 * f }')
fi
export IMG TAG2 B1 B2 PIP_STEP PIP_CACHED CHANGED CONTEXT_B
export -f devlab_image_lacks devlab_image_files

check "the image blog:fast exists" 'docker image inspect "$IMG" >/dev/null 2>&1'
check "a copy of ~/blog builds with your Dockerfile (twice, the second time after changing blog/views.py)" \
  'test -n "$B1" && test -n "$B2"'
if [ -n "$B1" ] && [ -z "$B2" ] && [ -f "$T/build2.log" ]; then
  info "The second build failed: $(grep -m 1 -E 'ERROR|error:' "$T/build2.log" | cut -c1-160)"
elif [ -z "$B1" ] && [ -f "$T/build1.log" ]; then
  info "The build failed: $(grep -m 1 -E 'ERROR|error:' "$T/build1.log" | cut -c1-160)"
fi
check "after a code change, every pip install step comes from the cache (requirements are copied and installed before the code)" \
  'test -n "$PIP_CACHED"'
if [ -n "$B2" ] && [ -z "$PIP_STEP" ]; then
  info "No RUN step with pip install found in the build output."
fi
check "the rebuilt image contains the changed code" 'test -n "$CHANGED"'
check "the build context is under 5 MB (.dockerignore keeps .venv, media-archive, .git and db.sqlite3 out)" \
  'test -n "$CONTEXT_B" && test "$CONTEXT_B" -lt 5000000'
if [ -n "$CONTEXT_B" ]; then
  info "Build context sent to Docker: $(awk -v b="$CONTEXT_B" 'BEGIN { if (b < 1000000) printf "%.1f kB", b / 1000; else printf "%.1f MB", b / 1000000 }')."
fi
check "the image holds no .venv, media-archive, .git or db.sqlite3" \
  'test -n "$B2" && devlab_image_lacks "$TAG2" "(^|/)(\.venv|media-archive|\.git)(/|$)|(^|/)db\.sqlite3$"'

C=$(devlab_check_name 3.6)
CIP=
if [ -n "$B2" ] && devlab_check_container "$C" -e "SECRET_KEY=check-$(rand 40)" "$TAG2" 2>/dev/null; then
  CIP=$(devlab_container_ip "$C" || true)
  [ -n "$CIP" ] && devlab_wait_http "http://$CIP:8000/health" 60 || true
fi
export CIP
check "a container from the rebuilt image answers /health within 60 s" \
  'test -n "$CIP" && test "$(curl -s -m 5 -o /dev/null -w "%{http_code}" "http://$CIP:8000/health")" = 200'
finish
