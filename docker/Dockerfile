# syntax=docker/dockerfile:1.7
FROM node:22-bookworm-slim AS base

RUN apt-get update && apt-get install -y --no-install-recommends \
        bash \
        rsync \
        git \
        jq \
        ca-certificates \
        coreutils \
        util-linux \
    && rm -rf /var/lib/apt/lists/*

# The shadow worktree (/var/refine/shadow) is rsync'd from the bind-mounted
# /work, so its files can carry a different UID than the container user; git
# 2.35+ then refuses with "detected dubious ownership". This image is a
# single-purpose sandbox, so opt out of the ownership check for all repos.
RUN git config --system --add safe.directory '*'

# Pi coding agent — pinned by exact version. The package moved from the now-deprecated
# @mariozechner/pi-coding-agent to @earendil-works/pi-coding-agent
# (github.com/earendil-works/pi). 0.80.x is the first line that ships the 2026
# Anthropic models (claude-sonnet-5, claude-opus-4-8, claude-fable-5, ...) and
# requires Node >=22.19 — hence the node:22 base above.
ARG PI_VERSION=0.80.8
RUN npm install -g "@earendil-works/pi-coding-agent@${PI_VERSION}"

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
