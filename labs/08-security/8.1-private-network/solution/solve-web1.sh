#!/usr/bin/env bash
# Lab 8.1 solution on web1: its own key pair, the public keys swapped with db's helper (see
# solve.sh), the tunnel up and at boot, and the shop moved to db's tunnel address.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/apt.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/peer.sh
DB_IP=$(devlab_peer_ip db)

devlab_apt_install wireguard-tools
umask 077
[ -s /etc/wireguard/private.key ] || wg genkey >/etc/wireguard/private.key
wg pubkey </etc/wireguard/private.key >/etc/wireguard/public.key
umask 022

# db's public key for ours; db adds us as its peer, then turns its firewall on.
DB_KEY=
for _ in $(seq 60); do
  # shellcheck disable=SC2016 # runs in the inner bash
  DB_KEY=$(timeout 60 bash -c 'exec 3<>"/dev/tcp/$1/51999" || exit 1
    read -r key <&3; cat /etc/wireguard/public.key >&3; read -r done <&3
    [ "$done" = ok ] && echo "$key"' _ "$DB_IP" 2>/dev/null) && [ -n "$DB_KEY" ] && break
  DB_KEY=
  sleep 2
done
[ -n "$DB_KEY" ] || { echo "db's key exchange helper didn't answer" >&2; exit 1; }

umask 077
cat >/etc/wireguard/wg0.conf <<EOF
[Interface]
Address = 10.99.0.2/24
PrivateKey = $(cat /etc/wireguard/private.key)

[Peer]
# db
PublicKey = $DB_KEY
Endpoint = db:51820
AllowedIPs = 10.99.0.1/32
PersistentKeepalive = 25
EOF
umask 022
systemctl enable wg-quick@wg0
systemctl restart wg-quick@wg0

# The shop: through the tunnel, started after it.
sed -i 's|^DB_URL=.*|DB_URL=jdbc:postgresql://10.99.0.1:5432/shop|' /etc/shop/shop.env
install -d -m 755 /etc/systemd/system/shop.service.d
cat >/etc/systemd/system/shop.service.d/wireguard.conf <<'EOF'
[Unit]
Wants=wg-quick@wg0.service
After=wg-quick@wg0.service
EOF
systemctl daemon-reload
systemctl restart shop
for _ in $(seq 180); do
  if curl -fs -m 5 http://localhost:8080/actuator/health/readiness | jq -e '.status == "UP"' >/dev/null 2>&1; then
    echo "web1: the shop uses PostgreSQL through the tunnel."
    exit 0
  fi
  sleep 1
done
echo "The shop didn't get ready through the tunnel." >&2
exit 1
