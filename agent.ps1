#requires -Version 5.1

$ErrorActionPreference = 'Stop'
$Arguments = @($args)
$ContainerPath = '/home/agent/.local/bin:/usr/local/share/mise/shims:/usr/local/share/cargo/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin'

function Show-Usage {
    @'
Usage:
  agent [options] [PROFILE]
  agent init
  agent upgrade
  agent build [PROFILE] [docker-build-options...]
  agent root [command...]
  agent stop
  agent delete
  agent status
  agent list
  agent cd ID

Behavior:
  agent
      If a container is already running for the current directory, attach to
      it with an interactive shell.

      If no container is running but a stopped container exists, start it.
      When the last interactive terminal exits, the container is stopped.
      The launcher then asks whether to keep or delete the stopped container.

      If no container exists, start a new container with a shell.

      If the configured image does not exist, offer to build it before starting
      the container.

  agent upgrade
      Move legacy agent state directories into volumes.

  agent build [PROFILE] [OPTIONS...]
      Build the selected profile image. Options are passed to the selected
      container runtime's build command.

  agent PROFILE
      Start an interactive shell in a configured profile (such as dev or ops).
      Without PROFILE, the core profile is used.

  agent init
      Interactively create or update a profile, then install shortcuts for the
      launcher itself. Use --defaults-file FILE --yes for unattended setup,
      --project-local to write .agent-container/profiles, and --no-shortcuts
      when automation should only generate the profile.

      If AI_AGENT_HOME/versions.env exists, init previews its supported 0.1.x
      values, requires confirmation, writes the dev profile, and renames it to
      versions.env.0.1.x.bak.

      Creates 'agent' and 'agent-container' shortcuts in:

        ~/.agent-container/bin

      and appends that directory to the user PATH. It also adds `agent cd`
      integration to the current user's PowerShell profile. Run it again to
      refresh the shortcuts, PATH entry, and shell integration.

  agent tunnel
      Open the configured SSH tunnels to the running workspace container.

      The SSH host port and forwarded ports are read from the container. Exits
      with an error if the container was not created with --forward-port.

  agent root COMMAND...
      Execute COMMAND as root inside the running agent container for the
      current workspace. If COMMAND is omitted, open an interactive root shell.

      This is a host-side maintenance command intended for tasks such as
      installing system packages. It does not install sudo or grant the
      in-container 'agent' user permission to become root.

      Examples:
        agent root
        agent root apt-get update
        agent root apt-get install -y PACKAGE

  agent stop
      Stop the running agent container for the current workspace.

  agent delete
      Delete the agent container for the current workspace, if it exists.

      Works whether the container is running or stopped.

  agent status
      Show whether an agent container is running for the current workspace.

  agent list
      List the IDs of running agent containers.

  agent cd ID
      Change to the host workspace directory for the agent container ID.

      This requires the PowerShell integration installed by `agent init`.
      Without it, print the directory so it can be used with
      `Set-Location (agent cd ID)`.

Options:
  -p, --port PORT
      Publish an additional port.

      Examples:
        -p 3000
        -p 3000:3000
        -p 8080:3000
        -p 127.0.0.1:3000:3000

      A single port such as:

        -p 3000

      is interpreted as:

        -p 3000:3000

      Docker fixes published ports when a container is created. For an existing
      container, the requested mapping must already be configured. Otherwise,
      delete the container first:

        agent delete
        agent -p 3000 [command...]

      When a new container would have no published ports, the launcher asks
      for confirmation because ports cannot be added later.

  --ssh-port PORT
      Host port to map to container SSH port 22.

      This is published when at least one --forward-port is supplied. If
      omitted, the launcher chooses the first available port starting at 2222.

  --forward-port PORT
      Forward a port from your computer through SSH to the container.

      PORT forwards the same local and container port. LOCAL:CONTAINER uses a
      different local port. This option can be repeated.

      Examples:
        --forward-port 1455
        --forward-port 8080:3000

      The launcher starts sshd, publishes its SSH port on 127.0.0.1, and prints
      the ssh command to run on your computer. The forwarded service ports are
      carried inside the SSH connection and are not published by Docker.

  --limit-egress-to-host-port PORT[,PORT...]
      Restrict container egress to host.docker.internal on the specified TCP
      and UDP port or comma-separated ports. All other outbound traffic is
      blocked, including DNS and internet access.

      This only applies when creating a container. To change it, delete the
      existing container first.

      Example:
        agent --limit-egress-to-host-port 3000,8080 dev

  --credentials DIR
      Share credentials from a home-style profile directory, read-write.

      Supported directories are mounted when present:
        DIR/.ssh       -> /home/agent/.ssh
        DIR/.config/gh -> /home/agent/.config/gh

  --credentials-ro DIR
      Share the same supported credential directories read-only.

      Credential sharing only applies when creating a new container. It is
      never enabled by default.

  --docker-arg ARG
      Pass an additional argument directly to docker run.

      Can be specified multiple times.

      Example:
        agent --docker-arg --privileged dev

  -v, --verbose
      Print every container runtime command the launcher runs, quoted so it can be copied
      and rerun as-is, plus notes about launcher decisions.

      Output goes to stderr.

  --version
      Show the launcher release version.

  -h, --help
      Show this help.

Environment:
  AI_AGENT_HOME
      Agent configuration and persistent-state directory.

      Default:
        ~/.agent-container

  AI_AGENT_IMAGE
      Image repository/tag prefix for generated profile images.

      Default:
        agent-container:VERSION

  AI_AGENT_VERSION
      Agent container release version. This controls the default image tag and
      the version label added when the profile image is built.

      Default: the VERSION file in AI_AGENT_HOME

  AI_AGENT_SSH_PORT
      Preferred host SSH port when --forward-port is used.

      If unset, the launcher automatically finds an available port.

  AI_AGENT_FORWARD_PORT
      One SSH-forwarded port, in PORT or LOCAL:CONTAINER form.

  AI_AGENT_VERBOSE
      Set to 1 to enable verbose command logging without passing --verbose.

Persistent state:
  The following directories are mounted into every agent container:

    ~/.agent-container/volumes/.codex
        -> /home/agent/.codex

    ~/.agent-container/volumes/.claude
        -> /home/agent/.claude

    ~/.agent-container/volumes/.config/opencode
        -> /home/agent/.config/opencode

    ~/.agent-container/volumes/.local/share/opencode
        -> /home/agent/.local/share/opencode

Workspace:
  The current directory is mounted at:

    /workspace

Examples:
  agent init

  agent

  agent dev

  agent -p 3000 dev

  agent --verbose -p 3000 ops

  agent --ssh-port 2222 dev

  agent --forward-port 1455 dev

  agent --credentials "$HOME/.agent-credentials/work" dev

  agent --credentials-ro "$HOME/.agent-credentials/personal" ops

  agent root

  agent root apt-get install -y PACKAGE

  agent status

  agent stop

  agent delete
'@ | Write-Output
}

function Write-CommandLog {
    param([string[]] $CommandArguments)

    if (-not $script:VerboseLogging) { return }
    $quoted = $CommandArguments | ForEach-Object {
        if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ }
    }
    [Console]::Error.WriteLine("+ $($script:RuntimeCommand) $($quoted -join ' ')")
}

function Write-VerboseNote {
    param([string] $Message)

    if (-not $script:VerboseLogging) { return }
    [Console]::Error.WriteLine("# $Message")
}

# Docker fixes published ports when a container is created. Reusing or attaching
# with -p is valid only when each requested mapping is already configured.
function Get-RequestedPortSummary {
    param([string[]] $Ports)

    return (($Ports | ForEach-Object { "  -p $_" }) -join "`n")
}

function Test-RequestedPortsConfigured {
    param(
        [string] $Container,
        [string[]] $Ports
    )

    Write-CommandLog @('inspect', '--format', '{{json .HostConfig.PortBindings}}', $Container)
    $json = & docker inspect --format '{{json .HostConfig.PortBindings}}' $Container
    if ($LASTEXITCODE -ne 0) { throw "Unable to inspect container $Container." }
    $bindings = $json | ConvertFrom-Json
    $script:MissingPorts = [System.Collections.Generic.List[string]]::new()

    foreach ($requested in $Ports) {
        $parts = @($requested -split ':')
        $containerSpec = $parts[-1]
        $containerParts = @($containerSpec -split '/', 2)
        $containerPort = $containerParts[0]
        $protocol = if ($containerParts.Count -gt 1) { $containerParts[1] } else { 'tcp' }

        if ($parts.Count -eq 1) {
            $hostPort = $containerPort
            $hostIp = $null
        } else {
            $hostPort = $parts[-2]
            $hostIp = if ($parts.Count -gt 2) { ($parts[0..($parts.Count - 3)] -join ':') } else { $null }
        }

        $property = $bindings.PSObject.Properties | Where-Object Name -CEQ "${containerPort}/${protocol}"
        $matched = $false
        if ($property) {
            foreach ($binding in @($property.Value)) {
                $ipMatches = $null -eq $hostIp -or $binding.HostIp -ceq $hostIp -or
                    ($hostIp -eq '0.0.0.0' -and -not $binding.HostIp)
                if ($binding.HostPort -ceq $hostPort -and $ipMatches) {
                    $matched = $true
                    break
                }
            }
        }
        if (-not $matched) { $script:MissingPorts.Add($requested) }
    }

    return -not $script:MissingPorts.Count
}

function Test-RequestedForwardsConfigured {
    param(
        [string] $Container,
        [string[]] $Ports
    )

    $expected = $Ports -join ','
    $labelArguments = @('inspect', '--format', '{{index .Config.Labels "agent-forward-ports"}}', $Container)
    Write-CommandLog $labelArguments
    $configured = & docker @labelArguments
    if ($LASTEXITCODE -ne 0) { throw "Unable to inspect container $Container." }

    $sshArguments = @('inspect', '--format', '{{with index .NetworkSettings.Ports "22/tcp"}}{{(index . 0).HostPort}}{{end}}', $Container)
    Write-CommandLog $sshArguments
    $sshPort = & docker @sshArguments
    if ($LASTEXITCODE -ne 0) { throw "Unable to inspect container $Container." }

    return $configured -ceq $expected -and [bool] $sshPort
}

