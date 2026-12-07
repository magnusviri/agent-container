# syntax=docker/dockerfile:1

ARG DEBIAN_VERSION=bookworm-slim
FROM debian:${DEBIAN_VERSION}

ENV DEBIAN_FRONTEND=noninteractive \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1 \
    PIP_NO_CACHE_DIR=1 \
    NPM_CONFIG_UPDATE_NOTIFIER=false \
    NPM_CONFIG_FUND=false \
    NPM_CONFIG_AUDIT=false \
    DISABLE_AUTOUPDATER=1 \
    CLAUDE_CONFIG_DIR=/home/agent/.claude \
    MISE_DATA_DIR=/usr/local/share/mise \
    MISE_CONFIG_DIR=/etc/mise \
    RUSTUP_HOME=/usr/local/share/rustup \
    CARGO_HOME=/usr/local/share/cargo \
    PATH=/home/agent/.local/bin:/usr/local/share/mise/shims:/usr/local/share/cargo/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

RUN apt-get update && apt-get install -y --no-install-recommends \
    bash \
    ca-certificates \
    passwd \
    coreutils \
    findutils \
    diffutils \
    util-linux \
    procps \
    file \
    imagemagick \
    less \
    vim \
    xxd \
    tree \
    locales \
    git \
    gh \
    gosu \
    ripgrep \
    jq \
    minify \
    curl \
    wget \
    openssh-client \
    openssh-server \
    iproute2 \
    netcat-openbsd \
    dnsutils \
    tar \
    gzip \
    zip \
    unzip \
    xz-utils \
    bzip2 \
    build-essential \
    gcc \
    g++ \
    make \
    cmake \
    ninja-build \
    pkg-config \
    autoconf \
    automake \
    libtool \
    patch \
    libssl-dev \
    libffi-dev \
    zlib1g-dev \
    libbz2-dev \
    libreadline-dev \
    libsqlite3-dev \
    libncurses-dev \
    liblzma-dev \
    libgdbm-dev \
    libyaml-dev \
    gdb \
    strace \
    lsof \
    shellcheck \
    shfmt \
    clang-format \
    clang-tidy \
    sqlite3 \
    tesseract-ocr \
    rsync \
    ansible \
    docker.io \
    && rm -rf /var/lib/apt/lists/*

RUN set -eux; \
    . /etc/os-release; \
    wget -q "https://packages.microsoft.com/config/debian/${VERSION_ID}/packages-microsoft-prod.deb" \
        -O /tmp/packages-microsoft-prod.deb; \
    dpkg -i /tmp/packages-microsoft-prod.deb; \
    rm /tmp/packages-microsoft-prod.deb; \
    apt-get update; \
    apt-get install -y --no-install-recommends powershell; \
    pwsh -NoLogo -NoProfile -Command \
        "Install-Module -Name PSScriptAnalyzer -Repository PSGallery -Scope AllUsers -Force"; \
    rm -rf /var/lib/apt/lists/*

RUN curl -fsSL https://mise.run | sh \
    && install -m 0755 /root/.local/bin/mise /usr/local/bin/mise \
    && rm -rf /root/.local

# These tools and the base user setup do not vary with versions.env. Keep them
# before version-dependent layers so changing a version reuses their cache.
RUN curl -LsSf https://astral.sh/uv/install.sh | UV_NO_MODIFY_PATH=1 sh \
    && install -m 0755 /root/.local/bin/uv /usr/local/bin/uv \
    && rm -rf /root/.local

RUN cd /tmp \
    && curl -fsSL https://getmic.ro | bash \
    && install -m 0755 micro /usr/local/bin/micro \
    && rm micro

RUN useradd -m -s /bin/bash agent

WORKDIR /workspace

RUN git config --system --add safe.directory '*' \
    && git config --system init.defaultBranch main \
    && git config --system core.autocrlf false \
    && git config --system advice.detachedHead false

# Version build arguments intentionally begin here. versions.env is expected to
# change more frequently than the Debian package and bootstrap layers above.
ARG PYTHON_VERSION=latest
ARG RUBY_VERSION=latest
ARG NODE_VERSION=latest
ARG RUST_VERSION=latest
ARG GO_VERSION=
ARG SWIFT_VERSION=
ARG DOTNET_VERSION=
ARG TERRAFORM_VERSION=
ARG DART_VERSION=
ARG FLUTTER_VERSION=
ARG JAMF_CLI_VERSION=
ARG HF_VERSION=latest
ARG BUNDLER_VERSION=latest
ARG CLAUDE_CODE_VERSION=latest
ARG CODEX_VERSION=latest
ARG OPENCODE_VERSION=latest
ARG GEMINI_CLI_VERSION=latest
ARG COPILOT_CLI_VERSION=latest
ARG AIDER_VERSION=latest
ARG ANTIGRAVITY_CLI_VERSION=latest
ARG CURSOR_AGENT_VERSION=latest

ENV PYTHON_VERSION=${PYTHON_VERSION} \
    RUBY_VERSION=${RUBY_VERSION} \
    NODE_VERSION=${NODE_VERSION} \
    RUST_VERSION=${RUST_VERSION} \
    GO_VERSION=${GO_VERSION} \
    SWIFT_VERSION=${SWIFT_VERSION} \
    DOTNET_VERSION=${DOTNET_VERSION} \
    TERRAFORM_VERSION=${TERRAFORM_VERSION} \
    DART_VERSION=${DART_VERSION} \
    FLUTTER_VERSION=${FLUTTER_VERSION} \
    JAMF_CLI_VERSION=${JAMF_CLI_VERSION} \
    HF_VERSION=${HF_VERSION} \
    CLAUDE_CODE_VERSION=${CLAUDE_CODE_VERSION} \
    CODEX_VERSION=${CODEX_VERSION} \
    OPENCODE_VERSION=${OPENCODE_VERSION} \
    GEMINI_CLI_VERSION=${GEMINI_CLI_VERSION} \
    COPILOT_CLI_VERSION=${COPILOT_CLI_VERSION} \
    AIDER_VERSION=${AIDER_VERSION} \
    ANTIGRAVITY_CLI_VERSION=${ANTIGRAVITY_CLI_VERSION} \
    CURSOR_AGENT_VERSION=${CURSOR_AGENT_VERSION}

# RubyGems treats BUNDLER_VERSION as an exact version selector. Keep the build
# setting out of its environment so the special "latest" value is safe. Rust's
# mise plugin exposes rustc and cargo rather than a binary named `rust`.
RUN set -eux; \
    configured_bundler_version="$BUNDLER_VERSION"; \
    unset BUNDLER_VERSION; \
    install_mise_tool() { \
        mise install --system "$1@$2"; \
        mise use -g "$1@$2"; \
        if [ "$1" = rust ]; then mise which rustc >/dev/null; else mise which "$1" >/dev/null; fi; \
        rm -rf "$MISE_DATA_DIR/downloads" /root/.cache/mise; \
    }; \
    if [ -n "$PYTHON_VERSION" ]; then install_mise_tool python "$PYTHON_VERSION"; fi; \
    if [ -n "$RUBY_VERSION" ]; then install_mise_tool ruby "$RUBY_VERSION"; fi; \
    if [ -n "$NODE_VERSION" ]; then install_mise_tool node "$NODE_VERSION"; fi; \
    if [ -n "$RUST_VERSION" ]; then install_mise_tool rust "$RUST_VERSION"; fi; \
    if [ -n "$GO_VERSION" ]; then install_mise_tool go "$GO_VERSION"; fi; \
    if [ -n "$SWIFT_VERSION" ]; then install_mise_tool swift "$SWIFT_VERSION"; fi; \
    if [ -n "$DOTNET_VERSION" ]; then install_mise_tool dotnet "$DOTNET_VERSION"; fi; \
    if [ -n "$TERRAFORM_VERSION" ]; then install_mise_tool terraform "$TERRAFORM_VERSION"; fi; \
    if [ -n "$DART_VERSION" ]; then install_mise_tool dart "$DART_VERSION"; fi; \
    if [ -n "$FLUTTER_VERSION" ]; then install_mise_tool flutter "$FLUTTER_VERSION"; fi; \
    mise reshim; \
    if [ -n "$PYTHON_VERSION" ]; then \
        python --version; \
        python -m pip install ruff cmakelang; \
    fi; \
    if [ -n "$RUBY_VERSION" ]; then \
        ruby --version; \
        gem --version; \
        if [ -n "$configured_bundler_version" ]; then \
            if [ "$configured_bundler_version" = "latest" ]; then \
                gem install bundler --no-document; \
            else \
                gem install bundler -v "$configured_bundler_version" --no-document; \
            fi; \
            bundle --version; \
        fi; \
        gem install standard --no-document; \
    fi; \
    if [ -n "$NODE_VERSION" ]; then node --version; fi; \
    if [ -n "$RUST_VERSION" ]; then \
        mise exec "rust@$RUST_VERSION" -- rustup component add clippy rustfmt rust-analyzer rust-src; \
        mise exec "rust@$RUST_VERSION" -- rustc --version; \
        mise exec "rust@$RUST_VERSION" -- cargo --version; \
        mise exec "rust@$RUST_VERSION" -- rustfmt --version; \
        mise exec "rust@$RUST_VERSION" -- cargo clippy --version; \
        mise exec "rust@$RUST_VERSION" -- rust-analyzer --version; \
    fi; \
    if [ -n "$GO_VERSION" ]; then go version; gofmt -h >/dev/null 2>&1; go vet -h >/dev/null 2>&1 || [ "$?" -eq 2 ]; fi; \
    if [ -n "$SWIFT_VERSION" ]; then swift --version; swift-format --version; fi; \
    if [ -n "$DOTNET_VERSION" ]; then dotnet --version; dotnet format --version; fi; \
    if [ -n "$TERRAFORM_VERSION" ]; then terraform --version; terraform fmt -help >/dev/null; terraform validate -help >/dev/null; fi; \
    if [ -n "$DART_VERSION" ]; then mise exec "dart@$DART_VERSION" -- dart --version; mise exec "dart@$DART_VERSION" -- dart format --help >/dev/null; mise exec "dart@$DART_VERSION" -- dart analyze --help >/dev/null; fi; \
    if [ -n "$FLUTTER_VERSION" ]; then mise exec "flutter@$FLUTTER_VERSION" -- flutter --version; mise exec "flutter@$FLUTTER_VERSION" -- flutter analyze --help >/dev/null; fi; \
    mise reshim; \
    rm -rf /root/.cache "$MISE_DATA_DIR/downloads" "$RUSTUP_HOME/downloads" "$RUSTUP_HOME/tmp" "$CARGO_HOME/registry" "$CARGO_HOME/git"

RUN set -eux; \
    if [ -n "$JAMF_CLI_VERSION" ]; then \
        if [ "$JAMF_CLI_VERSION" = "latest" ]; then \
            jamf_cli_tag="$(curl -fsSIL -o /dev/null -w '%{url_effective}' https://github.com/Jamf-Concepts/jamf-cli/releases/latest)"; \
            jamf_cli_tag="${jamf_cli_tag##*/}"; \
        else \
            jamf_cli_tag="v${JAMF_CLI_VERSION#v}"; \
        fi; \
        jamf_cli_version="${jamf_cli_tag#v}"; \
        case "$(dpkg --print-architecture)" in \
            amd64) jamf_cli_arch=amd64 ;; \
            arm64) jamf_cli_arch=arm64 ;; \
            *) echo "Unsupported architecture for jamf-cli: $(dpkg --print-architecture)" >&2; exit 1 ;; \
        esac; \
        jamf_cli_archive="jamf-cli-${jamf_cli_version}-linux-${jamf_cli_arch}.tar.gz"; \
        curl -fsSL "https://github.com/Jamf-Concepts/jamf-cli/releases/download/${jamf_cli_tag}/${jamf_cli_archive}" -o /tmp/jamf-cli.tar.gz; \
        tar -xzf /tmp/jamf-cli.tar.gz -C /tmp; \
        install -m 0755 /tmp/jamf-cli /usr/local/bin/jamf-cli; \
        rm -f /tmp/jamf-cli.tar.gz /tmp/jamf-cli; \
        jamf-cli --version; \
    fi

