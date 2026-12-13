#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/home/profiles" "$tmp/project"
cp -R "$root/profiles/presets" "$tmp/home/profiles/"
cp "$root/VERSION" "$tmp/home/VERSION"

cat > "$tmp/defaults.env" <<'EOF'
PROFILE=dev
SCOPE=global
RUBY_VERSION=3.3.6
CODEX_VERSION=latest
EOF

(cd "$tmp/project" && HOME="$tmp/user" AI_AGENT_HOME="$tmp/home" "$root/agent" init --defaults-file "$tmp/defaults.env" --yes --no-shortcuts) > "$tmp/bash.out"
grep -Fxq 'PROFILE_KIND=dev' "$tmp/home/profiles/dev.env"
grep -Fxq 'PROFILE_VERSION=1' "$tmp/home/profiles/dev.env"
grep -Fxq 'PARENT_PROFILE=core' "$tmp/home/profiles/dev.env"
grep -Fxq 'RUBY_VERSION=3.3.6' "$tmp/home/profiles/dev.env"
grep -Fxq 'CODEX_VERSION=latest' "$tmp/home/profiles/dev.env"

cat > "$tmp/project-defaults.env" <<'EOF'
PROFILE=ops
SCOPE=project
TERRAFORM_VERSION=1.10.2
EOF
(cd "$tmp/project" && HOME="$tmp/user" AI_AGENT_HOME="$tmp/home" "$root/agent" init --defaults-file "$tmp/project-defaults.env" --yes --no-shortcuts) > /dev/null
grep -Fxq 'TERRAFORM_VERSION=1.10.2' "$tmp/project/.agent-container/profiles/ops.env"

printf 'custom\nglobal\n\ncore\n\n\n\n\n\n\n\nn\n' | (cd "$tmp/project" && HOME="$tmp/user" AI_AGENT_HOME="$tmp/home" "$root/agent" init --no-shortcuts) > "$tmp/cancel.out"
[[ ! -e "$tmp/home/profiles/custom.env" ]] || { echo 'cancelled init wrote a profile' >&2; exit 1; }
grep -Fq 'Profile creation cancelled.' "$tmp/cancel.out"

printf '1\nglobal\n\n\n\n\n\n\n\n\ny\n' | (cd "$tmp/project" && HOME="$tmp/user" AI_AGENT_HOME="$tmp/home" "$root/agent" init --no-shortcuts) > /dev/null
grep -Fxq 'PROFILE_KIND=core' "$tmp/home/profiles/core.env"

pwsh_home="$tmp/pwsh-home"
mkdir -p "$pwsh_home/profiles"
cp -R "$root/profiles/presets" "$pwsh_home/profiles/"
cp "$root/VERSION" "$pwsh_home/VERSION"
(cd "$tmp/project" && HOME="$tmp/user" AI_AGENT_HOME="$pwsh_home" pwsh -NoLogo -NoProfile -File "$root/agent.ps1" init --defaults-file "$tmp/defaults.env" --yes --no-shortcuts) > /dev/null
diff -u "$tmp/home/profiles/dev.env" "$pwsh_home/profiles/dev.env"

echo 'Profile init tests passed.'
