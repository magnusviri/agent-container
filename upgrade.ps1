#requires -Version 5.1
param(
    [string] $AgentHome = $(if ($env:AI_AGENT_HOME) { $env:AI_AGENT_HOME } else { Join-Path $HOME '.agent-container' })
)

$ErrorActionPreference = 'Stop'
$volumesDirectory = Join-Path $AgentHome 'volumes'
$conflicts = $false
foreach ($name in @('.codex', '.claude', '.config', '.local')) {
    $source = Join-Path $AgentHome $name
    $destination = Join-Path $volumesDirectory $name
    if (-not (Test-Path -LiteralPath $source)) { continue }
    if (Test-Path -LiteralPath $destination) {
        [Console]::Error.WriteLine("Skipped ${source}: destination already exists: $destination")
        $conflicts = $true
        continue
    }
    New-Item -ItemType Directory -Force -Path $volumesDirectory | Out-Null
    Move-Item -LiteralPath $source -Destination $destination -ErrorAction Stop
    Write-Output "Moved $source to $destination"
}
if ($conflicts) {
    [Console]::Error.WriteLine('Resolve the skipped directories manually and run upgrade again.')
    exit 1
}
exit 0
