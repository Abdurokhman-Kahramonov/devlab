#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/apt.sh

devlab_apt_install restic

# The new repository and its password file (only root may read it).
if [ ! -s /root/.restic-password ]; then
  (umask 077 && head -c 32 /dev/urandom | base64 >/root/.restic-password)
fi
chmod 600 /root/.restic-password
if [ ! -f /backup/restic/config ]; then
  restic init -r /backup/restic --password-file /root/.restic-password
fi

# The nightly job: everything it needs is in the script, nothing comes from a login shell.
cat >/usr/local/bin/backup.sh <<'EOF'
#!/usr/bin/env bash
# Nightly backup of /srv/appdata into the restic repository on the backup disk.
set -euo pipefail
export RESTIC_REPOSITORY=/backup/restic
export RESTIC_PASSWORD_FILE=/root/.restic-password

restic backup --quiet /srv/appdata
restic forget --quiet --keep-daily 7 --keep-weekly 4 --prune
EOF
chmod 755 /usr/local/bin/backup.sh
{
  crontab -u root -l 2>/dev/null | grep -v 'backup\.sh' || true
  echo '30 2 * * * /usr/local/bin/backup.sh'
} | crontab -u root -

# The lost contract: the newest old snapshot that still has it.
old() { restic -r /backup/old-repo --password-file /root/old-repo-password "$@"; }
file=/srv/appdata/contracts/2025-annual.pdf
for id in $(old snapshots --json | jq -r 'sort_by(.time) | reverse | .[].id'); do
  if old ls "$id" | grep -x "$file" >/dev/null; then
    old restore "$id" --target / --include "$file"
    break
  fi
done
sha256sum "$file"
