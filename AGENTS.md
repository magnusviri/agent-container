# Repository Guidelines

## Project Structure & Module Organization

`bin/agent` is the Bash launcher for Linux and macOS; `bin/agent.ps1` and `bin/agent.cmd` provide the Windows launcher. Shared image and upgrade logic lives in `lib/`, with Bash and PowerShell counterparts. `agent-entrypoint` initializes the container user. `dockerfiles/` contains the base and layered image definitions, `volumes/` contains container guidance and configuration, and `VERSION` records the release version. The checkout has no dedicated tests or assets directory.

## Build, Test, and Development Commands

- `bash -n bin/agent agent-entrypoint lib/images lib/upgrade` checks Bash syntax.
- `shellcheck bin/agent agent-entrypoint lib/images lib/upgrade` reports common shell issues.
- `AI_AGENT_HOME="$PWD" ./bin/agent --version` exercises version reporting from this checkout.
- `AI_AGENT_HOME="$PWD" ./bin/agent build base` builds the configured base image; it requires an image configuration and a reachable container runtime.

See `README.md` for image configuration and launcher usage. The development container may not have access to a Docker daemon.

## Coding Style & Naming Conventions

Follow the surrounding file's indentation: the Bash launcher generally uses four spaces, while the entrypoint uses two. Use descriptive lowercase function names and uppercase environment variables. Quote shell expansions, validate external input, and preserve existing error handling. Use `shfmt` and ShellCheck for Bash, and PowerShell's `Invoke-Formatter` where appropriate. Keep equivalent Bash and PowerShell behavior aligned.

## Testing Guidelines

There is no dedicated automated test suite or coverage threshold in this checkout. Run syntax and lint checks for affected shell scripts and exercise changed launcher options when dependencies permit. For cross-platform changes, check the PowerShell launcher and Windows wrapper on a suitable system. Report checks that could not run.

## Commit & Pull Request Guidelines

Recent commits use short, imperative subjects, such as “Remove legacy behavior.” Describe the user-visible change in the pull request, list verification performed, and link relevant issues. Include platform details or command output when useful for reproduction.

## Security & Configuration

Treat image files and environment variables as configuration, not executable shell code. Do not commit credentials, local agent state, or session data; review `.gitignore` before adding files.
