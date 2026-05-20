# syntax=docker/dockerfile:1.7
FROM node:20-bookworm-slim AS base

RUN apt-get update && apt-get install -y --no-install-recommends \
        bash \
        rsync \
        git \
        jq \
        ca-certificates \
        coreutils \
        util-linux \
    && rm -rf /var/lib/apt/lists/*

# Pi.dev coding agent — pinned by exact version.
ARG PI_VERSION=0.50.0
RUN npm install -g "@mariozechner/pi-coding-agent@${PI_VERSION}"

# Skill bundles baked at image build from upstream skillforge monorepo
# (Apache 2.0, https://github.com/WrathZA/skillforge). Tag pinned for
# reproducibility; bump via --build-arg SKILLFORGE_REF=<tag>.
ARG SKILLFORGE_URL=https://github.com/WrathZA/skillforge
ARG SKILLFORGE_REF=2026.04.30

# Image layout.
RUN mkdir -p /opt/refine-skill/bin /opt/refine-skill/lib /opt/refine-skill/skills /var/refine

RUN git clone --depth 1 --branch "$SKILLFORGE_REF" "$SKILLFORGE_URL" /tmp/skillforge \
 && cp -r /tmp/skillforge/skill-forge-judge /opt/refine-skill/skills/skill-forge-judge \
 && cp -r /tmp/skillforge/skill-forge-hitl /opt/refine-skill/skills/skill-forge-hitl \
 && cp /tmp/skillforge/LICENSE /opt/refine-skill/skills/SKILLFORGE-LICENSE \
 && rm -rf /tmp/skillforge

COPY bin/refine.sh /opt/refine-skill/bin/refine.sh
COPY lib/ /opt/refine-skill/lib/
COPY pi-config.json /opt/refine-skill/pi-config.json

RUN chmod +x /opt/refine-skill/bin/refine.sh \
             /opt/refine-skill/lib/decide-stop.sh \
             /opt/refine-skill/lib/extract-json.sh

ENV PI_BIN=/usr/local/bin/pi
ENV PI_CONFIG=/opt/refine-skill/pi-config.json

WORKDIR /work
ENTRYPOINT ["/opt/refine-skill/bin/refine.sh"]
CMD ["--help"]
