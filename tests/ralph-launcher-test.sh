#!/usr/bin/env bash
set -euo pipefail

# Historical filename retained so downstream callers keep a stable test entry
# point. This validates the 0.2 launcher lifecycle rather than the removed
# command-specific agent entry points.
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/project" "$tmp/credentials/.ssh" "$tmp/credentials/.config/gh"

cat > "$tmp/bin/docker" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >> "${FAKE_DOCKER_LOG:?}"
case "${1:-}" in
    image)
        [[ "${2:-}" == inspect ]]
        ;;
    ps)
        # No containers exist in this fake daemon.
        ;;
    inspect)
        # The launcher asks for labels and port state before creation.
        ;;
esac
EOF
chmod 0755 "$tmp/bin/docker"

run_agent() {
    (cd "$tmp/project" && PATH="$tmp/bin:$PATH" FAKE_DOCKER_LOG="$tmp/docker.log" \
        AI_AGENT_HOME="$root" "$root/agent" "$@")
}

# A profile-created container preserves the security/lifecycle controls.
printf 'y\n' | run_agent --credentials-ro "$tmp/credentials" \
    --limit-egress-to-host-port 8080 --forward-port 3000 -p 4567 dev >/dev/null

grep -Fq -- 'label agent-profile=dev' "$tmp/docker.log"
grep -Fq -- 'label agent-profile-hash=' "$tmp/docker.log"
grep -Fq -- "volume $tmp/credentials/.ssh:/home/agent/.ssh:ro" "$tmp/docker.log"
grep -Fq -- "volume $tmp/credentials/.config/gh:/home/agent/.config/gh:ro" "$tmp/docker.log"
grep -Fq -- 'cap-add NET_ADMIN' "$tmp/docker.log"
grep -Fq -- 'label agent-limit-egress-to-host-ports=8080' "$tmp/docker.log"
grep -Fq -- 'label agent-forward-ports=3000' "$tmp/docker.log"
grep -Fq -- 'publish 4567:4567' "$tmp/docker.log"

# Root requires an existing, running container and must not create one.
: > "$tmp/docker.log"
if run_agent root >/dev/null 2>&1; then
    echo 'root unexpectedly succeeded without a profile container' >&2
    exit 1
fi
if grep -Fq -- 'run ' "$tmp/docker.log"; then
    echo 'root unexpectedly created a container' >&2
    exit 1
fi

echo 'Launcher lifecycle regression tests passed.'
