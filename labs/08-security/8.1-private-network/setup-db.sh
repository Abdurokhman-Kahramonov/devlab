#!/usr/bin/env bash
# Lab 8.1 (db): the stack as a cheap provider leaves it. PostgreSQL with the role and database shop,
# listening on every address, and pg_hba.conf letting shop in from the whole shared network (the
# provider's network, where other customers' machines live too). No firewall, no WireGuard.
# Safe to run more than once: a PostgreSQL, a tunnel or firewall rules left from an earlier attempt
# are removed first.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/postgres.sh

LAB=8.1-private-network
STATE=/var/lib/devlab/$LAB
TUNNEL_NET=10.99.0.0/24

# --- leftovers of an earlier attempt -------------------------------------------------------------
systemctl disable --now wg-quick@wg0 >/dev/null 2>&1 || true
ip link delete wg0 >/dev/null 2>&1 || true
if dpkg -s wireguard-tools >/dev/null 2>&1; then
  echo "Removing WireGuard left from an earlier attempt..."
  DEBIAN_FRONTEND=noninteractive apt-get purge -y -q -o DPkg::Lock::Timeout=300 wireguard-tools
fi
rm -rf /etc/wireguard /etc/systemd/system/wg-quick@*.d
# The check's own packet counter (check-db.sh adds it, check-db-net.sh removes it).
nft delete table inet devlab_81 >/dev/null 2>&1 || true
ufw --force reset >/dev/null
ufw disable >/dev/null
devlab_pg_purge
rm -rf /etc/systemd/system/postgresql.service.d /etc/systemd/system/postgresql@*.service.d
systemctl daemon-reload
rm -rf "$STATE"
install -d -m 700 "$STATE"

# The tunnel's network must not be in use on this machine already.
if ip -4 -o addr show | awk '{print $4}' | python3 -c '
import ipaddress, sys
net = ipaddress.ip_network(sys.argv[1])
sys.exit(0 if any(ipaddress.ip_interface(a).network.overlaps(net) for a in sys.stdin.read().split()) else 1)
' "$TUNNEL_NET"; then
  echo "This machine's own network overlaps $TUNNEL_NET, the network this lab uses for the tunnel." >&2
  exit 1
fi

# --- PostgreSQL, open to the shared network ------------------------------------------------------
devlab_pg_install
devlab_pg_sql "create role shop login password 'quartz-ledger-58'"
devlab_pg_sql "create database shop owner shop"

# db's network: the shared network of the provider, for example 10.97.0.0/24.
SHARED_NET=$(ip -4 -o addr show scope global | awk '{print $4}' | head -n 1 |
  python3 -c 'import ipaddress, sys; print(ipaddress.ip_interface(sys.stdin.read().strip()).network)')
CONF_DIR=$(dirname "$(devlab_pg_sql 'show config_file')")
HBA=$(devlab_pg_sql 'show hba_file')
echo "listen_addresses = '*'" >"$CONF_DIR/conf.d/50-network.conf"
cat >>"$HBA" <<EOF
# The shop's servers are somewhere on the provider's network.
host    shop    shop    $SHARED_NET    scram-sha-256
EOF
systemctl restart postgresql
devlab_pg_wait 60
echo "$SHARED_NET" >"$STATE/shared-net"
chmod 600 "$STATE/shared-net"
echo "db: PostgreSQL listens on every address and lets shop in from $SHARED_NET."
