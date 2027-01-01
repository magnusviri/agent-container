# Image management functions, dot-sourced by agent.ps1.

# Mirror the image setting lists in lib/images.
$script:ImageValueKeys = @(
    'AI_AGENT_IMAGE', 'CODEX_VERSION', 'CLAUDE_VERSION', 'OPENCODE_VERSION',
    'GEMINI_CLI_VERSION', 'COPILOT_CLI_VERSION', 'RUBY_VERSION', 'NODE_VERSION',
    'PYTHON_VERSION', 'RUST_VERSION', 'GO_VERSION', 'TERRAFORM_VERSION'
)
$script:ImageInitKeys = @('AI_AGENT_RUNTIME', 'AI_AGENT_RUNTIME_COMMAND') + $script:ImageValueKeys
$script:ImageSummaryKeys = @('IMAGE_KIND', 'IMAGE_VERSION', 'PARENT_IMAGE') + $script:ImageInitKeys
$script:ImageBuildEnvKeys = @(
    'PYTHON_VERSION', 'RUBY_VERSION', 'NODE_VERSION', 'RUST_VERSION', 'GO_VERSION',
    'TERRAFORM_VERSION', 'CODEX_VERSION', 'OPENCODE_VERSION'
)

function Invoke-AgentBuild {
    param([string[]] $DockerBuildArguments = @())

    $dockerfile = 'Dockerfile.core'
    $baseArguments = @()
    if ($script:ImageConfig.ParentName) {
        $previousImage = $env:AI_AGENT_IMAGE_NAME
        try {
            $env:AI_AGENT_IMAGE_NAME = $script:ImageConfig.ParentName
            & $script:AgentLauncherPath build
            if ($LASTEXITCODE -ne 0) { throw "Parent image build failed with exit code $LASTEXITCODE." }
        } finally { $env:AI_AGENT_IMAGE_NAME = $previousImage }
        $dockerfile = 'Dockerfile.image'
        $baseArguments = @('--build-arg', "BASE_IMAGE=$($script:ParentImage)", '--build-arg', "IMAGE_NAME=$($script:ImageConfig.Name)", '--build-arg', "IMAGE_HASH=$($script:ImageConfig.Hash)")
    }
    $buildContext = Join-Path ([System.IO.Path]::GetTempPath()) ("agent-build-" + [guid]::NewGuid().ToString())
    New-Item -ItemType Directory -Path $buildContext | Out-Null
    try {
        foreach ($file in @("dockerfiles/$dockerfile", 'agent-entrypoint', 'lib/image-contents')) {
            Copy-Item -LiteralPath (Join-Path $script:AgentHome $file) -Destination $buildContext
        }
        $lines = foreach ($key in ($script:ImageConfig.Settings.Keys | Sort-Object)) { "$key=$($script:ImageConfig.Settings[$key])" }
        if ($script:ImageConfig.ParentName) {
            foreach ($key in $script:ImageBuildEnvKeys) {
                if ($script:ImageConfig.Settings.ContainsKey($key)) { $baseArguments += @('--build-arg', "$key=$($script:ImageConfig.Settings[$key])") }
            }
            $claudeVersion = $script:ImageConfig.Settings['CLAUDE_VERSION']
            if (-not $claudeVersion) { $claudeVersion = $script:ImageConfig.Settings['CLAUDE_CODE_VERSION'] }
            if ($claudeVersion) { $baseArguments += @('--build-arg', "CLAUDE_CODE_VERSION=$claudeVersion") }
        }
        $imageContent = $lines -join "`n"
        $arguments = @('build') + $baseArguments + @('--build-arg', "IMAGE_CONTENT=$imageContent", '--build-arg', "IMAGE_VERSION=$($script:ImageConfig.Version)", '--build-arg', "PROJECT_VERSION=$($script:AgentVersion)") + $DockerBuildArguments + @('--tag', $script:Image, '-f', (Join-Path $buildContext $dockerfile), $buildContext)
        Write-CommandLog $arguments
        & $script:RuntimeCommand @arguments
        if ($LASTEXITCODE -ne 0) { throw "Container runtime image build failed with exit code $LASTEXITCODE." }
    } finally {
        Remove-Item -LiteralPath $buildContext -Recurse -Force
    }
}

