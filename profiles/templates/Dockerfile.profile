# syntax=docker/dockerfile:1
# Generated profile Dockerfiles copy this committed template verbatim. Values
# are supplied as build arguments from the resolved profile, so the generated
# file is reviewable and never interpolates untrusted shell configuration.
ARG BASE_IMAGE
FROM ${BASE_IMAGE}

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
ARG GEMINI_CLI_VERSION=
ARG COPILOT_CLI_VERSION=

ENV PYTHON_VERSION=${PYTHON_VERSION} \
    RUBY_VERSION=${RUBY_VERSION} \
    NODE_VERSION=${NODE_VERSION} \
    RUST_VERSION=${RUST_VERSION} \
    GO_VERSION=${GO_VERSION} \
    TERRAFORM_VERSION=${TERRAFORM_VERSION} \
    CLAUDE_CODE_VERSION=${CLAUDE_CODE_VERSION} \
    CODEX_VERSION=${CODEX_VERSION} \
    OPENCODE_VERSION=${OPENCODE_VERSION}

# Only non-empty selections are installed. Terraform is an operations feature;
# language runtimes and coding CLIs are likewise absent unless selected.
RUN set -eux; \
    install_mise_tool() { mise install --system "$1@$2"; mise use -g "$1@$2"; }; \
    if [ -n "$PYTHON_VERSION" ]; then install_mise_tool python "$PYTHON_VERSION"; fi; \
    if [ -n "$RUBY_VERSION" ]; then install_mise_tool ruby "$RUBY_VERSION"; fi; \
    if [ -n "$NODE_VERSION" ]; then install_mise_tool node "$NODE_VERSION"; fi; \
    if [ -n "$RUST_VERSION" ]; then install_mise_tool rust "$RUST_VERSION"; fi; \
    if [ -n "$GO_VERSION" ]; then install_mise_tool go "$GO_VERSION"; fi; \
    if [ -n "$TERRAFORM_VERSION" ]; then install_mise_tool terraform "$TERRAFORM_VERSION"; fi; \
    mise reshim; \
    rm -rf "$MISE_DATA_DIR/downloads" /root/.cache/mise

RUN set -eux; \
    if [ -n "$NODE_VERSION" ]; then \
        if [ -n "$CLAUDE_CODE_VERSION" ]; then npm install --global "@anthropic-ai/claude-code@$CLAUDE_CODE_VERSION"; fi; \
        if [ -n "$CODEX_VERSION" ]; then npm install --global "@openai/codex@$CODEX_VERSION"; fi; \
        if [ -n "$OPENCODE_VERSION" ]; then npm install --global "opencode-ai@$OPENCODE_VERSION"; fi; \
        if [ -n "$GEMINI_CLI_VERSION" ]; then npm install --global "@google/gemini-cli@$GEMINI_CLI_VERSION"; fi; \
        if [ -n "$COPILOT_CLI_VERSION" ]; then npm install --global "@github/copilot@$COPILOT_CLI_VERSION"; fi; \
        npm cache clean --force; \
    fi; \
    rm -rf /root/.npm /tmp/node-compile-cache

LABEL org.opencontainers.image.title="agent-container" \
    org.opencontainers.image.version="${PROJECT_VERSION}" \
    org.opencontainers.image.profile="${PROFILE_NAME}" \
    org.opencontainers.image.profile-version="${PROFILE_VERSION}" \
    org.opencontainers.image.profile-hash="${PROFILE_HASH}"
