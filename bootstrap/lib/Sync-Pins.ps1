# =============================================================================
#  Sync-Pins.ps1 -Role <devbox|user|server> [-RepoRoot <clone>] [-Strict]
#
#  Brings a Windows machine to the pins in its plan (Plan.ps1):
#    python   uv's Python at the pinned minor version, as the default python
#             (python.exe in ~/.local/bin)
#    uvtool   uv tools at their pinned spec (server-motd on a server)
#    module   PowerShell modules at exactly their pinned version
#  Anything already at its pin is left alone, so it is safe to run any number
#  of times. bootstrap.ps1 runs it with -Strict (throw at the first failure);
#  Update-System and Update-PSProfile run it without (warn about each failure,
#  carry on, exit 1 at the end if any failed).
#
#  The Linux counterpart is setup/linux/steps/05-downloaded-tools.sh.
# =============================================================================
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [ValidateSet('devbox', 'user', 'server')] [string]$Role,
    [string]$RepoRoot = (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent),
    [switch]$Strict
)

. (Join-Path $PSScriptRoot 'Plan.ps1')
. (Join-Path $PSScriptRoot 'UvToolPin.ps1')
$script:failed = $false
function Fail([string]$Message) {
    if ($Strict) { throw $Message }
    Write-Warning $Message
    $script:failed = $true
}

$plan = @(Get-NowherePlan -Role $Role -RepoRoot $RepoRoot)

# --default is still a uv preview feature, so it is opted into by name.
foreach ($p in @($plan | Where-Object Kind -eq 'python')) {
    if (-not (Get-Command uv -ErrorAction SilentlyContinue)) {
        if ($Strict) { Fail "uv not found; cannot install Python $($p.Version)" }
        else { Write-Host "uv not found, skipping Python $($p.Version) (run bootstrap)" }
        continue
    }
    $python = Join-Path $HOME '.local/bin/python.exe'
    $have = if (Test-Path -LiteralPath $python) { "$(& $python --version 2>$null)" } else { '' }
    if ($have -eq "Python $($p.Version)" -or $have.StartsWith("Python $($p.Version).")) { continue }
    Write-Host "==> installing Python $($p.Version) (uv, default python)"
    & uv python install $p.Version --default --preview-features python-install-default
    if ($LASTEXITCODE -ne 0) { Fail "uv python install $($p.Version) failed (exit $LASTEXITCODE)" }
}

foreach ($t in @($plan | Where-Object Kind -eq 'uvtool')) {
    if (-not (Get-Command uv -ErrorAction SilentlyContinue)) {
        if ($Strict) { Fail "uv not found; cannot install $($t.Name)" }
        else { Write-Host "uv not found, skipping $($t.Name) (run bootstrap)" }
        continue
    }
    $listed = @(& uv tool list --show-version-specifiers 2>$null)
    if (Test-NowhereUvToolPinned -Spec $t.Spec -Listed $listed) { continue }
    Write-Host "==> installing $($t.Spec) (uv tool)"
    & uv tool install $t.Spec
    if ($LASTEXITCODE -ne 0) { Fail "uv tool install $($t.Name) failed (exit $LASTEXITCODE)" }
}

foreach ($m in @($plan | Where-Object Kind -eq 'module')) {
    $have = Get-Module -ListAvailable -Name $m.Name | Where-Object { $_.Version -eq [version]$m.Version }
    if ($have) { continue }
    Write-Host "==> installing module $($m.Name) $($m.Version)"
    try {
        $ErrorActionPreference = 'Stop'
        # Pester: Windows ships 3.4.0 signed by another publisher (modules.json).
        $skip = if ($m.SkipPublisherCheck) { @{ SkipPublisherCheck = $true } } else { @{} }
        Install-Module -Name $m.Name -RequiredVersion $m.Version -Scope CurrentUser -Force -AllowClobber @skip
    } catch {
        Fail "module $($m.Name) $($m.Version) could not be installed: $_"
    } finally {
        $ErrorActionPreference = 'Continue'
    }
}

if ($script:failed) { exit 1 }
exit 0
