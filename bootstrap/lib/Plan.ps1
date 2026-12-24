# =============================================================================
#  Plan.ps1  (dot-source it)
#
#  The Windows install plan: what shared/tools.json and powershell/modules.json
#  ask for on a role. Reads files only and installs nothing. bootstrap.ps1 and
#  Sync-Pins.ps1 read this instead of interpreting the manifests themselves.
#
#    Get-NowherePlan -Role <devbox|user|server> -RepoRoot <clone>
#      one object per planned action, in manifest order:
#        Kind winget     Name, Id
#        Kind installer  Name, Installer        (uv: astral)
#        Kind python     Version                (uv's default python, every role)
#        Kind uvtool     Name, Spec             (name==version or name @ source)
#        Kind module     Name, Version, SkipPublisherCheck
#
#  A tool in the "infrastructure" group (kubectl, tofu...) is left out when
#  $env:NOWHERE_INFRASTRUCTURE is 0. The profile stub bootstrap writes sets it;
#  unset counts as yes, so a DevBox from before the question keeps its tools.
#
#  The Linux plan is bootstrap/lib/plan.sh: same manifest, same spec rule.
# =============================================================================

function Get-NowherePlan {
    param(
        [Parameter(Mandatory)] [ValidateSet('devbox', 'user', 'server')] [string]$Role,
        [Parameter(Mandatory)] [string]$RepoRoot,
        [string]$ToolsPath = (Join-Path $RepoRoot 'shared/tools.json'),
        [string]$ModulesPath = (Join-Path $RepoRoot 'powershell/modules.json')
    )
    $manifest = Get-Content -LiteralPath $ToolsPath -Raw | ConvertFrom-Json
    $layers = if ($Role -eq 'devbox') { 'core', 'dev' } else { 'core' }
    $wanted = { param($tool) $env:NOWHERE_INFRASTRUCTURE -ne '0' -or $tool.group -ne 'infrastructure' }
    foreach ($t in @($manifest.tools | Where-Object { (& $wanted $_) -and $_.layer -in $layers -and (-not $_.PSObject.Properties['roles'] -or $Role -in $_.roles) })) {
        if ($t.packages.winget) { [pscustomobject]@{ Kind = 'winget'; Name = $t.name; Id = $t.packages.winget } }
        if ($t.installer) { [pscustomobject]@{ Kind = 'installer'; Name = $t.name; Installer = $t.installer } }
    }
    if ($manifest.python) { [pscustomobject]@{ Kind = 'python'; Version = [string]$manifest.python } }
    foreach ($u in @($manifest.uvTools | Where-Object { $_ -and (& $wanted $_) -and $Role -in $_.roles -and (-not $_.PSObject.Properties['platforms'] -or 'windows' -in $_.platforms) })) {
        $spec = if ($u.source) { "$($u.name) @ $($u.source)" } else { "$($u.name)==$($u.version)" }
        [pscustomobject]@{ Kind = 'uvtool'; Name = $u.name; Spec = $spec }
    }
    if (Test-Path -LiteralPath $ModulesPath) {
        $modules = @((Get-Content -LiteralPath $ModulesPath -Raw | ConvertFrom-Json).modules)
        foreach ($m in @($modules | Where-Object { $_ -and (-not $_.PSObject.Properties['roles'] -or $Role -in $_.roles) -and (-not $_.PSObject.Properties['platforms'] -or 'windows' -in $_.platforms) })) {
            [pscustomobject]@{ Kind = 'module'; Name = $m.name; Version = $m.version; SkipPublisherCheck = [bool]$m.skipPublisherCheck }
        }
    }
}
