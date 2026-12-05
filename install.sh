#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
CONFIG_DIR="/etc/wireguard"
CONFIG_FILE="\${CONFIG_DIR}/wg0.conf"
BACKUP_FILE=""
die(){ echo "ERROR: $*" >&2; exit 1; }
info(){ echo "[INFO] $*"; }
ask(){
  local prompt="$1" default="$2" answer
  [[ -r /dev/tty ]] || die "Interactive terminal required."
  printf "%s [%s]: " "$prompt" "$default" > /dev/tty
  IFS= read -r answer < /dev/tty || true
  printf '%s' "\${answer:-$default}"
}
[[ $EUID -eq 0 ]] || die "Run as root: curl ... | sudo bash"
[[ -r /etc/os-release ]] || die "Cannot identify OS."
. /etc/os-release
[[ "\${ID:-}" == ubuntu && "\${VERSION_ID:-}" == 24.04 ]] || die "This installer targets Ubuntu 24.04."

SSH_PORT="$(ask 'SSH server port to bypass' '22')"
[[ "$SSH_PORT" =~ ^[0-9]+$ ]] && (( SSH_PORT >= 1 && SSH_PORT <= 65535 )) || die "Invalid SSH port."
ADDRESS="$(ask 'WireGuard client address (CIDR)' '10.0.0.2/32')"
[[ "$ADDRESS" =~ ^[0-9a-fA-F:.]+/[0-9]{1,3}$ ]] || die "Invalid CIDR format."
PEER_PUBLIC_KEY="$(ask 'WireGuard server public key' '2Ts2CX3lftGHg9XVCmLM6cOZaGIH4tYvtDSIvdzUKls=')"
[[ "$PEER_PUBLIC_KEY" =~ ^[A-Za-z0-9+/]{43}=$ ]] || die "Invalid peer public key."
ENDPOINT="$(ask 'WireGuard endpoint (host:port)' '185.215.228.68:11399')"
[[ "$ENDPOINT" =~ ^[A-Za-z0-9.-]+:[0-9]+$ ]] || die "Invalid endpoint."
ENDPOINT_PORT="\${ENDPOINT##*:}"
(( ENDPOINT_PORT >= 1 && ENDPOINT_PORT <= 65535 )) || die "Invalid endpoint port."
MTU="$(ask 'WireGuard MTU' '1350')"
[[ "$MTU" =~ ^[0-9]+$ ]] && (( MTU >= 576 && MTU <= 9000 )) || die "Invalid MTU."

echo
echo "Installs WireGuard full tunnel. TCP SSH packets (source/destination port $SSH_PORT) bypass the tunnel."
echo "A fresh client keypair will be generated. PrivateKey will not be printed or uploaded."
read -r -p "Continue? [y/N] " CONFIRM < /dev/tty
[[ "$CONFIRM" =~ ^[Yy]$ ]] || die "Cancelled."

export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y wireguard iptables
install -d -m 700 "$CONFIG_DIR"
if [[ -f "$CONFIG_FILE" ]]; then
  BACKUP_FILE="\${CONFIG_FILE}.backup.$(date +%Y%m%d-%H%M%S)"
  cp -a "$CONFIG_FILE" "$BACKUP_FILE"
  info "Previous config backed up to $BACKUP_FILE"
fi
if systemctl is-active --quiet wg-quick@wg0 2>/dev/null; then
  systemctl stop wg-quick@wg0
elif ip link show wg0 >/dev/null 2>&1; then
  wg-quick down wg0 || true
fi

CLIENT_PRIVATE_KEY="$(wg genkey)"
CLIENT_PUBLIC_KEY="$(printf '%s' "$CLIENT_PRIVATE_KEY" | wg pubkey)"
[[ -n "$CLIENT_PUBLIC_KEY" ]] || die "Key generation failed."
TMP_FILE="$(mktemp "\${CONFIG_DIR}/.wg0.conf.XXXXXX")"
chmod 600 "$TMP_FILE"
cat > "$TMP_FILE" <<EOF
[Interface]
PrivateKey = $CLIENT_PRIVATE_KEY
Address = $ADDRESS
MTU = $MTU
FwMark = 51820
PostUp = iptables -t mangle -A OUTPUT -p tcp --sport $SSH_PORT -j MARK --set-mark 51820
PostUp = iptables -t mangle -A OUTPUT -p tcp --dport $SSH_PORT -j MARK --set-mark 51820
PostUp = ip6tables -t mangle -A OUTPUT -p tcp --sport $SSH_PORT -j MARK --set-mark 51820
PostUp = ip6tables -t mangle -A OUTPUT -p tcp --dport $SSH_PORT -j MARK --set-mark 51820
PostDown = iptables -t mangle -D OUTPUT -p tcp --sport $SSH_PORT -j MARK --set-mark 51820
PostDown = iptables -t mangle -D OUTPUT -p tcp --dport $SSH_PORT -j MARK --set-mark 51820
PostDown = ip6tables -t mangle -D OUTPUT -p tcp --sport $SSH_PORT -j MARK --set-mark 51820
PostDown = ip6tables -t mangle -D OUTPUT -p tcp --dport $SSH_PORT -j MARK --set-mark 51820

[Peer]
PublicKey = $PEER_PUBLIC_KEY
AllowedIPs = 0.0.0.0/0, ::/0
Endpoint = $ENDPOINT
PersistentKeepalive = 25
EOF
unset CLIENT_PRIVATE_KEY
chown root:root "$TMP_FILE"
mv -f "$TMP_FILE" "$CONFIG_FILE"
chmod 600 "$CONFIG_FILE"

echo
echo "IMPORTANT: Add this NEW client public key to the WireGuard SERVER peer list:"
echo
echo "$CLIENT_PUBLIC_KEY"
echo
echo "Do not share the private key. It is stored only in $CONFIG_FILE."
read -r -p "After registering the public key on the server, press Enter to activate wg0 (Ctrl+C to cancel): " _ < /dev/tty

if ! wg-quick up wg0; then
  echo "Activation failed." >&2
  if [[ -n "$BACKUP_FILE" ]]; then cp -a "$BACKUP_FILE" "$CONFIG_FILE"; echo "Previous config restored."; else rm -f "$CONFIG_FILE"; fi
  exit 1
fi
systemctl enable wg-quick@wg0
cat > /usr/local/sbin/wg0-status <<'STATUS_EOF'
#!/usr/bin/env bash
set -u
if [[ $EUID -ne 0 ]]; then echo "Run with sudo: sudo /usr/local/sbin/wg0-status"; exit 1; fi
echo "=== WireGuard ==="
wg show wg0 2>/dev/null || echo "wg0 is not running."
echo
echo "=== IPv4 policy rules ==="
ip -4 rule show
echo
echo "=== IPv6 policy rules ==="
ip -6 rule show 2>/dev/null || true
echo
echo "=== Public egress IPv4 ==="
curl -4 --max-time 8 -fsS https://icanhazip.com || echo "Could not determine IPv4 egress."
echo
echo "=== Public egress IPv6 ==="
curl -6 --max-time 8 -fsS https://icanhazip.com || echo "Could not determine IPv6 egress."
echo
STATUS_EOF
chmod 750 /usr/local/sbin/wg0-status
info "Status command installed: sudo /usr/local/sbin/wg0-status"
info "wg0 is active and enabled at boot."
info "Check: sudo wg show"
info "Egress IP: curl -4 https://icanhazip.com"
info "Keep this SSH session open; test a SECOND SSH login before closing it."
[[ -n "$BACKUP_FILE" ]] && info "Backup: $BACKUP_FILE"
