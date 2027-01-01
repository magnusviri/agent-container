# syntax=docker/dockerfile:1
ARG BASE_IMAGE
FROM ${BASE_IMAGE}
ARG PROFILE_CONTENT=
ARG PROFILE_NAME
ARG PROFILE_VERSION=1
ARG PROJECT_VERSION=dev
COPY install-profile /tmp/agent-profile/install-profile
RUN printf '%s\n' "$PROFILE_CONTENT" > /tmp/agent-profile/profile.env \
    && /bin/bash /tmp/agent-profile/install-profile /tmp/agent-profile/profile.env \
    && rm -rf /tmp/agent-profile
LABEL org.opencontainers.image.version="${PROJECT_VERSION}" \
    org.opencontainers.image.profile="${PROFILE_NAME}" \
    org.opencontainers.image.profile-version="${PROFILE_VERSION}"
