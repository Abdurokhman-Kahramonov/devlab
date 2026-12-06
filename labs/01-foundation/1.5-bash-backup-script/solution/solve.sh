#!/usr/bin/env bash
set -euo pipefail

cat > /home/learner/backup.sh <<'SCRIPT'
#!/usr/bin/env bash
# Usage: backup.sh SOURCE_DIR DEST_DIR
set -euo pipefail

if [ "$#" -ne 2 ]; then
  echo "Usage: $0 SOURCE_DIR DEST_DIR" >&2
  exit 1
fi
src=$1
dest=$2
if [ ! -d "$src" ]; then
  echo "Error: $src is not a directory" >&2
  exit 2
fi
mkdir -p "$dest"
archive="$(cd "$dest" && pwd)/backup-$(date +%Y%m%d-%H%M%S).tar.gz"
tar -czf "$archive" -C "$src" .
echo "$archive"
SCRIPT
chown learner:learner /home/learner/backup.sh
chmod 755 /home/learner/backup.sh
