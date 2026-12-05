#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
CONFIG_DIR="/etc/wireguard"
CONFIG_FILE="$CONFIG_DIR/wg0.conf"
BACKUP_FILE=""
TMP_FILE=""
PASTE_DIR=""
die(){ echo "ERROR: $*" >&2; exit 1; }
info(){ echo "[INFO] $*"; }
cleanup(){
  if [[ -n "$TMP_FILE" ]]; then rm -f "$TMP_FILE"; fi
  if [[ -n "$PASTE_DIR" ]]; then rm -rf "$PASTE_DIR"; fi
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# Everything runs inside main() so bash reads the whole script before running any of it
# (no partial run after a broken download, even with `curl | bash`).
main(){
[[ $EUID -eq 0 ]] || die "Run as root: sudo bash install-wg.sh"
[[ -r /dev/tty ]] || die "Interactive terminal required."
[[ -r /etc/os-release ]] || die "Cannot identify operating system."
. /etc/os-release
[[ "${ID:-}" == "ubuntu" && "${VERSION_ID:-}" == "24.04" ]] || die "This installer targets Ubuntu 24.04."

export DEBIAN_FRONTEND=noninteractive
if ! command -v nano >/dev/null; then apt-get update && apt-get install -y nano; fi

# The config is pasted into nano (visible, no END marker). /run is in RAM.
PASTE_DIR="$(mktemp -d /run/wg-install.XXXXXX)"
PASTE_FILE="$PASTE_DIR/wg0.conf"
printf '%s\n' \
  '# Paste your COMPLETE WireGuard client config below.' \
  '# Then press Ctrl+O, Enter (save) and Ctrl+X (exit).' \
  '' > "$PASTE_FILE"
nano -I +3 "$PASTE_FILE" < /dev/tty > /dev/tty || die "The editor failed. Try: export TERM=xterm"
grep -qi '^[[:space:]]*\[Interface\]' "$PASTE_FILE" || die "No config was saved (paste it, then Ctrl+O, Enter, Ctrl+X)."
CONFIG_TEXT="$(<"$PASTE_FILE")"
rm -rf "$PASTE_DIR"
PASTE_DIR=""

SECTION=""
PRIVATE_KEY=""
ADDRESS=""
MTU=""
DNS=""
PEER_PUBLIC_KEY=""
ALLOWED_IPS=""
ENDPOINT=""
PERSISTENT_KEEPALIVE=""
while IFS= read -r line; do
  line="${line%%#*}"
  line="$(printf '%s' "$line" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
  [[ -z "$line" ]] && continue
  if [[ "$line" =~ ^\[([A-Za-z]+)\]$ ]]; then
    SECTION="${BASH_REMATCH[1],,}"
    continue
  fi
  [[ "$line" == *=* ]] || continue
  key="${line%%=*}"
  value="${line#*=}"
  key="$(printf '%s' "$key" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
  value="$(printf '%s' "$value" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
  if [[ "$SECTION" == "interface" ]]; then
    case "$key" in
      privatekey) PRIVATE_KEY="$value" ;;
      address) ADDRESS="$value" ;;
      mtu) MTU="$value" ;;
      dns) DNS="$value" ;;
    esac
  elif [[ "$SECTION" == "peer" ]]; then
    case "$key" in
      publickey) PEER_PUBLIC_KEY="$value" ;;
      allowedips) ALLOWED_IPS="$value" ;;
      endpoint) ENDPOINT="$value" ;;
      persistentkeepalive) PERSISTENT_KEEPALIVE="$value" ;;
    esac
  fi
done <<< "$CONFIG_TEXT"
unset CONFIG_TEXT
[[ -n "$PRIVATE_KEY" ]] || die "Missing [Interface] PrivateKey."
[[ -n "$ADDRESS" ]] || die "Missing [Interface] Address."
[[ -n "$PEER_PUBLIC_KEY" ]] || die "Missing [Peer] PublicKey."
[[ -n "$ALLOWED_IPS" ]] || die "Missing [Peer] AllowedIPs."
[[ -n "$ENDPOINT" ]] || die "Missing [Peer] Endpoint."
[[ "$PRIVATE_KEY" =~ ^[A-Za-z0-9+/]{43}=$ ]] || die "PrivateKey format is invalid."
[[ "$PEER_PUBLIC_KEY" =~ ^[A-Za-z0-9+/]{43}=$ ]] || die "Peer PublicKey format is invalid."
[[ "$ADDRESS" =~ ^[0-9a-fA-F:.,/[:space:]]+$ ]] || die "Address format is invalid."
[[ "$ALLOWED_IPS" == *"0.0.0.0/0"* && "$ALLOWED_IPS" == *"::/0"* ]] || die "AllowedIPs must include 0.0.0.0/0 and ::/0 for dual-stack full tunnel."
[[ "$ENDPOINT" =~ ^(\[[0-9a-fA-F:]+\]|[A-Za-z0-9.-]+):[0-9]+$ ]] || die "Endpoint must be host:port or [IPv6]:port."
ENDPOINT_PORT="${ENDPOINT##*:}"
(( ENDPOINT_PORT >= 1 && ENDPOINT_PORT <= 65535 )) || die "Endpoint port is invalid."
if [[ -n "$MTU" ]]; then [[ "$MTU" =~ ^[0-9]+$ ]] && (( MTU >= 576 && MTU <= 9000 )) || die "MTU is invalid."; fi
if [[ -n "$PERSISTENT_KEEPALIVE" ]]; then [[ "$PERSISTENT_KEEPALIVE" =~ ^[0-9]+$ ]] || die "PersistentKeepalive must be numeric."; fi

