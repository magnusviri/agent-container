# Agent Container

Agent Container manages sandboxed workspaces for AI coding agents using OCI containers. Agent Container mounts the current directory at `/workspace`. This keeps the AI agent sandboxed so it can't access your hard disk.

Release 0.2.0 replaces the former all-in-one image with generated, layered OCI images in an effort to reduce the image sizes and in order to have containers devoted to different purposes, like development, devops, Blender 3D, manim, and reverse engineering. The base image contains common tools; coding agents and language runtimes are selected through image configuration. It can be configured to use Docker, Podman, or a custom command, but so far, `docker` is the only runtime that has been tested.

This project includes the `agent` Bash cli for macOS and Linux, and `agent.cmd` and the `agent.ps1` PowerShell cli on Windows. The `agent` command is interactive and not meant to be scriptable.

Most of this project is vibe coded. Because I'm publishing it, I try to examine most of it, but it moves so fast I just have to throw in the towel at some point or else I wont get anything else done. I am putting in a lot of thought and I use this a lot, so it isn't just a pile of slop.

## Similar Projects

If you still are unsure what this project is, here are other projects that server the same purpose.

- [Docker Sandboxes](https://www.docker.com/products/docker-sandboxes/)
- [Vercel Sandbox](https://vercel.com/sandbox)

Why do I manage my own when there are other projects? Because I made mine before the others existed.

Also, check out [Running Freehand in a container](https://github.com/microsoft/FreeHand/blob/main/docs/container.md). This project is basically an improved version of their Dockerfile.

## Prerequisites

- A Linux container runtime (Docker Desktop, Podman, WSL, etc).
- Bash and either `sha256sum` or `shasum` on Linux or macOS, or Windows PowerShell on Windows.
- Git.

Automatic SSH-port selection on Bash requires `lsof`, `ss`, or `nc`. The project has been tested on macOS; Linux and Windows support have not been similarly verified.

## Installing


Clone the repository into the default agent home and initialize the launcher:

```bash
git clone https://github.com/magnusviri/agent-container.git "$HOME/.agent-container"
"$HOME/.agent-container/bin/agent" init
```

## Upgrading

Upgrading is usually done by running `git pull` and then rebuilding the image.

```bash
cd ~/.agent-container && \
git pull
```

Upgrading from 0.1.x to 0.2.x is as follows.


```bash
cd ~/.agent-container && \
rm bin/* && \
git pull
agent upgrade
```

After upgrading, you'll need to rebuild the image (see below).

## Getting started

If the checkout is not located at ~/.agent-container, set `AI_AGENT_HOME` to its location before running the launcher.
 
### macOS or Linux

Restart your shell or source the startup file named by `agent init`. This adds the launcher to your path and enables `agent cd` shell integration. Then configure and build an image:

```bash
agent image          # Create the base image configuration first
agent build base
cd /path/to/project
agent run base
```

Use `agent image` again to create additional named images and select their tools. To run a configured image, replace `base` with its name. Inside the container, start any coding agent installed in that image using its usual command.

### Windows

Clone and initialize from PowerShell:

```powershell
git clone https://github.com/magnusviri/agent-container.git "$HOME\.agent-container"
& "$HOME\.agent-container\bin\agent.cmd" init
```

Open a new PowerShell or Command Prompt after initialization. See `agent --help` for the options supported by your launcher.

## Working with containers

Run `agent` in a workspace to resume its existing container or choose an image for a new one. The launcher stops the container when the last interactive terminal exits and asks whether to keep or delete it. 

The main management commands are:

| Command | Purpose |
| --- | --- |
| `agent run IMAGE` | Start or attach to a workspace container using a named image. |
| `agent build [IMAGE]` | Build the OCI image. |
| `agent status` / `agent stop` | Inspect or stop the current workspace container. |
| `agent delete` | Delete the current workspace container, whether running or stopped. |
| `agent list` | List running containers. |
| `agent cd ID` | Change directory to a host workspace. |
| `agent root [COMMAND...]` | The user in the container is non-admin. This starts a root shell or runs a command as root in the running workspace container (container must already be running). |
| `agent upgrade` | Migrate legacy configuration and state. |

When a different image is requested for a workspace with an existing container, the launcher asks whether to use it or replace it.

Container files outside mounted directories do not survive container deletion. Workspace files and the agent config directories described below are stored on the host in `~/.agent-container/volumes`.

## Ports, forwarding, firewalls

Publish a service port at container creation, or forward it over SSH:

```bash
agent run base -p 3000
agent run base --forward-port 8080:3000
```

Published ports are fixed when a container is created. To change them, delete and recreate the container. `--forward-port` starts SSH and prints a connection command; `agent tunnel` reconnects using the running container's configuration. Use `--ssh-port PORT` to choose the host SSH port.

`--limit-egress-to-host-port 3000,8080` restricts outbound traffic to those TCP and UDP ports on `host.docker.internal`, blocking DNS and internet access.

## Credentials

Credentials are not shared by default. `--credentials DIR` mounts `DIR/.ssh` and `DIR/.config/gh` when present; `--credentials-ro DIR` mounts them read-only. These options apply when creating a container. Other options include `--docker-arg` and `--verbose`; see `agent --help` for details and platform-specific behavior.

## Mounted volumes

The `agent` launcher always mounts the current directory at `/workspace`.

`AI_AGENT_HOME` defaults to `~/.agent-container`. It holds persistent agent state under `volumes/`, including Codex, Claude, and OpenCode directories. Skills, plugins, and login credentials are stored in these directories. There is also a default AGENTS.md (CLAUDE.md) file present, which explains the nature of the container and this is injected to the agent so it knows what is available.

## Configuring images

Images are configured with bash environment files located at `images/NAME.env`. Non-base images specify a parent image. Building an image builds its parent chain first; image versions and content hashes distinguish generated image tags.

The configured runtime can be Docker, Podman, or a custom compatible executable. `AI_AGENT_RUNTIME` and `AI_AGENT_RUNTIME_COMMAND` can override the image configuration.

Useful environment variables include `AI_AGENT_IMAGE` for the image repository/tag prefix, `AI_AGENT_VERSION` for the container release version, `AI_AGENT_SSH_PORT`, `AI_AGENT_FORWARD_PORT`, and `AI_AGENT_VERBOSE=1`. `agent --help` lists their defaults.

## Upgrading from 0.1.x

Version 0.2 replaces the previous all-in-one image workflow with layered images. Run `agent upgrade` to move legacy state into `volumes/`, migrate supported `versions.env` settings into a `dev` image, and back up that file as `versions.env.0.1.x.bak`. Review the backup for unsupported settings; conflicts must be resolved manually. Select and rebuild the image afterward, since 0.1.x containers are not reused.

The old `agent exec`, `agent codex`, `agent claude`, and `agent opencode` launcher commands have been removed. Open a shell with `agent run IMAGE`, then run the installed CLI inside it.

## License

[MIT](LICENSE)
