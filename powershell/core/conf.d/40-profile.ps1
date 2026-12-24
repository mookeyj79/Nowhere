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

# Brings modules and uv tools to their pins without admin rights; never floats
# anything. `Update-System` (elevated) is the full refresh.
function Update-PSProfile {
    Write-Host 'Bringing modules and uv tools to their pins...' -ForegroundColor Cyan
    & (Join-Path $global:NowhereRepoDir 'bootstrap/lib/Sync-Pins.ps1') -Role $global:NowhereRole -RepoRoot $global:NowhereRepoDir
    Write-Host "Done. Run 'reload' to pick up changes." -ForegroundColor Green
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
    & (Join-Path $global:NowhereProfileDir 'core/bin/Update-System.ps1') @args
}