function Throw-ForwardsRequireNewContainer {
    throw "This container is already created without the requested SSH forwards.`nDelete it and start over with the forwarding option:`n  agent delete`n  agent --forward-port PORT [command...]"
}

function Throw-PortsRequireNewContainer {
    throw "This container is already created, and its port configuration cannot be changed.`nIt does not publish:`n$(Get-RequestedPortSummary $script:MissingPorts)`n`nDelete the container and start over with the port option:`n  agent delete`n  agent -p PORT [command...]"
}

function Test-EgressLimitConfigured {
    param(
        [string] $Container,
        [string] $Ports
    )

    $labelArguments = @('inspect', '--format', '{{index .Config.Labels "agent-limit-egress-to-host-ports"}}', $Container)
    Write-CommandLog $labelArguments
    $configured = & docker @labelArguments
    if ($LASTEXITCODE -ne 0) { throw "Unable to inspect container $Container." }

    return $configured -ceq $Ports
}

function Throw-EgressLimitRequiresNewContainer {
    throw "The egress limit can only be configured when creating a container.`nDelete the existing workspace container, then relaunch with:`n  agent delete`n  agent --limit-egress-to-host-port PORT[,PORT...] [command...]"
}

function Write-PublishedPorts {
    param([string] $Container)

    Write-CommandLog @('port', $Container)
    $ports = @(& docker port $Container)
    if ($LASTEXITCODE -ne 0) { throw "Unable to query published ports for container $Container." }
    Write-Output 'Published ports:'
    if ($ports.Count) {
        $ports | ForEach-Object { Write-Output "  $_" }
    } else {
        Write-Output '  (none)'
    }
}

function Confirm-NoPublishedPorts {
    $response = Read-Host "Are you sure you don't want to publish any ports? Once created, ports cannot be added later. [y/N]"
    if ($response -notmatch '^(?i:y|yes)$') {
        throw 'Cancelled.'
    }
}

function Assert-DockerAvailable {
    if (-not $script:RuntimeExecutable) {
        throw "The selected container runtime '$($script:RuntimeName)' was not found. Install and start it, then try again."
    }
}

function Get-MatchingContainer {
    param([switch] $IncludeStopped)

    $dockerArguments = @('ps')
    if ($IncludeStopped) { $dockerArguments += '-a' }
    $dockerArguments += @(
        '--filter', 'label=agent-container=true',
        '--filter', "label=agent-workspace=$script:WorkspaceId",
        '--filter', "label=agent-profile=$($script:Profile.Name)",
        '--filter', "label=agent-profile-hash=$($script:Profile.Hash)",
        '--format', '{{.ID}}'
    )
    Write-CommandLog $dockerArguments
    $result = & docker @dockerArguments
    if ($LASTEXITCODE -ne 0) {
        throw 'Unable to query Docker. Make sure Docker Desktop is running.'
    }
    return @($result)[0]
}

function Get-RunningContainer {
    $container = Get-MatchingContainer
    if (-not $container) {
        throw "No running agent container found for:`n  $script:Workspace"
    }
    return $container
}

function Get-ContainerWorkspacePath {
    param([Parameter(Mandatory)] [string] $ContainerId)

    $listArguments = @(
        'ps', '-aq',
        '--filter', 'label=agent-container=true',
        '--filter', "id=$ContainerId",
        '--format', '{{.ID}}'
    )
    Write-CommandLog $listArguments
    $container = @(& docker @listArguments)[0]
    if ($LASTEXITCODE -ne 0) {
        throw 'Unable to query Docker. Make sure Docker Desktop is running.'
    }
    if (-not $container) {
        throw "No agent container found with ID: $ContainerId"
    }

    $inspectArguments = @('inspect', '--format', '{{index .Config.Labels "agent-workspace-path"}}', $container)
    Write-CommandLog $inspectArguments
    $workspacePath = (@(& docker @inspectArguments) -join "`n").Trim()
    if ($LASTEXITCODE -ne 0) {
        throw "Unable to inspect container $container."
    }
    if (-not $workspacePath) {
        throw "Agent container $container has no workspace path."
    }
    if (-not (Test-Path -LiteralPath $workspacePath -PathType Container)) {
        throw "The workspace directory for agent container ${container} no longer exists: $workspacePath"
    }

    return $workspacePath
}

function Test-CodexControlSocketIsolated {
    param([string] $Container)

    $inspectArguments = @(
        'inspect', '--format',
        '{{range .Mounts}}{{if and (eq .Destination "/home/agent/.codex/app-server-control") (eq .Type "tmpfs")}}true{{end}}{{end}}{{range $destination, $_ := .HostConfig.Tmpfs}}{{if eq $destination "/home/agent/.codex/app-server-control"}}true{{end}}{{end}}',
        $Container
    )
    Write-CommandLog $inspectArguments
    $isolationMount = & docker @inspectArguments
    if ($LASTEXITCODE -ne 0) {
        throw "Unable to inspect container $Container."
    }
    return ((@($isolationMount) -join "`n").Trim() -match 'true')
}

function Assert-CodexControlSocketIsolated {
    param([string] $Container)

    if (-not (Test-CodexControlSocketIsolated $Container)) {
        throw "This workspace container predates Codex control-socket isolation and cannot be reused safely. Delete it, then run agent [PROFILE]."
    }
}

function Test-PortAvailable {
    param([int] $Port)

    $listener = $null
    try {
        $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $Port)
        $listener.Start()
        return $true
    }
    catch [System.Net.Sockets.SocketException] {
        return $false
    }
    finally {
        if ($listener) { $listener.Stop() }
    }
}

function Test-GitSymlinkPlaceholder {
    param(
        [string] $Path,
        [string] $ExpectedTarget
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    try {
        return (Get-Content -LiteralPath $Path -Raw).Trim() -eq $ExpectedTarget
    }
    catch {
        return $false
    }
}

function Get-SshPort {
    if ($script:SshHostPort) { return $script:SshHostPort }
    foreach ($port in 2222..2299) {
        if (Test-PortAvailable $port) { return $port }
    }
    throw 'Unable to find an available SSH host port between 2222 and 2299.'
}

function Invoke-AgentBuild {
    param([string[]] $DockerBuildArguments = @())

    $buildArguments = [System.Collections.Generic.List[string]]::new()
    $profileDockerfile = if ($script:Profile.Name -eq 'core') { Join-Path $script:AgentHome 'Dockerfile.core' } else { Join-Path $script:AgentHome "dockerfiles/Dockerfile.$($script:Profile.Name)" }
    $projectDockerfile = Join-Path (Get-Location) ".agent-container/dockerfiles/Dockerfile.$($script:Profile.Name)"
    if ($script:Profile.Name -ne 'core' -and (Test-Path -LiteralPath $projectDockerfile -PathType Leaf)) { $profileDockerfile = $projectDockerfile }
    if ($script:Profile.Name -ne 'core' -and -not (Test-Path -LiteralPath $profileDockerfile -PathType Leaf)) {
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $profileDockerfile) | Out-Null
        Copy-Item -LiteralPath (Join-Path $script:AgentHome 'profiles/templates/Dockerfile.profile') -Destination $profileDockerfile
    }

    foreach ($key in ($script:Profile.Settings.Keys | Sort-Object)) {
        if ($key -in @('PROFILE_KIND', 'PARENT_PROFILE', 'AI_AGENT_RUNTIME', 'AI_AGENT_RUNTIME_COMMAND', 'AI_AGENT_IMAGE')) { continue }
        $buildArguments.Add('--build-arg')
        $buildArguments.Add("$key=$($script:Profile.Settings[$key])")
    }

    if ($script:Profile.ParentName) {
        $previousProfile = $env:AI_AGENT_PROFILE
        try { $env:AI_AGENT_PROFILE = $script:Profile.ParentName; & $PSCommandPath build } finally { $env:AI_AGENT_PROFILE = $previousProfile }
        if ($LASTEXITCODE -ne 0) { throw "Parent profile build failed with exit code $LASTEXITCODE." }
    }
    $baseArguments = if ($script:Profile.ParentName) { @('--build-arg', "BASE_IMAGE=$($script:ParentImage)") } else { @() }
    $arguments = @('build') + $buildArguments.ToArray() + $baseArguments + @('--build-arg', "PROFILE_NAME=$($script:Profile.Name)", '--build-arg', "PROFILE_HASH=$($script:Profile.Hash)", '--build-arg', "PROFILE_VERSION=$($script:Profile.Version)", '--build-arg', "PROJECT_VERSION=$($script:AgentVersion)") + $DockerBuildArguments + @('--tag', $script:Image, '-f', $profileDockerfile, $script:AgentHome)
    Write-CommandLog $arguments
    & docker @arguments
    if ($LASTEXITCODE -ne 0) { throw "Container runtime image build failed with exit code $LASTEXITCODE." }
}

function Assert-AgentImage {
    Write-CommandLog @('image', 'inspect', $script:Image)
    & docker image inspect $script:Image 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0) { return }

    Write-Output "Container image '$($script:Image)' is not built for runtime '$($script:RuntimeName)'."
    if ([Console]::IsInputRedirected) {
        throw "Run 'agent build' to build it, then try again."
    }

    $response = Read-Host 'Build it now? [Y/n]'
    if (-not $response -or $response -match '^(?i:y|yes)$') {
        Invoke-AgentBuild
        return
    }

    throw "Build cancelled. Run 'agent build' when you are ready."
}

function Invoke-Docker {
    param([string[]] $DockerArguments)
    Write-CommandLog $DockerArguments
    & docker @DockerArguments
    exit $LASTEXITCODE
}

