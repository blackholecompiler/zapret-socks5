# AGENTS.md

## Working agreement

The owner runs tests on GitHub Actions or a separate deployment. Do not run
tests, syntax checks, builds, containers or firewall commands on the owner's
machine unless explicitly authorized. Review source locally and put automated
checks in GitHub Actions. The owner pushes the branch and shares results.

## Architecture

One Debian Bookworm container runs gost and bol-van/zapret2. gost originates
traffic inside the container. nftables sends selected packets to nfqws2 via
NFQUEUE. Keep bridge networking and `NET_ADMIN` as the only added capability.
Never use host networking or privileged mode. Compose publishes TCP on
127.0.0.1 by default. Plain SOCKS5 has no transport encryption.

- `Dockerfile` downloads official prebuilt archives for linux/amd64 and
  linux/arm64. The runtime includes nfqws2, mdig, ip2net, Lua, SysV scripts,
  blockcheck2.d, blockcheck2.sh, gost and an HTTP/3-capable static curl.
  Keep hexdump (bsdextrautils), DNS tools, nc, flock, procps and tini.
- `entrypoint.sh` is POSIX sh under tini. It prepares the config, starts
  zapret2, checks readiness, starts gost and watches both services. Keep
  `udp=true&udpBufferSize=65535&notls=true`. Set both credentials or neither.
  URL-encode credentials before putting them in the listener URL.
- `zapret-ready` checks the process, queue binding where procfs exposes it,
  and nftables rules. The image healthcheck also checks the SOCKS port.
  Docker restart policies require process exit to restart a failed service.
- `config` is the Compose bind mount. `config.default` is the image fallback.
  Apply shared default changes to both files, preserving any user edits.
  SysV functions already load zapret-lib.lua, zapret-antidpi.lua and
  zapret-auto.lua. Avoid duplicating them in NFQWS2_OPT.
- `blockcheck` uses Bash to wrap /opt/zapret2/blockcheck2.sh. It suspends
  zapret2 while gost continues serving. Keep /run/blockcheck.lock exclusive
  across stop, scan and restart. Never pass the lock to a background daemon.
  `blockcheck-status` reads that lock and /opt/zapret2/tmp/blockcheck2.log.
  In batch mode enable TLS 1.3 explicitly with ENABLE_HTTPS_TLS13=1.
- The old zapret v1 tpws prerequisite does not apply to blockcheck2 on Linux.
  Preserve CI assertions for nfqws2, mdig, ip2net, Lua and scan startup.
- SOCKS5 UDP ASSOCIATE uses a dynamic UDP port. For Docker port mapping
  use a client-side gost relay over TCP as described in README.md.
- Keep .env private and the .dockerignore build-context allowlist current.

## Releases and testing

Update ZAPRET2_TAG and ZAPRET2_SHA256 together in the Dockerfile. For
GOST_VERSION and CURL_VERSION update both architecture checksums too.
CI resolves the upstream zapret2 release and its asset digest together.
Pushes to main/master and manual builds publish both the release tag and
latest to GHCR. Daily polling skips a release tag already published.

.github/workflows/docker.yml runs syntax checks and native amd64 and arm64
builds. .github/scripts/smoke.sh runs the runtime checks and invokes
.github/scripts/udp_check.py for the gost UDP tunnel. Keep diagnostics
available for failures. The scanner smoke check disables external protocol
scans. Queue activity verifies packet delivery to NFQUEUE. Only the owner’s
target network can establish which strategies work there.