function Resolve-AgentImage {
    param(
        [string] $ImageConfig,
        [string] $AgentHome,
        [string[]] $Ancestors = @()
    )

    if ($ImageConfig -notmatch '^[a-z0-9][a-z0-9_-]*$') {
        throw "Invalid image name: $ImageConfig"
    }
    if ($Ancestors -contains $ImageConfig) { throw "Image inheritance cycle: $($Ancestors -join ' -> ') -> $ImageConfig" }

    $globalImages = Join-Path $AgentHome 'images'
    $imageFiles = @(
        (Join-Path $globalImages "presets/$ImageConfig.env"),
        (Join-Path $globalImages "$ImageConfig.env")
    )
    if ($ImageConfig -ne 'core' -and -not ($imageFiles | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf })) {
        $names = @(
            (Get-ChildItem -LiteralPath $globalImages -Filter '*.env' -File -ErrorAction SilentlyContinue | ForEach-Object BaseName),
            (Get-ChildItem -LiteralPath (Join-Path $globalImages 'presets') -Filter '*.env' -File -ErrorAction SilentlyContinue | ForEach-Object BaseName)
        ) | Sort-Object -Unique
        $configured = if ($names) { $names -join ', ' } else { 'none' }
        throw "Unknown image '$ImageConfig'. Configured images: $configured."
    }

    $settings = @{}
    foreach ($imageFile in $imageFiles) {
        if (-not (Test-Path -LiteralPath $imageFile -PathType Leaf)) { continue }
        foreach ($line in Get-Content -LiteralPath $imageFile) {
            if (-not $line -or $line.StartsWith('#')) { continue }
            if ($line -notmatch '^([A-Z][A-Z0-9_]*)=(.*)$' -or $Matches[2].Contains("`t")) {
                throw "Invalid image entry in ${imageFile}: $line"
            }
            $settings[$Matches[1]] = $Matches[2]
        }
    }

    $parentImage = $settings['PARENT_IMAGE']
    if ($ImageConfig -eq 'core' -and $parentImage) { throw 'The core image cannot have a parent image.' }
    if ($ImageConfig -ne 'core' -and -not $parentImage) { throw "Image '$ImageConfig' must declare PARENT_IMAGE. Select a parent with agent init or add PARENT_IMAGE=core." }
    $parentHash = ''
    $parentVersion = ''
    if ($parentImage) {
        $parent = Resolve-AgentImage -ImageConfig $parentImage -AgentHome $AgentHome -Ancestors ($Ancestors + $ImageConfig)
        $parentHash = $parent.Hash
        $parentVersion = $parent.Version
    }
    $version = if ($settings['IMAGE_VERSION']) { $settings['IMAGE_VERSION'] } else { '1' }
    if ($version -notmatch '^\d+$') { throw 'IMAGE_VERSION must be a positive integer.' }
    $canonical = @("IMAGE_CONFIG=$ImageConfig") + @($settings.Keys | Sort-Object | ForEach-Object { "$_=$($settings[$_])" }) + @("PARENT_HASH=$parentHash")
    $sha256 = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = $sha256.ComputeHash([System.Text.Encoding]::UTF8.GetBytes(($canonical -join "`n") + "`n"))
    }
    finally {
        $sha256.Dispose()
    }
    [pscustomobject]@{
        Name = $ImageConfig
        Settings = $settings
        ParentName = $parentImage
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
    $values = @{ IMAGE_CONFIG = 'dev'; IMAGE_KIND = 'dev' }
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
    foreach ($key in $script:ImageValueKeys) {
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

function Invoke-ImageInit {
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

Interactively creates an image configuration under AI_AGENT_HOME/images. A defaults file
uses KEY=VALUE lines; supported init keys are IMAGE_CONFIG,
IMAGE_KIND, IMAGE_VERSION, PARENT_IMAGE, AI_AGENT_RUNTIME, AI_AGENT_RUNTIME_COMMAND, AI_AGENT_IMAGE, CODEX_VERSION, CLAUDE_VERSION, OPENCODE_VERSION,
RUBY_VERSION, NODE_VERSION, PYTHON_VERSION, and TERRAFORM_VERSION.
'@ | Write-Output
                return
            }
            default { throw "Unknown init option: $($InitArguments[$index])" }
        }
    }
    $coreDockerfile = Join-Path $AgentHome 'dockerfiles/Dockerfile.core'
    $coreImage = Join-Path $AgentHome 'images/core.env'
    $corePreset = Join-Path $AgentHome 'images/presets/core.env'
    if ((Test-Path -LiteralPath $coreDockerfile -PathType Leaf) -and
        ((Test-Path -LiteralPath $coreImage -PathType Leaf) -or (Test-Path -LiteralPath $corePreset -PathType Leaf))) {
        Write-Output 'Core image already exists; skipping image creation.'
        return
    }
    $legacyPath = Join-Path $AgentHome 'versions.env'
    $values = if ($defaultsFile) { Read-InitDefaults $defaultsFile } elseif (Test-Path -LiteralPath $legacyPath -PathType Leaf) { $legacyMigration = $true; Read-LegacyVersions $legacyPath } else { @{} }
    if (-not $defaultsFile -and -not $legacyMigration) {
        $values['IMAGE_CONFIG'] = Read-Host 'Image (1 core, 2 dev, 3 ops, 4 custom; or a name) [2]'
        if (-not $values['IMAGE_CONFIG']) { $values['IMAGE_CONFIG'] = '2' }
        switch ($values['IMAGE_CONFIG']) {
            '1' { $values['IMAGE_CONFIG'] = 'core' }
            '2' { $values['IMAGE_CONFIG'] = 'dev' }
            '3' { $values['IMAGE_CONFIG'] = 'ops' }
            '4' {
                $values['IMAGE_CONFIG'] = Read-Host 'Custom image name [custom]'
                if (-not $values['IMAGE_CONFIG']) { $values['IMAGE_CONFIG'] = 'custom' }
            }
        }
        if ($values['IMAGE_CONFIG'] -ne 'core') {
            $values['PARENT_IMAGE'] = Read-Host 'Parent image [core]'
            if (-not $values['PARENT_IMAGE']) { $values['PARENT_IMAGE'] = 'core' }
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
    $imageName = if ($values['IMAGE_CONFIG']) { $values['IMAGE_CONFIG'] } else { 'dev' }
    if ($imageName -notmatch '^[a-z0-9][a-z0-9_-]*$') { throw "Invalid image name: $imageName" }
    if ($values.ContainsKey('SCOPE') -and $values['SCOPE'] -ne 'global') { throw 'Images are global; remove SCOPE from the defaults file.' }
    $targetDirectory = Join-Path $AgentHome 'images'
    if (-not $values['IMAGE_KIND']) { $values['IMAGE_KIND'] = $imageName }
    if ($imageName -ne 'core' -and -not $values['PARENT_IMAGE']) { $values['PARENT_IMAGE'] = 'core' }
    $existingImagePath = Join-Path $targetDirectory "$imageName.env"
    if (-not $values['IMAGE_VERSION'] -and (Test-Path -LiteralPath $existingImagePath -PathType Leaf)) {
        $existingVersion = (Get-Content -LiteralPath $existingImagePath | Where-Object { $_ -match '^IMAGE_VERSION=(\d+)$' } | Select-Object -First 1)
        $values['IMAGE_VERSION'] = if ($existingVersion) { ([int]($existingVersion -replace '^IMAGE_VERSION=', '') + 1).ToString() } else { '1' }
    }
    if (-not $values['IMAGE_VERSION']) { $values['IMAGE_VERSION'] = '1' }
    if (-not $values['AI_AGENT_RUNTIME']) { $values['AI_AGENT_RUNTIME'] = 'docker' }
    if ($values['AI_AGENT_RUNTIME'] -notin @('docker', 'podman', 'custom', 'rancher-desktop', 'colima', 'orbstack')) {
        throw 'AI_AGENT_RUNTIME must be docker, podman, or custom.'
    }
    if ($values['AI_AGENT_RUNTIME'] -eq 'custom' -and -not $values['AI_AGENT_RUNTIME_COMMAND']) { throw 'AI_AGENT_RUNTIME_COMMAND is required when AI_AGENT_RUNTIME=custom.' }
    Write-Output "Image summary: $imageName"
    foreach ($key in $script:ImageSummaryKeys) {
        if ($values[$key]) { Write-Output "  $key=$($values[$key])" }
    }
    if (-not $assumeYes -and (Read-Host 'Write this image? [y/N]') -notmatch '^[Yy](es)?$') {
        Write-Output 'Image creation cancelled.'
        return
    }
    $null = New-Item -ItemType Directory -Force -Path $targetDirectory
    $imagePath = Join-Path $targetDirectory "$imageName.env"
    $contents = @('# Generated by agent init. Edit values or rerun init to update.', "IMAGE_KIND=$($values['IMAGE_KIND'])", "IMAGE_VERSION=$($values['IMAGE_VERSION'])")
    if ($imageName -ne 'core') { $contents += "PARENT_IMAGE=$($values['PARENT_IMAGE'])" }
    foreach ($key in $script:ImageInitKeys) {
        if ($values[$key]) { $contents += "$key=$($values[$key])" }
    }
    Set-Content -LiteralPath $imagePath -Value $contents -Encoding ASCII
    if ($imageName -ne 'core') {
        $imageDockerfile = Join-Path (Join-Path (Split-Path -Parent $targetDirectory) 'dockerfiles') "Dockerfile.$imageName"
        if (-not (Test-Path -LiteralPath $imageDockerfile -PathType Leaf) -and (Test-Path -LiteralPath (Join-Path $AgentHome 'images/templates/Dockerfile.image') -PathType Leaf)) {
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $imageDockerfile) | Out-Null
            Copy-Item -LiteralPath (Join-Path $AgentHome 'images/templates/Dockerfile.image') -Destination $imageDockerfile
        }
    }
    Write-Output "Wrote image configuration: $imagePath"
    if ($legacyMigration) { Backup-LegacyVersions $legacyPath }
}

