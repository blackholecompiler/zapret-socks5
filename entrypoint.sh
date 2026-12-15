#!/bin/sh
set -eu

ZAPRET=/opt/zapret2
PORT="${SOCKS_PORT:-1080}"
INIT="$ZAPRET/init.d/sysv/zapret2"
SOCKS_PID=

if [ -d "$ZAPRET/config" ]; then
  echo "[entrypoint] $ZAPRET/config must be a file. Create ./config from config.default." >&2
  exit 1
fi
if [ ! -f "$ZAPRET/config" ]; then
  cp "$ZAPRET/config.default" "$ZAPRET/config"
fi

# Encode bytes individually so URL delimiters in credentials stay literal.
userinfo() {
  printf '%s' "$1" | od -An -v -tx1 | awk '{for (i=1; i<=NF; i++) printf "%%%s", $i}'
}

AUTH=
if [ -n "${SOCKS_USER:-}" ] && [ -n "${SOCKS_PASSWORD:-}" ]; then
  AUTH="$(userinfo "$SOCKS_USER"):$(userinfo "$SOCKS_PASSWORD")@"
elif [ -n "${SOCKS_USER:-}${SOCKS_PASSWORD:-}" ]; then
  echo "[entrypoint] Set both SOCKS_USER and SOCKS_PASSWORD or leave both empty." >&2
  exit 1
fi

cleanup() {
  trap '' TERM INT
  if [ -n "${SOCKS_PID:-}" ]; then
    kill "$SOCKS_PID" 2>/dev/null || true
    wait "$SOCKS_PID" || true
  fi
  "$INIT" stop || true
}
trap cleanup EXIT
trap 'exit 0' TERM INT

echo "[entrypoint] starting zapret2"
"$INIT" start
attempt=0
until zapret-ready; do
  attempt=$((attempt + 1))
  if [ "$attempt" -ge 10 ]; then
    echo "[entrypoint] nfqws2 or nftables queue unavailable" >&2
    exit 1
  fi
  sleep 1
done

GOST_OPTS="udp=true&udpBufferSize=65535&notls=true"
gost -L "socks5://${AUTH}0.0.0.0:${PORT}?${GOST_OPTS}" &
SOCKS_PID=$!

# Docker restart policies act on process exit, not an unhealthy status.
while kill -0 "$SOCKS_PID" 2>/dev/null; do
  sleep 5 &
  wait "$!"
  if ! zapret-ready && ! { sleep 1 && zapret-ready; }; then
    echo "[entrypoint] lost nfqws2 or nftables queue, shutting down" >&2
    exit 1
  fi
done
wait "$SOCKS_PID"
