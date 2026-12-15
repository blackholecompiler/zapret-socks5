# zapret-socks5

Run a SOCKS5 proxy with [gost](https://github.com/go-gost/gost) and
[zapret2](https://github.com/bol-van/zapret2) in one Docker container.
gost opens connections from inside the container. The container's nftables
rules queue selected packets to `nfqws2`. The shipped profiles cover IPv4
TCP ports 80 and 443 and UDP port 443. Results depend on the network.

## Quick start

From a checkout with the included `config` file, pull and run the published image.

```sh
docker compose pull
docker compose up -d --no-build
```

To build from this checkout instead, use `docker compose up -d --build`.
The local build uses the release pinned in the Dockerfile. The published
image follows upstream releases through GitHub Actions.

Point your SOCKS5 client at **127.0.0.1:1080**. Compose publishes the TCP
port on localhost only. A successful request shows that the proxy works.
It cannot establish whether a strategy works on a particular ISP.

```sh
curl --socks5-hostname 127.0.0.1:1080 https://example.com
```

### Host requirements

- Linux containers on amd64 or arm64, Docker and Docker Compose v2.
- Kernel support for nftables and NFQUEUE (`nf_tables`, `nfnetlink_queue`,
  `nft_queue` and their dependencies).
- Compose adds `NET_ADMIN` in the container's network namespace. Keep bridge
  networking. Host networking would put the rules in the host namespace.

## Configuration

| File | Purpose |
| --- | --- |
| `config` | Live zapret2 shell configuration mounted at `/opt/zapret2/config`. Must exist before Compose starts. |
| `config.default` | Fallback copied on first startup when no config is mounted. |
| `scripts/custom.d/` | Optional trusted scripts mounted at `/opt/zapret2/init.d/sysv/custom.d`. |
| `.env` | Optional port and authentication settings. Copy `.env.example` to get started. |

Set `SOCKS_PORT` to change the listener and published port together. Set
both `SOCKS_USER` and `SOCKS_PASSWORD` to require authentication. Leave both
empty for anonymous access. The container refuses to start with just one
value. Enter literal credentials and use single quotes in `.env` for values
containing Compose interpolation characters such as `$`.

SOCKS5 here provides no transport encryption. Keep the listener private.
Other containers on the same Docker network may reach it directly.
Treat the mounted config and custom scripts as trusted code.

After changing a bind-mounted file or `.env`, recreate the container with
`docker compose up -d --force-recreate`. The image expects nfqws2 and
nftables queue rules to be enabled. It checks them before starting gost and
periodically thereafter. Persistent loss of either makes the container exit
so Compose's `unless-stopped` policy can restart it. Docker health also
checks the local SOCKS TCP listener.

## UDP and QUIC

gost supports SOCKS5 UDP ASSOCIATE. A client must be able to reach the
dynamically assigned UDP relay address and port. Publishing the SOCKS TCP
port alone does not provide that access through Docker NAT.

For a client behind port mapping, run a second gost on the client to tunnel
UDP over the SOCKS5 TCP connection. This example assumes the published port
is available at `127.0.0.1:1080`, directly or through a private tunnel.

```sh
gost -L 'socks5://127.0.0.1:1081?udp=true&udpBufferSize=65535&notls=true' \
     -F 'socks5://127.0.0.1:1080'
```

Point the client at `127.0.0.1:1081` and enable UDP in the client. If the
upstream proxy requires authentication, supply credentials in the upstream
gost configuration. See the [gost SOCKS5 options](https://gost.run/en/reference/handlers/socks5/).

## Blockcheck

**During a scan the proxy stays available without normal zapret2 processing.**
Run this on the target network when that interruption is acceptable.

```sh
docker compose exec zapret-socks5 blockcheck
```

The wrapper stops zapret2, runs upstream `blockcheck2.sh`, records stdout
and stderr, then starts zapret2 again. An exclusive lock prevents overlapping
scans and suspends the daemon check during the scan. Use a second terminal
to check activity, results and the latest output.

```sh
docker compose exec zapret-socks5 blockcheck-status
docker compose exec zapret-socks5 tail -f /opt/zapret2/tmp/blockcheck2.log
```

The next scan replaces the log. Recreating the container discards it.
For long interactive sessions, run the scan in tmux. In batch mode set
`ENABLE_HTTPS_TLS13=1` explicitly to include TLS 1.3. The image includes
[static curl](https://github.com/stunnel/static-curl) with HTTP/3 support.

## Builds and CI

[GitHub Actions](.github/workflows/docker.yml) resolves the zapret2 release
and archive SHA-256 from GitHub on pushes to main or master, manual runs,
and a daily schedule. Scheduled builds skip already published tags.
The Dockerfile verifies all three release archives before extracting them.

Native amd64 and arm64 jobs check startup, blockcheck prerequisites and
restart, HTTP and HTTPS queue activity, SOCKS authentication, UDP over TCP,
and shutdown after daemon failure. They do not measure ISP-specific results.
After both jobs pass, the workflow publishes the release tag and `latest`
to `ghcr.io/blackholecompiler/zapret-socks5`. A manual run with a specific
release also updates `latest`.

To override the pinned zapret2 version locally, supply the matching archive
digest from the [release assets](https://github.com/bol-van/zapret2/releases)
as 64 hex characters without the `sha256:` prefix.

```sh
docker compose build --build-arg ZAPRET2_TAG="$TAG" --build-arg ZAPRET2_SHA256="$SHA256"
```

Inspired by [vernette/ss-zapret](https://github.com/vernette/ss-zapret).
