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

# Skill bundles baked at image build (Task 14 fills these refs).
ARG SKILL_FORGE_JUDGE_REF=main
ARG SKILL_FORGE_HITL_REF=main

# Image layout.
RUN mkdir -p /opt/refine-skill/bin /opt/refine-skill/lib /opt/refine-skill/skills /var/refine

COPY bin/refine.sh /opt/refine-skill/bin/refine.sh
COPY lib/ /opt/refine-skill/lib/
COPY pi-config.json /opt/refine-skill/pi-config.json

RUN chmod +x /opt/refine-skill/bin/refine.sh /opt/refine-skill/lib/decide-stop.sh

ENV PI_BIN=/usr/local/bin/pi
ENV PI_CONFIG=/opt/refine-skill/pi-config.json

WORKDIR /work
ENTRYPOINT ["/opt/refine-skill/bin/refine.sh"]
CMD ["--help"]
