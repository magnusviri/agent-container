# Profile format

Profiles select the contents of generated agent images. They are plain UTF-8
`.env` files, not shell scripts: each active line must be `UPPERCASE_KEY=value`.
Blank lines and lines beginning with `#` are ignored. Values are literal and
are never evaluated by either launcher.

The global profile directory is `AI_AGENT_HOME/profiles` (normally
`~/.agent-container/profiles`). A repository can opt into project-specific
overrides in `.agent-container/profiles`. For a selected profile named `dev`,
the resolver applies files in this exact order:

1. `AI_AGENT_HOME/profiles/presets/dev.env`
2. `AI_AGENT_HOME/profiles/dev.env`
3. `.agent-container/profiles/dev.env`

Later values replace only the matching key, leaving all other earlier settings
intact. The committed generator inputs include `core`, `dev`, and `ops`
presets. Core selects `NODE_VERSION=latest` and `CODEX_VERSION=latest`;
other presets inherit the resulting installation through their parent images.
Override these values in a core profile file to pin versions. An empty value
disables that selection; Codex installation requires a non-empty Node version.

Every non-`core` profile must set `PARENT_PROFILE` to an existing profile.
`core` is the root and can include coding-agent tools directly. A coding-agent
profile can inherit from `core`, and `dev` or `ops` can inherit from that
profile. Parent cycles are rejected. `PROFILE_VERSION` is an editable positive
integer; `init` starts it at 1 and increments it when updating a profile unless
you explicitly supply a version.

Set `AI_AGENT_PROFILE` to choose a profile (default: `core`). `AI_AGENT_IMAGE`
still has highest precedence over a profile's optional `AI_AGENT_IMAGE` value.
`AI_AGENT_RUNTIME` selects the host runtime for that profile: `docker` (the
default), `podman`, or `custom`. A custom runtime requires
`AI_AGENT_RUNTIME_COMMAND`, the executable name or path. `AI_AGENT_RUNTIME`
and `AI_AGENT_RUNTIME_COMMAND` can each be overridden for one invocation with
environment variables.
Use `agent --print-profile` to inspect the resolved values and the deterministic
12-character profile hash. The hash is SHA-256 of the profile name plus sorted
resolved key/value pairs, so identical selections receive identical hashes on
Bash and PowerShell.

## Image layers

`agent build` builds parents before their children. Core uses the editable
`Dockerfile.core`; each non-core profile gets an editable
`profiles/Dockerfile.<profile>` from the template on init or first build. Its
Dockerfile inherits from the resolved parent's versioned image. Image tags and
OCI labels include the profile name, profile version, and content hash.
