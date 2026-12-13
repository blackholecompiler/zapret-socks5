#!/bin/sh

set -e

ZAPRET=/opt/zapret
PORT="${SOCKS_PORT:-1080}"

if [ -d "$ZAPRET/config" ]; then
  echo "[entrypoint] ERROR : $ZAPRET/config is a directory."
  echo "[entrypoint] if you mount ./config create it as a FILE first : cp config.default config"
  exit 1
fi

if [ ! -f "$ZAPRET/config" ]; then
  echo "[entrypoint] no config found, using config.default"
  cp "$ZAPRET/config.default" "$ZAPRET/config"
fi

echo "[entrypoint] starting zapret (nfqws)"
"$ZAPRET/init.d/sysv/zapret" start

cleanup() {
  echo "[entrypoint] stopping"
  "$ZAPRET/init.d/sysv/zapret" stop || true
  [ -n "${SOCKS_PID:-}" ] && kill "$SOCKS_PID" 2>/dev/null || true
}

trap cleanup TERM INT

if [ -n "${SOCKS_USER:-}" ]; then
  microsocks -i 0.0.0.0 -p "$PORT" -u "$SOCKS_USER" -P "${SOCKS_PASSWORD:-}" "$@" &
else
  microsocks -i 0.0.0.0 -p "$PORT" "$@" &
fi
SOCKS_PID=$!

echo "[entrypoint] SOCKS5 proxy listening on 0.0.0.0:$PORT"

rc=0
wait "$SOCKS_PID" || rc=$?
exit $rc
