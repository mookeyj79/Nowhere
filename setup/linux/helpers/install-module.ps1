# =============================================================================
#  install-module.ps1 <name> <version>
#
#  Brings one PowerShell module to exactly its pinned version, for the current
#  user, on Linux: the powershell-modules step runs it for each module on the
#  tool list. Does nothing when that version is already installed. Exits 1 when the
#  install fails. -Check only looks: 100 when it is there, 0 when it isn't.
#
#  It uses Install-PSResource, which pwsh 7.4+ ships with PSGallery already
#  registered; Install-Module finds no repository on a fresh Linux pwsh. On
#  Windows, its own powershell-modules step does this.
# =============================================================================
param(
    [Parameter(Mandatory)] [string]$Name,
    [Parameter(Mandatory)] [string]$Version,
    [switch]$Check
)

if (Get-Module -ListAvailable -Name $Name | Where-Object { $_.Version -eq [version]$Version }) { exit $(if ($Check) { 100 } else { 0 }) }
if ($Check) { exit 0 }
try {
    # [x] is NuGet's exact-version range: a bare version would allow newer ones.
    Install-PSResource -Name $Name -Version "[$Version]" -Repository PSGallery -Scope CurrentUser -TrustRepository -ErrorAction Stop
} catch {
    Write-Error "module $Name $Version could not be installed: $_" -ErrorAction Continue
    exit 1
}
exit 0
