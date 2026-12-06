#!/usr/bin/env bash
set -euo pipefail

# The one huge file outside the app's logs and the uploads.
find /data -xdev -type f -size +100M -not -path '/data/app/*' -not -path '/data/uploads/*' -delete
df -h /data
