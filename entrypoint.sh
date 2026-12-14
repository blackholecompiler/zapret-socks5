#!/usr/bin/env bash
set -euo pipefail

ZAPRET_DIR="/opt/zapret2"

# Fallback to config.default if user didn't mount a custom config
if [ ! -f "${ZAPRET_DIR}/config" ]; then
    cp "${ZAPRET_DIR}/config.default" "${ZAPRET_DIR}/config"
fi

# Start zapret2 (applies nftables rules + launches nfqws2)
"${ZAPRET_DIR}/init.d/sysv/zapret2" start

cleanup() {
    "${ZAPRET_DIR}/init.d/sysv/zapret2" stop || true
}
trap cleanup EXIT INT TERM

# Build gost SOCKS5 listener string
SOCKS_PORT="${SOCKS_PORT:-1080}"
if [ -n "${SOCKS_USER:-}" ] && [ -n "${SOCKS_PASSWORD:-}" ]; then
    LISTEN="socks5://${SOCKS_USER}:${SOCKS_PASSWORD}@0.0.0.0:${SOCKS_PORT}"
else
    LISTEN="socks5://0.0.0.0:${SOCKS_PORT}"
fi

exec gost -L "${LISTEN}"
