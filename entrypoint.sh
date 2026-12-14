#!/bin/sh

set -e

ZAPRET=/opt/zapret2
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

echo "[entrypoint] starting zapret2 (nfqws2)"
"$ZAPRET/init.d/sysv/zapret2" start

cleanup() {
  echo "[entrypoint] stopping"
  "$ZAPRET/init.d/sysv/zapret2" stop || true
  [ -n "${SOCKS_PID:-}" ] && kill "$SOCKS_PID" 2>/dev/null || true
}

trap cleanup TERM INT

# gost socks5 : TCP + UDP (UDP ASSOCIATE and gost<->gost UDP-over-TCP).
# udpBufferSize=65535 : QUIC datagrams ; notls=true : standard SOCKS5 negotiation
GOST_OPTS="udp=true&udpBufferSize=65535&notls=true"

if [ -n "${SOCKS_USER:-}" ]; then
  gost -L "socks5://${SOCKS_USER}:${SOCKS_PASSWORD:-}@0.0.0.0:${PORT}?${GOST_OPTS}" &
else
  gost -L "socks5://0.0.0.0:${PORT}?${GOST_OPTS}" &
fi
SOCKS_PID=$!

echo "[entrypoint] SOCKS5 proxy (TCP + UDP) listening on 0.0.0.0:$PORT"

rc=0
wait "$SOCKS_PID" || rc=$?
exit $rc
