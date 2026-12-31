#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
version="$(tr -d '\r\n' < "$root/VERSION")"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/home/profiles" "$tmp/project" "$tmp/bin"
cp "$root/VERSION" "$tmp/home/VERSION"
cp -R "$root/profiles/presets" "$tmp/home/profiles/"

cat > "$tmp/bin/docker" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${FAKE_DOCKER_LOG:?}"
if [[ -n "${FAKE_EXISTING_PROFILE:-}" ]]; then
    case "$1" in
        ps)
            [[ " $* " == *" -a "* ]] || exit 0
            if [[ "$*" == *"label=agent-profile="* ]] \
                && [[ "$*" != *"label=agent-profile=${FAKE_EXISTING_PROFILE}"* ]]; then
                exit 0
            fi
            printf 'existing-container\n'
            ;;
        inspect)
            if [[ "$*" == *"agent-profile\"}}"* ]]; then
                printf '%s\n' "$FAKE_EXISTING_PROFILE"
            elif [[ "$*" == *"app-server-control"* ]]; then
                printf 'true\n'
            fi
            ;;
    esac
fi
EOF
chmod +x "$tmp/bin/docker"

run_agent() {
    (cd "$tmp/project" && PATH="$tmp/bin:$PATH" FAKE_DOCKER_LOG="$tmp/docker.log" \
        AI_AGENT_HOME="$tmp/home" "$root/agent" "$@")
}

# An explicit run profile selects its own image and labels.
printf 'y\n' | run_agent run dev
grep -Fq -- 'label=agent-profile=dev' "$tmp/docker.log"
grep -Fq -- 'label=agent-profile-hash=' "$tmp/docker.log"
grep -Fq -- "agent-container:${version}-dev-" "$tmp/docker.log"

# The profile follows the explicit run command.
run_agent run dev --print-profile > "$tmp/profile.out"
grep -Fxq 'profile=dev' "$tmp/profile.out"
if run_agent run missing-profile --print-profile >/dev/null 2>&1; then
    echo 'unknown profile unexpectedly resolved through run' >&2
    exit 1
fi

# A bare launch resumes a workspace container without asking for a profile.
: > "$tmp/docker.log"
FAKE_EXISTING_PROFILE=ops run_agent >/dev/null
grep -Fq -- 'start existing-container' "$tmp/docker.log"
grep -Fq -- 'exec --interactive' "$tmp/docker.log"

# A bare launch with a terminal prompts for a profile; redirected output does not.
: > "$tmp/docker.log"
# Keep the pseudo-terminal open while the launcher processes the answers.
# shellcheck disable=SC2016 # Variables are expanded by the shell started by script.
{ printf 'dev\ny\n'; sleep 3; } | env TEST_PROJECT="$tmp/project" TEST_ROOT="$root" \
    AI_AGENT_HOME="$tmp/home" FAKE_DOCKER_LOG="$tmp/docker.log" PATH="$tmp/bin:$PATH" \
    script -q -e -c 'cd "$TEST_PROJECT" && "$TEST_ROOT/agent"' /dev/null > "$tmp/interactive.out" || {
        cat "$tmp/interactive.out" >&2
        exit 1
    }
grep -Fq 'Profile:' "$tmp/interactive.out"
grep -Fq -- 'label=agent-profile=dev' "$tmp/docker.log"
if run_agent >"$tmp/noninteractive.out" 2>&1; then
    echo 'non-interactive bare launch unexpectedly succeeded' >&2
    exit 1
fi
grep -Fq 'non-interactive shell' "$tmp/noninteractive.out"

# A different explicit profile offers the existing type instead of silently
# creating another workspace container.
: > "$tmp/docker.log"
printf 'u\n' | FAKE_EXISTING_PROFILE=ops run_agent run dev >/dev/null
grep -Fq -- 'start existing-container' "$tmp/docker.log"
if grep -Fq -- 'run --interactive --init' "$tmp/docker.log"; then
    echo 'profile switch unexpectedly created a new container after use' >&2
    exit 1
fi

# The former shorthand is no longer a profile selector.
if run_agent dev >/dev/null 2>&1; then
    echo 'legacy profile shorthand unexpectedly succeeded' >&2
    exit 1
fi

# Removed command guidance is uniform and no longer appears in help output.
for removed in exec codex claude opencode; do
    if run_agent "$removed" >"$tmp/$removed.out" 2>&1; then
        echo "removed $removed command unexpectedly succeeded" >&2
        exit 1
    fi
    grep -Fq -- "'agent $removed' was removed" "$tmp/$removed.out"
done
if run_agent --help | grep -Eq '^  agent (exec|codex|claude|opencode)( |$)'; then
    echo 'help still documents a removed command' >&2
    exit 1
fi

# Lifecycle lookup is profile scoped, and root never creates a container.
: > "$tmp/docker.log"
if run_agent root >/dev/null 2>&1; then
    echo 'root unexpectedly created or attached a container' >&2
    exit 1
fi
grep -Fq -- 'label=agent-profile=core' "$tmp/docker.log"

run_agent list >/dev/null
grep -Fq -- 'Profile: {{.Label "agent-profile"}}' "$tmp/docker.log"
grep -Fq -- 'Profile hash: {{.Label "agent-profile-hash"}}' "$tmp/docker.log"

echo 'Profile launcher tests passed.'
