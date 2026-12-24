# =============================================================================
#  tool-list.ps1  (dot-source it)
#
#  What this machine gets, from tools.json and powershell/modules.json. It only
#  reads: the steps do the installing. The Linux list is
#  setup/linux/helpers/tool-list.sh; docs/tool-list.md explains every key.
#
#    Get-NowhereToolList -Role <devbox|user|server> -RepoRoot <clone>
#      one object per tool. Source says where it comes from:
#        winget-package     Name, Id
#        installer          Name, Installer
#        python             Version
#        python-tool        Name, Spec   (name==version, or name @ source)
#        powershell-module  Name, Version, SkipPublisherCheck
#
#  With $env:NOWHERE_INFRASTRUCTURE set to 0 the infrastructure tools are left
#  out. Unset counts as yes: a DevBox from before the question keeps its tools.
# =============================================================================

function Get-NowhereToolList {
    param(
        [Parameter(Mandatory)] [ValidateSet('devbox', 'user', 'server')] [string]$Role,
        [Parameter(Mandatory)] [string]$RepoRoot
    )
    # Does this machine get the tool?
    $wanted = {
        ($_.layer -ne 'dev' -or $Role -eq 'devbox') -and
        (-not $_.roles -or $Role -in $_.roles) -and
        (-not $_.platforms -or 'windows' -in $_.platforms) -and
        ($_.group -ne 'infrastructure' -or $env:NOWHERE_INFRASTRUCTURE -ne '0')
    }
    $list = Get-Content -LiteralPath (Join-Path $RepoRoot 'tools.json') -Raw | ConvertFrom-Json
    foreach ($tool in $list.tools | Where-Object $wanted) {
        if ($tool.packages.winget) { [pscustomobject]@{ Source = 'winget-package'; Name = $tool.name; Id = $tool.packages.winget } }
        if ($tool.installer) { [pscustomobject]@{ Source = 'installer'; Name = $tool.name; Installer = $tool.installer } }
    }
    if ($list.python) { [pscustomobject]@{ Source = 'python'; Version = [string]$list.python } }
    foreach ($tool in $list.uvTools | Where-Object $wanted) {
        $spec = if ($tool.source) { "$($tool.name) @ $($tool.source)" } else { "$($tool.name)==$($tool.version)" }
        [pscustomobject]@{ Source = 'python-tool'; Name = $tool.name; Spec = $spec }
    }

    $modules = Join-Path $RepoRoot 'powershell/modules.json'
    if (-not (Test-Path -LiteralPath $modules)) { return }
    foreach ($module in (Get-Content -LiteralPath $modules -Raw | ConvertFrom-Json).modules | Where-Object $wanted) {
        [pscustomobject]@{ Source = 'powershell-module'; Name = $module.name; Version = $module.version; SkipPublisherCheck = [bool]$module.skipPublisherCheck }
    }
}
