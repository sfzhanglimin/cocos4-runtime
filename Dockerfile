# syntax=docker/dockerfile:1.7
#
# COCOS 4 CLI (cocos/cocos-cli) runtime image for headless Linux builds (web-mobile / web-desktop).
# Build args pin the exact CLI commit; the engine is pinned by cocos-cli's repo.json and asserted below.

ARG NODE_VERSION=22.17.0
ARG COCOS_CLI_REPO=https://github.com/cocos/cocos-cli.git
# cocos/cocos-cli main @ 0.0.1-alpha.43
ARG COCOS_CLI_SHA=4aeaf59a7d7694a69e753ed7d2c649d98eb18134
ARG COCOS_CLI_VERSION=0.0.1-alpha.43
# cocos/cocos4 tag 4.0.0-alpha.35 (pinned by the CLI's repo.json; asserted in the build, not chosen here)
ARG COCOS_ENGINE_SHA=47ebc462e51dc768c6e7f005f29ccc577080de40
ARG COCOS_ENGINE_TAG=4.0.0-alpha.35

############################ builder ############################
FROM node:${NODE_VERSION}-bookworm AS builder

ARG COCOS_CLI_REPO
ARG COCOS_CLI_SHA
ARG COCOS_CLI_VERSION
ARG COCOS_ENGINE_SHA
ARG COCOS_ENGINE_TAG

# headers for native npm modules (headless-gl) in case no prebuilt binary matches
RUN apt-get update \
 && apt-get install -y --no-install-recommends libxi-dev libglu1-mesa-dev libglew-dev pkg-config \
 && rm -rf /var/lib/apt/lists/*

ENV COCOS_CLI_DIR=/opt/cocos-cli
WORKDIR /opt/cocos-cli

RUN set -eux; \
    git init -q; \
    git remote add origin "$COCOS_CLI_REPO"; \
    git fetch -q --depth 1 origin "$COCOS_CLI_SHA"; \
    git -c advice.detachedHead=false checkout -q FETCH_HEAD; \
    npm i -g node-gyp; \
    # clones cocos/cocos4 (+ cocos-engine-external, ~3 GB) and installs engine deps
    npm run init; \
    test "$(git -C packages/engine rev-parse HEAD)" = "$COCOS_ENGINE_SHA"; \
    # postinstall compiles the engine, builds dist/ and downloads tools; FORCE_UPDATE skips the prompt
    FORCE_UPDATE=true npm ci; \
    test -f dist/cli.js; \
    test "$(node -p 'require("./package.json").version')" = "$COCOS_CLI_VERSION"; \
    # web builds only need the emscripten wasm libs from cocos-engine-external
    ext=packages/engine/native/external; \
    find "$ext" -mindepth 1 -maxdepth 1 ! -name emscripten ! -name cmake \
      ! -name CMakeLists.txt ! -name versions.txt -exec rm -rf {} +; \
    test -f "$ext/emscripten/physx/physx.release.wasm.wasm"; \
    # record versions, then drop VCS metadata / repo-only content
    printf 'COCOS_CLI_SHA=%s\nCOCOS_CLI_VERSION=%s\nCOCOS_ENGINE_SHA=%s\nCOCOS_ENGINE_TAG=%s\nNODE_VERSION=%s\n' \
      "$COCOS_CLI_SHA" "$(node -p 'require("./package.json").version')" \
      "$(git -C packages/engine rev-parse HEAD)" "$(git -C packages/engine describe --tags --exact-match 2>/dev/null || echo unknown)" \
      "$(node -v)" > VERSIONS; \
    cat VERSIONS; \
    rm -rf .git packages/engine/.git "$ext/.git" tests e2e docs; \
    rm -rf /root/.npm /root/.cache/node-gyp /tmp/*; \
    # the CLI writes a few files into its own tree during a build (e.g. engine/editor/library);
    # make the tree writable so the image also works with `docker run -u <uid>`
    chmod -R a+rwX /opt/cocos-cli; \
    du -sh /opt/cocos-cli

############################ runtime ############################
FROM node:${NODE_VERSION}-bookworm-slim

ARG COCOS_CLI_SHA
ARG COCOS_CLI_VERSION
ARG COCOS_ENGINE_SHA
ARG COCOS_ENGINE_TAG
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

COPY --from=builder /opt/cocos-cli /opt/cocos-cli
COPY cocos4 /usr/local/bin/cocos4
RUN chmod 755 /usr/local/bin/cocos4 && ln -s cocos4 /usr/local/bin/cocos && cocos4 --version

ENV COCOS_CLI_DIR=/opt/cocos-cli \
    COCOS_CLI_SHA=${COCOS_CLI_SHA} \
    COCOS_CLI_VERSION=${COCOS_CLI_VERSION} \
    COCOS_ENGINE_SHA=${COCOS_ENGINE_SHA} \
    COCOS_ENGINE_TAG=${COCOS_ENGINE_TAG}

LABEL org.opencontainers.image.title="cocos4-runtime" \
      org.opencontainers.image.description="Headless COCOS 4 CLI (cocos/cocos-cli ${COCOS_CLI_VERSION}, engine ${COCOS_ENGINE_TAG}) with Node ${NODE_VERSION}, Xvfb and Mesa for Linux CI builds" \
      org.opencontainers.image.source="https://github.com/nathan77886/cocos4-runtime" \
      io.cocos.cli.repo="https://github.com/cocos/cocos-cli" \
      io.cocos.cli.sha="${COCOS_CLI_SHA}" \
      io.cocos.cli.version="${COCOS_CLI_VERSION}" \
      io.cocos.engine.repo="https://github.com/cocos/cocos4" \
      io.cocos.engine.sha="${COCOS_ENGINE_SHA}" \
      io.cocos.engine.tag="${COCOS_ENGINE_TAG}" \
      io.nodejs.version="${NODE_VERSION}"

WORKDIR /workspace
# tini as PID 1: xvfb-run hangs forever when it is PID 1 itself (`docker run IMAGE cocos4 ...`).
# GitHub `container:` jobs override the entrypoint and run steps via `docker exec`, so this only
# matters for docker run.
ENTRYPOINT ["/usr/bin/tini", "-g", "--"]
CMD ["cocos4", "--help"]
