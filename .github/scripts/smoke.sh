#!/bin/bash
set -euo pipefail

image=zapret-socks5:test
cleanup() {
  local rc=$?
  set +e
  if [[ -n ${relay_pid:-} ]]; then kill "$relay_pid"; fi
  if (( rc != 0 )); then
    for name in test test-auth; do
      docker logs "$name"
      docker exec "$name" nft list ruleset
      docker exec "$name" cat /proc/net/netfilter/nfnetlink_queue
      docker exec "$name" blockcheck-status
    done
  fi
  docker rm -f test test-auth >/dev/null
}
trap cleanup EXIT

ready() {
  for i in {1..30}; do
    if docker exec "$1" ss -H -ltn 'sport = :1080' | grep -q LISTEN && docker exec "$1" zapret-ready; then
      return 0
    fi
    sleep 1
  done
  return 1
}

# Field 8 is the kernel's per-queue packet ID sequence.
queued() {
  docker exec test awk '{n += $8} END {if (!NR) exit 1; print n}' /proc/net/netfilter/nfnetlink_queue
}

echo '::group::Default config and blockcheck prerequisites'
docker run -d --name test --cap-add NET_ADMIN -p 127.0.0.1:1080:1080 "$image"
ready test
docker exec test sh -ec '
  cd /opt/zapret2
  for file in nfq2/nfqws2 mdig/mdig ip2net/ip2net blockcheck2.sh init.d/sysv/zapret2; do
    test -x "$file"
  done
  for file in lua/zapret-lib.lua lua/zapret-antidpi.lua lua/zapret-auto.lua; do
    test -s "$file"
  done
  curl --version
  curl --version | grep -w HTTP3
  curl --version | grep OpenSSL
  command -v hexdump
'
# Run actual upstream initialization and cleanup, without scanning external targets.
docker exec -e BATCH=1 -e SKIP_DNSCHECK=1 -e DOMAINS=example.com -e IPVS=4 \
  -e ENABLE_HTTP=0 -e ENABLE_HTTPS_TLS12=0 -e ENABLE_HTTPS_TLS13=0 -e ENABLE_HTTP3=0 \
  test timeout 60 blockcheck
docker exec test grep -F '* SUMMARY' /opt/zapret2/tmp/blockcheck2.log
docker exec test blockcheck-status | grep -F 'state       : idle'
ready test
echo '::endgroup::'

echo '::group::Concurrent and interrupted scans'
# Substitute a waiting scanner only in this disposable container. Exercise
# the real wrapper, lock, watchdog and SysV scripts without a live scan.
docker exec -i test sh -c 'cat > /opt/zapret2/blockcheck2.sh' <<'SCANNER'
#!/bin/sh
echo "!!!!! http: working strategy found for ipv4 example.com : fixture !!!!!"
echo "https: fixture strategy for ipv4 example.com not found" >&2
exec sleep 45
SCANNER
docker exec -d test bash -c 'echo $$ >/run/wrapper.pid; exec blockcheck'
for i in {1..15}; do
  if docker exec test blockcheck-status | grep -Fq 'classes done: 2'; then break; fi
  sleep 1
done
status=$(docker exec test blockcheck-status)
echo "$status"
grep -F 'classes done: 2' <<< "$status"
grep -F 'state       : active' <<< "$status"
if docker exec test pgrep -x nfqws2; then exit 1; fi
docker exec test zapret-ready
if output=$(docker exec test timeout 5 blockcheck 2>&1); then exit 1; fi
grep -F 'Another blockcheck is running' <<< "$output"
docker exec test sh -c 'kill -TERM "$(cat /run/wrapper.pid)"'
for i in {1..10}; do
  if docker exec test blockcheck-status | grep -Fq 'state       : idle'; then break; fi
  sleep 1
done
docker exec test blockcheck-status | grep -F 'state       : idle'
ready test
echo '::endgroup::'

echo '::group::HTTP and HTTPS with queue activity'
for scheme in http https; do
  before=$(queued)
  curl -fsS --max-time 30 --socks5-hostname 127.0.0.1:1080 "$scheme://example.com" -o /dev/null
  after=$(queued)
  echo "$scheme queue sequence: $before -> $after"
  (( after > before ))
done
# Exercise local DNS resolution and TLS 1.3, as used by curl --socks5.
curl -fsSI --max-time 30 --tlsv1.3 --socks5 127.0.0.1:1080 https://example.com -o /dev/null
echo '::endgroup::'

echo '::group::UDP over TCP through the published SOCKS port'
gateway=$(docker network inspect bridge -f '{{(index .IPAM.Config 0).Gateway}}')
docker cp test:/usr/local/bin/gost "$RUNNER_TEMP/gost"
"$RUNNER_TEMP/gost" -L "udp://127.0.0.1:15353/${gateway}:9999" -F socks5://127.0.0.1:1080 &
relay_pid=$!
python3 .github/scripts/udp_check.py
kill "$relay_pid"
relay_pid=
echo '::endgroup::'

echo '::group::Mounted config and authentication'
if output=$(timeout 10 docker run --rm -e SOCKS_PASSWORD=only "$image" 2>&1); then
  echo 'proxy started with incomplete credentials' >&2
  exit 1
fi
grep -F 'Set both SOCKS_USER and SOCKS_PASSWORD' <<< "$output"
password='p@ss:/?#%&+'
docker run -d --name test-auth --cap-add NET_ADMIN -p 127.0.0.1:1081:1080 \
  --mount "type=bind,src=$PWD/config,dst=/opt/zapret2/config,readonly" \
  -e SOCKS_USER=user -e SOCKS_PASSWORD="$password" "$image"
ready test-auth
proxy=(curl -fsS --max-time 20 --socks5-hostname 127.0.0.1:1081 https://example.com -o /dev/null)
"${proxy[@]}" --proxy-user "user:$password"
if "${proxy[@]}" --proxy-user wrong:creds || "${proxy[@]}"; then
  echo 'proxy accepted invalid or absent credentials' >&2
  exit 1
fi
echo '::endgroup::'

echo '::group::Watchdog stops the proxy after daemon failure'
docker exec test pkill -KILL -x nfqws2
rc=$(timeout 20 docker wait test)
[[ "$rc" == 1 ]]
docker logs test 2>&1 | grep -F 'lost nfqws2'
echo '::endgroup::'
