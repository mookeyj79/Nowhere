# =============================================================================
#  ThemeCleanup.ps1 [-HomeDir] [-BtopDir]
#
#  Removes what Nowhere's old theme script (gone, ADR 0019) left on a machine
#  where a theme was applied and never taken off with `theme default`. Run by
#  bootstrap.ps1 and by Update-System's Tools step; safe to re-run, and silent when
#  there is nothing to remove. Counterpart of theme-cleanup.sh.
#
#  Only what the script itself wrote, found by its markers:
#    btop     themes/nowhere.theme, and color_theme in btop.conf put back to
#             the line the script recorded in theme/state (only while it still
#             says "nowhere"); btop4win keeps both next to its binary
#    carapace styles.json (%APPDATA%\carapace on Windows), when theme/state
#             says the script created it
#    k9s      skins/nowhere.yaml, when its first line is '# nowhere-theme: '
#    nvim     plugin/nowhere-theme.lua (%LOCALAPPDATA%\nvim on Windows), when
#             it holds '-- nowhere-theme:'
#    nano     the '# >>> nowhere theme >>>' block in ~/.nanorc
#    ~/.config/nowhere/theme/, and theme.ps1 or theme.zsh there when its first
#             line is '# nowhere-theme: <name>' (one the owner wrote is kept)
#
#  -HomeDir and -BtopDir exist for the sandbox tests.
# =============================================================================
[CmdletBinding()]
param(
    [string]$HomeDir = $HOME,
    [string]$BtopDir
)
$ErrorActionPreference = 'Stop'

$cfg      = Join-Path $HomeDir '.config/nowhere'
$themeDir = Join-Path $cfg 'theme'
$xdg      = if ($env:XDG_CONFIG_HOME) { $env:XDG_CONFIG_HOME } else { Join-Path $HomeDir '.config' }
$marker   = '# nowhere-theme: '
$utf8     = [Text.UTF8Encoding]::new($false)

function Say([string]$What) { Write-Host "==> removed the old theme's $What" }
function Read-Lines([string]$Path) { @(([IO.File]::ReadAllText($Path) -replace "\r", '').TrimEnd("`n") -split "`n") }
function Write-Lines([string]$Path, [string[]]$Lines) {
    $text = ($Lines -join "`n").TrimEnd("`n")
    if ($text) { [IO.File]::WriteAllText($Path, $text + "`n", $utf8) } else { Remove-Item -LiteralPath $Path -Force }
}
function Test-FirstLineMarked([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    $first = Get-Content -LiteralPath $Path -TotalCount 1
    [bool]($first -and $first.StartsWith($marker))
}
function Get-State([string]$Key) {
    $f = Join-Path $themeDir 'state'
    if (-not (Test-Path -LiteralPath $f)) { return '' }
    $line = Get-Content -LiteralPath $f | Where-Object { $_.StartsWith("$Key=") } | Select-Object -First 1
    if ($line) { $line.Substring($Key.Length + 1) } else { '' }
}
function Remove-EmptyDir([string[]]$Dirs) {
    foreach ($d in $Dirs) {
        if ((Test-Path -LiteralPath $d) -and -not (Get-ChildItem -LiteralPath $d -Force)) { Remove-Item -LiteralPath $d -Force }
    }
}

# --- btop -----------------------------------------------------------------------
if (-not $BtopDir) {
    $BtopDir = Join-Path $xdg 'btop'
    if ($IsWindows) {
        $b = Get-Command btop4win, btop -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($b) {
            $item = Get-Item -LiteralPath $b.Source
            $BtopDir = Split-Path $(if ($item.LinkType) { $item.ResolveLinkTarget($true).FullName } else { $item.FullName }) -Parent
        }
    }
}
$btopTheme = Join-Path $BtopDir 'themes/nowhere.theme'
if (Test-Path -LiteralPath $btopTheme) {
    Remove-Item -LiteralPath $btopTheme -Force
    Remove-EmptyDir (Join-Path $BtopDir 'themes')
    Say "btop colors ($btopTheme)"
}
$was = Get-State btop
$conf = Join-Path $BtopDir 'btop.conf'
$ours = 'color_theme = "nowhere"'
if ($was -and (Test-Path -LiteralPath $conf) -and (Read-Lines $conf) -contains $ours) {
    $lines = if ($was -in 'created', 'none') { @(Read-Lines $conf | Where-Object { $_ -ne $ours }) }
             else { @(Read-Lines $conf | ForEach-Object { if ($_ -eq $ours) { $was } else { $_ } }) }
    Write-Lines $conf $lines
    Say "color_theme in $conf"
}

# --- carapace ---------------------------------------------------------------------
$styles = Join-Path $(if ($IsWindows) { $env:APPDATA } else { $xdg }) 'carapace/styles.json'
if ((Get-State carapace) -eq 'created' -and (Test-Path -LiteralPath $styles)) {
    Remove-Item -LiteralPath $styles -Force
    Remove-EmptyDir (Split-Path $styles -Parent)
    Say "carapace styles ($styles)"
}

# --- k9s --------------------------------------------------------------------------
$k9s = if ($env:K9S_CONFIG_DIR) { $env:K9S_CONFIG_DIR } elseif ($env:XDG_CONFIG_HOME) { Join-Path $env:XDG_CONFIG_HOME 'k9s' } elseif ($IsWindows) { Join-Path $env:LOCALAPPDATA 'k9s' } else { Join-Path $HomeDir '.config/k9s' }
$skin = Join-Path $k9s 'skins/nowhere.yaml'
if (Test-FirstLineMarked $skin) {
    Remove-Item -LiteralPath $skin -Force
    Remove-EmptyDir (Split-Path $skin -Parent), $k9s
    Say "k9s skin ($skin)"
}

# --- nvim -------------------------------------------------------------------------
$nvimFile = Join-Path $(if ($IsWindows) { Join-Path $env:LOCALAPPDATA 'nvim' } else { Join-Path $xdg 'nvim' }) 'plugin/nowhere-theme.lua'
if ((Test-Path -LiteralPath $nvimFile) -and [IO.File]::ReadAllText($nvimFile).Contains('-- nowhere-theme:')) {
    Remove-Item -LiteralPath $nvimFile -Force
    Say "nvim colors ($nvimFile)"
}

# --- nano -------------------------------------------------------------------------
$nanorc = Join-Path $HomeDir '.nanorc'
if ((Test-Path -LiteralPath $nanorc) -and (Read-Lines $nanorc) -contains '# >>> nowhere theme >>>') {
    $skip = $false
    $kept = @(foreach ($l in Read-Lines $nanorc) {
        if ($l -eq '# >>> nowhere theme >>>') { $skip = $true; continue }
        if ($l -eq '# <<< nowhere theme <<<') { $skip = $false; continue }
        if (-not $skip) { $l }
    })
    Write-Lines $nanorc $kept
    Say "block in $nanorc"
}

# --- The theme directory and file -------------------------------------------------
if (Test-Path -LiteralPath $themeDir) {
    Remove-Item -LiteralPath $themeDir -Recurse -Force
    Say "files ($themeDir)"
}
foreach ($f in (Join-Path $cfg 'theme.ps1'), (Join-Path $cfg 'theme.zsh')) {
    if (Test-FirstLineMarked $f) {
        Remove-Item -LiteralPath $f -Force
        Say "file ($f)"
    }
}
