#!/usr/bin/env bash
# Lab 3.1 check. Commands are single-quoted on purpose (they run later, in check()).
# Docker's own state decides (D31): docker inspect, the volume's content, the page over the network.
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/docker.sh
devlab_check_trap

A=/var/lib/devlab/3.1-run-containers
ANSWERS=/home/learner/answers
VM_IP=$(devlab_vm_address || true)
# The container's settings, or null when there is no container `web`.
WEB=$(docker container inspect web 2>/dev/null | jq '.[0]' 2>/dev/null) || WEB=null
[ -n "$WEB" ] || WEB=null
NGINX_ID=$(docker image inspect -f '{{.Id}}' nginx:1.30-alpine 2>/dev/null || true)
# The throwaway container that reads the volume. A name, not --rm: --rm removes it in the
# background, and a setup right after the check could trip over that removal.
PROBE=$(devlab_check_name 3.1)
export A ANSWERS VM_IP WEB NGINX_ID DEVLAB_CHECK_LABEL PROBE

check "a container named web is running" 'jq -e ".State.Running == true" <<<"$WEB"'
check "web runs the nginx image that is already on the VM (nginx:1.30-alpine)" \
  'test -n "$NGINX_ID" && test "$(jq -r .Image <<<"$WEB")" = "$NGINX_ID"'
check "web publishes container port 80 on port 8080 of every VM address" '
  jq -e "(.HostConfig.PortBindings[\"80/tcp\"] // []) as \$b | (\$b | length) > 0
    and all(\$b[]; .HostPort == \"8080\" and (.HostIp == \"\" or .HostIp == \"0.0.0.0\" or .HostIp == \"::\"))" <<<"$WEB"'
if jq -e '(.HostConfig.PortBindings["80/tcp"] // [])[] | select(.HostIp == "127.0.0.1")' \
  <<<"$WEB" >/dev/null 2>&1; then
  info "Port 8080 is published on 127.0.0.1 only, so only the VM itself can reach it. -p 8080:80 publishes it on every address."
fi
check "web restarts by itself (restart policy unless-stopped)" \
  'jq -e ".HostConfig.RestartPolicy.Name | . == \"unless-stopped\" or . == \"always\"" <<<"$WEB"'
if [ "$(jq -r '.HostConfig.RestartPolicy.Name' <<<"$WEB" 2>/dev/null)" = always ]; then
  info "Restart policy 'always' works too; it also starts a container again that you stopped on purpose once Docker restarts. 'unless-stopped' respects your docker stop."
fi
check "web may use at most 128 MB of memory" 'jq -e ".HostConfig.Memory == 134217728" <<<"$WEB"'
check "web may use at most half a CPU" 'jq -e ".HostConfig.NanoCpus == 500000000" <<<"$WEB"'
check "web has the named volume site mounted at /usr/share/nginx/html" '
  jq -e "any(.Mounts[]?; .Type == \"volume\" and .Name == \"site\" and .Destination == \"/usr/share/nginx/html\")" <<<"$WEB"'
if jq -e 'any(.Mounts[]?; .Type == "bind" and .Destination == "/usr/share/nginx/html")' \
  <<<"$WEB" >/dev/null 2>&1; then
  info "/usr/share/nginx/html is a bind mount (a host folder). The task asks for a named volume: docker volume create site, then -v site:/usr/share/nginx/html."
fi
if [ -n "$VM_IP" ]; then
  check "http://$VM_IP:8080/ shows ~/site/index.html, unchanged" \
    'cmp -s <(curl -fs -m 5 "http://$VM_IP:8080/") "$A/index.html"'
else
  check "the page answers on the VM's address, port 8080 (devlab could not find the address)" 'false'
fi
# Read the page straight from the volume with a throwaway container (removed by the trap if the
# check is interrupted). `docker volume inspect` first: `-v site:...` would create a missing volume.
check "the page is stored in the volume site itself" '
  docker volume inspect site >/dev/null 2>&1 || exit 1
  page=$(docker run --name "$PROBE" --pull=never --label "$DEVLAB_CHECK_LABEL=1" -v site:/v:ro \
    alpine:3.25 cat /v/index.html)
  rc=$?
  docker rm -f -v "$PROBE" >/dev/null 2>&1
  test "$rc" = 0 && cmp -s <(printf "%s\n" "$page") "$A/index.html"'
check "the file answers/log-token.txt in your home folder holds the token from legacy-app's log" \
  'test "$(tr -d "[:space:]" <"$ANSWERS/log-token.txt")" = "$(cat "$A/log-token")"'
check "the file answers/secret-token.txt in your home folder holds the token from /srv/secret.txt inside legacy-app" \
  'test "$(tr -d "[:space:]" <"$ANSWERS/secret-token.txt")" = "$(cat "$A/secret-token")"'
check "the container legacy-app is removed" '! docker container inspect legacy-app >/dev/null 2>&1'
finish
