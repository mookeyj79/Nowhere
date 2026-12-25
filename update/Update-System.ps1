#Requires -RunAsAdministrator
[CmdletBinding()]
param(
    [switch]$Windows,
    [switch]$Winget,
    [switch]$Store,
    [switch]$WSL,
    [switch]$Modules,
    [switch]$DiskCleanup,
    [switch]$Tools
)

# The steps, their order and the run itself live in windows/UpdateSystem.ps1,
# where tests reach them without admin rights. A failed step is reported and
# the rest still run; the exit status is 1 if any step failed, as in zsh.
# What each command prints is in %LOCALAPPDATA%\nowhere\update.log; -Debug shows it too.
$DebugPreference = 'SilentlyContinue'        # -Debug is ours, not every cmdlet's
$env:NOWHERE_LOG = if ($env:NOWHERE_UPDATED_FROM) { $env:NOWHERE_LOG }
$env:NOWHERE_DEBUG = if ($PSBoundParameters['Debug']) { '1' }
. (Join-Path $PSScriptRoot 'windows/UpdateSystem.ps1')
$RepoRoot = Split-Path $PSScriptRoot
$Role = if ($global:NowhereRole) { $global:NowhereRole } elseif ($env:NOWHERE_ROLE -in 'devbox', 'user') { $env:NOWHERE_ROLE } else { 'server' }

Open-Log update
$requested = @($PSBoundParameters.Keys | Where-Object { $_ -ne 'Debug' -and $PSBoundParameters[$_] })
# Nowhere itself comes first, when its tools are part of the run. After an update
# this script starts again, once, on the new version (ADR 0031).
$updatedFrom = $env:NOWHERE_UPDATED_FROM
$env:NOWHERE_UPDATED_FROM = $null
$failed = @()
if (-not $updatedFrom -and (-not $requested.Count -or 'Tools' -in $requested)) {
    $self = Update-NowhereClone -RepoRoot $RepoRoot
    if ($self.From) {
        $env:NOWHERE_UPDATED_FROM = $self.From
        & $PSCommandPath @PSBoundParameters
        exit $LASTEXITCODE
    }
    if (-not $self.Ok) { $failed = @('Nowhere') }
}

$haveWinget = [bool](Get-Command winget -ErrorAction SilentlyContinue)
$haveStore = Test-MicrosoftStore

$steps = Resolve-UpdateSteps -Role $Role -Requested $requested -HaveWinget $haveWinget -HaveStore $haveStore
$results = Invoke-NowhereUpdate -Steps $steps -Role $Role -RepoRoot $RepoRoot -HaveWinget $haveWinget -HaveStore $haveStore -AlreadyFailed $failed
if ($updatedFrom) { Show-NowhereUpdateHint -RepoRoot $RepoRoot -From $updatedFrom -Role $Role }
Show-Log

if ($results | Where-Object { -not $_.Ok }) { exit 1 }
exit 0
