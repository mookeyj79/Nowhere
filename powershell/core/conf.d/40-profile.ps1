# =============================================================================
#  40-profile.ps1
#  Profile management: reload, edit, update, show aliases, theme.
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
# anything. `update` (Update-System, elevated) is the full refresh.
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

# Update-System is the PowerShell function behind the shared `update` name.
function Update-System {
    & (Join-Path $global:NowhereProfileDir 'core/bin/Update-System.ps1') @args
}
Set-Alias -Name update -Value Update-System

# The theme script in the clone (shared name with zsh's `theme`). It runs only
# when called: bootstrap and update never do.
function Set-NowhereTheme {
    $themeScript = Join-Path $global:NowhereRepoDir 'theme/theme.ps1'
    if (-not (Test-Path -LiteralPath $themeScript)) { Write-Error "theme: $themeScript not found"; return }
    & $themeScript @args
}
Set-Alias -Name theme -Value Set-NowhereTheme