RUN set -eux; \
    if [ -n "$HF_VERSION" ]; then \
        if [ "$HF_VERSION" = "latest" ]; then hf_package="hf"; else hf_package="hf==$HF_VERSION"; fi; \
        UV_TOOL_DIR=/usr/local/share/uv/tools UV_TOOL_BIN_DIR=/usr/local/bin uv tool install "$hf_package"; \
        hf version; \
        rm -rf /root/.cache/uv; \
    fi

RUN set -eux; \
    if [ -n "$AIDER_VERSION" ]; then \
        if [ "$AIDER_VERSION" = "latest" ]; then aider_package="aider-chat"; else aider_package="aider-chat==$AIDER_VERSION"; fi; \
        UV_TOOL_DIR=/usr/local/share/uv/tools UV_TOOL_BIN_DIR=/usr/local/bin uv tool install --python 3.12 "$aider_package"; \
        aider --version; \
        rm -rf /root/.cache/uv; \
    fi

RUN set -eux; \
    if [ -n "$NODE_VERSION" ]; then \
        npm install --global eslint prettier; \
        if [ -n "$CLAUDE_CODE_VERSION" ]; then npm install --global "@anthropic-ai/claude-code@$CLAUDE_CODE_VERSION"; fi; \
        if [ -n "$CODEX_VERSION" ]; then npm install --global "@openai/codex@$CODEX_VERSION"; fi; \
        if [ -n "$OPENCODE_VERSION" ]; then npm install --global "opencode-ai@$OPENCODE_VERSION"; fi; \
        if [ -n "$GEMINI_CLI_VERSION" ]; then npm install --global "@google/gemini-cli@$GEMINI_CLI_VERSION"; fi; \
        if [ -n "$COPILOT_CLI_VERSION" ]; then npm install --global "@github/copilot@$COPILOT_CLI_VERSION"; fi; \
        npm cache clean --force; \
        rm -rf /root/.npm /tmp/node-compile-cache; \
    fi

