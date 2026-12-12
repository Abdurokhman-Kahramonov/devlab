#!/usr/bin/env bash
# Lab 3.2 check. Commands are single-quoted on purpose (they run later, in check()).
# The image is tested with a container of the check's own (D31), so a container started by hand
# with other options doesn't decide the result; the learner's own `shop` is checked at the end.
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/docker.sh
devlab_check_trap

IMG=shop:1.0
JRE=eclipse-temurin:21-jre-noble
VM_IP=$(devlab_vm_address || true)
export IMG JRE VM_IP
export -f devlab_image_has_base

check "the image shop:1.0 exists" 'docker image inspect "$IMG" >/dev/null 2>&1'
check "shop:1.0 is built FROM $JRE (the Java runtime image on the VM)" \
  'devlab_image_has_base "$IMG" "$JRE"'
if docker image inspect "$IMG" >/dev/null 2>&1 && devlab_image_contains "$IMG" '(^|/)bin/javac$'; then
  info "shop:1.0 contains javac, so it is built on a JDK. Running a jar needs only a JRE, which is smaller and has fewer tools an attacker could use."
fi
check "shop:1.0 runs as a user other than root (USER in the Dockerfile)" '
  u=$(docker image inspect -f "{{.Config.User}}" "$IMG" 2>/dev/null) || exit 1
  u=${u%%:*}
  test -n "$u" && test "$u" != root && test "$u" != 0'
check "shop:1.0 declares port 8080 (EXPOSE 8080)" \
  'docker image inspect -f "{{json .Config.ExposedPorts}}" "$IMG" 2>/dev/null | jq -e "has(\"8080/tcp\")"'
# Shell form (ENTRYPOINT java -jar …, or CMD java -jar …) is stored as ["/bin/sh", "-c", "…"].
# Entrypoint and Cmd are read separately: the base image has an ENTRYPOINT of its own that runs
# CMD, so a shell-form CMD isn't first in the combined command line.
check "shop:1.0 starts java in exec form (ENTRYPOINT [\"java\", …], not /bin/sh -c; exec-form CMD also works)" '
  docker image inspect "$IMG" 2>/dev/null | jq -e ".[0].Config
    | def shell: (.[0] == \"/bin/sh\" or .[0] == \"sh\") and .[1] == \"-c\";
      ((.Entrypoint // []) + (.Cmd // []) | length) > 0
      and ((.Entrypoint // []) | shell | not) and ((.Cmd // []) | shell | not)"'

# The check's own container: no published port, reached at its address on Docker's bridge.
C=$(devlab_check_name 3.2)
CIP=
if docker image inspect "$IMG" >/dev/null 2>&1 && devlab_check_container "$C" "$IMG" 2>/dev/null; then
  CIP=$(devlab_container_ip "$C" || true)
  [ -n "$CIP" ] && devlab_wait_http "http://$CIP:8080/actuator/health" 90 || true
fi
export C CIP
check "a fresh container from shop:1.0 is healthy within 90 s (/actuator/health is UP)" \
  'test -n "$CIP" && curl -fs -m 5 "http://$CIP:8080/actuator/health" | jq -e ".status == \"UP\""'
check "it is the released shop (GET / says \"shop 0.1.0\")" \
  'test -n "$CIP" && curl -fs -m 5 "http://$CIP:8080/" | grep -q "^shop 0\.1\.0 on "'
check "java itself is the container's main process (PID 1)" '
  pid=$(docker inspect -f "{{.State.Pid}}" "$C" 2>/dev/null) && test "$pid" -gt 0 \
    && test "$(cat "/proc/$pid/comm")" = java'
# docker stop sends SIGTERM and waits 10 s before SIGKILL. A JVM that receives SIGTERM shuts down
# cleanly and exits with 143 (128 + 15); 137 (128 + 9) means it never got the signal.
stop_ms=
stop_code=
if [ -n "$CIP" ]; then
  t0=$(date +%s%N)
  docker stop -t 10 "$C" >/dev/null 2>&1 || true
  stop_ms=$((($(date +%s%N) - t0) / 1000000))
  stop_code=$(docker inspect -f '{{.State.ExitCode}}' "$C" 2>/dev/null || true)
fi
export stop_ms stop_code
check "docker stop ends it cleanly in under 5 s (exit code 143, not killed after 10 s)" \
  'test -n "$stop_ms" && test "$stop_ms" -lt 5000 && test "$stop_code" = 143'
if [ "$stop_code" = 137 ]; then
  info "The container was killed after ${stop_ms} ms (exit code 137): java never got SIGTERM. With the shell form (ENTRYPOINT java -jar …) /bin/sh is PID 1 and doesn't pass the signal on; use the exec form: ENTRYPOINT [\"java\", \"-jar\", \"/app/shop.jar\"]."
fi

check "your container shop is running from shop:1.0" '
  id=$(docker image inspect -f "{{.Id}}" "$IMG" 2>/dev/null) || exit 1
  test "$(docker inspect -f "{{.State.Running}} {{.Image}}" shop 2>/dev/null)" = "true $id"'
if [ -n "$VM_IP" ]; then
  check "http://$VM_IP:8080/api/products lists the products" \
    'curl -fs -m 10 "http://$VM_IP:8080/api/products" | jq -e "length > 0"'
else
  check "the shop answers on the VM's address, port 8080 (devlab could not find the address)" 'false'
fi
finish
