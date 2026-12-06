#!/usr/bin/env bash
# Lab 1.3 check. Commands are single-quoted on purpose (they run later, in check()).
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh

check "group devteam exists" 'getent group devteam'
for u in alice bob; do
  export U=$u
  check "user $u exists with home /home/$u and shell /bin/bash" \
    'test "$(getent passwd "$U" | cut -d: -f6,7)" = "/home/$U:/bin/bash" && test -d "/home/$U"'
  check "$u is a member of devteam" 'id -nG "$U" | tr " " "\n" | grep -qx devteam'
done
check "charlie is not in devteam" 'id charlie && ! id -nG charlie | tr " " "\n" | grep -qx devteam'
check "/srv/team is owned by root:devteam" 'test "$(stat -c %U:%G /srv/team)" = root:devteam'
check "/srv/team has mode 2770 (setgid, rwx for owner and group, nothing for others)" \
  'test "$(stat -c %a /srv/team)" = 2770'
check "a file alice creates in /srv/team belongs to group devteam" \
  'f=/srv/team/.devlab-check-alice; sudo -u alice touch "$f" && g=$(stat -c %G "$f"); rm -f "$f"; test "$g" = devteam'
check "bob can write in /srv/team" \
  'f=/srv/team/.devlab-check-bob; sudo -u bob touch "$f" && rm -f "$f"'
check "charlie can't list /srv/team" 'id charlie && test -d /srv/team && ! sudo -u charlie ls /srv/team'
finish
