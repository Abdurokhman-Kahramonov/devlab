#!/usr/bin/env bash
set -euo pipefail

cd /home/learner
sudo -H -u learner bash -s <<'LEARNER'
set -euo pipefail
mkdir -p ~/projects/webapp/{src,tests,docs}
echo '# webapp' > ~/projects/webapp/README.md
cp "$(find /srv/data -type f -name report-2026.csv)" ~/projects/webapp/docs/
find /srv/data -type f -size +5M > ~/answers/big-file.txt
LEARNER
