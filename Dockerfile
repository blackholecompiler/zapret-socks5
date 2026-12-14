FROM debian:bookworm-slim

ARG TARGETARCH
ARG ZAPRET2_TAG=v1.0.9
ARG GOST_VERSION=3.3.3

RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    nftables \
    procps \
    iproute2 \
    dnsutils \
    netcat-openbsd \
    bsdextrautils \
    && rm -rf /var/lib/apt/lists/*

# Install zapret2 (nfqws2, mdig, ip2net, lua scripts, init.d, ipset, blockcheck2)
RUN case "${TARGETARCH}" in \
    amd64) ARCH="linux-x86_64" ;; \
    arm64) ARCH="linux-arm64" ;; \
    *) echo "Unsupported arch: ${TARGETARCH}" && exit 1 ;; \
    esac && \
    mkdir -p /tmp/z2 /opt/zapret2/nfq2 /opt/zapret2/mdig /opt/zapret2/ip2net && \
    curl -fsSL "https://github.com/bol-van/zapret2/releases/download/${ZAPRET2_TAG}/zapret2-${ZAPRET2_TAG}.tar.gz" \
    | tar -xz --strip-components=1 -C /tmp/z2 && \
    cp "/tmp/z2/binaries/${ARCH}/nfqws2" /opt/zapret2/nfq2/nfqws2 && \
    cp "/tmp/z2/binaries/${ARCH}/mdig" /opt/zapret2/mdig/mdig && \
    cp "/tmp/z2/binaries/${ARCH}/ip2net" /opt/zapret2/ip2net/ip2net && \
    chmod +x /opt/zapret2/nfq2/nfqws2 /opt/zapret2/mdig/mdig /opt/zapret2/ip2net/ip2net && \
    cp -r /tmp/z2/lua /tmp/z2/init.d /tmp/z2/ipset /tmp/z2/common /tmp/z2/blockcheck2.d /opt/zapret2/ && \
    cp /tmp/z2/blockcheck2.sh /opt/zapret2/blockcheck2.sh && \
    chmod +x /opt/zapret2/blockcheck2.sh && \
    rm -rf /tmp/z2

# Install gost v3
RUN curl -fsSL "https://github.com/go-gost/gost/releases/download/v${GOST_VERSION}/gost_${GOST_VERSION}_linux_${TARGETARCH}.tar.gz" \
    | tar -xz -C /usr/local/bin gost && \
    chmod +x /usr/local/bin/gost

COPY config.default /opt/zapret2/config.default
COPY entrypoint.sh /entrypoint.sh
COPY blockcheck /usr/local/bin/blockcheck
COPY blockcheck-status /usr/local/bin/blockcheck-status

RUN chmod +x /entrypoint.sh /usr/local/bin/blockcheck /usr/local/bin/blockcheck-status

EXPOSE 1080/tcp 1080/udp

ENTRYPOINT ["/entrypoint.sh"]
