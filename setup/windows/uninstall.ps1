# Takes Nowhere off this machine. It says what it will do and asks first; -Yes goes
# ahead without asking.
#
# Your profile and your files go back to how they were. The programs setup
# installed stay, since you may use them by now: it says how to remove them.
[CmdletBinding()]
param([switch]$Yes)
. (Join-Path $PSScriptRoot 'helpers/common.ps1')
. (Join-Path $PSScriptRoot 'helpers/ask.ps1')
$DebugPreference = 'SilentlyContinue'        # -Debug is ours, not every cmdlet's
$env:NOWHERE_LOG = $null
$env:NOWHERE_DEBUG = if ($PSBoundParameters['Debug']) { '1' }
$startup = Get-StartupFile
$local = Join-Path $HomeDir '.config/nowhere/local.ps1'
$xdg = if ($env:XDG_CONFIG_HOME) { $env:XDG_CONFIG_HOME } else { Join-Path $HomeDir '.config' }

Write-Host @"

This takes Nowhere off this machine:
  your PowerShell profile       your own from before Nowhere is put back, if there was one
  ~\.nanorc and nvim            Nowhere's lines are taken out; yours stay
  ~\.config\nowhere\local.ps1   kept, renamed to local.ps1.old

The programs it installed stay, and so does this folder ($RepoRoot).

"@
try { $go = $Yes -or (Confirm-Yes 'Go ahead?') } catch { Fail "$_"; exit 1 }
if (-not $go) { Say 'Nothing was changed'; exit 3 }
Open-Log install uninstall

# --- Your profile: the newest backup that isn't an older startup file of Nowhere's ---
$current = Read-Text $startup
if ($current -and (Test-StartupFile $current)) {
    $before = Get-ChildItem -Path "$startup.bak-*" -File -ErrorAction SilentlyContinue | Sort-Object Name |
        Where-Object { -not (Test-StartupFile (Read-Text $_.FullName)) } | Select-Object -Last 1
    # Lines someone added below Nowhere's own would be lost: keep a copy
    $added = $current -split "`n" | Where-Object {
        $_.Trim() -and $_ -notmatch "^# (Nowhere stub|Written by Nowhere)|^\`$env:NOWHERE_(ROLE|INFRASTRUCTURE) =|^\. '.*[\\/]powershell[\\/]profile\.ps1'"
    }
    if ($added) {
        Copy-Item -LiteralPath $startup -Destination "$startup.nowhere-old" -Force
        Say "Your profile had lines of its own: kept as $startup.nowhere-old"
    }
    if ($before) {
        Move-Item -LiteralPath $before.FullName -Destination $startup -Force
        Say "Put back your profile from $($before.Name)"
    } else {
        Remove-Item -LiteralPath $startup -Force
        Say "Removed $startup (you had none before Nowhere)"
    }
}

# --- Settings files -------------------------------------------------------------------
# Writes a file without some of its lines; gone when nothing is left
function Set-Rest([string]$File, [string]$Rest) {
    if ($Rest.TrimEnd("`n") -eq (Read-Text $File).TrimEnd("`n")) { return }
    if ($Rest.Trim()) { Write-Text $File ($Rest.TrimEnd("`n") + "`n") } else { Remove-Item -LiteralPath $File -Force }
    Say "Took Nowhere's lines out of $File"
}
$nanorc = Join-Path $HomeDir '.nanorc'
if (Test-Path -LiteralPath $nanorc) {
    Set-Rest $nanorc ((Read-Text $nanorc) -replace '(?ms)^# >>> nowhere config >>>$.*?^# <<< nowhere config <<<$\n?', '')
}
$nvim = if ($IsWindows -and -not $env:NOWHERE_TEST_HOME) { Join-Path $env:LOCALAPPDATA 'nvim' } else { Join-Path $xdg 'nvim' }
foreach ($file in (Join-Path $nvim 'init.lua'), (Join-Path $nvim 'init.vim')) {
    if (-not (Test-Path -LiteralPath $file)) { continue }
    $kept = (Read-Text $file) -split "`n" | Where-Object { $_ -notmatch '^(--|") (Nowhere stub|Written by Nowhere)|/config/nvim\.lua' }
    Set-Rest $file ($kept -join "`n")
}
# from versions that had git settings
if (Get-Command git -ErrorAction SilentlyContinue) {
    foreach ($path in 'shared/config/gitconfig', 'config/gitconfig') {
        & git config --global --fixed-value --unset-all include.path ((Join-Path $RepoRoot $path) -replace '\\', '/')
    }
}
if (Test-Path -LiteralPath $local) {
    Move-Item -LiteralPath $local -Destination "$local.old" -Force
    Say "Your own settings are in $local.old"
}

Say 'Nowhere is off. Open a new terminal. Still installed, in case you use them:'
Write-Host @"
  programs from winget:   winget uninstall --id <id>   (the ids are in tools.json)
  Python tools:           uv tool list
  PowerShell modules, VS Code's extensions and font, and the terminal font
  Nowhere itself:         $RepoRoot
"@
Show-Log
exit 0
