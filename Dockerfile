# syntax=docker/dockerfile:1

FROM ubuntu:24.04 AS build

ARG BLOOD_VERSION=0.0.29

RUN apt-get update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        ca-certificates curl git clang lld \
    && rm -rf /var/lib/apt/lists/*

RUN set -eu; \
    case "$(dpkg --print-architecture)" in \
        amd64) host=linux-x86_64 ;; \
        arm64) host=linux-arm64 ;; \
        *) echo "unsupported architecture" >&2; exit 1 ;; \
    esac; \
    archive="blood-${BLOOD_VERSION}-${host}.tar.gz"; \
    base="https://github.com/anomalyco/blood/releases/download/v${BLOOD_VERSION}"; \
    curl -fsSL --retry 8 --retry-delay 2 --retry-all-errors "$base/$archive" -o /tmp/blood.tar.gz; \
    mkdir -p /opt/blood; \
    tar -xzf /tmp/blood.tar.gz -C /opt/blood; \
    rm /tmp/blood.tar.gz; \
    ln -s /opt/blood/blood /usr/local/bin/blood; \
    blood --version

WORKDIR /src
COPY app/package.blood app/package.lock ./
RUN --mount=type=cache,target=/root/.cache/blood \
    blood pkg fetch

COPY app/ ./
RUN --mount=type=cache,target=/root/.cache/blood \
    blood check \
    && blood test \
    && blood build app.main -o /out/2fa-tool

FROM debian:bookworm-slim

RUN mkdir -p /data && chown 10001:10001 /data

COPY --from=build /out/2fa-tool /usr/local/bin/2fa-tool

ENV TOTP_DATA_DIR=/data \
    TOTP_HOST=0.0.0.0 \
    TOTP_PORT=8080

VOLUME ["/data"]
EXPOSE 8080
USER 10001:10001

ENTRYPOINT ["/usr/local/bin/2fa-tool"]
CMD ["serve"]
