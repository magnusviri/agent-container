# Agent Container

Agent Container is a container-runtime-based development environment for coding work. It
mounts the current directory at `/workspace` and keeps agent state outside the
disposable container. Release 0.2.0 replaces the former all-in-one image with
generated, layered profiles; this is a significant breaking workflow change.

The reason I did this is because my images kept getting bigger and bigger as I added
more and more. I was already thinking of splitting up the images, but then I started to
use Blender MCP, and I wanted to use Ghidra and REA, and all that pushed me to actually
go through with it.

Not all, but a lot of this project is vibe coded. Because I'm publishing it, I try to
examine most of it, but it moves so fast I just have to throw in the towel at some point
or else I wont get anything else done. I am putting in a lot of thought and I use this
a lot, so it isn't just a pile of slop.

This project has only been tested on macOS. Linux should just work. Windows users are at
the mercy of the AI generated PowerShell code (I don't know PowerShell).

## Requirements

Install a Docker-compatible runtime and ensure its container engine is running. Linux
and macOS also need Bash, Git, and either `sha256sum` (common on Linux) or `shasum`
(included with macOS). Windows needs Windows PowerShell 5.1 or PowerShell 7, Git, and
a Linux-container runtime. Automatic SSH-port selection requires one of `lsof`, `ss`,
or `nc` on those hosts.

## Install

Clone the repository into the default agent home and run `init`:

```bash
git clone https://github.com/magnusviri/agent-container.git ~/.agent-container
~/.agent-container/agent init
```

`init` asks a series of questions and creates a profile, then adds
`~/.agent-container/bin` to your shell startup file. Start a new shell afterward.

On Windows:

```powershell
git clone https://github.com/magnusviri/agent-container.git "$HOME\.agent-container"
& "$HOME\.agent-container\agent.cmd" init
```

Open a new PowerShell or Command Prompt after initialization.

## Profiles and generated images

`core` is the editable root profile: it provides the shared Git, shell,
network, and SSH essentials, plus Codex and its Node.js runtime. Every
other profile selects an editable parent profile. A coding-agent profile
normally inherits from `core`, while `dev` and `ops` can inherit from that
coding-agent profile (or directly from `core`). The built-in preset inputs are
`core`, `dev`, and `ops`.

Profiles are `.env` files containing literal `UPPERCASE_KEY=value` entries.
For a profile such as `dev`, values are resolved in this order:

1. `AI_AGENT_HOME/profiles/presets/dev.env`
2. `AI_AGENT_HOME/profiles/dev.env`
3. `.agent-container/profiles/dev.env` in the project

The core preset installs the latest Node.js and Codex; descendant profiles inherit
them through their parent image. Pin either version in a core override and rebuild
the profile to change the shared installation. Existing containers must be replaced
to use the rebuilt image.

Later files override only matching keys. This allows a project to pin Ruby
without losing the rest of a global development profile:

```text
# .agent-container/profiles/dev.env
RUBY_VERSION=3.3.6
```

Use the interactive generator to select a preset, container runtime, and tool
versions. Choose Docker, Podman, or Custom; Custom accepts the executable name
or path for any compatible runtime:

```bash
agent init
```

For unattended setup, provide a defaults file and confirm automatically:

```bash
agent init --defaults-file ./profile-defaults.env --yes --no-shortcuts
```

Add `--project-local` to write an opted-in project override under
`.agent-container/profiles`. Set `AI_AGENT_PROFILE` to choose the default for
profile-scoped commands, or use `agent run PROFILE` to select one explicitly.
`agent --print-profile` shows the resolved profile and its deterministic hash. See
[PROFILE_FORMAT.md](PROFILE_FORMAT.md) for the complete format.

Each build produces the complete parent chain before building the selected
profile. Core uses the editable `Dockerfile.core`; other profiles use editable
`profiles/Dockerfile.<profile>` files. Final image tags and OCI labels include
the profile name, `PROFILE_VERSION`, and content hash. `init` starts versions
at 1 and increments an existing profile's version when it is updated, so a
profile change selects a new image and container identity.

The selected runtime is stored as `AI_AGENT_RUNTIME` in the generated profile.
Set it to `docker`, `podman`, or `custom`; custom profiles also set
`AI_AGENT_RUNTIME_COMMAND`. Either setting can be temporarily overridden with
an environment variable.

## Everyday commands

```bash
# Resume the existing workspace container. If none exists, choose a profile.
agent

# Create or use a specific configured profile.
agent run dev
agent run ops

# Build the default profile or one selected profile.
agent build
agent build dev

# Inspect, maintain, or remove the current workspace/profile container.
agent status
agent root apt-get update
agent stop
agent delete
# Print IDs, then jump to one container's host workspace.
agent list
agent cd CONTAINER_ID
```

PowerShell uses the same command shape:

```powershell
agent init
agent run dev
agent build ops
agent status
```

`agent root` only opens or runs commands in an existing container; it never
creates one. `agent` resumes the workspace container regardless of its profile.
Use `agent run PROFILE` to create a profile explicitly. If another profile's
container already exists, it asks whether to use that one or delete it before
creating the requested profile.

`agent list` prints one running agent-container ID per line. After running
`agent init` and opening a new Bash, Zsh, or PowerShell session,
`agent cd CONTAINER_ID` changes the current directory to that container's host
workspace. Without the shell integration, use `cd "$(agent cd CONTAINER_ID)"`
in Bash/Zsh or `Set-Location (agent cd CONTAINER_ID)` in PowerShell.

## Build and image behavior

Builds are optional: when a selected image is absent, an interactive launch
offers to build it. Use `agent build PROFILE` in automation. The release
version is stored in [VERSION](VERSION) and shown by `agent --version`; generated images record it in the
`org.opencontainers.image.version` label alongside profile metadata.

`AI_AGENT_VERSION` selects the agent-container release version used for the
default generated-image tag and OCI version label. It defaults to the checked
out `VERSION` value, so a one-off build can target another release with
`AI_AGENT_VERSION=0.2.0 agent build dev`. `AI_AGENT_IMAGE` selects the image
repository/tag prefix used for generated core and profile images; it has
precedence over an `AI_AGENT_IMAGE` setting in a resolved profile.
`AI_AGENT_HOME` selects where global profiles and persistent agent state live
(default: `~/.agent-container`).

## 0.1.x migration

`versions.env` is legacy configuration in 0.2.0. Run:

```bash
agent init
```

When `AI_AGENT_HOME/versions.env` exists, `init` previews supported legacy
values, asks for confirmation, creates the corresponding `dev` profile, and
renames the source to `versions.env.0.1.x.bak`. Exact versions, `latest`, blank
omissions, and an applicable `AI_AGENT_IMAGE` setting are retained. Declining
or failing migration leaves `versions.env` untouched; a rerun never overwrites
the original backup.

The former `agent exec`, `agent codex`, `agent claude`, and `agent opencode`
commands are also removed as part of this migration. Open the appropriate
profile shell with `agent PROFILE`, then run any installed CLI there.

## Ports, credentials, and lifecycle

Published ports and credential mounts are fixed when a container is created.
Use `agent delete` before changing them. These options work before a profile:

```bash
agent run dev -p 3000
agent run dev --forward-port 1455
agent run dev --credentials "$HOME/.agent-credentials/work"
agent run ops --credentials-ro "$HOME/.agent-credentials/personal"
agent run dev --limit-egress-to-host-port 3000,8080
```

`--forward-port` carries traffic over SSH rather than publishing service ports
directly. `--limit-egress-to-host-port` restricts outbound traffic to the named
TCP/UDP ports on `host.docker.internal`; it also blocks DNS and internet
access. Credential mounts are opt-in and support `.ssh` and `.config/gh` from
the supplied directory. Use `agent tunnel` to open configured SSH tunnels.

Persistent Codex, Claude, and OpenCode state lives below `AI_AGENT_HOME` and
is mounted into each container. It is local state and should not be committed.

## Legacy configuration reference

[versions.env_example](versions.env_example) is retained only as a 0.1.x
migration reference. New installations should use `agent init` and profiles.

## Release process

Update `VERSION` with a SemVer version, commit it, and create the matching Git
tag (for example `v0.2.0`). Verify shell syntax, ShellCheck, both launcher test
suites, and representative profile builds when Docker is available.
