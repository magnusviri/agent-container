#requires -Version 5.1
param(
    [switch] $Check,
    [switch] $Upgrade,
    [string] $AgentHome = $(if ($env:AI_AGENT_HOME) { $env:AI_AGENT_HOME } else { Join-Path $HOME '.agent-container' })
)

$ErrorActionPreference = 'Stop'
if ($Check) {
    $needed = @('.codex', '.claude', '.config', '.local') | Where-Object {
        Test-Path -LiteralPath (Join-Path $AgentHome $_)
    }
    if (-not $needed) { exit 0 }
    if ([Console]::IsInputRedirected -or [Console]::IsErrorRedirected) {
        [Console]::Error.WriteLine("Legacy agent state needs upgrading. Run 'agent upgrade' before continuing.")
        exit 1
    }
    $answer = Read-Host 'Legacy agent state found. Run upgrade now? [y/N]'
    if ($answer -notmatch '^[Yy]([Ee][Ss])?$') { exit 0 }
}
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
if ($Check) {
    Write-Output 'Upgrade complete. Please re-run your original command.'
    exit 10
}
exit 0
