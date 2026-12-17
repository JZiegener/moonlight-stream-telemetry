# shellcheck shell=bash
# Shared by client/setup.sh and server/setup.sh. They set REPO_DIR first.

load_settings() {
    if [[ "$(id -u)" -ne 0 ]]; then
        echo "ERROR: needs root. Run it with sudo." >&2
        exit 1
    fi
    if [[ ! -f "${REPO_DIR}/settings.env" ]]; then
        echo "ERROR: copy settings.env.example to settings.env and set your addresses." >&2
        exit 1
    fi
    if grep -qF '=192.0.2.' "${REPO_DIR}/settings.env" || grep -qF '//192.0.2.' "${REPO_DIR}/settings.env"; then
        echo "ERROR: settings.env still has example addresses (192.0.2.x)." >&2
        exit 1
    fi
    # shellcheck source=settings.env.example
    source "${REPO_DIR}/settings.env"
    : "${GATEWAY_ADDRESS:?}" "${SERVER_ADDRESS:?}" "${PROMETHEUS_WRITE_URL:?}" "${LOKI_PUSH_URL:?}"
}

# Installs Alloy if it's missing, then the given config and the addresses.
install_alloy() {
    local config="$1" key
    if command -v alloy >/dev/null; then
        echo "==> Alloy is already installed."
    else
        echo "==> Installing Alloy from the Grafana apt repo..."
        apt-get update -qq
        apt-get install -y -qq curl ca-certificates
        # The key is ASCII-armored; apt only reads armored keys named *.asc.
        curl --connect-timeout 10 --max-time 300 -fsSL https://apt.grafana.com/gpg.key \
            -o /usr/share/keyrings/grafana.asc
        echo "deb [signed-by=/usr/share/keyrings/grafana.asc] https://apt.grafana.com stable main" \
            > /etc/apt/sources.list.d/grafana.list
        apt-get update -qq
        apt-get install -y -qq alloy
    fi

    if ! cmp -s "$config" /etc/alloy/config.alloy; then
        echo "==> Installing /etc/alloy/config.alloy (any old one is kept as config.alloy.bak)..."
        install -b -S .bak -m 0644 "$config" /etc/alloy/config.alloy
    fi

    echo "==> Writing the addresses to /etc/default/alloy..."
    for key in GATEWAY_ADDRESS SERVER_ADDRESS PROMETHEUS_WRITE_URL LOKI_PUSH_URL; do
        sed -i "/^${key}=/d" /etc/default/alloy
        echo "${key}=${!key}" >> /etc/default/alloy
    done
    # Turn off usage reporting to Grafana Labs, unless you set your own arguments.
    sed -i 's|^CUSTOM_ARGS=""$|CUSTOM_ARGS="--disable-reporting"|' /etc/default/alloy
}

start_alloy() {
    echo "==> Starting Alloy..."
    systemctl enable alloy
    systemctl restart alloy
}