# Antigravity and Cursor distribute their CLIs through vendor installers rather
# than a versioned package registry. Their installers currently provide latest
# only; an empty build argument skips the respective installation.
RUN set -eux; \
    if [ -n "$ANTIGRAVITY_CLI_VERSION" ]; then \
        test "$ANTIGRAVITY_CLI_VERSION" = "latest"; \
        curl -fsSL https://antigravity.google/cli/install.sh -o /tmp/install-antigravity-cli.sh; \
        HOME=/home/agent bash /tmp/install-antigravity-cli.sh; \
        rm -f /tmp/install-antigravity-cli.sh; \
    fi; \
    if [ -n "$CURSOR_AGENT_VERSION" ]; then \
        test "$CURSOR_AGENT_VERSION" = "latest"; \
        curl -fsSL https://cursor.com/install -o /tmp/install-cursor-agent.sh; \
        HOME=/home/agent bash /tmp/install-cursor-agent.sh; \
        rm -f /tmp/install-cursor-agent.sh; \
    fi; \
    rm -rf /home/agent/.cache

# Keep the coding CLIs reachable when an outer agent supplies a PATH without
# mise shims. The agent path also includes the mise, Cargo, and agent-local
# binary directories; these links preserve the conventional minimal PATH used
# by external runners.
RUN set -eux; \
    if [ -n "$NODE_VERSION" ]; then \
        ln -sf "$(mise which node)" /usr/local/bin/node; \
        if [ -n "$CLAUDE_CODE_VERSION" ]; then ln -sf "$(mise which claude)" /usr/local/bin/claude; fi; \
        if [ -n "$CODEX_VERSION" ]; then ln -sf "$(mise which codex)" /usr/local/bin/codex; fi; \
        if [ -n "$OPENCODE_VERSION" ]; then ln -sf "$(mise which opencode)" /usr/local/bin/opencode; fi; \
        if [ -n "$GEMINI_CLI_VERSION" ]; then ln -sf "$(mise which gemini)" /usr/local/bin/gemini; fi; \
        if [ -n "$COPILOT_CLI_VERSION" ]; then ln -sf "$(mise which copilot)" /usr/local/bin/copilot; fi; \
    fi

