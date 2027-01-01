#requires -Version 5.1
param(
    [switch] $Check,
    [switch] $Upgrade,
    [string] $AgentHome = $(if ($env:AI_AGENT_HOME) { $env:AI_AGENT_HOME } else { Join-Path $HOME '.agent-container' })
)

$ErrorActionPreference = 'Stop'
# Add detection/apply function pairs to this ordered list for future upgrades.
# Detection is repeated after each preceding migration has completed.
$migrations = @(@{ Needed = 'Test-ImageDirectoryMigration'; Apply = 'Invoke-ImageDirectoryMigration' }, @{ Needed = 'Test-Migration01To02'; Apply = 'Invoke-Migration01To02' })

function Test-Migration01To02 {
    foreach ($name in @('.codex', '.claude', '.config', '.local')) {
        if (Test-Path -LiteralPath (Join-Path $AgentHome $name)) { return $true }
    }
    return (Test-Path -LiteralPath (Join-Path $AgentHome 'versions.env') -PathType Leaf)
}

function Test-Migration01To02Managed {
    param([string] $Path)
    $normalized = $Path.Replace('\', '/')
    if ($normalized -notmatch '/(\.codex/AGENTS\.md|\.claude/CLAUDE\.md|\.config/opencode/AGENTS\.md)$') { return $false }
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if (-not $item) { return $false }
    $target = '/usr/local/share/agent-container/AGENTS.md'
    if ($item.LinkType) { return $item.Target -eq $target }
    if (-not $item.PSIsContainer) { return (Get-Content -LiteralPath $Path -Raw).TrimEnd("`r", "`n") -eq $target }
    return $false
}

function Merge-Migration01To02State {
    param([string] $Source, [string] $Destination)
    $sourceItem = Get-Item -LiteralPath $Source -Force
    $destinationItem = Get-Item -LiteralPath $Destination -Force -ErrorAction SilentlyContinue
    if (-not $destinationItem) {
        Move-Item -LiteralPath $Source -Destination $Destination -ErrorAction Stop
        return $true
    }
    if ($sourceItem.PSIsContainer -and -not $sourceItem.LinkType -and $destinationItem.PSIsContainer -and -not $destinationItem.LinkType) {
        $success = $true
        foreach ($child in Get-ChildItem -LiteralPath $Source -Force) {
            if (-not (Merge-Migration01To02State $child.FullName (Join-Path $Destination $child.Name))) { $success = $false }
        }
        if ($success) { Remove-Item -LiteralPath $Source -Force }
        return $success
    }
    if ((Test-Migration01To02Managed $Source) -and (Test-Migration01To02Managed $Destination)) {
        Remove-Item -LiteralPath $Source -Force
        return $true
    }
    [Console]::Error.WriteLine("Skipped ${Source}: destination already exists: $Destination")
    return $false
}

function Test-ImageDirectoryMigration {
    return (Test-Path -LiteralPath (Join-Path $AgentHome 'profiles'))
}

function Invoke-ImageDirectoryMigration {
    $source = Join-Path $AgentHome 'profiles'
    $destination = Join-Path $AgentHome 'images'
    if (-not (Merge-Migration01To02State $source $destination)) {
        throw 'Resolve the skipped items manually and run upgrade again.'
    }
    Write-Output "Moved image configurations to $destination"
}

function Invoke-Migration01To02 {
    $volumesDirectory = Join-Path $AgentHome 'volumes'
    $conflicts = $false
    foreach ($name in @('.codex', '.claude', '.config', '.local')) {
        $source = Join-Path $AgentHome $name
        $destination = Join-Path $volumesDirectory $name
        if (-not (Test-Path -LiteralPath $source)) { continue }
        New-Item -ItemType Directory -Force -Path $volumesDirectory | Out-Null
        if (-not (Merge-Migration01To02State $source $destination)) {
            $conflicts = $true
            continue
        }
        Write-Output "Moved $source to $destination"
    }
    $legacyFile = Join-Path $AgentHome 'versions.env'
    if (Test-Path -LiteralPath $legacyFile -PathType Leaf) {
        $profileDirectory = Join-Path $AgentHome 'images'
        $profile = Join-Path $profileDirectory 'dev.env'
        $backup = "$legacyFile.0.1.x.bak"
        if ((Test-Path -LiteralPath $profile) -or (Test-Path -LiteralPath $backup)) {
            [Console]::Error.WriteLine("Skipped ${legacyFile}: image or backup already exists; resolve manually.")
            $conflicts = $true
        } else {
            $values = [ordered]@{}
            $valid = $true
            foreach ($line in Get-Content -LiteralPath $legacyFile) {
                if (-not $line -or $line.StartsWith('#')) { continue }
                if ($line -notmatch '^([A-Z][A-Z0-9_]*)=(.*)$' -or $Matches[2].Contains("`t")) { $valid = $false; break }
                $key = $Matches[1]; $value = $Matches[2]
                if ($key -eq 'CLAUDE_CODE_VERSION') { $key = 'CLAUDE_VERSION' }
                if ($key -in @('AI_AGENT_IMAGE', 'CODEX_VERSION', 'CLAUDE_VERSION', 'OPENCODE_VERSION', 'RUBY_VERSION', 'NODE_VERSION', 'PYTHON_VERSION', 'TERRAFORM_VERSION')) { $values[$key] = $value }
            }
            if (-not $valid) {
                [Console]::Error.WriteLine("Malformed legacy configuration: $legacyFile")
                $conflicts = $true
            } else {
                New-Item -ItemType Directory -Force -Path $profileDirectory | Out-Null
                $contents = @('# Migrated from versions.env; review the backup for unsupported settings.', 'PROFILE_KIND=dev', 'PROFILE_VERSION=1', 'PARENT_PROFILE=core')
                foreach ($key in $values.Keys) { if ($values[$key]) { $contents += "$key=$($values[$key])" } }
                $stream = [System.IO.File]::Open($profile, [System.IO.FileMode]::CreateNew)
                try {
                    $writer = [System.IO.StreamWriter]::new($stream, [System.Text.Encoding]::ASCII)
                    try { foreach ($line in $contents) { $writer.WriteLine($line) } } finally { $writer.Dispose() }
                } finally { $stream.Dispose() }
                Move-Item -LiteralPath $legacyFile -Destination $backup -ErrorAction Stop
                Write-Output "Migrated configuration to $profile; review unsupported settings in $backup."
                Write-Output 'Select the dev image and rebuild the image; existing 0.1.x containers are not reused.'
            }
        }
    }
    if ($conflicts) {
        throw 'Resolve the skipped items manually and run upgrade again.'
    }
}

$needed = $false
foreach ($migration in $migrations) {
    if (& $migration.Needed) { $needed = $true; break }
}
if (-not $needed) { exit 0 }
if ($Check) {
    if ([Console]::IsInputRedirected -or [Console]::IsErrorRedirected) {
        [Console]::Error.WriteLine("Legacy agent state needs upgrading. Run 'agent upgrade' before continuing.")
        exit 1
    }
    $answer = Read-Host 'Legacy agent state found. Run upgrade now? [y/N]'
    if ($answer -notmatch '^[Yy]([Ee][Ss])?$') { exit 0 }
}
foreach ($migration in $migrations) {
    if (& $migration.Needed) { & $migration.Apply }
}
if ($Check) {
    Write-Output 'Upgrade complete. Please re-run your original command.'
    exit 10
}
exit 0
