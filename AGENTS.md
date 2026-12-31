# Repository Guidelines

## Project Structure & Module Organization

This repository contains container launcher scripts at the root. `agent` is the Bash launcher, `agent.ps1` is its PowerShell counterpart, and `agent.cmd` is the Windows command wrapper. `agent-entrypoint` initializes the container user and dispatches commands. `Dockerfile.core` defines the base image; `VERSION` contains the release version. Keep corresponding behavior aligned across the Bash and PowerShell launchers.

The current checkout has no dedicated tests or assets directory. The Dockerfile references additional build inputs, including `agent-config-audit`, `ralph`, and container guidance files, which are not present in this checkout.

## Build, Test, and Development Commands

- `bash -n agent agent-entrypoint` checks Bash syntax without starting a container.
- `shellcheck agent agent-entrypoint` checks shell scripts for common errors.
- `AI_AGENT_HOME="$PWD" ./agent --version` prints the launcher version using this checkout's `VERSION` file.
- `docker build -f Dockerfile.core .` builds the core image when all referenced build inputs and a Docker daemon are available.

Image builds and container runs require a reachable Docker daemon; the standard development container may not provide one.

## Coding Style & Naming Conventions

Follow the surrounding script's indentation and formatting: the launcher generally uses four spaces, while the entrypoint uses two. Use descriptive lowercase function names and uppercase names for environment variables and constants. Quote shell expansions, validate external input, and preserve existing error handling. Use `shfmt` and ShellCheck for Bash changes; use PowerShell's `Invoke-Formatter` where appropriate for `agent.ps1`.

## Testing Guidelines

No automated test suite or coverage threshold is present in this checkout. Run the syntax and lint checks above for Bash changes, and exercise affected launcher options where dependencies permit. For cross-platform changes, verify the equivalent PowerShell and Windows wrapper behavior on a suitable system. Document any checks that could not run.

## Commits & Pull Requests

Use concise, imperative commit subjects that describe the change. Pull requests should explain the user-visible behavior, list verification performed, and link relevant issues. Include platform details and command output when they help reviewers reproduce launcher or container changes.

## Security & Configuration

Treat profile files and environment variables as configuration, not executable shell code. Do not commit credentials, local agent state, or session data; consult `.gitignore` before adding files.
