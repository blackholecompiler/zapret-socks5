ARG ALPINE_VERSION=3.22

FROM alpine:${ALPINE_VERSION} AS build

ARG ZAPRET_TAG=v72.13
ARG MICROSOCKS_TAG=v1.0.5
ARG CURL_VERSION=8.24.0
ARG TARGETPLATFORM

RUN apk add --no-cache build-base

WORKDIR /opt

RUN case "$TARGETPLATFORM" in \
      "linux/amd64") ZAPRET_ARCH=linux-x86_64; CURL_ARCH=x86_64 ;; \
      "linux/arm64") ZAPRET_ARCH=linux-arm64;  CURL_ARCH=aarch64 ;; \
      *) echo "unsupported platform: $TARGETPLATFORM"; exit 1 ;; \
    esac && \
    echo "$ZAPRET_ARCH" > /tmp/zapret_arch && echo "$CURL_ARCH" > /tmp/curl_arch

RUN wget -qO- "https://github.com/bol-van/zapret/releases/download/${ZAPRET_TAG}/zapret-${ZAPRET_TAG}.tar.gz" | tar xz && \
    mv zapret-* zapret-src

RUN MS_DIR="microsocks-$(echo "$MICROSOCKS_TAG" | sed 's/^v//')" && \
    wget -qO- "https://github.com/rofl0r/microsocks/archive/refs/tags/${MICROSOCKS_TAG}.tar.gz" | tar xz && \
    make -C "$MS_DIR" && \
    mv "$MS_DIR/microsocks" /opt/microsocks

RUN wget -qO- "https://github.com/stunnel/static-curl/releases/download/${CURL_VERSION}/curl-linux-$(cat /tmp/curl_arch)-musl-${CURL_VERSION}.tar.xz" | tar -xJ && \
    mv curl /opt/curl && \
    chmod +x /opt/curl

# assemble a minimal zapret runtime dir
# tpws is not run here but must be present : blockcheck.sh refuses to start
# unless nfqws AND tpws AND mdig are all executable
RUN ZAPRET_ARCH=$(cat /tmp/zapret_arch) && \
    mkdir -p zapret-build/nfq zapret-build/tpws zapret-build/ip2net zapret-build/mdig && \
    cp "zapret-src/binaries/${ZAPRET_ARCH}/nfqws"  zapret-build/nfq/nfqws && \
    cp "zapret-src/binaries/${ZAPRET_ARCH}/tpws"   zapret-build/tpws/tpws && \
    cp "zapret-src/binaries/${ZAPRET_ARCH}/ip2net" zapret-build/ip2net/ip2net && \
    cp "zapret-src/binaries/${ZAPRET_ARCH}/mdig"   zapret-build/mdig/mdig && \
    chmod +x zapret-build/nfq/nfqws zapret-build/tpws/tpws zapret-build/ip2net/ip2net zapret-build/mdig/mdig

RUN cp -a zapret-src/common zapret-src/ipset zapret-src/files zapret-src/tmp \
          zapret-src/blockcheck.sh zapret-src/config.default \
          zapret-build/ && \
    cp -a zapret-src/init.d zapret-build/init.d && \
    cd zapret-build/init.d && \
    find . -mindepth 1 -maxdepth 1 -type d ! -name sysv ! -name "custom.d.examples.*" -exec rm -rf {} + && \
    chmod +x ../blockcheck.sh

FROM alpine:${ALPINE_VERSION}

RUN apk add --no-cache ipset iptables ip6tables netcat-openbsd ca-certificates

WORKDIR /opt

COPY --from=build /opt/zapret-build /opt/zapret
COPY --from=build /opt/microsocks /usr/local/bin/microsocks
COPY --from=build /opt/curl /usr/local/bin/curl
COPY config.default /opt/zapret/config.default
COPY entrypoint.sh /opt/entrypoint.sh
COPY blockcheck /opt/blockcheck

RUN chmod +x /opt/entrypoint.sh /opt/blockcheck /opt/zapret/init.d/sysv/zapret && \
    ln -s /opt/blockcheck /usr/local/bin/blockcheck

EXPOSE 1080

ENTRYPOINT ["/opt/entrypoint.sh"]
