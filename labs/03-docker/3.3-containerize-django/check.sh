#!/usr/bin/env bash
# Lab 3.3 check. Commands are single-quoted on purpose (they run later, in check()).
# The image is tested with containers of the check's own (D31): a fresh volume and a random
# SECRET_KEY, then a second container on the same volume for persistence.
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/docker.sh
devlab_check_trap

IMG=blog:1.0
BASE=python:3.13-slim
VM_IP=$(devlab_vm_address || true)
SECRET=$(sed -n 's/^SECRET_KEY=//p' /home/learner/blog/.env 2>/dev/null | head -n 1)
HAVE_IMG=
docker image inspect "$IMG" >/dev/null 2>&1 && HAVE_IMG=1
export IMG BASE VM_IP SECRET HAVE_IMG
export -f devlab_image_has_base devlab_image_lacks devlab_image_files

check "the image blog:1.0 exists" 'test -n "$HAVE_IMG"'
check "blog:1.0 is built FROM $BASE" 'devlab_image_has_base "$IMG" "$BASE"'
check "blog:1.0 runs as a user other than root" '
  u=$(docker image inspect -f "{{.Config.User}}" "$IMG" 2>/dev/null) || exit 1
  u=${u%%:*}
  test -n "$u" && test "$u" != root && test "$u" != 0'
# The secret must come from the environment at run time, never from the image: not in its ENV and
# not in any build step (docker history shows ENV, ARG and RUN lines).
check "no SECRET_KEY is baked into the image (ENV, build steps)" '
  test -n "$HAVE_IMG" || exit 1
  ! docker image inspect -f "{{json .Config.Env}}" "$IMG" | grep -q "SECRET_KEY" || exit 1
  hist=$(docker history --no-trunc --format "{{.CreatedBy}}" "$IMG") || exit 1
  ! grep -q "SECRET_KEY" <<<"$hist" && { test -z "$SECRET" || ! grep -qF "$SECRET" <<<"$hist"; }'
check "the image contains no .env file" 'devlab_image_lacks "$IMG" "(^|/)\.env$"'
check "the image contains no db.sqlite3 (data belongs on a volume)" \
  'devlab_image_lacks "$IMG" "(^|/)db\.sqlite3$"'

# The check's own container: fresh volume at /data, a random SECRET_KEY, nothing else.
rand() { tr -dc 'a-z0-9' </dev/urandom | head -c "$1" || true; }
C=$(devlab_check_name 3.3)
VOL=
CIP=
if [ -n "$HAVE_IMG" ]; then
  VOL=$(devlab_check_volume)
  if devlab_check_container "$C" -v "$VOL:/data" -e "SECRET_KEY=check-$(rand 40)" "$IMG" 2>/dev/null; then
    CIP=$(devlab_container_ip "$C" || true)
    [ -n "$CIP" ] && devlab_wait_http "http://$CIP:8000/health" 60 || true
  fi
fi
export C CIP
check "a fresh container on a new, empty volume is healthy within 60 s (migrations ran at start)" \
  'test -n "$CIP" && test "$(curl -s -m 5 -o /dev/null -w "%{http_code}" "http://$CIP:8000/health")" = 200'
# PID 1 must be gunicorn itself: not `manage.py runserver` (a development server) and not a shell
# that started gunicorn without `exec` (it wouldn't pass docker stop's signal on).
check "gunicorn is the container's main process (PID 1), not runserver or a shell" '
  pid=$(docker inspect -f "{{.State.Pid}}" "$C" 2>/dev/null) && test "$pid" -gt 0 || exit 1
  cmd=$(tr "\0" " " <"/proc/$pid/cmdline")
  argv0=$(cut -d" " -f1 <<<"$cmd")
  case ${argv0##*/} in sh|bash|dash) exit 1 ;; esac
  grep -q gunicorn <<<"$cmd" && ! grep -q runserver <<<"$cmd"'
check "a made-up URL answers 404 without Django's debug page (DEBUG is off)" '
  test -n "$CIP" || exit 1
  out=$(curl -s -m 5 -w "\n%{http_code}" "http://$CIP:8000/devlab-made-up-url")
  test "$(tail -n 1 <<<"$out")" = 404 && ! grep -q "URLconf" <<<"$out"'

# Persistence: a post written in this container must be there in a NEW container on the same
# volume (DATA_DIR on the volume, not in the container's own layer).
SLUG=devlab-check-$(rand 8)
KEPT=
if [ -n "$CIP" ] && docker exec "$C" python manage.py shell -c \
  "from blog.models import Post; Post.objects.create(title='devlab check', slug='$SLUG', body='check')" \
  >/dev/null 2>&1; then
  docker rm -f -v "$C" >/dev/null 2>&1
  C2=$(devlab_check_name 3.3)
  if devlab_check_container "$C2" -v "$VOL:/data" -e "SECRET_KEY=check-$(rand 40)" "$IMG" 2>/dev/null; then
    CIP2=$(devlab_container_ip "$C2" || true)
    if [ -n "$CIP2" ] && devlab_wait_http "http://$CIP2:8000/health" 60; then
      code=$(curl -s -m 5 -o /dev/null -w "%{http_code}" "http://$CIP2:8000/posts/$SLUG/")
      [ "$code" = 200 ] && KEPT=1
    fi
  fi
fi
export KEPT
check "a post saved in one container is still there in a new container on the same volume" \
  'test -n "$KEPT"'

check "your container blog is running from blog:1.0" '
  id=$(docker image inspect -f "{{.Id}}" "$IMG" 2>/dev/null) || exit 1
  test "$(docker inspect -f "{{.State.Running}} {{.Image}}" blog 2>/dev/null)" = "true $id"'
check "blog has the volume blog-data mounted at /data" '
  docker inspect blog 2>/dev/null | jq -e "any(.[0].Mounts[]?; .Type == \"volume\" and .Name == \"blog-data\" and .Destination == \"/data\")"'
if [ -n "$VM_IP" ]; then
  check "http://$VM_IP:8000/ lists the blog's posts" \
    'curl -fs -m 10 "http://$VM_IP:8000/" | grep -q "Hello, containers"'
else
  check "the blog answers on the VM's address, port 8000 (devlab could not find the address)" 'false'
fi
finish
