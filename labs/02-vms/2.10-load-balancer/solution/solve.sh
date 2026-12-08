#!/usr/bin/env bash
# Lab 2.10 solution on lb: an upstream with web1 and web2 as the default site for port 80, with a
# short connect timeout so a silent server costs a visitor about one second, once. The site itself
# is in vm-lib/apps.sh (devlab_hello_lb_site), because lab 2.11 starts from it.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/apps.sh

devlab_hello_lb_site