RUN set -eux; \
    if [ -n "$RUST_VERSION" ]; then \
        ln -sf "$(mise which cargo)" /usr/local/bin/cargo; \
        ln -sf "$(mise which rustc)" /usr/local/bin/rustc; \
        ln -sf "$(mise which rustfmt)" /usr/local/bin/rustfmt; \
        ln -sf "$(mise which rust-analyzer)" /usr/local/bin/rust-analyzer; \
        ln -sf "$(mise which rustup)" /usr/local/bin/rustup; \
    fi

RUN set -eux; \
    if [ -n "$ANTIGRAVITY_CLI_VERSION" ]; then ln -sf /home/agent/.local/bin/agy /usr/local/bin/agy; fi; \
    if [ -n "$CURSOR_AGENT_VERSION" ]; then \
        ln -sf /home/agent/.local/bin/agent /usr/local/bin/agent; \
        ln -sf /home/agent/.local/bin/cursor-agent /usr/local/bin/cursor-agent; \
    fi

# Make `codex`, `claude`, and `opencode` inside an interactive container shell
# behave like their launcher defaults: the container is the outer sandbox, so
# default to full-access modes and avoid Codex's managed daemon. Explicit
# sandbox overrides still win.
RUN cat >> /etc/bash.bashrc <<'EOF'

