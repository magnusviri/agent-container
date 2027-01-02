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

    $dockerfile = 'Dockerfile.base'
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
    if ($ImageConfig -ne 'base' -and -not ($imageFiles | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf })) {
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
    if ($ImageConfig -eq 'base' -and $parentImage) { throw 'The base image cannot have a parent image.' }
    if ($ImageConfig -ne 'base' -and -not $parentImage) { throw "Image '$ImageConfig' must declare PARENT_IMAGE. Select a parent with agent image or add PARENT_IMAGE=base." }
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
    for ($index = 0; $index -lt $InitArguments.Count; $index++) {
        switch ($InitArguments[$index]) {
            '--defaults-file' {
                if (++$index -ge $InitArguments.Count) { throw 'Missing value for image --defaults-file' }
                $defaultsFile = $InitArguments[$index]
            }
            '--yes' { $assumeYes = $true }
            '--help' {
                @'
Usage: agent image [--defaults-file FILE] [--yes]

Interactively creates or updates an image configuration under AI_AGENT_HOME/images. A defaults file
uses KEY=VALUE lines; supported keys are IMAGE_CONFIG,
IMAGE_KIND, IMAGE_VERSION, PARENT_IMAGE, AI_AGENT_RUNTIME, AI_AGENT_RUNTIME_COMMAND, AI_AGENT_IMAGE, CODEX_VERSION, CLAUDE_VERSION, OPENCODE_VERSION,
RUBY_VERSION, NODE_VERSION, PYTHON_VERSION, and TERRAFORM_VERSION.
'@ | Write-Output
                return
            }
            default { throw "Unknown image option: $($InitArguments[$index])" }
        }
    }
    $legacyPath = Join-Path $AgentHome 'versions.env'
    $values = if ($defaultsFile) { Read-InitDefaults $defaultsFile } else { @{} }
    if (-not $defaultsFile -and -not $legacyMigration) {
        $imageDirectory = Join-Path $AgentHome 'images'
        $availableImages = @(
            @(
            Get-ChildItem -LiteralPath $imageDirectory -Filter '*.env' -File -ErrorAction SilentlyContinue | ForEach-Object BaseName
            Get-ChildItem -LiteralPath (Join-Path $imageDirectory 'presets') -Filter '*.env' -File -ErrorAction SilentlyContinue | ForEach-Object BaseName
            ) | Sort-Object -Unique
        )
        if (-not $availableImages.Count) {
            Write-Output 'No images are configured. You must create the base image first.'
            $values['IMAGE_CONFIG'] = 'base'
        } else {
            Write-Output 'Configured images:'
            for ($choice = 0; $choice -lt $availableImages.Count; $choice++) {
                Write-Output "  $($choice + 1)) $($availableImages[$choice])"
            }
            Write-Output "  $($availableImages.Count + 1)) Create a new image"
            do {
                $response = Read-Host 'Select an image or create a new one'
                $choice = 0
            } until ([int]::TryParse($response, [ref]$choice) -and $choice -ge 1 -and $choice -le ($availableImages.Count + 1))
            if ($choice -eq $availableImages.Count + 1) {
                $name = Read-Host 'New image name'
                if (-not $name) { throw 'Image name is required.' }
                if ($name -in $availableImages) { throw 'Image already exists; select it from the list.' }
            } else {
                $name = $availableImages[$choice - 1]
                foreach ($path in @((Join-Path $imageDirectory "presets/$name.env"), (Join-Path $imageDirectory "$name.env"))) {
                    if (Test-Path -LiteralPath $path -PathType Leaf) {
                        $existing = Read-InitDefaults $path
                        foreach ($key in $existing.Keys) { $values[$key] = $existing[$key] }
                    }
                }
                $values.Remove('IMAGE_VERSION')
            }
            $values['IMAGE_CONFIG'] = $name
        }
        if ($values['IMAGE_CONFIG'] -ne 'base') {
            $parentDefault = if ($values['PARENT_IMAGE']) { $values['PARENT_IMAGE'] } else { 'base' }
            $parentImages = @($availableImages | Where-Object { $_ -ne $values['IMAGE_CONFIG'] })
            if (-not $parentImages.Count) { throw 'No parent images are configured.' }
            Write-Output 'Available parent images:'
            for ($choice = 0; $choice -lt $parentImages.Count; $choice++) {
                Write-Output "  $($choice + 1)) $($parentImages[$choice])"
            }
            do {
                $parentAnswer = Read-Host "Select a parent image [$parentDefault]"
                $choice = 0
                if (-not $parentAnswer -and $parentDefault -in $parentImages) {
                    $values['PARENT_IMAGE'] = $parentDefault
                    break
                }
                if ([int]::TryParse($parentAnswer, [ref]$choice) -and $choice -ge 1 -and $choice -le $parentImages.Count) {
                    $values['PARENT_IMAGE'] = $parentImages[$choice - 1]
                    break
                }
                Write-Output 'Enter a listed number.'
            } while ($true)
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
        )) {
            $current = $values[$prompt[0]]
            $answer = Read-Host "$($prompt[1]) [$current]"
            if ($answer) { $values[$prompt[0]] = $answer }
        }
        if (-not $values['AI_AGENT_RUNTIME']) { $values['AI_AGENT_RUNTIME'] = '1' }
        switch ($values['AI_AGENT_RUNTIME']) {
            '1' { $values['AI_AGENT_RUNTIME'] = 'docker' }
            '2' { $values['AI_AGENT_RUNTIME'] = 'podman' }
            '3' { $values['AI_AGENT_RUNTIME'] = 'custom'; $values['AI_AGENT_RUNTIME_COMMAND'] = Read-Host 'Custom container runtime command [docker]'; if (-not $values['AI_AGENT_RUNTIME_COMMAND']) { $values['AI_AGENT_RUNTIME_COMMAND'] = 'docker' } }
        }
    }
    # Legacy migration bypasses the normal questionnaire, so ask for the
    # runtime here to keep every interactive `agent image` flow consistent.
    if (-not $defaultsFile -and -not $values['AI_AGENT_RUNTIME']) {
        $values['AI_AGENT_RUNTIME'] = Read-Host 'Container runtime (1 Docker, 2 Podman, 3 Custom) [1]'
        if (-not $values['AI_AGENT_RUNTIME']) { $values['AI_AGENT_RUNTIME'] = '1' }
        switch ($values['AI_AGENT_RUNTIME']) {
            '1' { $values['AI_AGENT_RUNTIME'] = 'docker' }
            '2' { $values['AI_AGENT_RUNTIME'] = 'podman' }
            '3' { $values['AI_AGENT_RUNTIME'] = 'custom'; $values['AI_AGENT_RUNTIME_COMMAND'] = Read-Host 'Custom container runtime command [docker]'; if (-not $values['AI_AGENT_RUNTIME_COMMAND']) { $values['AI_AGENT_RUNTIME_COMMAND'] = 'docker' } }
        }
    }
    $imageName = if ($values['IMAGE_CONFIG']) { $values['IMAGE_CONFIG'] } else { 'base' }
    $existingImages = @(Get-ChildItem -LiteralPath (Join-Path $AgentHome 'images'), (Join-Path $AgentHome 'images/presets') -Filter '*.env' -File -ErrorAction SilentlyContinue)
    if (-not $existingImages.Count -and $imageName -ne 'base') { throw 'No images are configured. You must create the base image first.' }
    if ($imageName -notmatch '^[a-z0-9][a-z0-9_-]*$') { throw "Invalid image name: $imageName" }
    if ($values.ContainsKey('SCOPE') -and $values['SCOPE'] -ne 'global') { throw 'Images are global; remove SCOPE from the defaults file.' }
    $targetDirectory = Join-Path $AgentHome 'images'
    if (-not $values['IMAGE_KIND']) { $values['IMAGE_KIND'] = $imageName }
    if ($imageName -ne 'base' -and -not $values['PARENT_IMAGE']) { $values['PARENT_IMAGE'] = 'base' }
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
    $contents = @('# Generated by agent image. Edit values or rerun agent image to update.', "IMAGE_KIND=$($values['IMAGE_KIND'])", "IMAGE_VERSION=$($values['IMAGE_VERSION'])")
    if ($imageName -ne 'base') { $contents += "PARENT_IMAGE=$($values['PARENT_IMAGE'])" }
    foreach ($key in $script:ImageInitKeys) {
        if ($values[$key]) { $contents += "$key=$($values[$key])" }
    }
    Set-Content -LiteralPath $imagePath -Value $contents -Encoding ASCII
    if ($imageName -ne 'base') {
        $imageDockerfile = Join-Path (Join-Path (Split-Path -Parent $targetDirectory) 'dockerfiles') "Dockerfile.$imageName"
        if (-not (Test-Path -LiteralPath $imageDockerfile -PathType Leaf) -and (Test-Path -LiteralPath (Join-Path $AgentHome 'images/templates/Dockerfile.image') -PathType Leaf)) {
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $imageDockerfile) | Out-Null
            Copy-Item -LiteralPath (Join-Path $AgentHome 'images/templates/Dockerfile.image') -Destination $imageDockerfile
        }
    }
    Write-Output "Wrote image configuration: $imagePath"
    if ($legacyMigration) { Backup-LegacyVersions $legacyPath }
}

