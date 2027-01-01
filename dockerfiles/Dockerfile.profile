# syntax=docker/dockerfile:1
ARG BASE_IMAGE
FROM ${BASE_IMAGE}
ARG PROFILE_CONTENT=
ARG PROFILE_NAME
ARG PROFILE_HASH
ARG PROFILE_VERSION=1
ARG PROJECT_VERSION=dev
ARG PYTHON_VERSION=
ARG RUBY_VERSION=
ARG NODE_VERSION=
ARG RUST_VERSION=
ARG GO_VERSION=
ARG TERRAFORM_VERSION=
ARG CLAUDE_CODE_VERSION=
ARG CODEX_VERSION=
ARG OPENCODE_VERSION=
ENV PYTHON_VERSION=${PYTHON_VERSION} RUBY_VERSION=${RUBY_VERSION} \
    NODE_VERSION=${NODE_VERSION} RUST_VERSION=${RUST_VERSION} \
    GO_VERSION=${GO_VERSION} TERRAFORM_VERSION=${TERRAFORM_VERSION} \
    CLAUDE_CODE_VERSION=${CLAUDE_CODE_VERSION} CODEX_VERSION=${CODEX_VERSION} \
    OPENCODE_VERSION=${OPENCODE_VERSION}
COPY install-profile /tmp/agent-profile/install-profile
RUN printf '%s\n' "$PROFILE_CONTENT" > /tmp/agent-profile/profile.env \
    && /bin/bash /tmp/agent-profile/install-profile /tmp/agent-profile/profile.env \
    && rm -rf /tmp/agent-profile
LABEL org.opencontainers.image.title="agent-container" \
    org.opencontainers.image.version="${PROJECT_VERSION}" \
    org.opencontainers.image.profile="${PROFILE_NAME}" \
    org.opencontainers.image.profile-version="${PROFILE_VERSION}" \
    org.opencontainers.image.profile-hash="${PROFILE_HASH}"
