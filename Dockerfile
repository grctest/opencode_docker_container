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
    apt-get install -y --no-install-recommends \
    git \
    curl \
    ca-certificates \
    tini \
    fonts-liberation \
    fonts-noto-color-emoji \
    fonts-noto-cjk \
    && rm -rf /var/lib/apt/lists/*

RUN curl -fsSL https://opencode.ai/install | bash && \
    cp /root/.opencode/bin/opencode /usr/local/bin/opencode && \
    chmod 755 /usr/local/bin/opencode && \
    printf '#!/bin/sh\nexit 0\n' > /usr/local/bin/xdg-open && \
    chmod 755 /usr/local/bin/xdg-open && \
    npm cache clean --force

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
    && chown -R opencode:opencode /home/opencode /workspace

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

# Godot MCP server: lets opencode talk to a running Godot editor/engine.
RUN npm install -g @npgamedev/godot-mcp-server && \
    npm cache clean --force

USER opencode

ENV HOME=/home/opencode \
    NPM_CONFIG_CACHE=/home/opencode/.npm/_cacache \
    BROWSER= \
    PATH=/usr/local/bin:/usr/bin:/bin

WORKDIR /workspace

COPY opencode-run.sh /usr/local/bin/opencode-run.sh
#RUN chmod 755 /usr/local/bin/opencode-run.sh

ENTRYPOINT ["tini", "--"]

EXPOSE 9090

CMD ["opencode-run.sh"]
