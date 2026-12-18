#!/usr/bin/env bash
# Lab 8.1 solution on db (runs first; solve-web1.sh runs next). Each machine makes its own key pair,
# so the two public keys have to be exchanged: db waits for web1's public key with a small one-shot
# helper (on db's normal address, port 51999, only for web1), which adds web1 as the peer and then
# switches the firewall on. A learner copies the two public keys by hand instead.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/postgres.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/peer.sh

WEB1_IP=$(devlab_peer_ip web1)
DB_IP=$(getent ahostsv4 db | awk 'NR == 1 {print $1}')

# --- WireGuard ------------------------------------------------------------------------------------
devlab_apt_install wireguard-tools
umask 077
[ -s /etc/wireguard/private.key ] || wg genkey >/etc/wireguard/private.key
wg pubkey </etc/wireguard/private.key >/etc/wireguard/public.key
cat >/etc/wireguard/wg0.conf <<EOF
[Interface]
Address = 10.99.0.1/24
ListenPort = 51820
PrivateKey = $(cat /etc/wireguard/private.key)
EOF
umask 022
systemctl enable wg-quick@wg0
systemctl restart wg-quick@wg0

# --- PostgreSQL: only localhost and the tunnel, only web1's tunnel address, after the tunnel ------
CONF_DIR=$(dirname "$(devlab_pg_sql 'show config_file')")
HBA=$(devlab_pg_sql 'show hba_file')
echo "listen_addresses = 'localhost,10.99.0.1'" >"$CONF_DIR/conf.d/50-network.conf"
sed -i '/^host[[:space:]]\+shop[[:space:]]\+shop[[:space:]]/d; /^# The shop.s servers are somewhere/d' "$HBA"
echo 'host    shop    shop    10.99.0.2/32    scram-sha-256' >>"$HBA"
CLUSTER=$(pg_lsclusters -h | awk 'NR == 1 {print $1 "-" $2}')
install -d -m 755 "/etc/systemd/system/postgresql@$CLUSTER.service.d"
cat >"/etc/systemd/system/postgresql@$CLUSTER.service.d/wireguard.conf" <<'EOF'
[Unit]
# PostgreSQL listens on the tunnel's address, which exists only once wg0 is up.
Requires=wg-quick@wg0.service
After=wg-quick@wg0.service
EOF
systemctl daemon-reload
systemctl restart postgresql
devlab_pg_wait 60

# --- the key exchange with web1, then the firewall ------------------------------------------------
cat >/run/devlab-81-keyx.py <<'EOF'
import base64, socket, subprocess, sys
db_ip, web1_ip = sys.argv[1], sys.argv[2]
srv = socket.create_server((db_ip, 51999))
srv.settimeout(600)
while True:
    conn, (peer, _) = srv.accept()
    if peer == web1_ip:
        break
    conn.close()
conn.settimeout(30)
conn.sendall(open("/etc/wireguard/public.key", "rb").read())
key = conn.makefile().readline().strip()
if len(base64.b64decode(key, validate=True)) != 32:
    sys.exit("not a WireGuard key")
with open("/etc/wireguard/wg0.conf", "a") as conf:
    conf.write(f"\n[Peer]\n# web1\nPublicKey = {key}\nAllowedIPs = 10.99.0.2/32\n")
subprocess.run(["wg", "set", "wg0", "peer", key, "allowed-ips", "10.99.0.2/32"], check=True)
for rule in (["default", "deny", "incoming"], ["allow", "22/tcp"],
             ["allow", "from", web1_ip, "to", "any", "port", "51820", "proto", "udp"],
             ["allow", "in", "on", "wg0", "to", "any", "port", "5432", "proto", "tcp"]):
    subprocess.run(["ufw"] + rule, check=True)
subprocess.run(["ufw", "--force", "enable"], check=True)
conn.sendall(b"ok\n")
conn.close()
EOF
systemctl stop devlab-81-keyx >/dev/null 2>&1 || true
systemctl reset-failed devlab-81-keyx >/dev/null 2>&1 || true
systemd-run --unit devlab-81-keyx --collect python3 /run/devlab-81-keyx.py "$DB_IP" "$WEB1_IP"
echo "db: waiting for web1's public key on $DB_IP:51999 (solve-web1.sh)."