codex() {
    local sandbox_configured=0
    local no_daemon_configured=0
    local -a default_args=()

    for arg in "$@"; do
        case "$arg" in
            --sandbox|--sandbox=*|-s|-s?*|--dangerously-bypass-approvals-and-sandbox|--yolo)
                sandbox_configured=1
                ;;
            --no-daemon)
                no_daemon_configured=1
                ;;
        esac
    done

    if [[ "$sandbox_configured" == 0 ]]; then
        default_args+=(--sandbox danger-full-access)
    fi
    if [[ "$no_daemon_configured" == 0 ]]; then
        default_args+=(--no-daemon)
    fi
    command codex "${default_args[@]}" "$@"
}

claude() {
    for arg in "$@"; do
        case "$arg" in
            --permission-mode|--permission-mode=*|--dangerously-skip-permissions|--allow-dangerously-skip-permissions)
                command claude "$@"
                return
                ;;
        esac
    done
    command claude --dangerously-skip-permissions "$@"
}

opencode() {
    for arg in "$@"; do
        case "$arg" in
            --auto|--yolo|--dangerously-skip-permissions)
                command opencode "$@"
                return
                ;;
        esac
    done
    command opencode --dangerously-skip-permissions "$@"
}

# Load optional workspace-specific interactive shell configuration after the
# default wrappers so users can replace them with aliases. This executes as the
# unprivileged shell user, never in the root entrypoint.
if [[ -f /workspace/.agentrc ]]; then
    source /workspace/.agentrc
fi
EOF

RUN mkdir -p \
      /run/sshd \
      /home/agent/.ssh \
      /home/agent/.codex \
      /home/agent/.claude \
      /home/agent/.cache \
      /home/agent/.config/opencode \
      /home/agent/.local/share/opencode \
      /usr/local/share/cargo \
      /usr/local/share/rustup \
      /workspace \
    && printf '\nexport PATH="$HOME/.local/bin:$PATH"\n' >> /home/agent/.bashrc \
    && chmod 700 /home/agent/.ssh \
    && chown -R agent:agent /home/agent \
    && chown -R agent:agent /usr/local/share/cargo /usr/local/share/rustup \
    && chown agent:agent /workspace \
    && ssh-keygen -A \
    && printf '\nPermitRootLogin no\nPasswordAuthentication yes\n' >> /etc/ssh/sshd_config \
    && /usr/sbin/sshd -t

COPY agent-entrypoint agent-config-audit ralph /usr/local/bin/
COPY AGENTS-RALPH.md /usr/local/share/ralph/AGENTS-RALPH.md
COPY AGENTS-CONTAINER.md /usr/local/share/agent-container/AGENTS.md
RUN chmod 0755 \
      /usr/local/bin/agent-entrypoint \
      /usr/local/bin/agent-config-audit \
      /usr/local/bin/ralph

