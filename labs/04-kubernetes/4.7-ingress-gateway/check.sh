#!/usr/bin/env bash
# Lab 4.7 check. Commands are single-quoted on purpose (they run later, in check()).
# Requests through the VM's own address, as a visitor would send them (D40).
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/k8s.sh

VM_IP=$(devlab_vm_address || true)
OTHER_HOST=other-$RANDOM.lab.internal
export VM_IP OTHER_HOST
# ask <host>[/path] [curl options...]: the answer of port 80 for that host name.
ask() {
  local host=${1%%/*} path=/${1#*/}
  [ "$host" != "$1" ] || path=/
  shift
  curl -s -m 5 -H "Host: $host" "$@" "http://$VM_IP$path"
}
export -f ask

check "the Ingress shop has the class traefik and the host shop.lab.internal" '
  kubectl -n default get ingress shop -o json | jq -e "(.spec.ingressClassName
    // .metadata.annotations[\"kubernetes.io/ingress.class\"]) == \"traefik\"
    and any(.spec.rules[]; .host == \"shop.lab.internal\")"'
# New routes need a second or two to arrive in Traefik, so the first request of each may retry.
retry "shop.lab.internal answers from the shop" 10 'ask shop.lab.internal | grep -q "^shop "'
check "shop.lab.internal/api/products answers too (all paths go to the shop)" \
  'ask shop.lab.internal/api/products | jq -e "length >= 5"'
# parentRefs too: the status can still show a Gateway that the route no longer names.
check "the HTTPRoute hello is for hello.lab.internal, and the Gateway has accepted it" '
  kubectl -n default get httproute hello -o json | jq -e "
    (.spec.hostnames | index(\"hello.lab.internal\")) != null
    and any(.spec.parentRefs[]?; .name == \"traefik-gateway\" and .namespace == \"kube-system\")
    and any(.status.parents[]?; .parentRef.name == \"traefik-gateway\"
      and any(.conditions[]; .type == \"Accepted\" and .status == \"True\")
      and any(.conditions[]; .type == \"ResolvedRefs\" and .status == \"True\"))"'
retry "hello.lab.internal answers from hello" 10 'ask hello.lab.internal | grep -q "^Hello from go-hello"'
check "hello.lab.internal/health answers too (all paths go to hello)" \
  'ask hello.lab.internal/health | grep -q UP'

ANSWERS=$(for _ in $(seq 200); do ask hello.lab.internal; done)
OLD=$(grep -c '^Hello from go-hello 1\.0 on hello-' <<<"$ANSWERS")
NEW=$(grep -c '^Hello from go-hello 1\.1 on hello-next-' <<<"$ANSWERS")
export OLD NEW
check "about 10 % of 200 requests reach hello-next, the others hello" \
  'test "$((OLD + NEW))" = 200 && test "$NEW" -ge 8 && test "$NEW" -le 40'
if [ "$((OLD + NEW))" -gt 0 ]; then
  info "Of 200 requests, $OLD reached hello and $NEW reached hello-next."
fi
check "with the header X-Canary: true, every request reaches hello-next" '
  n=$(for _ in $(seq 20); do ask hello.lab.internal -H "X-Canary: true"; done | grep -c " 1\.1 on hello-next-")
  test "$n" = 20'
check "other values of X-Canary get no special treatment" '
  n=$(for _ in $(seq 20); do ask hello.lab.internal -H "X-Canary: false"; done | grep -c " 1\.0 on hello-")
  test "$n" -ge 10'
check "another host name gets 404" \
  'test "$(ask "$OTHER_HOST" -o /dev/null -w "%{http_code}")" = 404'
finish
