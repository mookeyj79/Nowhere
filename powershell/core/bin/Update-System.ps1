#Requires -RunAsAdministrator
param(
    [switch]$Windows,
    [switch]$Winget,
    [switch]$Store,
    [switch]$WSL,
    [switch]$Modules,
    [switch]$DiskCleanup,
    [switch]$Tools
)

# The steps, their order and the run itself live in ../lib/UpdateSystem.ps1,
# where tests reach them without admin rights. A failed step is reported and
# the rest still run; the exit status is 1 if any step failed, as in zsh.
. (Join-Path $PSScriptRoot '../lib/UpdateSystem.ps1')
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
$Role = if ($global:NowhereRole) { $global:NowhereRole } elseif ($env:NOWHERE_ROLE -in 'devbox', 'user') { $env:NOWHERE_ROLE } else { 'server' }

$requested = @($PSBoundParameters.Keys | Where-Object { $PSBoundParameters[$_] })
$haveWinget = [bool](Get-Command winget -ErrorAction SilentlyContinue)
$haveStore = Test-MicrosoftStore

$steps = Resolve-UpdateSteps -Role $Role -Requested $requested -HaveWinget $haveWinget -HaveStore $haveStore
$results = Invoke-NowhereUpdate -Steps $steps -Role $Role -RepoRoot $RepoRoot -HaveWinget $haveWinget -HaveStore $haveStore

if ($results | Where-Object { -not $_.Ok }) { exit 1 }
exit 0