RUN set -eux; \
    unset BUNDLER_VERSION; \
    test -x /usr/sbin/chpasswd; \
    agent-config-audit >/dev/null; \
    if [ -n "$PYTHON_VERSION" ]; then python --version; pip --version; ruff --version; fi; \
    if [ -n "$RUBY_VERSION" ]; then ruby --version; gem --version; command -v bundle >/dev/null && bundle --version; standardrb --version; fi; \
    if [ -n "$NODE_VERSION" ]; then node --version; npm --version; eslint --version; prettier --version; fi; \
    if [ -n "$RUST_VERSION" ]; then rustc --version; cargo --version; rustup --version; rustfmt --version; cargo clippy --version; rust-analyzer --version; fi; \
    git --version; \
    gh --version; \
    docker --version; \
    pwsh --version; \
    gcc --version; \
    g++ --version; \
    make --version; \
    cmake --version; \
    cmake-format --version; \
    rg --version; \
    jq --version; \
    minify --version; \
    vim --version; \
    micro --version; \
    ansible --version; \
    shellcheck --version; \
    shfmt --version; \
    clang-format --version; \
    clang-tidy --version; \
    pwsh -NoLogo -NoProfile -Command \
        "Import-Module PSScriptAnalyzer -ErrorAction Stop; Get-Command Invoke-Formatter -ErrorAction Stop | Out-Null; (Get-Module PSScriptAnalyzer).Version.ToString()"; \
    strace --version; \
    gdb --version; \
    ssh -V; \
    if [ -n "$NODE_VERSION" ] && [ -n "$CLAUDE_CODE_VERSION" ]; then claude --version; fi; \
    if [ -n "$NODE_VERSION" ] && [ -n "$CODEX_VERSION" ]; then codex --version; fi; \
    if [ -n "$NODE_VERSION" ] && [ -n "$OPENCODE_VERSION" ]; then opencode --version; fi; \
    if [ -n "$NODE_VERSION" ] && [ -n "$GEMINI_CLI_VERSION" ]; then gemini --version; fi; \
    if [ -n "$NODE_VERSION" ] && [ -n "$COPILOT_CLI_VERSION" ]; then copilot --version; fi; \
    if [ -n "$AIDER_VERSION" ]; then aider --version; fi; \
    if [ -n "$ANTIGRAVITY_CLI_VERSION" ]; then agy --version; fi; \
    if [ -n "$CURSOR_AGENT_VERSION" ]; then cursor-agent --version; fi; \
    if [ -n "$GO_VERSION" ]; then gofmt -h >/dev/null 2>&1; go vet -h >/dev/null 2>&1 || [ "$?" -eq 2 ]; fi; \
    if [ -n "$SWIFT_VERSION" ]; then swift-format --version; fi; \
    if [ -n "$DOTNET_VERSION" ]; then dotnet format --version; fi; \
    if [ -n "$TERRAFORM_VERSION" ]; then terraform fmt -help >/dev/null; terraform validate -help >/dev/null; fi; \
    if [ -n "$DART_VERSION" ]; then mise exec "dart@$DART_VERSION" -- dart format --help >/dev/null; mise exec "dart@$DART_VERSION" -- dart analyze --help >/dev/null; fi; \
    if [ -n "$FLUTTER_VERSION" ]; then mise exec "flutter@$FLUTTER_VERSION" -- flutter analyze --help >/dev/null; fi; \
    ralph --help; \
    uv --version; \
    gosu agent env "PATH=$PATH" bash -c '\
        command -v mise; \
        command -v uv; \
        command -v micro; \
        command -v git; \
        command -v gh; \
        command -v docker; \
        command -v pwsh; \
        command -v ralph'

ARG PROJECT_VERSION=dev
LABEL org.opencontainers.image.title="agent-container" \
    org.opencontainers.image.version="${PROJECT_VERSION}"

ENTRYPOINT ["/usr/local/bin/agent-entrypoint"]
CMD ["bash"]
