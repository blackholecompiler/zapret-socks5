# zapret-socks5

A tiny Docker container that exposes a **SOCKS5 proxy** whose traffic is passed
through [bol-van/zapret](https://github.com/bol-van/zapret) (`nfqws`) to bypass
DPI. Everything runs inside one isolated container — no changes to the host
network setup.

- zapret `nfqws` (latest release, prebuilt binaries) — packet desynchronization
- [gost](https://github.com/go-gost/gost) — SOCKS5 server with UDP support
- no shadowsocks, no encryption layer — just SOCKS5 in, DPI-bypassed traffic out

How it works: `microsocks` receives your connections and originates new ones
from inside the container. Those packets hit the container's own netfilter
`OUTPUT` chain, get queued to `nfqws`, and are desynchronized there. No routing
or forwarding is involved, so the only capability needed is `NET_ADMIN`.

## Quick start

```sh
docker compose up -d --build
```

Or pull the prebuilt image from GHCR (see [CI](#ci--docker-image)):

```sh
docker pull ghcr.io/<owner>/zapret-socks5:latest
```

Test it:

```sh
curl --socks5-hostname 127.0.0.1:1080 https://ifconfig.me
```

The proxy is published on `127.0.0.1:${SOCKS_PORT:-1080}`. Point any
SOCKS5-capable client at it (browser, sing-box, xray, curl, proxychains, ...).
TCP works everywhere; for UDP (QUIC/HTTP3) see [UDP / QUIC](#udp--quic).

## UDP / QUIC

The SOCKS5 server supports UDP ASSOCIATE. Whether UDP works out of the box
depends on where your client is:

- **client on the Docker host or a routed network** — standard UDP ASSOCIATE
  works directly: the UDP relay port returned by the server is reachable.
- **remote client behind Docker port-mapping** — the relay port is random and
  not published, so standard UDP can't reach it. Run a gost relay on the
  client box instead; it tunnels UDP inside the SOCKS5 TCP connection
  (no extra ports, works through any NAT):

  ```sh
  gost -L "socks5://127.0.0.1:1081" -F "socks5://user:pass@<docker-host>:1080"
  ```

  Then point your proxy client (e.g. xray's socks outbound) at
  `127.0.0.1:1081` and route UDP for the target domains there too. The
  container's zapret UDP strategies (e.g. `--filter-udp=443` for QUIC) then
  apply to the player's HTTP/3 streams.

## Configuration

| file                | purpose                                                                                                                                  |
| ------------------- | ---------------------------------------------------------------------------------------------------------------------------------------- |
| `config`            | zapret config (mounted into the container). Restart the container after editing. `config.default` is the fallback baked into the image.  |
| `scripts/custom.d/` | optional custom zapret scripts (mounted into the container). Examples ship in the image at `/opt/zapret/init.d/custom.d.examples.linux`. |
| `.env`              | `SOCKS_PORT`, `SOCKS_USER`, `SOCKS_PASSWORD` (see `.env.example`)                                                                        |

If `SOCKS_USER` is set, the proxy requires username/password auth.

## blockcheck — finding working desync strategies

`blockcheck.sh` scans for DPI bypass methods that work for your provider.
It needs a clean environment (all bypass processes stopped), so use the
bundled wrapper which stops/restarts zapret around the test:

```sh
docker compose exec zapret-socks5 blockcheck
```

Long scans are best run detached in tmux (survives SSH disconnects):

```sh
tmux new -d -s zapret-scan 'docker compose exec zapret-socks5 blockcheck'
tmux attach -t zapret-scan        # live output whenever you like
```

All output is also logged to `/opt/zapret/tmp/blockcheck.log`. There is no
progress bar (the candidate list is hard-coded in blockcheck.sh and the scan
adaptively skips tests), but winners are printed live as
`!!!!! ... working strategy found ... !!!!!` and can be checked any time:

```sh
docker compose exec zapret-socks5 blockcheck-status   # winners + finished classes + active/idle
docker compose exec zapret-socks5 tail -f /opt/zapret/tmp/blockcheck.log
```

Note: the wrapper keeps zapret stopped while the scan runs — the proxy still
works, but without DPI bypass until the scan finishes and zapret restarts.

## Host requirements

`cap_add: NET_ADMIN` is already in `docker-compose.yml`. The **host kernel**
must have these netfilter modules (they are not container-specific):

- `nfnetlink_queue`, `xt_NFQUEUE` (or nftables `nft_queue`) — packet queueing
- `ip_set`, `iptable_filter` — used by zapret firewall rules

Works on `linux/amd64` and `linux/arm64`.

## CI / Docker image

`.github/workflows/docker.yml` builds and publishes to
`ghcr.io/<owner>/<repo>` on every push:

- image tags: the zapret release tag (e.g. `v72.13`) and `latest`
- platforms: `linux/amd64`, `linux/arm64`
- a daily scheduled run polls [bol-van/zapret](https://github.com/bol-van/zapret)
  releases and builds automatically when a new one appears (GitHub Actions
  cannot be event-triggered by another repository, so updates arrive with up
  to 24 h delay)
- before publishing, CI smoke-tests the image: container starts with
  `NET_ADMIN`, `nfqws` runs, the NFQUEUE firewall rule is applied, all three
  zapret binaries exist (so `blockcheck` works), HTTP/HTTPS through the
  SOCKS5 proxy succeed, auth works, and UDP relay over TCP carries traffic

Manual build with a specific zapret version:

```sh
docker compose build --build-arg ZAPRET_TAG=v72.13
```

## Why not vernette/ss-zapret?

That image bundles shadowsocks (as a poor man's SOCKS5: `ss-local` talking to
`ss-server` over loopback) and its `blockcheck.sh` is broken:

```
* checking prerequisites
/opt/zapret/nfq/nfqws or /opt/zapret/tpws/tpws or /opt/zapret/mdig/mdig is not available.
```

The cause: `blockcheck.sh` requires **all three** binaries (`nfqws`, `tpws`,
`mdig`) to be executable, but that image's Dockerfile only copies `nfqws`,
`mdig` and `ip2net` into `/opt/zapret` — `tpws` is never installed, so the
prerequisite check always fails before testing anything.

Workarounds if you still want to use that image:

```sh
# skip the tpws part of the scan
docker compose exec -e SKIP_TPWS=1 ss-zapret sh /opt/zapret/blockcheck.sh

# or drop the missing binary in (arch is linux-x86_64 or linux-arm64)
docker compose exec ss-zapret sh -c \
  'mkdir -p /opt/zapret/tpws && cd /tmp &&
   curl -sL https://github.com/bol-van/zapret/releases/download/v72.13/zapret-v72.13.tar.gz | tar xz &&
   cp zapret-v72.13/binaries/linux-x86_64/tpws /opt/zapret/tpws/tpws && chmod +x /opt/zapret/tpws/tpws'
```

This image ships `tpws` in the right place from the start, so `blockcheck`
works out of the box (tpws itself is disabled — see `TPWS_ENABLE=0`).

## Credits

- [bol-van/zapret](https://github.com/bol-van/zapret) — the DPI bypass itself
- [rofl0r/microsocks](https://github.com/rofl0r/microsocks) — SOCKS5 server
- [vernette/ss-zapret](https://github.com/vernette/ss-zapret) — the idea and the
  nfqws tuning in `config.default`
