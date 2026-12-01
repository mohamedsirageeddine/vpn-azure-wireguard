#!/usr/bin/env bash
set -euo pipefail
TF_DIR="${1:-..}"
IP=$(terraform -chdir="$TF_DIR" output -raw public_ip)
printf '[vpn]\nvpn-server ansible_host=%s\n' "$IP" > inventory.ini
echo "inventory.ini -> $IP"
