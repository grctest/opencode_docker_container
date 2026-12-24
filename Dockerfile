FROM node:latest

LABEL org.opencontainers.image.title="opencode-web"
LABEL org.opencontainers.image.description="Docker image for running OpenCode web service in a secure sandbox"
LABEL org.opencontainers.image.source="https://opencode.ai"
LABEL org.opencontainers.image.documentation="https://opencode.ai/docs/web"

# Base tooling plus fonts for headless browser rendering. Chromium's own
# shared-library dependencies are installed by Playwright's own installer
# (playwright install --with-deps) further down, which knows the correct
# package names for the base distro.
RUN apt-get update && \
    apt-get install -y --no-install-recommends

RUN apt-get install -y --no-install-recommends \
    git \
    curl \
    ca-certificates \
    tini

RUN apt-get install -y --no-install-recommends \
    unzip \
    librsvg2-bin \
    pngquant \
    python3-venv \
    ripgrep \
    jq \
    fd-find \
    ffmpeg

RUN apt-get install -y --no-install-recommends \
    libglu1-mesa \
    libegl1 \
    mesa-utils \
    mesa-vulkan-drivers


# Build-time libraries for Rust game stacks (wgpu + winit + rodio + gilrs, as
# used by susuki): windowing backends, gamepad hotplug, audio, and vulkaninfo
# for checking the software Vulkan device. The runtime Vulkan loader and Mesa
# drivers are installed above.
RUN apt-get install -y --no-install-recommends \
    pkg-config \
    libasound2-dev \
    libudev-dev \
    libwayland-dev \
    libxkbcommon-dev \
    libx11-dev \
    libx11-xcb-dev \
    libxrandr-dev \
    libxcursor-dev \
    libxi-dev \
    vulkan-tools \
    vulkan-validationlayers \
    mold