function Remove-StaleSessionMarkers {
    param([string] $ContainerName)

    if (-not (Test-Path -LiteralPath $script:SessionsDir -PathType Container)) { return }
    $markers = Get-ChildItem -LiteralPath $script:SessionsDir -Filter "$ContainerName.*" -ErrorAction SilentlyContinue
    foreach ($marker in $markers) {
        $name = [string] $marker.Name
        $separator = $name.LastIndexOf('.')
        if ($separator -lt 0) { continue }
        $processId = 0
        if (-not [int]::TryParse($name.Substring($separator + 1), [ref] $processId)) { continue }
        if ($processId -eq $PID) { continue }
        if (-not (Get-Process -Id $processId -ErrorAction SilentlyContinue)) {
            Remove-Item -LiteralPath $marker.FullName -Force
        }
    }
}

function Add-SessionMarker {
    param([string] $ContainerName)

    New-Item -ItemType Directory -Force -Path $script:SessionsDir | Out-Null
    Remove-StaleSessionMarkers $ContainerName
    New-Item -ItemType File -Force -Path (Join-Path $script:SessionsDir "$ContainerName.$PID") | Out-Null
}

function Confirm-ContainerDisposition {
    param([string] $Container)

    if ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected) {
        Write-Output "Keeping stopped agent container $Container"
        return
    }

    while ($true) {
        try {
            $response = Read-Host 'Keep or delete the stopped agent container? [K/d]'
        }
        catch {
            $response = 'keep'
        }

        if (-not $response -or $response -match '^(?i:k|keep)$') {
            Write-Output "Keeping stopped agent container $Container"
            return
        }
        if ($response -match '^(?i:d|delete)$') {
            Write-Output "Deleting agent container $Container"
            Write-CommandLog @('rm', $Container)
            & docker rm $Container | Out-Null
            if ($LASTEXITCODE -ne 0) {
                [Console]::Error.WriteLine("Unable to delete agent container $Container")
            }
            return
        }

        Write-Output "Please enter 'keep' or 'delete'."
    }
}

function Remove-SessionMarker {
    param([string] $ContainerName)

    Remove-Item -LiteralPath (Join-Path $script:SessionsDir "$ContainerName.$PID") -Force -ErrorAction SilentlyContinue
    Remove-StaleSessionMarkers $ContainerName
    $markers = @(Get-ChildItem -LiteralPath $script:SessionsDir -Filter "$ContainerName.*" -ErrorAction SilentlyContinue)
    if ($markers.Count -gt 0) { return }

    $running = Get-MatchingContainer
    if ($running) {
        Write-Output "Stopping agent container $running"
        Write-CommandLog @('stop', $running)
        & docker stop $running | Out-Null
        if ($LASTEXITCODE -ne 0) {
            [Console]::Error.WriteLine("Unable to stop agent container $running")
            return
        }
    }

    $container = Get-MatchingContainer -IncludeStopped
    if ($container) { Confirm-ContainerDisposition $container }
}

function Invoke-InteractiveDocker {
    param(
        [string] $ContainerName,
        [string[]] $DockerArguments
    )

    Add-SessionMarker $ContainerName
    Write-CommandLog $DockerArguments
    try {
        & docker @DockerArguments
        $exitCode = $LASTEXITCODE
    }
    finally {
        Remove-SessionMarker $ContainerName
    }
    exit $exitCode
}

function Resolve-AgentProfile {
    param(
        [string] $Profile,
        [string] $AgentHome,
        [string] $Workspace,
        [string[]] $Ancestors = @()
    )

    if ($Profile -notmatch '^[a-z0-9][a-z0-9_-]*$') {
        throw "Invalid profile name: $Profile"
    }
    if ($Ancestors -contains $Profile) { throw "Profile inheritance cycle: $($Ancestors -join ' -> ') -> $Profile" }

    $globalProfiles = Join-Path $AgentHome 'profiles'
    $projectProfiles = Join-Path $Workspace '.agent-container/profiles'
    $profileFiles = @(
        (Join-Path $globalProfiles "presets/$Profile.env"),
        (Join-Path $globalProfiles "$Profile.env"),
        (Join-Path $projectProfiles "$Profile.env")
    )
    if ($Profile -ne 'core' -and -not ($profileFiles | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf })) {
        $names = @(
            (Get-ChildItem -LiteralPath $globalProfiles -Filter '*.env' -File -ErrorAction SilentlyContinue | ForEach-Object BaseName),
            (Get-ChildItem -LiteralPath (Join-Path $globalProfiles 'presets') -Filter '*.env' -File -ErrorAction SilentlyContinue | ForEach-Object BaseName),
            (Get-ChildItem -LiteralPath $projectProfiles -Filter '*.env' -File -ErrorAction SilentlyContinue | ForEach-Object BaseName)
        ) | Sort-Object -Unique
        $configured = if ($names) { $names -join ', ' } else { 'none' }
        throw "Unknown profile '$Profile'. Configured profiles: $configured."
    }

    $settings = @{}
    foreach ($profileFile in $profileFiles) {
        if (-not (Test-Path -LiteralPath $profileFile -PathType Leaf)) { continue }
        foreach ($line in Get-Content -LiteralPath $profileFile) {
            if (-not $line -or $line.StartsWith('#')) { continue }
            if ($line -notmatch '^([A-Z][A-Z0-9_]*)=(.*)$' -or $Matches[2].Contains("`t")) {
                throw "Invalid profile entry in ${profileFile}: $line"
            }
            $settings[$Matches[1]] = $Matches[2]
        }
    }

    $parentProfile = $settings['PARENT_PROFILE']
    if ($Profile -eq 'core' -and $parentProfile) { throw 'The core profile cannot have a parent profile.' }
    if ($Profile -ne 'core' -and -not $parentProfile) { throw "Profile '$Profile' must declare PARENT_PROFILE. Select a parent with agent init or add PARENT_PROFILE=core." }
    $parentHash = ''
    $parentVersion = ''
    if ($parentProfile) {
        $parent = Resolve-AgentProfile -Profile $parentProfile -AgentHome $AgentHome -Workspace $Workspace -Ancestors ($Ancestors + $Profile)
        $parentHash = $parent.Hash
        $parentVersion = $parent.Version
    }
    $version = if ($settings['PROFILE_VERSION']) { $settings['PROFILE_VERSION'] } else { '1' }
    if ($version -notmatch '^\d+$') { throw 'PROFILE_VERSION must be a positive integer.' }
    $canonical = @("PROFILE=$Profile") + @($settings.Keys | Sort-Object | ForEach-Object { "$_=$($settings[$_])" }) + @("PARENT_HASH=$parentHash")
    $sha256 = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = $sha256.ComputeHash([System.Text.Encoding]::UTF8.GetBytes(($canonical -join "`n") + "`n"))
    }
    finally {
        $sha256.Dispose()
    }
    [pscustomobject]@{
        Name = $Profile
        Settings = $settings
        ParentName = $parentProfile
        ParentHash = $parentHash
        ParentVersion = $parentVersion
        Version = $version
        Hash = (-join ($bytes | ForEach-Object { $_.ToString('x2') })).Substring(0, 12)
    }
}

function Read-InitDefaults {
    param([string] $Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "Defaults file is not readable: $Path" }
    $values = @{}
    foreach ($line in Get-Content -LiteralPath $Path) {
        if (-not $line -or $line.StartsWith('#')) { continue }
        if ($line -notmatch '^([A-Z][A-Z0-9_]*)=(.*)$' -or $Matches[2].Contains("`t")) {
            throw "Invalid defaults entry: $line"
        }
        $values[$Matches[1]] = $Matches[2]
    }
    return $values
}

