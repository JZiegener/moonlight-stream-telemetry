#!/usr/bin/env bash
# Sets up the streaming server (Debian or Ubuntu, with Sunshine installed):
#   - Sunshine's log in /var/log/sunshine, where Alloy can read it
#   - MangoHud frame logs for every game, in /var/log/mangohud
#   - GPU load, for AMD cards
#   - Alloy, with server/config.alloy
# Run it with sudo from the account that runs Sunshine and the games:
#   sudo server/setup.sh
# Safe to run again. Log out and back in afterwards.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=common.sh
source "${REPO_DIR}/common.sh"

load_settings
GAME_USER="${SUDO_USER:-}"
if [[ -z "$GAME_USER" || "$GAME_USER" == root ]]; then
    echo "ERROR: run it with sudo from the account that runs Sunshine." >&2
    exit 1
fi
USER_HOME="$(getent passwd "$GAME_USER" | cut -d: -f6)"
USER_GROUP="$(id -gn "$GAME_USER")"

# ---- Sunshine log, outside the home folder so Alloy can read it ----
echo "==> Moving Sunshine's log to /var/log/sunshine..."
echo "d /var/log/sunshine 0755 ${GAME_USER} ${USER_GROUP} -" > /etc/tmpfiles.d/sunshine-log.conf
systemd-tmpfiles --create /etc/tmpfiles.d/sunshine-log.conf

SUNSHINE_CONF="${USER_HOME}/.config/sunshine/sunshine.conf"
LOG_PATH_LINE="log_path = /var/log/sunshine/sunshine.log"
if [[ ! -f "$SUNSHINE_CONF" ]]; then
    echo "WARNING: ${SUNSHINE_CONF} not found. Add this line to Sunshine's config yourself:" >&2
    echo "    ${LOG_PATH_LINE}" >&2
elif ! grep -qxF "$LOG_PATH_LINE" "$SUNSHINE_CONF"; then
    sed -i '/^log_path[[:space:]]*=/d' "$SUNSHINE_CONF"
    printf '\n%s\n' "$LOG_PATH_LINE" >> "$SUNSHINE_CONF"
fi

# ---- MangoHud frame logs ----
# About 30 MB per hour of play, deleted after 7 days.
MANGOHUD_DIR="/var/log/mangohud"
# Log every frame (log_interval=0), starting 1 s after the game starts. The
# overlay is empty and transparent rather than hidden: with no_display,
# MangoHud 0.8 never starts logging.
MANGOHUD_CONFIG="legacy_layout=0,alpha=0,background_alpha=0,log_interval=0,autostart_log=1,output_folder=${MANGOHUD_DIR}"
STEAM="com.valvesoftware.Steam"
LUTRIS="net.lutris.Lutris"

echo "==> Turning on MangoHud frame logs in ${MANGOHUD_DIR}..."
echo "d ${MANGOHUD_DIR} 0755 ${GAME_USER} ${USER_GROUP} 7d" > /etc/tmpfiles.d/mangohud-log.conf
systemd-tmpfiles --create /etc/tmpfiles.d/mangohud-log.conf
apt-get update -qq
apt-get install -y -qq mangohud python3-vdf

# Every Vulkan game started from the desktop.
for line in "MANGOHUD=1" "MANGOHUD_CONFIG=${MANGOHUD_CONFIG}"; do
    sed -i "/^${line%%=*}=/d" /etc/environment
    echo "$line" >> /etc/environment
done

has_flatpak() {
    command -v flatpak >/dev/null && flatpak info --system "$1" >/dev/null 2>&1
}

# Steam and Lutris Flatpaks also need MangoHud inside the sandbox, and access
# to the log folder. The extension has to match Steam's runtime branch: run this
# script again after a Steam update moves it to a new one.
if has_flatpak "$STEAM"; then
    branch="$(flatpak info --system "$STEAM" | awk -F/ '/Runtime:/ {print $NF}')"
    flatpak install --system -y flathub "org.freedesktop.Platform.VulkanLayer.MangoHud//${branch}"
    flatpak override --system --filesystem="$MANGOHUD_DIR" \
        --env=MANGOHUD=1 --env="MANGOHUD_CONFIG=${MANGOHUD_CONFIG}" "$STEAM"
    install -m 0755 "${REPO_DIR}/server/steam-mangohud-launch-options.py" \
        /usr/local/bin/steam-mangohud-launch-options
    echo "    For OpenGL games, run steam-mangohud-launch-options while Steam is closed."
fi
if has_flatpak "$LUTRIS"; then
    flatpak override --system --filesystem="$MANGOHUD_DIR" "$LUTRIS"
fi

# ---- GPU load (AMD) ----
mkdir -p /var/lib/node_exporter/textfile_collector
if grep -qsx 0x1002 /sys/class/drm/card*/device/vendor; then
    echo "==> Installing the AMD GPU collector..."
    install -m 0755 "${REPO_DIR}/server/amdgpu-textfile.sh" /usr/local/bin/amdgpu-textfile.sh
    install -m 0644 "${REPO_DIR}/server/amdgpu-textfile.service" \
        "${REPO_DIR}/server/amdgpu-textfile.timer" /etc/systemd/system/
    systemctl daemon-reload
    systemctl enable --now amdgpu-textfile.timer
else
    echo "    No AMD GPU found, so the dashboard's GPU load line will be empty."
fi

# ---- Alloy ----
install_alloy "${REPO_DIR}/server/config.alloy"
start_alloy
sleep 5
echo "    Alloy: $(systemctl is-active alloy || true)"
echo "==> Done. Log out and back in, so Sunshine and your games pick this up."
