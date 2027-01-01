# Profile management functions, dot-sourced by agent.ps1.

# Mirror the profile setting lists in lib/profiles.
$script:ProfileValueKeys = @(
    'AI_AGENT_IMAGE', 'CODEX_VERSION', 'CLAUDE_VERSION', 'OPENCODE_VERSION',
    'GEMINI_CLI_VERSION', 'COPILOT_CLI_VERSION', 'RUBY_VERSION', 'NODE_VERSION',
    'PYTHON_VERSION', 'RUST_VERSION', 'GO_VERSION', 'TERRAFORM_VERSION'
)
$script:ProfileInitKeys = @('AI_AGENT_RUNTIME', 'AI_AGENT_RUNTIME_COMMAND') + $script:ProfileValueKeys
$script:ProfileSummaryKeys = @('PROFILE_KIND', 'PROFILE_VERSION', 'PARENT_PROFILE') + $script:ProfileInitKeys
$script:ProfileBuildEnvKeys = @(
    'PYTHON_VERSION', 'RUBY_VERSION', 'NODE_VERSION', 'RUST_VERSION', 'GO_VERSION',
    'TERRAFORM_VERSION', 'CODEX_VERSION', 'OPENCODE_VERSION'
)

function Invoke-AgentBuild {
    param([string[]] $DockerBuildArguments = @())

    $dockerfile = 'Dockerfile.core'
    $baseArguments = @()
    if ($script:Profile.ParentName) {
        $previousProfile = $env:AI_AGENT_PROFILE
        try {
            $env:AI_AGENT_PROFILE = $script:Profile.ParentName
            & $script:AgentLauncherPath build
            if ($LASTEXITCODE -ne 0) { throw "Parent profile build failed with exit code $LASTEXITCODE." }
        } finally { $env:AI_AGENT_PROFILE = $previousProfile }
        $dockerfile = 'Dockerfile.profile'
        $baseArguments = @('--build-arg', "BASE_IMAGE=$($script:ParentImage)", '--build-arg', "PROFILE_NAME=$($script:Profile.Name)", '--build-arg', "PROFILE_HASH=$($script:Profile.Hash)")
    }
    $buildContext = Join-Path ([System.IO.Path]::GetTempPath()) ("agent-build-" + [guid]::NewGuid().ToString())
    New-Item -ItemType Directory -Path $buildContext | Out-Null
    try {
        foreach ($file in @("dockerfiles/$dockerfile", 'agent-entrypoint', 'lib/install-profile')) {
            Copy-Item -LiteralPath (Join-Path $script:AgentHome $file) -Destination $buildContext
        }
        $lines = foreach ($key in ($script:Profile.Settings.Keys | Sort-Object)) { "$key=$($script:Profile.Settings[$key])" }
        if ($script:Profile.ParentName) {
            foreach ($key in $script:ProfileBuildEnvKeys) {
                if ($script:Profile.Settings.ContainsKey($key)) { $baseArguments += @('--build-arg', "$key=$($script:Profile.Settings[$key])") }
            }
            $claudeVersion = $script:Profile.Settings['CLAUDE_VERSION']
            if (-not $claudeVersion) { $claudeVersion = $script:Profile.Settings['CLAUDE_CODE_VERSION'] }
            if ($claudeVersion) { $baseArguments += @('--build-arg', "CLAUDE_CODE_VERSION=$claudeVersion") }
        }
        $profileContent = $lines -join "`n"
        $arguments = @('build') + $baseArguments + @('--build-arg', "PROFILE_CONTENT=$profileContent", '--build-arg', "PROFILE_VERSION=$($script:Profile.Version)", '--build-arg', "PROJECT_VERSION=$($script:AgentVersion)") + $DockerBuildArguments + @('--tag', $script:Image, '-f', (Join-Path $buildContext $dockerfile), $buildContext)
        Write-CommandLog $arguments
        & $script:RuntimeCommand @arguments
        if ($LASTEXITCODE -ne 0) { throw "Container runtime image build failed with exit code $LASTEXITCODE." }
    } finally {
        Remove-Item -LiteralPath $buildContext -Recurse -Force
    }
}

