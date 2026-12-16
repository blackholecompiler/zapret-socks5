FROM debian:bookworm-slim AS build

ARG TARGETARCH
ARG ZAPRET2_TAG=v1.0.9
ARG ZAPRET2_SHA256=00144e38f19ad1a82e5671310fcf854f0a27a7af3a17e2038b027336eb8caac6
ARG GOST_VERSION=3.3.3
ARG CURL_VERSION=8.24.0

RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl xz-utils

WORKDIR /tmp
# Check each archive before extracting it. CI resolves the zapret2 tag and
# asset digest together. Update the other pins when bumping gost or curl.
RUN set -eu; \
    case "$TARGETARCH" in \
      amd64) arch=linux-x86_64; curl_arch=x86_64; \
        gost_sha=f4c1255dc892a7014c0ad6e5f1c3573108f7bea4403f04f21873406ab58aa666; \
        curl_sha=baedef270fcafd7aa5cbf45a53848ac50d8ad26478a205bc1eb5c0c79155b7a6 ;; \
      arm64) arch=linux-arm64; curl_arch=aarch64; \
        gost_sha=4c704c92df6eeea8a3b08d0de4fd3c44343095a20136b3b6cf334f98d2f174ab; \
        curl_sha=1ff775b469c890c308c60aa00ce4f1cd418540087ec505ddf3b918515b9c1fe0 ;; \
      *) echo "Unsupported arch: $TARGETARCH" >&2; exit 1 ;; \
    esac; \
    fetch() { \
      curl -fsSL --retry 3 -o "$1" "$2"; \
      printf '%s  %s\n' "$3" "$1" | sha256sum -c -; \
    }; \
    fetch gost.tgz "https://github.com/go-gost/gost/releases/download/v${GOST_VERSION}/gost_${GOST_VERSION}_linux_${TARGETARCH}.tar.gz" "$gost_sha"; \
    fetch curl.tar.xz "https://github.com/stunnel/static-curl/releases/download/${CURL_VERSION}/curl-linux-${curl_arch}-musl-${CURL_VERSION}.tar.xz" "$curl_sha"; \
    fetch zapret2.tgz "https://github.com/bol-van/zapret2/releases/download/${ZAPRET2_TAG}/zapret2-${ZAPRET2_TAG}.tar.gz" "$ZAPRET2_SHA256"; \
    tar -xzf gost.tgz gost; \
    tar -xJf curl.tar.xz; \
    install -m 755 gost curl /usr/local/bin/; \
    mkdir z2; \
    tar -xzf zapret2.tgz --strip-components=1 -C z2; \
    cd z2; \
    install -D "binaries/$arch/nfqws2" /opt/zapret2/nfq2/nfqws2; \
    install -D "binaries/$arch/mdig" /opt/zapret2/mdig/mdig; \
    install -D "binaries/$arch/ip2net" /opt/zapret2/ip2net/ip2net; \
    cp -a lua init.d ipset common blockcheck2.d blockcheck2.sh /opt/zapret2/; \
    chmod +x /opt/zapret2/blockcheck2.sh /opt/zapret2/init.d/sysv/zapret2

FROM debian:bookworm-slim

RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates nftables procps iproute2 dnsutils netcat-openbsd \
    bsdextrautils util-linux tini iputils-ping \
    && rm -rf /var/lib/apt/lists/*

COPY --from=build /opt/zapret2 /opt/zapret2
COPY --from=build /usr/local/bin/ /usr/local/bin/
COPY config.default /opt/zapret2/config.default
COPY --chmod=755 entrypoint.sh /entrypoint.sh
COPY --chmod=755 blockcheck blockcheck-status zapret-ready /usr/local/bin/

EXPOSE 1080/tcp
HEALTHCHECK --interval=30s --timeout=10s --start-period=5s --retries=3 \
    CMD ss -H -ltn "sport = :${SOCKS_PORT:-1080}" | grep -q LISTEN && zapret-ready
ENTRYPOINT ["/usr/bin/tini", "--", "/entrypoint.sh"]
