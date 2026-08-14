FROM node:latest

LABEL org.opencontainers.image.title="opencode-web"
LABEL org.opencontainers.image.description="Docker image for running OpenCode web service in a secure sandbox"
LABEL org.opencontainers.image.source="https://opencode.ai"
LABEL org.opencontainers.image.documentation="https://opencode.ai/docs/web"

RUN apt-get update && \
    apt-get install -y --no-install-recommends \
    git \
    curl \
    ca-certificates \
    tini \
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
    && chown -R opencode:opencode /home/opencode /workspace

USER opencode

ENV HOME=/home/opencode \
    NPM_CONFIG_CACHE=/home/opencode/.npm/_cacache \
    NODE_ENV=production \
    BROWSER= \
    PATH=/usr/local/bin:/usr/bin:/bin

WORKDIR /workspace

ENTRYPOINT ["tini", "--"]

EXPOSE 4096

CMD ["opencode", "web", "--hostname", "0.0.0.0", "--port", "4096"]
