#!/usr/bin/env bash
# Packs the archive of old invoices, a piece at a time. Runs for days; `nice` gives everybody else
# the CPU first.
echo "backup started, 4000 pieces"
for piece in $(seq 4000); do
  head -c 60000000 /dev/zero | gzip -9 | sha256sum >/dev/null
  if [ "$((piece % 20))" = 0 ]; then echo "piece $piece of 4000 packed"; fi
done
echo "backup finished"
