# =============================================================================
#  40-profile.ps1
#  Profile management: reload, edit, update, show aliases.
# =============================================================================

# =============================================================================
#  Profile management
# =============================================================================

function Reload-Profile {
    Write-Host 'Reloading profile...' -ForegroundColor Cyan
    . $PROFILE
}
Set-Alias -Name reload -Value Reload-Profile

function Edit-Profile {
    $e, $editorArgs = -split $env:EDITOR
    & $e @editorArgs $global:NowhereRepoDir
}
Set-Alias -Name editp -Value Edit-Profile

# Brings PowerShell modules and Python tools to the versions Nowhere names, without
# admin rights. `Update-System` (elevated) is the full refresh.
function Update-PSProfile {
    . (Join-Path $global:NowhereRepoDir 'update/windows/UpdateSystem.ps1')
    $env:NOWHERE_LOG = $null
    Open-Log update 'Update-PSProfile'
    try {
        if (Invoke-NowherePinnedTools -Role $global:NowhereRole -RepoRoot $global:NowhereRepoDir) { Say "Run 'reload' to pick up changes" }
    } finally { $env:NOWHERE_LOG = $null }
}

function Show-Aliases {
    param([string]$Filter = '*')
    Get-Alias |
        Where-Object { $_.Name -like $Filter } |
        Sort-Object Name |
        Format-Table Name, Definition -AutoSize
}
Set-Alias -Name aliases -Value Show-Aliases

# zsh has it as update-system. There is no shorter name on either shell (ADR 0025).
function Update-System {
    & (Join-Path $global:NowhereRepoDir 'update/Update-System.ps1') @args
}