RUN apt-get install -y --no-install-recommends \   
    fonts-liberation \
    fonts-noto-color-emoji \
    fonts-noto-cjk \
    && rm -rf /var/lib/apt/lists/*



# bob 3d installation
RUN curl -fsSL https://raw.githubusercontent.com/bndrwe/bob/main/tools/install.sh | sh

# Debian ships fd as `fdfind`; expose the conventional `fd` name too.
RUN ln -s /usr/bin/fdfind /usr/local/bin/fd

RUN curl -fsSL https://opencode.ai/install | bash && \
    cp /root/.opencode/bin/opencode /usr/local/bin/opencode && \
    chmod 755 /usr/local/bin/opencode && \
    printf '#!/bin/sh\nexit 0\n' > /usr/local/bin/xdg-open && \
    chmod 755 /usr/local/bin/xdg-open && \
    npm cache clean --force

# Godot editor (Linux, standard build) so the Godot MCP Toolkit plugin can run
# inside the container: the plugin's WebSocket server, the MCP bridge, and
# opencode then share one loopback and one registry/user-data path.
ARG GODOT_VERSION=4.8-stable
RUN curl -fsSL -o /tmp/godot.zip \
    "https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}/Godot_v${GODOT_VERSION}_linux.x86_64.zip" && \
    unzip -j /tmp/godot.zip -d /usr/local/bin && \
    mv "/usr/local/bin/Godot_v${GODOT_VERSION}_linux.x86_64" /usr/local/bin/godot && \
    chmod +x /usr/local/bin/godot && \
    rm /tmp/godot.zip

# Blender (headless 3D authoring: modeling, UV unwrapping, texture baking,
# glTF export and preview renders) so agents can generate game assets.
# 5.2 LTS by default; override BLENDER_SERIES/BLENDER_VERSION for 4.5 LTS.
ARG BLENDER_SERIES=5.2
ARG BLENDER_VERSION=5.2.6
RUN curl -fsSL -o /tmp/blender.tar.xz \
    "https://download.blender.org/release/Blender${BLENDER_SERIES}/blender-${BLENDER_VERSION}-linux-x64.tar.xz" && \
    mkdir -p /opt/blender && \
    tar -xJf /tmp/blender.tar.xz -C /opt/blender --strip-components=1 && \
    ln -s /opt/blender/blender /usr/local/bin/blender && \
    rm /tmp/blender.tar.xz

# Python venv for asset scripts (procedural textures, image post-processing).
# Kept separate from Debian's system Python (PEP 668) and Blender's bundled one.
RUN python3 -m venv /opt/venv && \
    /opt/venv/bin/pip install --no-cache-dir pillow numpy gdtoolkit

ARG USER_ID=1001
ARG GROUP_ID=1001
RUN groupadd -g ${GROUP_ID} opencode 2>/dev/null || groupadd opencode; \
    useradd -u ${USER_ID} -g opencode -m -d /home/opencode -s /bin/bash opencode 2>/dev/null || \
    useradd -g opencode -m -d /home/opencode -s /bin/bash opencode

RUN mkdir -p /workspace \
    /home/opencode/.npm/_cacache \
    /home/opencode/.config/opencode \
    /home/opencode/.local/share/opencode \
    /home/opencode/.cache \
    /home/opencode/.cache/ms-playwright \
    /home/opencode/.cache/sccache \
    && chown -R opencode:opencode /home/opencode /workspace /opt/venv

# Pre-install the Playwright test runner (@playwright/test bundles the
# playwright + playwright-core CLI, so `npx playwright ...` and
# `npx playwright test` both work) plus Chromium and its system libraries, so
# agents can drive a real browser without needing root or sudo at runtime.
# @axe-core/playwright is a normal project dependency: it resolves from the
# project's node_modules (peer: playwright-core >= 1.0.0, satisfied by 1.66).
# Deliberately not on a named volume: the browsers must match the installed
# playwright version, and a stale volume would silently break that.
# HOME is set explicitly: the build stage runs as root, and the browser cache
# must land under /home/opencode, not /root.
ENV PLAYWRIGHT_BROWSERS_PATH=/home/opencode/.cache/ms-playwright
RUN npm install -g @playwright/test@1.66.0 && \
    HOME=/home/opencode playwright install --with-deps chromium && \
    chown -R opencode:opencode /home/opencode/.cache/ms-playwright && \
    npm cache clean --force && \
    rm -rf /var/lib/apt/lists/*

# lat.md (https://github.com/vercel-labs/lat.md): knowledge-graph CLI for
# agents. Installed globally so `lat` is on PATH for the opencode user.
RUN npm install -g lat.md && \
    npm cache clean --force

# iWe (https://iwe.md): Markdown note-graph tooling for agents. The npm package
# ships three binaries: `iwe` (CLI), `iwes` (Markdown LSP) and `iwec` (MCP server).
RUN npm install -g @iwe-org/iwe && \
    npm cache clean --force

# Godot MCP server: lets opencode talk to a running Godot editor/engine.
RUN npm install -g @npgamedev/godot-mcp-server && \
    npm cache clean --force

# glTF tooling for validating/optimizing exported .glb assets, pnpm for
# packages that require it, and svgo for optimizing generated SVG assets.
# Do not run the 'draco' command on Godot imports: stock Godot glTF import
# does not support KHR_draco_mesh_compression.
RUN npm install -g @gltf-transform/cli pnpm@10.30.2 svgo && \
    npm cache clean --force

# Bun (JavaScript runtime and package manager) from the official release
# binary, pinned like the other toolchains. `bunx` is the same binary run
# under another name. System-wide so the opencode user gets it on PATH;
# bun's own caches and global installs stay in the user's home at runtime.
ARG BUN_VERSION=1.5.0
RUN curl -fsSL -o /tmp/bun.zip \
    "https://github.com/oven-sh/bun/releases/download/bun-v${BUN_VERSION}/bun-linux-x64.zip" && \
    unzip -j /tmp/bun.zip -d /usr/local/bin && \
    chmod +x /usr/local/bin/bun && \
    ln -sf /usr/local/bin/bun /usr/local/bin/bunx && \
    rm /tmp/bun.zip && \
    bun --version && bunx --version

# Mermaid CLI for rendering docs diagrams (mmdc), reusing the Playwright
# Chromium instead of downloading another one. Installed into a local prefix
# because the current @mermaid-js/mermaid-cli dependency tree pins a
# @tanstack/virtual-core version that has not been published; the override
# pins the previous patch release. The shipped puppeteer config disables the
# Chromium sandbox, which this container (no-new-privileges, no caps) cannot
# support.
RUN ln -s "$(ls -d "${PLAYWRIGHT_BROWSERS_PATH}"/chromium-*/chrome-linux*/chrome | head -n1)" /usr/local/bin/chromium && \
    mkdir -p /opt/mermaid-cli && cd /opt/mermaid-cli && \
    npm init -y && \
    npm pkg set overrides.@tanstack/virtual-core=3.22.0 && \
    PUPPETEER_SKIP_DOWNLOAD=1 PUPPETEER_SKIP_CHROMIUM_DOWNLOAD=1 npm install @mermaid-js/mermaid-cli && \
    ln -s /opt/mermaid-cli/node_modules/.bin/mmdc /usr/local/bin/mmdc && \
    printf '{\n  "executablePath": "/usr/local/bin/chromium",\n  "args": ["--no-sandbox"]\n}\n' > /opt/mermaid-cli/puppeteer-config.json && \
    npm cache clean --force