function Resolve-AgentProfile {
    param(
        [string] $Profile,
        [string] $AgentHome,
        [string[]] $Ancestors = @()
    )

    if ($Profile -notmatch '^[a-z0-9][a-z0-9_-]*$') {
        throw "Invalid profile name: $Profile"
    }
    if ($Ancestors -contains $Profile) { throw "Profile inheritance cycle: $($Ancestors -join ' -> ') -> $Profile" }

    $globalProfiles = Join-Path $AgentHome 'profiles'
    $profileFiles = @(
        (Join-Path $globalProfiles "presets/$Profile.env"),
        (Join-Path $globalProfiles "$Profile.env")
    )
    if ($Profile -ne 'core' -and -not ($profileFiles | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf })) {
        $names = @(
            (Get-ChildItem -LiteralPath $globalProfiles -Filter '*.env' -File -ErrorAction SilentlyContinue | ForEach-Object BaseName),
            (Get-ChildItem -LiteralPath (Join-Path $globalProfiles 'presets') -Filter '*.env' -File -ErrorAction SilentlyContinue | ForEach-Object BaseName)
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
        $parent = Resolve-AgentProfile -Profile $parentProfile -AgentHome $AgentHome -Ancestors ($Ancestors + $Profile)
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
    $values = @{ PROFILE = 'dev'; PROFILE_KIND = 'dev' }
    foreach ($line in Get-Content -LiteralPath $Path) {
        if (-not $line -or $line.StartsWith('#')) { continue }
        if ($line -notmatch '^([A-Z][A-Z0-9_]*)=(.*)$' -or $Matches[2].Contains("`t")) {
            throw "Malformed legacy versions.env entry: $line"
        }
        $key = switch ($Matches[1]) {
            'CLAUDE_CODE_VERSION' { 'CLAUDE_VERSION'; break }
            { $_ -in @('AI_AGENT_IMAGE', 'CODEX_VERSION', 'OPENCODE_VERSION', 'GEMINI_CLI_VERSION', 'COPILOT_CLI_VERSION', 'RUBY_VERSION', 'NODE_VERSION', 'PYTHON_VERSION', 'RUST_VERSION', 'GO_VERSION', 'TERRAFORM_VERSION') } { $_; break }
            default { $null }
        }
        if ($key) { $values[$key] = $Matches[2] }
    }
    Write-Host 'Legacy versions.env migration preview: dev (global)'
    foreach ($key in $script:ProfileValueKeys) {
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
        [string] $AgentHome
    )
    $defaultsFile = $null
    $assumeYes = $false
    $legacyMigration = $false
    $script:InitSkipShortcuts = $false
    for ($index = 0; $index -lt $InitArguments.Count; $index++) {
        switch ($InitArguments[$index]) {
            '--defaults-file' {
                if (++$index -ge $InitArguments.Count) { throw 'Missing value for init --defaults-file' }
                $defaultsFile = $InitArguments[$index]
            }
            '--yes' { $assumeYes = $true }
            '--no-shortcuts' { $script:InitSkipShortcuts = $true }
            '--help' {
                @'
Usage: agent init [--defaults-file FILE] [--yes] [--no-shortcuts]

Interactively creates a profile under AI_AGENT_HOME/profiles. A defaults file
uses KEY=VALUE lines; supported init keys are PROFILE,
PROFILE_KIND, PROFILE_VERSION, PARENT_PROFILE, AI_AGENT_RUNTIME, AI_AGENT_RUNTIME_COMMAND, AI_AGENT_IMAGE, CODEX_VERSION, CLAUDE_VERSION, OPENCODE_VERSION,
RUBY_VERSION, NODE_VERSION, PYTHON_VERSION, and TERRAFORM_VERSION.
'@ | Write-Output
                return
            }
            default { throw "Unknown init option: $($InitArguments[$index])" }
        }
    }
    $coreDockerfile = Join-Path $AgentHome 'dockerfiles/Dockerfile.core'
    $coreProfile = Join-Path $AgentHome 'profiles/core.env'
    $corePreset = Join-Path $AgentHome 'profiles/presets/core.env'
    if ((Test-Path -LiteralPath $coreDockerfile -PathType Leaf) -and
        ((Test-Path -LiteralPath $coreProfile -PathType Leaf) -or (Test-Path -LiteralPath $corePreset -PathType Leaf))) {
        Write-Output 'Core profile already exists; skipping profile creation.'
        return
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
        if ($values['PROFILE'] -ne 'core') {
            $values['PARENT_PROFILE'] = Read-Host 'Parent profile [core]'
            if (-not $values['PARENT_PROFILE']) { $values['PARENT_PROFILE'] = 'core' }
        }
        foreach ($prompt in @(
            @('AI_AGENT_RUNTIME', 'Container runtime (1 Docker, 2 Podman, 3 Custom) [1]'),
            @('CODEX_VERSION', 'Codex version or latest (blank to skip)'),
            @('CLAUDE_VERSION', 'Claude Code version or latest (blank to skip)'),
            @('OPENCODE_VERSION', 'OpenCode version or latest (blank to skip)'),
            @('RUBY_VERSION', 'Ruby version or latest (blank to skip)'),
            @('NODE_VERSION', 'Node version or latest (blank to skip)'),
            @('PYTHON_VERSION', 'Python version or latest (blank to skip)'),
            @('TERRAFORM_VERSION', 'Terraform version or latest (blank to skip)')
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
    if ($values.ContainsKey('SCOPE') -and $values['SCOPE'] -ne 'global') { throw 'Profiles are global; remove SCOPE from the defaults file.' }
    $targetDirectory = Join-Path $AgentHome 'profiles'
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
    Write-Output "Profile summary: $profileName"
    foreach ($key in $script:ProfileSummaryKeys) {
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
    foreach ($key in $script:ProfileInitKeys) {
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

