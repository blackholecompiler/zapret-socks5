# AGENTS.md

Instructions for agents (and humans) working on this repository.

## What this repo is

A minimal Docker image exposing a **SOCKS5 proxy** whose traffic is passed
through [bol-van/zapret](https://github.com/bol-van/zapret) `nfqws` to bypass
DPI. One container, `NET_ADMIN` capability only, no host network changes.

Components: zapret `nfqws` (packet desync) + [microsocks](https://github.com/rofl0r/microsocks)
(SOCKS5 server). No shadowsocks, no encryption — TCP SOCKS5 only.

## Layout

| path | purpose |
|---|---|
| `Dockerfile` | multi-stage, multi-arch (amd64/arm64). Build stage downloads a zapret release (prebuilt binaries — no compilation), builds microsocks from source, fetches a static curl. Runtime stage: alpine + ipset/iptables + assembled `/opt/zapret`. |
| `entrypoint.sh` | copies `config.default` → `config` if absent, starts zapret (`init.d/sysv/zapret start`), starts microsocks, cleans up on SIGTERM. |
| `blockcheck` | wrapper installed as `/usr/local/bin/blockcheck`: stops zapret, runs upstream `blockcheck.sh`, restarts zapret. |
| `config` / `config.default` | zapret config. `config` is the mounted live copy (compose), `config.default` is the fallback baked into the image. Based on vernette/ss-zapret's nfqws tuning. |
| `docker-compose.yml` | mounts `./config` and `./scripts/custom.d`, binds proxy to `127.0.0.1`, `cap_add: NET_ADMIN`, healthcheck on the socks port. |
| `.env.example` | `SOCKS_PORT`, `SOCKS_USER`, `SOCKS_PASSWORD`. `.env` is gitignored (may hold a password). |
| `.github/workflows/docker.yml` | CI: resolve newest zapret release → test → publish to GHCR. |

## Root cause investigation (already done — don't repeat)

The original idea came from [vernette/ss-zapret](https://github.com/vernette/ss-zapret).
Its `blockcheck.sh` fails with:

```
/opt/zapret/nfq/nfqws or /opt/zapret/tpws/tpws or /opt/zapret/mdig/mdig is not available.
```

Cause: `blockcheck.sh` (upstream bol-van/zapret) requires **all three** of
`nfqws`, `tpws`, `mdig` to be executable (an AND check, despite the "or" in the
message), but that image's Dockerfile copies only `nfqws`, `mdig`, `ip2net`
into `/opt/zapret` — `tpws` is never installed.

**Consequence for this repo:** `tpws` must always be shipped (even though
`TPWS_ENABLE=0` keeps it from running). The CI smoke test asserts all three
binaries exist — keep that assertion.

## Design decisions

* A local SOCKS server is enough: microsocks originates connections from inside
  the container, they hit the container netns `OUTPUT` chain, get NFQUEUED to
  nfqws and desynced there. No forwarding/routing needed.
* microsocks instead of shadowsocks `ss-local`+`ss-server` loopback — same
  function, far less machinery. No UDP ASSOCIATE support (TCP only) — accepted.
* zapret binaries come from official release tarballs (`binaries/<arch>/`),
  not compiled from source — fast, reproducible builds. `make -C zapret` is the
  fallback if a platform without prebuilts is ever needed.
* static [stunnel/static-curl](https://github.com/stunnel/static-curl) (musl
  build) instead of alpine curl — it has HTTP/3, so `blockcheck.sh` can run its
  QUIC tests. blockcheck needs an SSL-capable curl anyway (it greps `--version`
  for `OpenSSL`).
* `tpws` is included only to satisfy blockcheck's prerequisite check.
* `init.d` is pruned to `sysv` + `custom.d.examples.*` (the rest is for other
  init systems and is dead weight).

## Versions and where to bump them

* `Dockerfile` ARGs: `ALPINE_VERSION`, `ZAPRET_TAG`, `MICROSOCKS_TAG`, `CURL_VERSION`.
* `ZAPRET_TAG` is overridden by CI to the **newest** bol-van/zapret release on
  every build — the Dockerfile default is only used for manual/local builds.
* Image tags in GHCR: `<zapret tag>` (e.g. `v72.13`) and `latest`.
* The workflow polls bol-van/zapret releases **daily** (GitHub Actions cannot
  be event-triggered by another repo) and skips the build if that zapret tag is
  already published. Latency to a new zapret release: ≤ 24 h.

## Testing

CI (`.github/workflows/docker.yml`) runs, before publishing:

1. `sh -n` on the shell scripts + sourcing both config files.
2. Container smoke test with `--cap-add NET_ADMIN`: proxy port opens, the three
   zapret binaries exist (blockcheck regression), `nfqws` process runs,
   `iptables-save` shows an NFQUEUE rule, HTTP+HTTPS through the proxy succeed.
3. Auth smoke test: `SOCKS_USER`/`SOCKS_PASSWORD` accepted, wrong creds rejected.

Local testing (no DPI on the test network, so this only proves plumbing):

```sh
docker compose up -d --build
curl --socks5-hostname 127.0.0.1:1080 https://example.com
docker compose exec zapret-socks5 blockcheck   # full upstream scan
```

## Gotchas

* The host kernel must provide `nfnetlink_queue`, `xt_NFQUEUE`/`nft_queue`,
  `ip_set`, `iptable_filter`. Container module autoloading goes through the
  host; on hardened hosts run `modprobe` manually. CI does this explicitly.
* `./config` is a mounted **file** — it must exist before `docker compose up`
  (it is committed to the repo). If it's missing, Docker creates a directory
  and the entrypoint exits with a clear error.
* Keep entrypoint POSIX `sh` (alpine has no bash).
* Only `linux/amd64` and `linux/arm64` are supported (mapped to zapret's
  `linux-x86_64` / `linux-arm64` binary dirs and static-curl's `x86_64` / `aarch64`).
* The workflow publishes to `ghcr.io/${GITHUB_REPOSITORY,,}` with
  `GITHUB_TOKEN`. For Docker Hub, change the login step and image name.
* Repo default branch may be `master` or `main` — the workflow covers both.
