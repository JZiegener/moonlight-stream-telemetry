#!/usr/bin/env bash
# Sets up the Moonlight client (Debian or Ubuntu): installs Alloy with
# client/config.alloy, then checks that data reaches Prometheus.
#   sudo client/setup.sh
# Safe to run again.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=common.sh
source "${REPO_DIR}/common.sh"

load_settings
install_alloy "${REPO_DIR}/client/config.alloy"
usermod -aG systemd-journal alloy    # to read Moonlight's log
start_alloy

echo "==> Waiting 20 s for the first data..."
sleep 20

query() {
    curl -s --max-time 10 "${PROMETHEUS_WRITE_URL%/api/v1/write}/api/v1/query" --data-urlencode "query=$1" \
        | python3 -c 'import json, sys; print(" ".join(r["value"][1] for r in json.load(sys.stdin)["data"]["result"]))' 2>/dev/null \
        || true
}
echo "    Alloy:        $(systemctl is-active alloy || true)"
echo "    Wi-Fi signal: $(query 'node_wifi_station_signal_dbm{host="client"}') dBm"
echo "    Gateway ping: $(query 'probe_icmp_duration_seconds{host="client",target="gateway",phase="rtt"}') s"
echo "    Server ping:  $(query 'probe_icmp_duration_seconds{host="client",target="server",phase="rtt"}') s"
echo
echo "    Each line should show a value. If one is empty: journalctl -u alloy -n 30"
