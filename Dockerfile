#
# COCOS 4 CLI kernel runtime image for headless Linux builds (web-mobile / web-desktop).
#
# The engine is NOT part of this image. It is provided at runtime as a prepared
# Engine SDK, mounted into the container and selected with `--engine-path`
# (or the `COCOS_ENGINE_PATH` environment variable handled by the cocos4 wrapper).
#
# The builder still fetches and compiles the engine that the CLI's repo.json pins:
# building the CLI needs the engine declarations, cc-module and dev-cli outputs.
# That engine is a build-time-only input and is never copied into the runtime stage.
# Build args pin the exact CLI commit.

ARG NODE_VERSION=22.17.0
ARG COCOS_CLI_REPO=https://github.com/cocos/cocos-cli.git
# cocos/cocos-cli tag 0.2.0-beta.5 @ bc001c6 (2026-12-31); package.json version 0.2.0-beta.5
ARG COCOS_CLI_SHA=bc001c662fd8af61d793b40a1f4395f472743691
ARG COCOS_CLI_VERSION=0.2.0-beta.5

############################ builder ############################
FROM node:${NODE_VERSION}-bookworm AS builder

ARG COCOS_CLI_REPO
ARG COCOS_CLI_SHA
ARG COCOS_CLI_VERSION

# headers for native npm modules (headless-gl) in case no prebuilt binary matches
RUN apt-get update \
 && apt-get install -y --no-install-recommends libxi-dev libglu1-mesa-dev libglew-dev pkg-config \
 && rm -rf /var/lib/apt/lists/*

ENV COCOS_CLI_DIR=/opt/cocos-cli \
    NODE_OPTIONS=--max-old-space-size=8192
WORKDIR /opt/cocos-cli

RUN set -eux; \
    git init -q; \
    git remote add origin "$COCOS_CLI_REPO"; \
    git fetch -q --depth 1 origin "$COCOS_CLI_SHA"; \
    git -c advice.detachedHead=false checkout -q FETCH_HEAD; \
    npm i -g node-gyp; \
    # The CLI build needs an engine with generated declarations; fetch the
    # version selected by the CLI's own repo.json and compile it. This is a
    # build dependency only and is deliberately not copied into the image.
    COCOS_SKIP_POSTINSTALL_PREPARE=true npm ci; \
    npm run fetch:engine; \
    npm run install:engine; \
    # compiles the engine into bin/, builds dist/, downloads the minimal tool set
    npm run setup:dev -- --minimal-tools; \
    test -f dist/cli.js; \
    test "$(node -p 'require("./package.json").version')" = "$COCOS_CLI_VERSION"; \
    # Package only the CLI runtime snapshot (CLI_ROOTS + runtime dependencies).
    # packages/engine is intentionally absent from the CLI SDK.
    npm run pack:cli-sdk -- --output /opt/cli-sdk; \
    test -f /opt/cli-sdk/dist/cli.js; \
    test ! -e /opt/cli-sdk/packages/engine; \
    # The CLI writes a few files into its own tree during a build; keep the
    # snapshot writable so the image also works with `docker run -u <uid>`.
    chmod -R a+rwX /opt/cli-sdk; \
    du -sh /opt/cli-sdk

############################ runtime ############################
FROM node:${NODE_VERSION}-bookworm-slim

ARG COCOS_CLI_SHA
ARG COCOS_CLI_VERSION
ARG NODE_VERSION

# git:        actions/checkout needs git >= 2.18 in the container (otherwise no .git)
# xvfb/xauth: the effect/shader compiler opens a WebGL context (ANGLE/headless-gl) -> needs an X display
# mesa:       software GL for that context
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      ca-certificates git openssh-client xz-utils zstd tini \
      xvfb xauth libgl1 libgl1-mesa-dri libglx-mesa0 libglu1-mesa libglew2.2 libxi6 libegl1 \
 && rm -rf /var/lib/apt/lists/* \
 # CI checkouts are often owned by another uid (GitHub container jobs run as root on a uid-1001 workspace)
 && git config --system --add safe.directory '*'

COPY --from=builder /opt/cli-sdk /opt/cocos-cli
# Extra Linux texture compression tools for project custom texture presets.
COPY texture-tools /opt/cocos-cli/static/tools/texture-compress
COPY cocos4 /usr/local/bin/cocos4
RUN chmod 755 /usr/local/bin/cocos4 \
 && chmod 755 /opt/cocos-cli/static/tools/texture-compress/etc2-rgba.mjs \
 && chmod 755 /opt/cocos-cli/static/tools/texture-compress/linux-x64/cwebp \
 && chmod 755 /opt/cocos-cli/static/tools/texture-compress/linux-x64/EtcTool \
 && chmod 755 /opt/cocos-cli/static/tools/texture-compress/linux-x64/jpegtran \
 && chmod 755 /opt/cocos-cli/static/tools/texture-compress/linux-x64/oxipng \
 && ln -s cocos4 /usr/local/bin/cocos \
 && mkdir -p /opt/engines \
 && test ! -e /opt/cocos-cli/packages/engine \
 && printf 'COCOS_CLI_SHA=%s\nCOCOS_CLI_VERSION=%s\nNODE_VERSION=%s\n' \
      "$COCOS_CLI_SHA" "$COCOS_CLI_VERSION" "$(node -v)" > /opt/cocos-cli/VERSIONS \
 && cocos4 --version

ENV COCOS_CLI_DIR=/opt/cocos-cli \
    NODE_OPTIONS=--max-old-space-size=8192 \
    COCOS_CLI_SHA=${COCOS_CLI_SHA} \
    COCOS_CLI_VERSION=${COCOS_CLI_VERSION}

LABEL org.opencontainers.image.title="cocos4-runtime" \
      org.opencontainers.image.description="Headless COCOS 4 CLI (cocos/cocos-cli ${COCOS_CLI_VERSION}) with Node ${NODE_VERSION}, Xvfb and Mesa for Linux CI builds. The COCOS 4 engine is not included; mount a compatible Engine SDK and pass it via --engine-path or COCOS_ENGINE_PATH." \
      org.opencontainers.image.source="https://github.com/sfzhanglimin/cocos4-runtime" \
      io.cocos.cli.repo="https://github.com/cocos/cocos-cli" \
      io.cocos.cli.sha="${COCOS_CLI_SHA}" \
      io.cocos.cli.version="${COCOS_CLI_VERSION}" \
      io.nodejs.version="${NODE_VERSION}"

WORKDIR /workspace
# tini as PID 1: xvfb-run hangs forever when it is PID 1 itself (`docker run IMAGE cocos4 ...`).
# GitHub `container:` jobs override the entrypoint and run steps via `docker exec`, so this only
# matters for docker run.
ENTRYPOINT ["/usr/bin/tini", "-g", "--"]
CMD ["cocos4", "--help"]
