#!/usr/bin/env bash
# Lab 8.8 check on web1, last. It restarts the shop, so only what is on disk counts, and waits until
# it is ready. Then it attacks: lb over HTTP, like any visitor (the shop's inner pages), and lb's SSH
# (which login methods does it offer?), and only when the address is lb's today (devlab_peer_ip);
# on web1 itself the stranger's key, and the user nobody who looks for the database password. No
# password is tried, and nothing is changed. Check can be clicked again.
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/peer.sh
# shellcheck source=/dev/null
if ! source files/audit-lib.sh 2>/dev/null || [ ! -s "$AUDIT_STATE/products" ] ||
  [ ! -s "$AUDIT_STATE/stranger.pub" ] || [ ! -s "$AUDIT_STATE/db-password" ]; then
  check "devlab's notes from setup are on web1 (click Reset to make them again)" 'false'
  finish
fi
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# --- the shop, restarted --------------------------------------------------------------------------
ready() {
  # Not Actuator's health page: moving Actuator to a port of its own is a good repair too.
  curl -fs -m 5 http://localhost:8080/api/products 2>/dev/null | jq -e 'length > 0' >/dev/null 2>&1
}
systemctl daemon-reload
READY=0
case "$(systemctl is-active shop 2>/dev/null)" in
  active | activating | reloading)
    systemctl restart shop >/dev/null 2>&1
    DEADLINE=$((SECONDS + 180))
    while [ "$SECONDS" -lt "$DEADLINE" ]; do
      if ready; then
        READY=1
        break
      fi
      case "$(systemctl is-active shop 2>/dev/null)" in active | activating | reloading) ;; *) break ;; esac
      sleep 2
    done
    ;;
esac
UP=0
[ "$READY" = 1 ] && [ "$(systemctl is-enabled shop 2>/dev/null)" = enabled ] && UP=1
check "the shop on web1 starts at boot, and is ready again after the check restarted it (it reaches its database)" "[ $UP = 1 ]"
if [ "$READY" = 0 ]; then
  info "shop.service is $(systemctl is-active shop 2>/dev/null): journalctl -u shop -n 30"
  # shellcheck disable=SC2016 # $1 expands in the inner bash, on purpose
  if ! DB=$(devlab_peer_ip db 2>&1); then
    info "$DB"
  elif ! timeout 3 bash -c 'exec 3<>"/dev/tcp/$1/5432"' _ "$DB" 2>/dev/null; then
    info "web1 can't open PostgreSQL's port on db: does db's firewall let web1 in, with web1's address of today (getent hosts web1)?"
  fi
fi

# --- lb, from outside -----------------------------------------------------------------------------
SHOP_LINE="through lb, the shop shows all its products"
PAGES_LINE="through lb, nobody gets at the shop's inner pages with its settings and its memory, however the address is written"
SSH_LINE="lb's SSH offers only login with a key (publickey), for root and for everybody else"
if ! LB=$(devlab_peer_ip lb 2>&1); then
  for line in "$SHOP_LINE" "$PAGES_LINE" "$SSH_LINE"; do
    check "$line (not checked: web1 doesn't find lb)" 'false'
  done
  info "Nothing was sent. $LB"