# Mirror the Bash migration mapping. Legacy values are parsed as data, never
# dot-sourced, so an old versions.env cannot execute PowerShell during init.
function Read-LegacyVersions {
    param([string] $Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    $backupPath = "$Path.0.1.x.bak"
    if (Test-Path -LiteralPath $backupPath) { throw "Legacy backup already exists: $backupPath. Refusing to overwrite it." }
    $values = @{ PROFILE = 'dev'; SCOPE = 'global'; PROFILE_KIND = 'dev' }
    foreach ($line in Get-Content -LiteralPath $Path) {
        if (-not $line -or $line.StartsWith('#')) { continue }
        if ($line -notmatch '^([A-Z][A-Z0-9_]*)=(.*)$' -or $Matches[2].Contains("`t")) {
            throw "Malformed legacy versions.env entry: $line"
        }
        $key = switch ($Matches[1]) {
            'CLAUDE_CODE_VERSION' { 'CLAUDE_VERSION'; break }
            { $_ -in @('AI_AGENT_IMAGE', 'CODEX_VERSION', 'OPENCODE_VERSION', 'RUBY_VERSION', 'NODE_VERSION', 'PYTHON_VERSION', 'TERRAFORM_VERSION') } { $_; break }
            default { $null }
        }
        if ($key) { $values[$key] = $Matches[2] }
    }
    Write-Host 'Legacy versions.env migration preview: dev (global)'
    foreach ($key in 'AI_AGENT_IMAGE', 'CODEX_VERSION', 'CLAUDE_VERSION', 'OPENCODE_VERSION', 'RUBY_VERSION', 'NODE_VERSION', 'PYTHON_VERSION', 'TERRAFORM_VERSION') {
        if ($values.ContainsKey($key)) { Write-Host "  $key=$($values[$key])" }
    }
    return $values
}

function Backup-LegacyVersions {
    param([string] $Path)
    $backupPath = "$Path.0.1.x.bak"
    if (Test-Path -LiteralPath $backupPath) { throw "Legacy backup already exists: $backupPath; leaving it unchanged." }
    Move-Item -LiteralPath $Path -Destination $backupPath -ErrorAction Stop
    Write-Output "Migrated legacy configuration backup: $backupPath"
}

function Invoke-ProfileInit {
    param(
        [string[]] $InitArguments,
        [string] $AgentHome,
        [string] $Workspace
    )
    $defaultsFile = $null
    $projectLocal = $false
    $assumeYes = $false
    $legacyMigration = $false
    $script:InitSkipShortcuts = $false
    for ($index = 0; $index -lt $InitArguments.Count; $index++) {
        switch ($InitArguments[$index]) {
            '--defaults-file' {
                if (++$index -ge $InitArguments.Count) { throw 'Missing value for init --defaults-file' }
                $defaultsFile = $InitArguments[$index]
            }
            '--project-local' { $projectLocal = $true }
            '--yes' { $assumeYes = $true }
            '--no-shortcuts' { $script:InitSkipShortcuts = $true }
            '--help' {
                @'
Usage: agent init [--defaults-file FILE] [--project-local] [--yes] [--no-shortcuts]

Interactively creates a global profile under AI_AGENT_HOME/profiles, or a
project profile under .agent-container/profiles with --project-local. A
defaults file uses KEY=VALUE lines; supported init keys are PROFILE, SCOPE,
PROFILE_KIND, PROFILE_VERSION, PARENT_PROFILE, AI_AGENT_RUNTIME, AI_AGENT_RUNTIME_COMMAND, AI_AGENT_IMAGE, CODEX_VERSION, CLAUDE_VERSION, OPENCODE_VERSION,
RUBY_VERSION, NODE_VERSION, PYTHON_VERSION, and TERRAFORM_VERSION.
'@ | Write-Output
                return
            }
            default { throw "Unknown init option: $($InitArguments[$index])" }
        }
    }
    $legacyPath = Join-Path $AgentHome 'versions.env'
    $values = if ($defaultsFile) { Read-InitDefaults $defaultsFile } elseif (Test-Path -LiteralPath $legacyPath -PathType Leaf) { $legacyMigration = $true; Read-LegacyVersions $legacyPath } else { @{} }
    if (-not $defaultsFile -and -not $legacyMigration) {
        $values['PROFILE'] = Read-Host 'Profile (1 core, 2 dev, 3 ops, 4 custom; or a name) [2]'
        if (-not $values['PROFILE']) { $values['PROFILE'] = '2' }
        switch ($values['PROFILE']) {
            '1' { $values['PROFILE'] = 'core' }
            '2' { $values['PROFILE'] = 'dev' }
            '3' { $values['PROFILE'] = 'ops' }
            '4' {
                $values['PROFILE'] = Read-Host 'Custom profile name [custom]'
                if (-not $values['PROFILE']) { $values['PROFILE'] = 'custom' }
            }
        }
        $scopeDefault = if ($projectLocal) { 'project' } else { 'global' }
        $values['SCOPE'] = Read-Host "Write scope (global or project) [$scopeDefault]"
        if (-not $values['SCOPE']) { $values['SCOPE'] = $scopeDefault }
        if ($values['PROFILE'] -ne 'core') {
            $values['PARENT_PROFILE'] = Read-Host 'Parent profile [core]'
            if (-not $values['PARENT_PROFILE']) { $values['PARENT_PROFILE'] = 'core' }
        }
        foreach ($prompt in @(
            @('AI_AGENT_RUNTIME', 'Container runtime (1 Docker, 2 Podman, 3 Custom) [1]'),
            @('CODEX_VERSION', 'Codex version (blank to skip)'),
            @('CLAUDE_VERSION', 'Claude Code version (blank to skip)'),
            @('OPENCODE_VERSION', 'OpenCode version (blank to skip)'),
            @('RUBY_VERSION', 'Ruby version (blank to skip)'),
            @('NODE_VERSION', 'Node version (blank to skip)'),
            @('PYTHON_VERSION', 'Python version (blank to skip)'),
            @('TERRAFORM_VERSION', 'Terraform version (blank to skip)')
        )) { $values[$prompt[0]] = Read-Host $prompt[1] }
        if (-not $values['AI_AGENT_RUNTIME']) { $values['AI_AGENT_RUNTIME'] = '1' }
        switch ($values['AI_AGENT_RUNTIME']) {
            '1' { $values['AI_AGENT_RUNTIME'] = 'docker' }
            '2' { $values['AI_AGENT_RUNTIME'] = 'podman' }
            '3' { $values['AI_AGENT_RUNTIME'] = 'custom'; $values['AI_AGENT_RUNTIME_COMMAND'] = Read-Host 'Custom container runtime command [docker]'; if (-not $values['AI_AGENT_RUNTIME_COMMAND']) { $values['AI_AGENT_RUNTIME_COMMAND'] = 'docker' } }
        }
    }
    # Legacy migration bypasses the normal questionnaire, so ask for the
    # runtime here to keep every interactive `agent init` flow consistent.
    if (-not $defaultsFile -and -not $values['AI_AGENT_RUNTIME']) {
        $values['AI_AGENT_RUNTIME'] = Read-Host 'Container runtime (1 Docker, 2 Podman, 3 Custom) [1]'
        if (-not $values['AI_AGENT_RUNTIME']) { $values['AI_AGENT_RUNTIME'] = '1' }
        switch ($values['AI_AGENT_RUNTIME']) {
            '1' { $values['AI_AGENT_RUNTIME'] = 'docker' }
            '2' { $values['AI_AGENT_RUNTIME'] = 'podman' }
            '3' { $values['AI_AGENT_RUNTIME'] = 'custom'; $values['AI_AGENT_RUNTIME_COMMAND'] = Read-Host 'Custom container runtime command [docker]'; if (-not $values['AI_AGENT_RUNTIME_COMMAND']) { $values['AI_AGENT_RUNTIME_COMMAND'] = 'docker' } }
        }
    }
    $profileName = if ($values['PROFILE']) { $values['PROFILE'] } else { 'dev' }
    if ($profileName -notmatch '^[a-z0-9][a-z0-9_-]*$') { throw "Invalid profile name: $profileName" }
    $scope = if ($values['SCOPE']) { $values['SCOPE'] } elseif ($projectLocal) { 'project' } else { 'global' }
    if ($scope -notin @('global', 'project')) { throw 'SCOPE must be global or project.' }
    $targetDirectory = if ($scope -eq 'project') { Join-Path $Workspace '.agent-container/profiles' } else { Join-Path $AgentHome 'profiles' }
    if (-not $values['PROFILE_KIND']) { $values['PROFILE_KIND'] = $profileName }
    if ($profileName -ne 'core' -and -not $values['PARENT_PROFILE']) { $values['PARENT_PROFILE'] = 'core' }
    $existingProfilePath = Join-Path $targetDirectory "$profileName.env"
    if (-not $values['PROFILE_VERSION'] -and (Test-Path -LiteralPath $existingProfilePath -PathType Leaf)) {
        $existingVersion = (Get-Content -LiteralPath $existingProfilePath | Where-Object { $_ -match '^PROFILE_VERSION=(\d+)$' } | Select-Object -First 1)
        $values['PROFILE_VERSION'] = if ($existingVersion) { ([int]($existingVersion -replace '^PROFILE_VERSION=', '') + 1).ToString() } else { '1' }
    }
    if (-not $values['PROFILE_VERSION']) { $values['PROFILE_VERSION'] = '1' }
    if (-not $values['AI_AGENT_RUNTIME']) { $values['AI_AGENT_RUNTIME'] = 'docker' }
    if ($values['AI_AGENT_RUNTIME'] -notin @('docker', 'podman', 'custom', 'rancher-desktop', 'colima', 'orbstack')) {
        throw 'AI_AGENT_RUNTIME must be docker, podman, or custom.'
    }
    if ($values['AI_AGENT_RUNTIME'] -eq 'custom' -and -not $values['AI_AGENT_RUNTIME_COMMAND']) { throw 'AI_AGENT_RUNTIME_COMMAND is required when AI_AGENT_RUNTIME=custom.' }
    Write-Output "Profile summary: $profileName ($scope)"
    foreach ($key in 'PROFILE_KIND', 'PROFILE_VERSION', 'PARENT_PROFILE', 'AI_AGENT_RUNTIME', 'AI_AGENT_RUNTIME_COMMAND', 'AI_AGENT_IMAGE', 'CODEX_VERSION', 'CLAUDE_VERSION', 'OPENCODE_VERSION', 'RUBY_VERSION', 'NODE_VERSION', 'PYTHON_VERSION', 'TERRAFORM_VERSION') {
        if ($values[$key]) { Write-Output "  $key=$($values[$key])" }
    }
    if (-not $assumeYes -and (Read-Host 'Write this profile? [y/N]') -notmatch '^[Yy](es)?$') {
        Write-Output 'Profile creation cancelled.'
        return
    }
    $null = New-Item -ItemType Directory -Force -Path $targetDirectory
    $profilePath = Join-Path $targetDirectory "$profileName.env"
    $contents = @('# Generated by agent init. Edit values or rerun init to update.', "PROFILE_KIND=$($values['PROFILE_KIND'])", "PROFILE_VERSION=$($values['PROFILE_VERSION'])")
    if ($profileName -ne 'core') { $contents += "PARENT_PROFILE=$($values['PARENT_PROFILE'])" }
    foreach ($key in 'AI_AGENT_RUNTIME', 'AI_AGENT_RUNTIME_COMMAND', 'AI_AGENT_IMAGE', 'CODEX_VERSION', 'CLAUDE_VERSION', 'OPENCODE_VERSION', 'RUBY_VERSION', 'NODE_VERSION', 'PYTHON_VERSION', 'TERRAFORM_VERSION') {
        if ($values[$key]) { $contents += "$key=$($values[$key])" }
    }
    Set-Content -LiteralPath $profilePath -Value $contents -Encoding ASCII
    if ($profileName -ne 'core') {
        $profileDockerfile = Join-Path (Join-Path (Split-Path -Parent $targetDirectory) 'dockerfiles') "Dockerfile.$profileName"
        if (-not (Test-Path -LiteralPath $profileDockerfile -PathType Leaf) -and (Test-Path -LiteralPath (Join-Path $AgentHome 'profiles/templates/Dockerfile.profile') -PathType Leaf)) {
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $profileDockerfile) | Out-Null
            Copy-Item -LiteralPath (Join-Path $AgentHome 'profiles/templates/Dockerfile.profile') -Destination $profileDockerfile
        }
    }
    Write-Output "Wrote profile: $profilePath"
    if ($legacyMigration) { Backup-LegacyVersions $legacyPath }
}