# latgd: forked lat.md CLI. The fork's @lat.md/core is injected through a
# pnpm override so it resolves to the local fork build, not the published
# package. The stock `lat` CLI stays installed globally via npm.
#COPY lat.md-0.13.14.tgz lat.md-core-0.1.6.tgz /opt/latgd/
#RUN cd /opt/latgd && \
#    printf '%s\n' '{"name":"latgd-install","private":true,"pnpm":{"overrides":{"@lat.md/core":"file:./lat.md-core-0.1.6.tgz"}}}' > package.json && \
#    pnpm add ./lat.md-0.13.14.tgz && \
#    ln -s /opt/latgd/node_modules/.bin/latgd /usr/local/bin/latgd && \
#    lat --version && \
#    latgd --version && \
#    rm -rf /root/.local/share/pnpm/store /opt/latgd/*.tgz

#COPY lat.md-0.13.14.tgz lat.md-core-0.1.6.tgz /opt/latgd/
#RUN cd /opt/latgd && \
#    printf '%s\n' '{"name":"latgd-install","private":true,"pnpm":{"overrides":{"@lat.md/core":"file:./lat.md-core-0.1.6.tgz"}}}' > package.json && \
#    pnpm config set store-dir /opt/latgd/.pnpm-store && \
#    pnpm add --virtual-store-dir=/opt/latgd/.pnpm ./lat.md-0.13.14.tgz && \
#    test -e /opt/latgd/node_modules/.bin/latgd && \
#    ln -sf /opt/latgd/node_modules/.bin/latgd /usr/local/bin/latgd && \
#    lat --version && \
#    latgd --version && \
#    rm -rf /opt/latgd/.pnpm-store /root/.local/share/pnpm/store /opt/latgd/*.tgz

# Install bubblewrap as root so the binary and setuid/caps setup are in place
USER root
RUN apt-get update && apt-get install -y --no-install-recommends bubblewrap && rm -rf /var/lib/apt/lists/*

USER opencode

ENV HOME=/home/opencode \
    NPM_CONFIG_CACHE=/home/opencode/.npm/_cacache \
    SCCACHE_DIR=/home/opencode/.cache/sccache \
    BROWSER= \
    PATH=/home/opencode/.agentastic/bin:/home/opencode/.cargo/bin:/opt/venv/bin:/usr/local/bin:/usr/bin:/bin

# Agentastic installation
RUN curl -fsSL https://releases.agentastic.ai/agent/install.sh | sh
#RUN export PATH="/home/opencode/.agentastic/bin:$PATH"

# Rust toolchain for game development (susuki is Rust with wgpu). Installed as
# the opencode user rather than root, so agents can add targets or
# `cargo install` tools at runtime without sudo. The wasm target builds the
# browser version of games; wasm-bindgen-cli is installed per project because
# it must match the wasm-bindgen version in that project's Cargo.lock.
#
# Dev-loop accelerators (usage in README.md):
# - sccache: caches compiled crates across rebuilds (and containers, if
#   SCCACHE_DIR is mounted). Note it disables incremental compilation;
#   `RUSTC_WRAPPER= cargo build` bypasses it for quick debug iterations.
# - mold: much faster linking than GNU ld. Debian's mold provides both
#   `mold` and `ld.mold`, and the base image's GCC is 12.1+ as mold requires.
# - cargo-nextest: parallel test runner for `cargo nextest run --release`.
# - naga-cli: validates/prints WGSL shaders without building the game.
ARG SCCACHE_VERSION=0.21.0
ARG CARGO_NEXTEST_VERSION=0.9.154
ARG NAGA_CLI_VERSION=31.0.1
RUN curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs -o /tmp/rustup-init.sh && \
    sh /tmp/rustup-init.sh -y --profile default --default-toolchain stable && \
    rm /tmp/rustup-init.sh && \
    . "$HOME/.cargo/env" && \
    rustup target add wasm32-unknown-unknown && \
    cargo install --locked --version "${SCCACHE_VERSION}" sccache && \
    cargo install --locked --version "${CARGO_NEXTEST_VERSION}" cargo-nextest && \
    cargo install --version "${NAGA_CLI_VERSION}" naga-cli && \
    printf '%s\n' \
        '[build]' \
        'rustc-wrapper = "sccache"' \
        '' \
        '[target.x86_64-unknown-linux-gnu]' \
        'rustflags = ["-C", "link-arg=-fuse-ld=mold"]' \
        > "$HOME/.cargo/config.toml" && \
    rustc --version && cargo --version && \
    sccache --version && cargo nextest --version && naga --help > /dev/null

WORKDIR /workspace

COPY opencode-run.sh /usr/local/bin/opencode-run.sh
#RUN chmod 755 /usr/local/bin/opencode-run.sh

ENTRYPOINT ["tini", "--"]

EXPOSE 9090

CMD ["opencode-run.sh"]
