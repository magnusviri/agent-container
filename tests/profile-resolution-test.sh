#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/home/profiles" "$tmp/project/.agent-container/profiles"
cp -R "$root/profiles/presets" "$tmp/home/profiles/"
cp "$root/VERSION" "$tmp/home/VERSION"

cat > "$tmp/home/profiles/dev.env" <<'EOF'
RUBY_VERSION=3.3.1
NODE_VERSION=22.1.0
EOF
cat > "$tmp/project/.agent-container/profiles/dev.env" <<'EOF'
RUBY_VERSION=3.4.0
EOF

cat > "$tmp/home/profiles/ops.env" <<'EOF'
TERRAFORM_VERSION=1.10.0
EOF

run_bash() {
    (cd "$tmp/project" && AI_AGENT_HOME="$tmp/home" AI_AGENT_PROFILE=dev "$root/agent" --print-profile)
}
run_ps() {
    (cd "$tmp/project" && AI_AGENT_HOME="$tmp/home" AI_AGENT_PROFILE=dev pwsh -NoLogo -NoProfile -File "$root/agent.ps1" --print-profile)
}

core="$(cd "$tmp/project" && AI_AGENT_HOME="$tmp/home" "$root/agent" --print-profile)"
grep -Fxq 'profile=core' <<< "$core"
grep -Fxq 'PROFILE_KIND=core' <<< "$core"

ops="$(cd "$tmp/project" && AI_AGENT_HOME="$tmp/home" AI_AGENT_PROFILE=ops "$root/agent" --print-profile)"
grep -Fxq 'PROFILE_KIND=ops' <<< "$ops"
grep -Fxq 'TERRAFORM_VERSION=1.10.0' <<< "$ops"

bash_one="$(run_bash)"
bash_two="$(run_bash)"
[[ "$bash_one" == "$bash_two" ]] || { echo 'Bash hash was not stable' >&2; exit 1; }
grep -Fxq 'RUBY_VERSION=3.4.0' <<< "$bash_one"
grep -Fxq 'NODE_VERSION=22.1.0' <<< "$bash_one"

selected_version='9.8.7'
selected_bash="$(cd "$tmp/project" && AI_AGENT_HOME="$tmp/home" AI_AGENT_VERSION="$selected_version" "$root/agent" --print-profile)"
grep -Fxq "agent_version=$selected_version" <<< "$selected_bash"

selected_ps="$(cd "$tmp/project" && AI_AGENT_HOME="$tmp/home" AI_AGENT_VERSION="$selected_version" pwsh -NoLogo -NoProfile -File "$root/agent.ps1" --print-profile)"
[[ "$selected_bash" == "$selected_ps" ]] || { echo 'Bash and PowerShell selected-version resolution differ' >&2; exit 1; }

if (cd "$tmp/project" && AI_AGENT_HOME="$tmp/home" AI_AGENT_VERSION='not-a-version' "$root/agent" --print-profile 2> "$tmp/version-error"); then
    echo 'Invalid agent version succeeded' >&2
    exit 1
fi
grep -Fq 'Invalid agent container version: not-a-version' "$tmp/version-error"

ps_one="$(run_ps)"
[[ "$bash_one" == "$ps_one" ]] || { echo 'Bash and PowerShell profile resolution differ' >&2; diff -u <(printf '%s\n' "$bash_one") <(printf '%s\n' "$ps_one"); exit 1; }

if (cd "$tmp/project" && AI_AGENT_HOME="$tmp/home" AI_AGENT_PROFILE=missing "$root/agent" --print-profile 2> "$tmp/error"); then
    echo 'Unknown profile succeeded' >&2
    exit 1
fi
grep -Fq "Unknown profile 'missing'. Configured profiles: core, dev, ops." "$tmp/error"

echo 'Profile resolution tests passed.'
