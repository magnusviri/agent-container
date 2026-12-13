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
presets. They intentionally contain no fixed image or tool selections.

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

`agent build` first builds `Dockerfile.core`, the common Git, SSH, shell, and
launcher layer, then copies `profiles/templates/Dockerfile.profile` to
`AI_AGENT_HOME/.agent-container/generated/` for the selected profile. The
generated image inherits from the matching core tag. Its tag includes the
profile name and hash, and its OCI labels record the profile name, hash, and
project version. Consequently a tool/version change selects a distinct image
rather than reusing an image built for an older profile.
