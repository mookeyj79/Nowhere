# The PowerShell modules in powershell/modules.json (line editing, fzf keys,
# Windows Update), each at one exact version, for your user.
#
# A module already at its version is left alone, so Update-System runs this too.
# A failure is reported and the rest still run; the exit code is then 1.
. (Join-Path $PSScriptRoot '../helpers/common.ps1')
$failed = 0

foreach ($module in Get-ToolsFrom 'powershell-module') {
    if (Get-Module -ListAvailable -Name $module.Name | Where-Object { $_.Version -eq [version]$module.Version }) { continue }
    Step "installing module $($module.Name) $($module.Version)"
    # Pester: Windows ships an old one signed by another publisher
    $check = if ($module.SkipPublisherCheck) { @{ SkipPublisherCheck = $true } } else { @{} }
    try { Install-Module -Name $module.Name -RequiredVersion $module.Version -Scope CurrentUser -Force -AllowClobber @check }
    catch { Write-Warning "module $($module.Name) $($module.Version) could not be installed: $_"; $failed = 1 }
}
exit $failed
