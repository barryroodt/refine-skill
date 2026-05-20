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

# Skill bundles baked at image build.
ARG SKILL_FORGE_JUDGE_URL=https://github.com/barryroodt/skill-forge-judge
ARG SKILL_FORGE_JUDGE_REF=main
ARG SKILL_FORGE_HITL_URL=https://github.com/barryroodt/skill-forge-hitl
ARG SKILL_FORGE_HITL_REF=main

# Image layout.
RUN mkdir -p /opt/refine-skill/bin /opt/refine-skill/lib /opt/refine-skill/skills /var/refine

RUN git clone --depth 1 --branch "$SKILL_FORGE_JUDGE_REF" "$SKILL_FORGE_JUDGE_URL" /tmp/judge \
 && cp -r /tmp/judge /opt/refine-skill/skills/skill-forge-judge \
 && rm -rf /opt/refine-skill/skills/skill-forge-judge/.git \
 && git clone --depth 1 --branch "$SKILL_FORGE_HITL_REF" "$SKILL_FORGE_HITL_URL" /tmp/hitl \
 && cp -r /tmp/hitl /opt/refine-skill/skills/skill-forge-hitl \
 && rm -rf /opt/refine-skill/skills/skill-forge-hitl/.git \
 && rm -rf /tmp/judge /tmp/hitl

COPY bin/refine.sh /opt/refine-skill/bin/refine.sh
COPY lib/ /opt/refine-skill/lib/
COPY pi-config.json /opt/refine-skill/pi-config.json

RUN chmod +x /opt/refine-skill/bin/refine.sh /opt/refine-skill/lib/decide-stop.sh

ENV PI_BIN=/usr/local/bin/pi
ENV PI_CONFIG=/opt/refine-skill/pi-config.json

WORKDIR /work
ENTRYPOINT ["/opt/refine-skill/bin/refine.sh"]
CMD ["--help"]
