#!/usr/bin/env bash
# Lab 5.3: the runner, as the learner would set it up.
set -euo pipefail
sudo -iu learner bash -euo pipefail <<'LEARNER'
id runner >/dev/null 2>&1 ||
  sudo useradd --system --home-dir /var/lib/runner --create-home --shell /usr/sbin/nologin runner
# The web page shows this token under Settings -> Actions -> Runners -> Create new Runner.
token=$(curl -fsS -X POST -u learner:learner-devlab \
  http://ci:3000/api/v1/repos/acme/hello/actions/runners/registration-token | jq -r .token)
sudo test -e /var/lib/runner/.runner ||
  sudo -u runner env -C /var/lib/runner HOME=/var/lib/runner gitea-runner register --no-interactive \
    --instance http://ci:3000 --name own --labels ubuntu-latest:host --token "$token"
sudo tee /etc/systemd/system/runner.service >/dev/null <<'UNIT'
[Unit]
Description=Runner for acme/hello
After=network.target

[Service]
User=runner
WorkingDirectory=/var/lib/runner
Environment=HOME=/var/lib/runner
ExecStart=/usr/local/bin/gitea-runner daemon
Restart=always
RestartSec=2

[Install]
WantedBy=multi-user.target
UNIT
sudo systemctl daemon-reload
sudo systemctl enable --now runner
LEARNER
