#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

prepare_home() {
    local home="$1"
    mkdir -p "$home/profiles"
    cp -R "$root/profiles/presets" "$home/profiles/"
    cp "$root/VERSION" "$home/VERSION"
}

prepare_home "$tmp/bash-home"
cat > "$tmp/bash-home/versions.env" <<'EOF'
AI_AGENT_IMAGE=registry.example/agent:legacy
RUBY_VERSION=3.3.6
NODE_VERSION=latest
PYTHON_VERSION=
CLAUDE_CODE_VERSION=2.1.0
TERRAFORM_VERSION=
EOF
mkdir -p "$tmp/project"
(cd "$tmp/project" && HOME="$tmp/user" AI_AGENT_HOME="$tmp/bash-home" "$root/agent" init --yes --no-shortcuts) > "$tmp/bash.out"
[[ ! -e "$tmp/bash-home/versions.env" ]]
[[ -f "$tmp/bash-home/versions.env.0.1.x.bak" ]]
grep -Fxq 'AI_AGENT_IMAGE=registry.example/agent:legacy' "$tmp/bash-home/profiles/dev.env"
grep -Fxq 'RUBY_VERSION=3.3.6' "$tmp/bash-home/profiles/dev.env"
grep -Fxq 'NODE_VERSION=latest' "$tmp/bash-home/profiles/dev.env"
grep -Fxq 'CLAUDE_VERSION=2.1.0' "$tmp/bash-home/profiles/dev.env"
! grep -q '^PYTHON_VERSION=' "$tmp/bash-home/profiles/dev.env"

# A declined migration never writes a profile or renames the source.
prepare_home "$tmp/cancel-home"
printf 'RUBY_VERSION=3.4.1\n' > "$tmp/cancel-home/versions.env"
printf '\nn\n' | (cd "$tmp/project" && HOME="$tmp/user" AI_AGENT_HOME="$tmp/cancel-home" "$root/agent" init --no-shortcuts) > /dev/null
[[ -f "$tmp/cancel-home/versions.env" ]]
[[ ! -e "$tmp/cancel-home/versions.env.0.1.x.bak" ]]
[[ ! -e "$tmp/cancel-home/profiles/dev.env" ]]

# Malformed input remains untouched and cannot create a profile.
prepare_home "$tmp/bad-home"
printf 'not an assignment\n' > "$tmp/bad-home/versions.env"
if (cd "$tmp/project" && HOME="$tmp/user" AI_AGENT_HOME="$tmp/bad-home" "$root/agent" init --yes --no-shortcuts) >/dev/null 2>&1; then exit 1; fi
[[ -f "$tmp/bad-home/versions.env" ]]
[[ ! -e "$tmp/bad-home/profiles/dev.env" ]]

prepare_home "$tmp/pwsh-home"
cp "$tmp/bash-home/versions.env.0.1.x.bak" "$tmp/pwsh-home/versions.env"
(cd "$tmp/project" && HOME="$tmp/user" AI_AGENT_HOME="$tmp/pwsh-home" pwsh -NoLogo -NoProfile -File "$root/agent.ps1" init --yes --no-shortcuts) > /dev/null
diff -u "$tmp/bash-home/profiles/dev.env" "$tmp/pwsh-home/profiles/dev.env"
[[ -f "$tmp/pwsh-home/versions.env.0.1.x.bak" ]]

# A minimal file still produces the standard dev profile and can be migrated by
# either launcher without inventing tool selections.
prepare_home "$tmp/minimal-home"
printf '# no optional tools\n' > "$tmp/minimal-home/versions.env"
(cd "$tmp/project" && HOME="$tmp/user" AI_AGENT_HOME="$tmp/minimal-home" "$root/agent" init --yes --no-shortcuts) > /dev/null
grep -Fxq 'PROFILE_KIND=dev' "$tmp/minimal-home/profiles/dev.env"
grep -Fxq 'PROFILE_VERSION=1' "$tmp/minimal-home/profiles/dev.env"
grep -Fxq 'PARENT_PROFILE=core' "$tmp/minimal-home/profiles/dev.env"

# If a user later restores a legacy file after a successful migration, refuse
# to overwrite the original backup and leave the existing generated profile
# unchanged. This makes an attempted migration rerun lossless and idempotent.
cp "$tmp/bash-home/versions.env.0.1.x.bak" "$tmp/bash-home/versions.env"
cp "$tmp/bash-home/profiles/dev.env" "$tmp/first-migration-profile.env"
if (cd "$tmp/project" && HOME="$tmp/user" AI_AGENT_HOME="$tmp/bash-home" "$root/agent" init --yes --no-shortcuts) >/dev/null 2>&1; then exit 1; fi
cmp "$tmp/bash-home/profiles/dev.env" "$tmp/first-migration-profile.env"
cmp "$tmp/bash-home/versions.env" "$tmp/bash-home/versions.env.0.1.x.bak"

echo 'Profile migration tests passed.'
