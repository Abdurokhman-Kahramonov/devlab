#!/usr/bin/env bash
# stock-sync of Acme Tea Co.: reads the suppliers' list and updates the stock numbers.
echo "stock-sync 4.1 starting, 2 workers"
echo "WARNING: no cache folder, going on without a cache"
n=0
while IFS=, read -r supplier _ amount; do
  n=$((n + 1))
  if ! [[ $amount =~ ^[0-9]+$ ]]; then
    echo "ERROR: suppliers.csv, line $n: the amount \"$amount\" is not a number" >&2
    echo "nothing was saved, $((n - 1)) lines are lost" >&2
    echo "stopping the workers"
    for worker in 1 2; do echo "worker $worker stopped"; done
    echo "cleaning up"
    exit 3
  fi
  echo "line $n: $supplier delivers $amount boxes"
done </etc/stock-sync/suppliers.csv
echo "done"