else
  FRONT=0
  if curl -fs -m 15 "http://$LB/api/products" 2>/dev/null |
    jq -r '.[] | "\(.id)|\(.name)|\(.priceCents)"' >"$WORK/products" 2>/dev/null &&
    [ -z "$(comm -23 <(sort "$AUDIT_STATE/products") <(sort "$WORK/products"))" ]; then
    FRONT=1
  fi
  check "$SHOP_LINE" "[ $FRONT = 1 ]"
  [ "$FRONT" = 1 ] || info "http://lb/api/products answers web1 with HTTP $(curl -s -m 15 -o /dev/null -w '%{http_code}' "http://$LB/api/products")"

  if [ "$FRONT" = 1 ]; then
    # Settings and memory are judged by what comes back, the other pages by the status code. The same
    # page has many addresses: a part of it, a doubled slash, an encoded letter, and ;x=1, which Java
    # throws away and nginx doesn't.
    OPEN=
    for path in /actuator/env /actuator/env/DB_PASSWORD //actuator/env /actuator/%65nv '/actuator;x=1/env'; do
      curl -s -m 20 --path-as-is "http://$LB$path" >"$WORK/page" 2>/dev/null
      grep -qE '"(propertySources|activeProfiles|property)"' "$WORK/page" && OPEN="$OPEN $path"
    done
    for path in /actuator/heapdump '/actuator;x=1/heapdump'; do
      # Only its first bytes: the file is big.
      START=$(curl -s -m 60 --path-as-is "http://$LB$path" 2>/dev/null | head -c 12 | tr -d '\0')
      [ "$START" != 'JAVA PROFILE' ] || OPEN="$OPEN $path"
    done
    # The other pages for the team. Only the first byte: some are big.
    for name in configprops threaddump beans mappings loggers conditions caches flyway scheduledtasks sbom; do
      for path in "/actuator/$name" "/actuator;x=1/$name"; do
        [[ "$(curl -s -m 20 -r 0-0 --path-as-is -o /dev/null -w '%{http_code}' "http://$LB$path")" != 2* ]] || OPEN="$OPEN $path"
      done
    done
    PAGES_OK=0
    [ -z "$OPEN" ] && PAGES_OK=1
    check "$PAGES_LINE" "[ $PAGES_OK = 1 ]"
    if [ "$PAGES_OK" = 0 ]; then
      info "still open for every visitor ($(wc -w <<<"$OPEN") addresses), for example: $(tr ' ' '\n' <<<"$OPEN" | grep . | head -n 8 | xargs)"
      [[ "$OPEN" == *' /actuator/'* ]] ||
        info "the usual address is closed, but another way to write it still works. In the shop itself you can switch the page off, whatever its address"
    fi
  else
    check "$PAGES_LINE (not checked: the shop doesn't answer as it should)" 'false'
  fi

  ROOT=$(audit_login_methods root "$LB")
  OTHER=$(audit_login_methods learner "$LB")
  KEY_ONLY=0
  [ "$ROOT" = publickey ] && [ "$OTHER" = publickey ] && KEY_ONLY=1
  check "$SSH_LINE" "[ $KEY_ONLY = 1 ]"
  [ "$KEY_ONLY" = 1 ] || info "lb offers root: ${ROOT:-no answer}; learner: ${OTHER:-no answer}. Compare with: sudo sshd -T on lb (sshd keeps the first value it reads)"
fi

# --- web1 itself ----------------------------------------------------------------------------------
# The planted key: asked at the running sshd, and looked for in the files sshd reads.
STRANGER=$(audit_offer root "$AUDIT_STATE/stranger.pub")
AS_LEARNER=$(audit_offer learner "$AUDIT_STATE/stranger.pub")
BLOB=$(audit_keys "$AUDIT_STATE/stranger.pub")
# (A line behind a # opens nothing; audit_keys leaves it out.)
FOUND=
for f in {/root,/home/learner}/.ssh/authorized_keys{,2}; do
  if audit_keys "$f" | grep -qxF -- "${BLOB:-no key}"; then FOUND="$FOUND $f"; fi
done
KEYS_OK=0
[ "$STRANGER" = refused ] && [ "$AS_LEARNER" = refused ] && [ -z "$FOUND" ] && KEYS_OK=1
check "on web1, nobody but devlab can log in as root, and who has left has no way in" "[ $KEYS_OK = 1 ]"
if [ "$STRANGER" = accepted ] || [ "$AS_LEARNER" = accepted ] || [ -n "$FOUND" ]; then
  info "somebody who doesn't work here any more still gets in with a key"
elif [ "$KEYS_OK" = 0 ]; then
  info "devlab couldn't ask sshd on web1 (ssh to 127.0.0.1 failed)"
fi

# Passwords: the one from setup, and the one the shop uses now, if it was changed. nobody looks for
# them where people keep such files.
PID=$(systemctl show -p MainPID --value shop 2>/dev/null)
{
  cat "$AUDIT_STATE/db-password"
  [ "${PID:-0}" = 0 ] || tr '\0' '\n' <"/proc/$PID/environ" 2>/dev/null | sed -n 's/^DB_PASSWORD=//p'
} | grep . | sort -u >"$WORK/passwords"
COUNT=$(wc -l <"$WORK/passwords")
# A short new password is a word that many files have: then only together with its name.
SHORT=$(grep -cE '^.{1,11}$' "$WORK/passwords")
sed -i -E 's/^.{1,11}$/DB_PASSWORD=&/' "$WORK/passwords"
# On stdin: nobody can't open devlab's file, and a command line is visible to everybody.
LEAKS=$(timeout 90 runuser -u nobody -- grep -rlsF -f - /etc /home /mnt /opt /root /srv /tmp /usr/local /var/backups /var/lib \
  /var/log /var/tmp /var/www <"$WORK/passwords" 2>/dev/null)
RC=$?
# systemd tells everybody what a unit's Environment= says, whatever the rights of its file.
if runuser -u nobody -- systemctl show shop -p Environment 2>/dev/null | grep -qF -f "$WORK/passwords"; then
  LEAKS="systemctl show shop${LEAKS:+$'\n'$LEAKS}"
fi
LEAK_OK=0
[ -z "$LEAKS" ] && [ "$RC" != 124 ] && LEAK_OK=1
check "on web1, nobody without rights can read the shop's database password, in no file and not from systemd" "[ $LEAK_OK = 1 ]"
[ -z "$LEAKS" ] || info "nobody, a user without any rights, can read it in: $(head -n 5 <<<"$LEAKS" | paste -sd , - | sed 's/,/, /g')"
[ "$RC" != 124 ] || info "the search took too long"
if [ "$READY" = 1 ] && [ "$COUNT" = 1 ]; then
  info "the password is still the old one. Everybody could read it, so in real life you would change it too (lab 8.4)"
fi
[ "$SHORT" = 0 ] || info "the new password is short, so it can be guessed. Better: openssl rand -hex 16"
audit_ssh_line web1
audit_keep_line web1
finish
