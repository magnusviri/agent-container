#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
version="$(tr -d '\r\n' < "$root/VERSION")"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/home/profiles" "$tmp/project/.agent-container/profiles" "$tmp/bin"
cp "$root/VERSION" "$tmp/home/VERSION"
cp -R "$root/profiles/presets" "$tmp/home/profiles/"
cp -R "$root/profiles/templates" "$tmp/home/profiles/"
cp "$root/Dockerfile.core" "$tmp/home/Dockerfile.core"

cat > "$tmp/home/profiles/dev.env" <<'EOF'
NODE_VERSION=22.0.0
RUBY_VERSION=3.3.0
CODEX_VERSION=latest
EOF
cat > "$tmp/home/profiles/ops.env" <<'EOF'
TERRAFORM_VERSION=1.9.0
EOF

cat > "$tmp/bin/docker" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${FAKE_DOCKER_LOG:?}"
EOF
chmod +x "$tmp/bin/docker"

run_build() {
    (cd "$tmp/project" && PATH="$tmp/bin:$PATH" FAKE_DOCKER_LOG="$tmp/docker.log" \
        AI_AGENT_HOME="$tmp/home" AI_AGENT_PROFILE="$1" "$root/agent" build)
}

run_build_with_version() {
    (cd "$tmp/project" && PATH="$tmp/bin:$PATH" FAKE_DOCKER_LOG="$tmp/docker.log" \
        AI_AGENT_HOME="$tmp/home" AI_AGENT_PROFILE="$1" AI_AGENT_VERSION="$2" "$root/agent" build)
}

run_build dev
dev_profile="$tmp/home/.agent-container/generated/"
generated="$(find "$dev_profile" -name 'Dockerfile.dev.*' -type f)"
[[ -f "$generated" ]]
cmp -s "$root/profiles/templates/Dockerfile.profile" "$generated"
grep -Fq -- "--tag agent-container:${version}-core-v1-" "$tmp/docker.log"
grep -Fq -- "--build-arg NODE_VERSION=latest" "$tmp/docker.log"
grep -Fq -- "--build-arg CODEX_VERSION=latest" "$tmp/docker.log"
grep -Fq -- "--build-arg BASE_IMAGE=agent-container:${version}-core-v1-" "$tmp/docker.log"
grep -Fq -- '-f /tmp/' "$tmp/docker.log"
grep -Fq -- '--build-arg RUBY_VERSION=3.3.0' "$tmp/docker.log"
grep -Fq -- '--build-arg TERRAFORM_VERSION=1.9.0' "$tmp/docker.log" && {
    echo 'dev build unexpectedly selected ops tooling' >&2; exit 1;
}

: > "$tmp/docker.log"
run_build ops
grep -Fq -- '--build-arg TERRAFORM_VERSION=1.9.0' "$tmp/docker.log"
grep -Fq -- '--build-arg RUBY_VERSION=3.3.0' "$tmp/docker.log" && {
    echo 'ops build unexpectedly selected dev language tooling' >&2; exit 1;
}

: > "$tmp/docker.log"
run_build_with_version dev 9.8.7
grep -Fq -- '--tag agent-container:9.8.7-core-v1-' "$tmp/docker.log"
grep -Fq -- '--build-arg BASE_IMAGE=agent-container:9.8.7-core-v1-' "$tmp/docker.log"
grep -Fq -- '--build-arg PROJECT_VERSION=9.8.7' "$tmp/docker.log"

grep -Fq 'org.opencontainers.image.profile-hash' "$root/profiles/templates/Dockerfile.profile"
grep -Fq 'org.opencontainers.image.profile' "$root/profiles/templates/Dockerfile.profile"
grep -Fq 'git' "$root/Dockerfile.core"
echo 'Profile build generation tests passed.'
