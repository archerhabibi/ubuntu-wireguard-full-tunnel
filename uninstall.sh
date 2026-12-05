#!/usr/bin/env bash
set -Eeuo pipefail
[[ $EUID -eq 0 ]] || { echo "Run with sudo."; exit 1; }
if systemctl is-active --quiet wg-quick@wg0 2>/dev/null; then systemctl stop wg-quick@wg0
elif ip link show wg0 >/dev/null 2>&1; then wg-quick down wg0 || true; fi
systemctl disable wg-quick@wg0 2>/dev/null || true
rm -f /etc/wireguard/wg0.conf
echo "wg0 stopped, disabled, and config removed."
echo "Timestamped backups and WireGuard packages were preserved."
echo "Optional package removal: apt-get purge wireguard wireguard-tools"
