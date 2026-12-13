# Profile build templates

`Dockerfile.profile` is the committed generated-profile template. The launcher
copies it to `AI_AGENT_HOME/.agent-container/generated/` and supplies the
resolved profile values as Docker build arguments. `Dockerfile.core` is the
committed common base template. This split keeps generated artifacts out of
the repository and gives profile images a stable, inspectable parent.

The profile template has three feature sections: language runtimes (mise),
coding agents (npm), and operations tooling (Terraform via mise). Empty values
skip their respective installs.
