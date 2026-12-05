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
