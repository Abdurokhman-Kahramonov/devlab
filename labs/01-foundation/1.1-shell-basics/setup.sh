#!/usr/bin/env bash
# Lab 1.1: a messy /srv/data tree with one report-2026.csv at a random place and one file > 5 MB.
# The expected answers go to a root-only folder for check.sh. Safe to run more than once.
set -euo pipefail

SECRET=/var/lib/devlab/1.1-shell-basics
install -d -m 700 "$SECRET"
rm -rf /srv/data /home/learner/projects /home/learner/answers
install -d -o learner -g learner -m 755 /home/learner/answers

depts=(sales marketing ops hr finance legal)
years=(2023 2024 2025)
for d in "${depts[@]}"; do
  for y in "${years[@]}"; do
    for part in q1 q2 archive; do
      dir="/srv/data/$d/$y/$part"
      mkdir -p "$dir"
      for i in 1 2 3; do
        printf 'id,amount\n%d,%d\n' "$i" "$RANDOM" > "$dir/notes-$i.csv"
      done
      printf 'meeting notes %s %s\n' "$d" "$y" > "$dir/README.txt"
    done
  done
done

# Look-alikes, so the name has to match exactly.
echo "old" > /srv/data/sales/2024/q1/report-2025.csv
echo "draft" > /srv/data/ops/2023/q2/report-2026.csv.bak
echo "copy" > /srv/data/hr/2025/archive/Report-2026.csv

# The real report, at a random depth.
report_dir="/srv/data/${depts[RANDOM % ${#depts[@]}]}/${years[RANDOM % ${#years[@]}]}/archive/old-$RANDOM"
mkdir -p "$report_dir"
{
  echo "region,quarter,revenue"
  echo "north,Q1,$RANDOM"
  echo "south,Q1,$RANDOM"
  echo "check-token,$(head -c 8 /dev/urandom | od -An -tx1 | tr -d ' \n')"
} > "$report_dir/report-2026.csv"
echo "$report_dir/report-2026.csv" > "$SECRET/report-path"

# The one big file (6 MB), with a random name in a random folder.
big_dir="/srv/data/${depts[RANDOM % ${#depts[@]}]}/${years[RANDOM % ${#years[@]}]}/q2"
big="$big_dir/cache-$RANDOM.bin"
head -c 6M /dev/urandom > "$big"
echo "$big" > "$SECRET/big-path"

chown -R root:root /srv/data
chmod -R a+rX,go-w /srv/data
echo "Lab ready: /srv/data has $(find /srv/data -type f | wc -l) files."