try {
    $script:AgentHome = if ($env:AI_AGENT_HOME) {
        [System.IO.Path]::GetFullPath($env:AI_AGENT_HOME)
    } else {
        [System.IO.Path]::GetFullPath((Join-Path $HOME '.agent-container'))
    }
    $upgradeScript = Join-Path $PSScriptRoot 'upgrade.ps1'
    if ($Arguments.Count -and $Arguments[0] -eq 'upgrade') {
        if ($Arguments.Count -ne 1) { throw 'Usage: agent upgrade' }
        & $upgradeScript -AgentHome $script:AgentHome
        exit $LASTEXITCODE
    }
    $upgradeNeeded = @('.codex', '.claude', '.config', '.local') | Where-Object {
        Test-Path -LiteralPath (Join-Path $script:AgentHome $_)
    }
    if ($upgradeNeeded -and ($Arguments.Count -eq 0 -or $Arguments[0] -notin @('--help', '-h', '--version'))) {
        if ([Console]::IsInputRedirected -or [Console]::IsErrorRedirected) {
            throw "Legacy agent state needs upgrading. Run 'agent upgrade' before continuing."
        }
        $answer = Read-Host 'Legacy agent state found. Run upgrade now? [y/N]'
        if ($answer -match '^[Yy]([Ee][Ss])?$') {
            & $upgradeScript -AgentHome $script:AgentHome
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
            Write-Output 'Upgrade complete. Please re-run your original command.'
            exit 0
        }
    }
    $versionFile = Join-Path $script:AgentHome 'VERSION'
    if (-not (Test-Path -LiteralPath $versionFile -PathType Leaf)) {
        throw "Project version file is missing: $versionFile"
    }
    $script:ProjectVersion = (Get-Content -LiteralPath $versionFile -Raw).Trim()
    if ($script:ProjectVersion -notmatch '^\d+\.\d+\.\d+(?:[-.][0-9A-Za-z.-]+)?$') {
        throw "Invalid project version in ${versionFile}: $($script:ProjectVersion)"
    }
    if ($Arguments.Count -and $Arguments[0] -eq '--version') {
        Write-Output "agent $($script:ProjectVersion)"
        exit 0
    }
    $script:AgentVersion = if ($env:AI_AGENT_VERSION) { $env:AI_AGENT_VERSION } else { $script:ProjectVersion }
    if ($script:AgentVersion -notmatch '^\d+\.\d+\.\d+(?:[-.][0-9A-Za-z.-]+)?$') {
        throw "Invalid agent container version: $($script:AgentVersion)"
    }
    $script:VerboseLogging = $env:AI_AGENT_VERBOSE -eq '1'
    $script:SshHostPort = $env:AI_AGENT_SSH_PORT
    $script:Workspace = (Get-Item -LiteralPath (Get-Location).Path).FullName
    $requestedProfile = if ($env:AI_AGENT_PROFILE) { $env:AI_AGENT_PROFILE } else { 'core' }
    $legacyCommands = @('init', 'build', 'root', 'stop', 'delete', 'status', 'list', 'ls', 'cd', 'tunnel', 'exec', 'codex', 'claude', 'opencode')
    if ($Arguments.Count -and $Arguments[0] -match '^-') {
        # Options precede the profile in the documented form (`agent -p 3000 dev`).
        # Skip option values while looking for that positional profile.
        $profileIndex = -1
        for ($scan = 0; $scan -lt $Arguments.Count;) {
            $candidate = $Arguments[$scan]
            if ($candidate -in @('-p', '--port', '--ssh-port', '--forward-port', '--limit-egress-to-host-port', '--credentials', '--credentials-ro', '--docker-arg')) {
                $scan += 2
            } elseif ($candidate -in @('-v', '--verbose', '-h', '--help', '--version', '--print-profile')) {
                $scan++
            } elseif ($candidate -eq '--' -or $candidate -in $legacyCommands) {
                break
            } elseif ($candidate -match '^-') {
                $scan++
            } else {
                $profileIndex = $scan
                break
            }
        }
        if ($profileIndex -ge 0) {
            $requestedProfile = $Arguments[$profileIndex]
            $remainingArguments = [System.Collections.Generic.List[string]]::new()
            for ($index = 0; $index -lt $Arguments.Count; $index++) {
                if ($index -ne $profileIndex) { $remainingArguments.Add($Arguments[$index]) }
            }
            $Arguments = $remainingArguments.ToArray()
        }
    }
    if ($Arguments.Count -and $Arguments[0] -notmatch '^-' -and $Arguments[0] -notin $legacyCommands) {
        $requestedProfile = $Arguments[0]
        $Arguments = @($Arguments | Select-Object -Skip 1)
    } elseif ($Arguments.Count -gt 1 -and $Arguments[0] -eq 'build' -and $Arguments[1] -notmatch '^-') {
        $requestedProfile = $Arguments[1]
        $Arguments = @('build') + @($Arguments | Select-Object -Skip 2)
    }
    $script:Profile = Resolve-AgentProfile -Profile $requestedProfile -AgentHome $script:AgentHome -Workspace $script:Workspace
    $profileImage = $script:Profile.Settings['AI_AGENT_IMAGE']
    $profileRuntime = $script:Profile.Settings['AI_AGENT_RUNTIME']
    $profileRuntimeCommand = $script:Profile.Settings['AI_AGENT_RUNTIME_COMMAND']
    $script:RuntimeName = if ($env:AI_AGENT_RUNTIME) { $env:AI_AGENT_RUNTIME } elseif ($profileRuntime) { $profileRuntime } else { 'docker' }
    switch ($script:RuntimeName) {
        'docker' { $script:RuntimeCommand = 'docker' }
        'podman' { $script:RuntimeCommand = 'podman' }
        'custom' {
            $script:RuntimeCommand = if ($env:AI_AGENT_RUNTIME_COMMAND) { $env:AI_AGENT_RUNTIME_COMMAND } else { $profileRuntimeCommand }
            if (-not $script:RuntimeCommand) { throw 'AI_AGENT_RUNTIME_COMMAND is required when AI_AGENT_RUNTIME=custom.' }
        }
        'rancher-desktop' { $script:RuntimeCommand = 'docker' }
        'colima' { $script:RuntimeCommand = 'docker' }
        'orbstack' { $script:RuntimeCommand = 'docker' }
        default { throw "Invalid container runtime: $($script:RuntimeName). Choose docker, podman, or custom." }
    }
    $runtimeApplication = Get-Command $script:RuntimeCommand -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    $script:RuntimeExecutable = if ($runtimeApplication) { $runtimeApplication.Source } else { $null }
    function docker {
        & $script:RuntimeExecutable @args
    }
    $script:ImageRepository = if ($env:AI_AGENT_IMAGE) { $env:AI_AGENT_IMAGE } elseif ($profileImage) { $profileImage } else { "agent-container:$($script:AgentVersion)" }
    $script:Image = "$($script:ImageRepository)-$($script:Profile.Name)-v$($script:Profile.Version)-$($script:Profile.Hash)"
    $script:ParentImage = if ($script:Profile.ParentName) { "$($script:ImageRepository)-$($script:Profile.ParentName)-v$($script:Profile.ParentVersion)-$($script:Profile.ParentHash)" } else { $null }
    $script:LatestImage = $null
    $sha256 = [System.Security.Cryptography.SHA256]::Create()
    $hashBytes = $sha256.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($script:Workspace))
    $sha256.Dispose()
    $script:WorkspaceId = -join ($hashBytes | ForEach-Object { $_.ToString('x2') })
    $script:WorkspaceId = $script:WorkspaceId.Substring(0, 12)
    $workspaceName = [string](Split-Path -Leaf $script:Workspace)
    $workspaceName = $workspaceName.ToLowerInvariant() -replace '[^a-z0-9]+', '-'
    $workspaceName = $workspaceName.Trim('-')
    if ($workspaceName.Length -gt 50) { $workspaceName = $workspaceName.Substring(0, 50).TrimEnd('-') }
    if (-not $workspaceName) { $workspaceName = 'workspace' }
    $ContainerHostname = "$workspaceName-$($script:WorkspaceId)"
    $ContainerName = "agent-$ContainerHostname-$($script:Profile.Name)-$($script:Profile.Hash)"
    $script:SessionsDir = Join-Path $script:AgentHome 'sessions'

    $ExtraPorts = [System.Collections.Generic.List[string]]::new()
    $ForwardPorts = [System.Collections.Generic.List[string]]::new()
    if ($env:AI_AGENT_FORWARD_PORT) { $ForwardPorts.Add($env:AI_AGENT_FORWARD_PORT) }
    $DockerRunArguments = [System.Collections.Generic.List[string]]::new()
    $Command = [System.Collections.Generic.List[string]]::new()
    $CredentialsDirectory = $null
    $CredentialsReadOnly = $false
    $CredentialsRequested = $false
    $LimitEgressToHostPorts = $null
    $PrintProfile = $false

    for ($index = 0; $index -lt $Arguments.Count; $index++) {
        $argument = $Arguments[$index]
        switch -Regex ($argument) {
            '^(-p|--port)$' {
                if (++$index -ge $Arguments.Count) { throw "Missing value for $argument" }
                $ExtraPorts.Add($Arguments[$index]); continue
            }
            '^--ssh-port$' {
                if (++$index -ge $Arguments.Count) { throw 'Missing value for --ssh-port' }
                $script:SshHostPort = $Arguments[$index]; continue
            }
            '^--forward-port$' {
                if (++$index -ge $Arguments.Count) { throw 'Missing value for --forward-port' }
                $ForwardPorts.Add($Arguments[$index]); continue
            }
            '^--limit-egress-to-host-port$' {
                if (++$index -ge $Arguments.Count) { throw 'Missing value for --limit-egress-to-host-port' }
                if ($LimitEgressToHostPorts) { throw 'Specify --limit-egress-to-host-port only once.' }
                $normalizedPorts = [System.Collections.Generic.List[string]]::new()
                foreach ($portText in $Arguments[$index].Split(',')) {
                    $port = 0
                    if ($portText -notmatch '^\d+$' -or -not [int]::TryParse($portText, [ref] $port) -or $port -lt 1 -or $port -gt 65535) {
                        throw "Invalid --limit-egress-to-host-port value: $($Arguments[$index]). Expected one or more comma-separated ports between 1 and 65535."
                    }
                    if ($normalizedPorts.Contains([string] $port)) {
                        throw "Duplicate --limit-egress-to-host-port value: $port"
                    }
                    $normalizedPorts.Add([string] $port)
                }
                $LimitEgressToHostPorts = $normalizedPorts -join ','
                continue
            }
            '^(-v|--verbose)$' { $script:VerboseLogging = $true; continue }
            '^--credentials(-ro)?$' {
                if (++$index -ge $Arguments.Count) { throw "Missing value for $argument" }
                if ($CredentialsRequested) { throw 'Specify only one of --credentials or --credentials-ro.' }
                $CredentialsRequested = $true
                $CredentialsReadOnly = $argument -eq '--credentials-ro'
                $CredentialsDirectory = $Arguments[$index]
                continue
            }
            '^--docker-arg$' {
                if (++$index -ge $Arguments.Count) { throw 'Missing value for --docker-arg' }
                $DockerRunArguments.Add($Arguments[$index]); continue
            }
            '^--print-profile$' { $PrintProfile = $true; continue }
            '^--version$' { Write-Output "agent $($script:ProjectVersion)"; exit 0 }
            '^(-h|--help)$' { Show-Usage; exit 0 }
            '^--$' {
                for ($index++; $index -lt $Arguments.Count; $index++) { $Command.Add($Arguments[$index]) }
                break
            }
            default {
                for (; $index -lt $Arguments.Count; $index++) { $Command.Add($Arguments[$index]) }
                break
            }
        }
        if ($Command.Count -gt 0 -or $argument -eq '--') { break }
    }

    foreach ($forwardPort in $ForwardPorts) {
        if ($forwardPort -notmatch '^(\d+)(?::(\d+))?$') {
            throw "Invalid --forward-port value: $forwardPort. Expected PORT or LOCAL:CONTAINER."
        }
        $localPort = [int] $Matches[1]
        $containerPort = if ($Matches[2]) { [int] $Matches[2] } else { $localPort }
        if ($localPort -lt 1 -or $localPort -gt 65535 -or
            $containerPort -lt 1 -or $containerPort -gt 65535) {
            throw "Invalid --forward-port value: $forwardPort. Ports must be between 1 and 65535."
        }
    }

    if ($PrintProfile) {
        Write-Output "profile=$($script:Profile.Name)"
        Write-Output "profile_hash=$($script:Profile.Hash)"
        Write-Output "profile_version=$($script:Profile.Version)"
        Write-Output "agent_version=$($script:AgentVersion)"
        if ($script:Profile.ParentName) {
            Write-Output "parent_profile=$($script:Profile.ParentName)"
            Write-Output "parent_hash=$($script:Profile.ParentHash)"
        }
        foreach ($key in $script:Profile.Settings.Keys | Sort-Object) {
            Write-Output "$key=$($script:Profile.Settings[$key])"
        }
        exit 0
    }

    $builtIn = if ($Command.Count) { $Command[0] } else { '' }
    if ($builtIn -in @('exec', 'codex', 'claude', 'opencode')) {
        throw "'agent $builtIn' was removed in 0.2. Use 'agent [PROFILE]' to open a shell (for example: agent dev)."
    }
    if ($builtIn -eq 'init') {
        if ($CredentialsRequested) {
            throw "Credential options cannot be used with 'agent init'; they only apply when creating a container."
        }

        $initArguments = if ($Command.Count -gt 1) { $Command.GetRange(1, $Command.Count - 1).ToArray() } else { @() }
        Invoke-ProfileInit -InitArguments $initArguments -AgentHome $script:AgentHome -Workspace $script:Workspace
        if ($script:InitSkipShortcuts) { exit 0 }

        $installDirectory = $PSScriptRoot.TrimEnd('\')
        $binDirectory = Join-Path $script:AgentHome 'bin'
        $null = New-Item -ItemType Directory -Force -Path $binDirectory

        $agentCmdShortcut = Join-Path $binDirectory 'agent.cmd'
        $agentPs1Shortcut = Join-Path $binDirectory 'agent.ps1'
        $agentContainerCmdShortcut = Join-Path $binDirectory 'agent-container.cmd'
        $agentContainerPs1Shortcut = Join-Path $binDirectory 'agent-container.ps1'

        $cmdBody = "@echo off`r`n`"%~dp0agent.ps1`" %*`r`nexit /b %ERRORLEVEL%"
        $ps1Body = "& `"$($installDirectory.Replace('\', '\\'))\\agent.ps1`" @args"

        Set-Content -LiteralPath $agentCmdShortcut -Value $cmdBody -NoNewline -Encoding ASCII
        Set-Content -LiteralPath $agentContainerCmdShortcut -Value $cmdBody -NoNewline -Encoding ASCII
        Set-Content -LiteralPath $agentPs1Shortcut -Value $ps1Body -NoNewline -Encoding ASCII
        Set-Content -LiteralPath $agentContainerPs1Shortcut -Value $ps1Body -NoNewline -Encoding ASCII

        $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
        $pathEntries = @($userPath -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        $alreadyPresent = $pathEntries | Where-Object { $_.TrimEnd('\') -ieq $binDirectory }

        if ($alreadyPresent) {
            Write-Output "PATH already contains $binDirectory."
        } else {
            $newPath = if ($userPath) { "$userPath;$binDirectory" } else { $binDirectory }
            [Environment]::SetEnvironmentVariable('Path', $newPath, 'User')
            Write-Output "Added $binDirectory to the user PATH."
        }

        $profilePath = $PROFILE.CurrentUserAllHosts
        $profileDirectory = Split-Path -Parent $profilePath
        $profileMarker = '# agent-container PowerShell integration'
        $profileContent = if (Test-Path -LiteralPath $profilePath -PathType Leaf) {
            Get-Content -LiteralPath $profilePath -Raw
        } else {
            ''
        }
        if ($profileContent -like "*$profileMarker*") {
            Write-Output "PowerShell integration already present in $profilePath."
        } else {
            $null = New-Item -ItemType Directory -Force -Path $profileDirectory
            $escapedAgentCommand = $agentCmdShortcut.Replace("'", "''")
            $profileIntegration = @"

# agent-container PowerShell integration
# An external command cannot change this session's location, so handle
# `agent cd ID` here while forwarding every other invocation to the launcher.
function agent {
    param([Parameter(ValueFromRemainingArguments = `$true)] [string[]] `$AgentArguments)

    if (`$AgentArguments.Count -gt 0 -and `$AgentArguments[0] -eq 'cd') {
        if (`$AgentArguments.Count -ne 2) {
            & '$escapedAgentCommand' @AgentArguments
            return
        }

        `$target = & '$escapedAgentCommand' @AgentArguments
        if (`$LASTEXITCODE -ne 0) {
            return
        }
        Set-Location -LiteralPath `$target
        return
    }

    & '$escapedAgentCommand' @AgentArguments
}
"@
            Add-Content -LiteralPath $profilePath -Value $profileIntegration -Encoding UTF8
            Write-Output "Added PowerShell integration to $profilePath."
        }

        Write-Output ''
        Write-Output 'Installed shortcuts:'
        Write-Output "  $agentCmdShortcut"
        Write-Output "  $agentContainerCmdShortcut"
        Write-Output ''
        Write-Output 'Open a new terminal window so the PATH and shell integration take effect,'
        Write-Output 'then use agent or agent-container from anywhere.'
        exit 0
    }

    Assert-DockerAvailable

    if ($CredentialsRequested -and $builtIn -in @('build', 'root', 'stop', 'delete', 'status', 'list', 'ls', 'cd')) {
        throw "Credential options cannot be used with 'agent $builtIn'; they only apply when creating a container."
    }
    if ($LimitEgressToHostPorts -and $builtIn -in @('build', 'root', 'stop', 'delete', 'status', 'list', 'ls', 'cd', 'init')) {
        throw "The egress limit cannot be used with 'agent $builtIn'; it only applies when creating a new container."
    }

    if ($builtIn -eq 'build') {
        $buildOptions = if ($Command.Count -gt 1) { $Command.GetRange(1, $Command.Count - 1).ToArray() } else { @() }
        Invoke-AgentBuild $buildOptions
        exit 0
    }

    if ($builtIn -eq 'tunnel') {
        if (-not (Get-Command ssh -ErrorAction SilentlyContinue)) {
            throw 'OpenSSH Client is required. Install it from Windows Optional Features.'
        }
        $container = Get-RunningContainer
        $inspectArguments = @('inspect', '--format', '{{with index .NetworkSettings.Ports "22/tcp"}}{{(index . 0).HostPort}}{{end}}', $container)
        Write-CommandLog $inspectArguments
        $sshPort = & docker @inspectArguments
        $labelArguments = @('inspect', '--format', '{{index .Config.Labels "agent-forward-ports"}}', $container)
        Write-CommandLog $labelArguments
        $forwardPortLabel = & docker @labelArguments
        if (-not $sshPort -or -not $forwardPortLabel) {
            throw 'The running workspace container has no SSH forwards. Recreate it with: agent --forward-port PORT [command...]'
        }
        if (Get-Command ssh-keygen -ErrorAction SilentlyContinue) {
            & ssh-keygen -R "[localhost]:$sshPort" 2>$null | Out-Null
        }
        $sshArguments = @('-N', '-p', $sshPort)
        foreach ($port in $forwardPortLabel -split ',') {
            $parts = $port -split ':', 2
            if ($parts.Count -eq 1) { $sshArguments += @('-L', "${port}:localhost:${port}") }
            else { $sshArguments += @('-L', "$($parts[0]):localhost:$($parts[1])") }
        }
        $sshArguments += 'agent@localhost'
        & ssh @sshArguments
        exit $LASTEXITCODE
    }

    if ($builtIn -eq 'exec') {
        $container = Get-RunningContainer
        if ($Command.Count -gt 1 -and $Command[1] -eq 'codex') {
            Assert-CodexControlSocketIsolated $container
        }
        $execArguments = @('exec', '--interactive')
        $interactive = -not [Console]::IsInputRedirected -and -not [Console]::IsOutputRedirected
        if ($interactive) { $execArguments += '--tty' }
        $execArguments += @('--user', 'agent', '--env', 'HOME=/home/agent', '--workdir', '/workspace', '--env', "PATH=$ContainerPath", $container)
        if ($Command.Count -eq 1) { $execArguments += 'bash' } else { $execArguments += $Command.GetRange(1, $Command.Count - 1) }
        if ($interactive -and $Command.Count -eq 1) {
            Invoke-InteractiveDocker $ContainerName $execArguments
        }
        Invoke-Docker $execArguments
    }

    if ($builtIn -eq 'root') {
        $container = Get-RunningContainer
        $execArguments = @('exec', '--interactive')
        $interactive = -not [Console]::IsInputRedirected -and -not [Console]::IsOutputRedirected
        if ($interactive) { $execArguments += '--tty' }
        $execArguments += @('--user', 'root', '--env', 'HOME=/root', '--workdir', '/workspace', '--env', "PATH=$ContainerPath", $container)
        if ($Command.Count -eq 1) { $execArguments += 'bash' } else { $execArguments += $Command.GetRange(1, $Command.Count - 1) }
        if ($interactive -and $Command.Count -eq 1) {
            Invoke-InteractiveDocker $ContainerName $execArguments
        }
        Invoke-Docker $execArguments
    }

    if ($builtIn -eq 'stop') {
        $container = Get-MatchingContainer
        if (-not $container) { Write-Output "No running agent container for:`n  $script:Workspace"; exit 0 }
        Write-Output "Stopping agent container $container"
        Write-CommandLog @('stop', $container)
        & docker stop $container | Out-Null
        exit 0
    }

    if ($builtIn -eq 'delete') {
        $container = Get-MatchingContainer -IncludeStopped
        if (-not $container) { Write-Output "No agent container to delete for:`n  $script:Workspace"; exit 0 }
        Write-Output "Deleting agent container $container"
        Write-CommandLog @('rm', '-f', $container)
        & docker rm -f $container | Out-Null
        exit 0
    }

    if ($builtIn -eq 'status') {
        $container = Get-MatchingContainer
        if (-not $container) { Write-Output "No agent container is running for:`n  $script:Workspace"; exit 1 }
        Write-Output 'Agent container is running:'
        Invoke-Docker @('ps', '--filter', "id=$container", '--format', "  ID:       {{.ID}}`n  Name:     {{.Names}}`n  Image:    {{.Image}}`n  Status:   {{.Status}}`n  Ports:    {{.Ports}}")
    }

    if ($builtIn -in @('list', 'ls')) {
        Invoke-Docker @('ps', '--filter', 'label=agent-container=true', '--format', '{{.ID}}')
        exit $LASTEXITCODE
    }

    if ($builtIn -eq 'cd') {
        if ($Command.Count -ne 2) {
            throw 'Usage: agent cd ID'
        }
        Get-ContainerWorkspacePath -ContainerId $Command[1]
        exit 0
    }

    if ($Command.Count -and $builtIn -notin @('codex', 'claude', 'opencode')) {
        throw "Custom commands are no longer supported; use 'agent [PROFILE]' to open an interactive shell."
    }

    $runningContainer = Get-MatchingContainer
    if (-not $Command.Count -and $runningContainer) {
        Assert-CodexControlSocketIsolated $runningContainer
        if ($CredentialsRequested) { throw 'Credential mounts require a new container. Run agent stop first.' }
        if ($LimitEgressToHostPorts -and -not (Test-EgressLimitConfigured $runningContainer $LimitEgressToHostPorts)) {
            Throw-EgressLimitRequiresNewContainer
        }
        if ($ExtraPorts.Count -and -not (Test-RequestedPortsConfigured $runningContainer $ExtraPorts)) {
            Throw-PortsRequireNewContainer
        }
        if ($ForwardPorts.Count -and -not (Test-RequestedForwardsConfigured $runningContainer $ForwardPorts)) {
            Throw-ForwardsRequireNewContainer
        }
        Write-Output "Attaching to agent container $runningContainer"
        $execArguments = @('exec', '--interactive')
        $interactive = -not [Console]::IsInputRedirected -and -not [Console]::IsOutputRedirected
        if ($interactive) { $execArguments += '--tty' }
        $execArguments += @('--user', 'agent', '--env', 'HOME=/home/agent', '--workdir', '/workspace', '--env', "PATH=$ContainerPath", $runningContainer, 'bash')
        if ($interactive) {
            Invoke-InteractiveDocker $ContainerName $execArguments
        }
        Invoke-Docker $execArguments
    }

    if ($runningContainer) {
        if ($LimitEgressToHostPorts -and -not (Test-EgressLimitConfigured $runningContainer $LimitEgressToHostPorts)) {
            Throw-EgressLimitRequiresNewContainer
        }
        if ($ExtraPorts.Count -and -not (Test-RequestedPortsConfigured $runningContainer $ExtraPorts)) {
            Throw-PortsRequireNewContainer
        }
        if ($ForwardPorts.Count -and -not (Test-RequestedForwardsConfigured $runningContainer $ForwardPorts)) {
            Throw-ForwardsRequireNewContainer
        }
        throw "An agent container is already running for this workspace:`n  $script:Workspace`n`nContainer:`n  $runningContainer`n`nUse one of:`n  agent [PROFILE]`n  agent root [command]`n  agent stop`n  agent delete"
    }

    Assert-AgentImage

    $CredentialMountArguments = [System.Collections.Generic.List[string]]::new()
    if ($CredentialsRequested) {
        if (-not (Test-Path -LiteralPath $CredentialsDirectory -PathType Container)) {
            throw "Credential profile is not a directory: $CredentialsDirectory"
        }
        $CredentialsDirectory = (Get-Item -LiteralPath $CredentialsDirectory).FullName
        $credentialPaths = @(
            @{ Host = Join-Path $CredentialsDirectory '.ssh'; Container = '/home/agent/.ssh' },
            @{ Host = Join-Path $CredentialsDirectory '.config/gh'; Container = '/home/agent/.config/gh' }
        )
        foreach ($credentialPath in $credentialPaths) {
            if (Test-Path -LiteralPath $credentialPath.Host) {
                if (-not (Test-Path -LiteralPath $credentialPath.Host -PathType Container)) {
                    throw "Credential path is not a directory: $($credentialPath.Host)"
                }
                $suffix = if ($CredentialsReadOnly) { ':ro' } else { '' }
                $CredentialMountArguments.Add('--volume')
                $CredentialMountArguments.Add("$($credentialPath.Host):$($credentialPath.Container)$suffix")
            }
        }
        if (-not $CredentialMountArguments.Count) {
            throw "Credential profile contains no supported credential directories:`n  $CredentialsDirectory`nExpected .ssh and/or .config/gh."
        }
    }

    $existingContainer = Get-MatchingContainer -IncludeStopped
    if ($existingContainer) {
        Assert-CodexControlSocketIsolated $existingContainer
        if ($CredentialsRequested) { throw 'Credential mounts require a new container. Run agent delete first.' }
        if ($LimitEgressToHostPorts -and -not (Test-EgressLimitConfigured $existingContainer $LimitEgressToHostPorts)) {
            Throw-EgressLimitRequiresNewContainer
        }
        if ($ExtraPorts.Count -and -not (Test-RequestedPortsConfigured $existingContainer $ExtraPorts)) {
            Throw-PortsRequireNewContainer
        }
        if ($ForwardPorts.Count -and -not (Test-RequestedForwardsConfigured $existingContainer $ForwardPorts)) {
            Throw-ForwardsRequireNewContainer
        }
        Write-Output "Starting existing container $existingContainer..."
        Write-CommandLog @('start', $existingContainer)
        & docker start $existingContainer | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "Unable to start container $existingContainer." }
        Write-PublishedPorts $existingContainer

        Write-Output 'Attaching to existing container...'
        $execArguments = @('exec', '--interactive')
        $interactive = -not [Console]::IsInputRedirected -and -not [Console]::IsOutputRedirected
        if ($interactive) { $execArguments += '--tty' }
        $execArguments += @('--user', 'agent', '--env', 'HOME=/home/agent', '--workdir', '/workspace', '--env', "PATH=$ContainerPath", $existingContainer, 'bash')
        if ($interactive) {
            Invoke-InteractiveDocker $ContainerName $execArguments
        }
        Invoke-Docker $execArguments
    }

    $PublishSsh = $false
    if ($Command.Count -and $Command[0] -eq 'codex') {
        $sandboxConfigured = $false
        $noDaemonConfigured = $false
        foreach ($argument in @($Command | Select-Object -Skip 1)) {
            if ($argument -eq '--sandbox' -or $argument -eq '-s' -or $argument -like '--sandbox=*' -or
                $argument -like '-s?*' -or $argument -in @('--dangerously-bypass-approvals-and-sandbox', '--yolo')) {
                $sandboxConfigured = $true
            }
            if ($argument -eq '--no-daemon') {
                $noDaemonConfigured = $true
            }
        }
        if (-not $sandboxConfigured -or -not $noDaemonConfigured) {
            $remainingCommand = @($Command | Select-Object -Skip 1)
            $Command = [System.Collections.Generic.List[string]]::new()
            $Command.Add('codex')
            if (-not $sandboxConfigured) { @('--sandbox', 'danger-full-access') | ForEach-Object { $Command.Add($_) } }
            if (-not $noDaemonConfigured) { $Command.Add('--no-daemon') }
            $remainingCommand | ForEach-Object { $Command.Add($_) }
        }
    }

    if ($ForwardPorts.Count) { $PublishSsh = $true }

    if (-not $ExtraPorts.Count -and -not $PublishSsh) {
        Confirm-NoPublishedPorts
    }

    if ($Command.Count -and $Command[0] -eq 'claude') {
        $permissionsConfigured = $false
        foreach ($argument in @($Command | Select-Object -Skip 1)) {
            if ($argument -eq '--permission-mode' -or $argument -like '--permission-mode=*' -or
                $argument -in @('--dangerously-skip-permissions', '--allow-dangerously-skip-permissions')) {
                $permissionsConfigured = $true; break
            }
        }
        if (-not $permissionsConfigured) {
            $remainingCommand = @($Command | Select-Object -Skip 1)
            $Command = [System.Collections.Generic.List[string]]::new()
            @('claude', '--dangerously-skip-permissions') + $remainingCommand | ForEach-Object { $Command.Add($_) }
        }
    }

    if ($Command.Count -and $Command[0] -eq 'opencode') {
        $permissionsConfigured = $false
        foreach ($argument in @($Command | Select-Object -Skip 1)) {
            if ($argument -in @('--auto', '--yolo', '--dangerously-skip-permissions')) {
                $permissionsConfigured = $true; break
            }
        }
        if (-not $permissionsConfigured) {
            $remainingCommand = @($Command | Select-Object -Skip 1)
            $Command = [System.Collections.Generic.List[string]]::new()
            @('opencode', '--dangerously-skip-permissions') + $remainingCommand | ForEach-Object { $Command.Add($_) }
        }
    }

    $stateDirectories = @('volumes/.codex', 'volumes/.claude', 'volumes/.config/opencode', 'volumes/.local/share/opencode')
    foreach ($relativePath in $stateDirectories) {
        New-Item -ItemType Directory -Force -Path (Join-Path $script:AgentHome $relativePath) | Out-Null
    }

    $runArguments = [System.Collections.Generic.List[string]]::new()
    @('run', '--interactive') | ForEach-Object { $runArguments.Add($_) }
    if (-not [Console]::IsInputRedirected -and -not [Console]::IsOutputRedirected) { $runArguments.Add('--tty') }
    @(
        '--init', '--name', $ContainerName, '--hostname', $ContainerHostname,
        '--label', 'agent-container=true',
        '--label', "agent-workspace=$($script:WorkspaceId)",
        '--label', "agent-workspace-path=$($script:Workspace)",
        '--label', "agent-profile=$($script:Profile.Name)",
        '--label', "agent-profile-hash=$($script:Profile.Hash)",
        '--add-host', 'host.docker.internal:host-gateway',
        '--workdir', '/workspace',
        # Claude Code refuses --dangerously-skip-permissions as root unless it
        # is told the surrounding environment is already a sandbox.
        '--env', 'IS_SANDBOX=1',
        '--volume', "$($script:Workspace):/workspace",
        '--volume', "$(Join-Path $script:AgentHome 'volumes/.codex'):/home/agent/.codex",
        # Codex app-server creates a Unix-domain control socket here. Keep it
        # out of the host-backed Codex state mount to avoid host filesystem
        # event forwarding for a live socket.
        '--tmpfs', '/home/agent/.codex/app-server-control:rw,nosuid,nodev,noexec,uid=1000,gid=1000,mode=0700',
        '--volume', "$(Join-Path $script:AgentHome 'volumes/.claude'):/home/agent/.claude",
        '--volume', "$(Join-Path $script:AgentHome 'volumes/.config/opencode'):/home/agent/.config/opencode",
        '--volume', "$(Join-Path $script:AgentHome 'volumes/.local/share/opencode'):/home/agent/.local/share/opencode"
    ) | ForEach-Object { $runArguments.Add($_) }

    $entrypointArguments = [System.Collections.Generic.List[string]]::new()
    if ($LimitEgressToHostPorts) {
        $egressEntrypointScript = @'
set -euo pipefail
host_ip="$(getent ahostsv4 host.docker.internal | awk 'NR == 1 { print $1 }')"
if [[ -z "$host_ip" ]]; then
    echo "Unable to resolve host.docker.internal for the egress limit." >&2
    exit 1
fi
iptables -P OUTPUT DROP
iptables -A OUTPUT -o lo -j ACCEPT
ip6tables -P OUTPUT DROP
ip6tables -A OUTPUT -o lo -j ACCEPT
IFS="," read -r -a ports <<< "$AGENT_LIMIT_EGRESS_TO_HOST_PORTS"
for port in "${ports[@]}"; do
    iptables -A OUTPUT -d "$host_ip" -p tcp --dport "$port" -j ACCEPT
    iptables -A OUTPUT -d "$host_ip" -p udp --dport "$port" -j ACCEPT
done
exec /usr/local/bin/agent-entrypoint "$@"
'@
        @(
            '--cap-add', 'NET_ADMIN',
            '--label', "agent-limit-egress-to-host-ports=$LimitEgressToHostPorts",
            '--env', "AGENT_LIMIT_EGRESS_TO_HOST_PORTS=$LimitEgressToHostPorts",
            '--entrypoint', '/bin/bash'
        ) | ForEach-Object { $runArguments.Add($_) }
        @('-ceu', $egressEntrypointScript, 'agent-egress-entrypoint') | ForEach-Object { $entrypointArguments.Add($_) }
    }

    # Git for Windows may check symlinks out as files containing only their
    # target. Overlay the image instruction source in that case without
    # changing the host checkout. Linux containers use the tracked symlinks to
    # the canonical file installed in the image.
    $canonicalInstructions = Join-Path $script:AgentHome 'AGENTS-CONTAINER.md'
    $codexInstructions = Join-Path $script:AgentHome 'volumes/.codex/AGENTS.md'
    $claudeInstructions = Join-Path $script:AgentHome 'volumes/.claude/CLAUDE.md'
    $openCodeInstructions = Join-Path $script:AgentHome 'volumes/.config/opencode/AGENTS.md'
    if ((Test-Path -LiteralPath $canonicalInstructions -PathType Leaf) -and
        (Test-GitSymlinkPlaceholder $codexInstructions '/usr/local/share/agent-container/AGENTS.md')) {
        @('--volume', "${canonicalInstructions}:/home/agent/.codex/AGENTS.md:ro") |
            ForEach-Object { $runArguments.Add($_) }
    }
    if ((Test-Path -LiteralPath $canonicalInstructions -PathType Leaf) -and
        (Test-GitSymlinkPlaceholder $claudeInstructions '/usr/local/share/agent-container/AGENTS.md')) {
        @('--volume', "${canonicalInstructions}:/home/agent/.claude/CLAUDE.md:ro") |
            ForEach-Object { $runArguments.Add($_) }
    }
    if ((Test-Path -LiteralPath $canonicalInstructions -PathType Leaf) -and
        (Test-GitSymlinkPlaceholder $openCodeInstructions '/usr/local/share/agent-container/AGENTS.md')) {
        @('--volume', "${canonicalInstructions}:/home/agent/.config/opencode/AGENTS.md:ro") |
            ForEach-Object { $runArguments.Add($_) }
    }

    $CredentialMountArguments | ForEach-Object { $runArguments.Add($_) }
    if ($ForwardPorts.Count) {
        $forwardPortLabel = $ForwardPorts -join ','
        @(
            '--label', "agent-forward-ports=$forwardPortLabel",
            '--env', 'AGENT_SSH_ENABLED=1',
            '--env', "AGENT_FORWARD_PORTS=$forwardPortLabel"
        ) | ForEach-Object { $runArguments.Add($_) }
    }

    Write-VerboseNote "workspace:      $script:Workspace"
    Write-VerboseNote "workspace id:   $script:WorkspaceId"
    Write-VerboseNote "container name: $ContainerName"
    Write-VerboseNote "hostname:       $ContainerHostname"
    Write-VerboseNote "image:          $script:Image"
    Write-VerboseNote "requested ports: $(if ($ExtraPorts.Count) { $ExtraPorts -join ' ' } else { 'none' })"

    Write-Output 'Published ports:'
    $publishedPortCount = 0
    if ($PublishSsh) {
        $resolvedSshPort = Get-SshPort
        @('--publish', "127.0.0.1:${resolvedSshPort}:22") | ForEach-Object { $runArguments.Add($_) }
        @('--env', "AGENT_SSH_HOST_PORT=$resolvedSshPort") | ForEach-Object { $runArguments.Add($_) }
        Write-Output "  SSH:   localhost:$resolvedSshPort -> container:22"
        $publishedPortCount++
    }
    foreach ($port in $ExtraPorts) {
        if ($port -notmatch ':') { $port = "${port}:${port}" }
        @('--publish', $port) | ForEach-Object { $runArguments.Add($_) }
        $containerPort = $port.Substring($port.LastIndexOf(':') + 1)
        $hostPort = $port.Substring(0, $port.LastIndexOf(':'))
        Write-Output "  Port:  $hostPort -> container:$containerPort"
        $publishedPortCount++
    }
    if (-not $publishedPortCount) { Write-Output '  (none)' }
    $DockerRunArguments | ForEach-Object { $runArguments.Add($_) }

    $runArguments.Add($script:Image)
    $entrypointArguments | ForEach-Object { $runArguments.Add($_) }
    $Command | ForEach-Object { $runArguments.Add($_) }
    Invoke-InteractiveDocker $ContainerName $runArguments.ToArray()
}
catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}