read -r -p "SSH server port to bypass [22]: " SSH_PORT < /dev/tty || true
SSH_PORT="${SSH_PORT:-22}"
[[ "$SSH_PORT" =~ ^[0-9]+$ ]] && (( SSH_PORT >= 1 && SSH_PORT <= 65535 )) || die "Invalid SSH port."
echo
echo "The supplied config will be installed as /etc/wireguard/wg0.conf."
echo "SSH TCP traffic with source OR destination port $SSH_PORT will bypass the tunnel."
echo "Security: never use a PrivateKey that has been publicly exposed."
read -r -p "Continue? [y/N] " CONFIRM < /dev/tty
[[ "$CONFIRM" =~ ^[Yy]$ ]] || die "Cancelled."

apt-get update
apt-get install -y wireguard iptables curl
printf '%s' "$PRIVATE_KEY" | wg pubkey >/dev/null || die "PrivateKey is not a valid WireGuard key."
install -d -m 700 "$CONFIG_DIR"
if [[ -f "$CONFIG_FILE" ]]; then
  BACKUP_FILE="$CONFIG_FILE.backup.$(date +%Y%m%d-%H%M%S)"
  cp -a "$CONFIG_FILE" "$BACKUP_FILE"
  info "Previous config backed up to $BACKUP_FILE"
fi
if systemctl is-active --quiet wg-quick@wg0 2>/dev/null; then
  systemctl stop wg-quick@wg0
elif ip link show wg0 >/dev/null 2>&1; then
  wg-quick down wg0 || true
fi

TMP_FILE="$(mktemp "$CONFIG_DIR/.wg0.conf.XXXXXX")"
chmod 600 "$TMP_FILE"
{
  echo "[Interface]"
  printf 'PrivateKey = %s\n' "$PRIVATE_KEY"
  printf 'Address = %s\n' "$ADDRESS"
  [[ -n "$DNS" ]] && printf 'DNS = %s\n' "$DNS"
  [[ -n "$MTU" ]] && printf 'MTU = %s\n' "$MTU"
  echo "FwMark = 51820"
  echo "PostUp = iptables -t mangle -A OUTPUT -p tcp --sport $SSH_PORT -j MARK --set-mark 51820"
  echo "PostUp = iptables -t mangle -A OUTPUT -p tcp --dport $SSH_PORT -j MARK --set-mark 51820"
  echo "PostUp = ip6tables -t mangle -A OUTPUT -p tcp --sport $SSH_PORT -j MARK --set-mark 51820"
  echo "PostUp = ip6tables -t mangle -A OUTPUT -p tcp --dport $SSH_PORT -j MARK --set-mark 51820"
  echo "PostDown = iptables -t mangle -D OUTPUT -p tcp --sport $SSH_PORT -j MARK --set-mark 51820"
  echo "PostDown = iptables -t mangle -D OUTPUT -p tcp --dport $SSH_PORT -j MARK --set-mark 51820"
  echo "PostDown = ip6tables -t mangle -D OUTPUT -p tcp --sport $SSH_PORT -j MARK --set-mark 51820"
  echo "PostDown = ip6tables -t mangle -D OUTPUT -p tcp --dport $SSH_PORT -j MARK --set-mark 51820"
  echo
  echo "[Peer]"
  printf 'PublicKey = %s\n' "$PEER_PUBLIC_KEY"
  printf 'AllowedIPs = %s\n' "$ALLOWED_IPS"
  printf 'Endpoint = %s\n' "$ENDPOINT"
  [[ -n "$PERSISTENT_KEEPALIVE" ]] && printf 'PersistentKeepalive = %s\n' "$PERSISTENT_KEEPALIVE"
} > "$TMP_FILE"
unset PRIVATE_KEY
chown root:root "$TMP_FILE"
mv -f "$TMP_FILE" "$CONFIG_FILE"
TMP_FILE=""
chmod 600 "$CONFIG_FILE"

# Start through systemd (not `wg-quick up`) so `systemctl stop/restart` work afterwards.
if ! systemctl start wg-quick@wg0; then
  echo "WireGuard activation failed." >&2
  journalctl -u wg-quick@wg0 -n 20 --no-pager >&2 || true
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
info "wg0 is active and enabled at boot."
info "Status: sudo /usr/local/sbin/wg0-status"
info "Keep this SSH session open and test a SECOND SSH login before closing it."
if [[ -n "$BACKUP_FILE" ]]; then info "Previous config backup: $BACKUP_FILE"; fi
}

main "$@" < /dev/null; exit
