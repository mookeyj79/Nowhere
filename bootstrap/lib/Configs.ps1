# =============================================================================
#  Configs.ps1 -Role <role> -RepoRoot <clone>
#
#  Wires Nowhere's tool settings (shared/config/) into the tools that have no
#  variable the profile could set. Run by bootstrap.ps1; safe to re-run. The
#  same rules as configs.sh on Linux: each tool keeps its own file, Nowhere
#  adds a line or a marked block that points at the clone, and never replaces
#  a file someone else wrote.
#
#    git     an [include] of shared/config/gitconfig at the top of
#            ~/.gitconfig, so anything set further down in it wins
#    nano    a '# >>> nowhere config >>>' block at the top of ~/.nanorc,
#            replaced each run (the theme script's own block is separate)
#    nvim    init.lua (%LOCALAPPDATA%\nvim on Windows), a stub that runs
#            shared/config/nvim.lua, only when there is no init.lua or init.vim
#    btop    update_ms = 500 in btop.conf (next to the btop4win binary on
#            Windows), when it is missing or still has btop's default (2000)
#    code    on a devbox, the extensions in shared/config/vscode-extensions.txt
#            that are not installed yet (a failure warns and goes on), and the
#            settings in shared/config/vscode-settings.json that settings.json
#            does not have yet (a settings file with comments is left alone,
#            with a note naming the missing keys)
#
#  screen has no Windows build, so its stub is Linux only.
#  -HomeDir, -NvimDir and -BtopDir exist for the sandbox tests.
# =============================================================================
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string]$Role,
    [Parameter(Mandatory)] [string]$RepoRoot,
    [string]$HomeDir = $HOME,
    [string]$NvimDir,
    [string]$BtopDir
)
$ErrorActionPreference = 'Stop'
function Step($msg) { Write-Host "==> $msg" }
function Write-Lf([string]$Path, [string]$Text) {
    $null = [IO.Directory]::CreateDirectory((Split-Path $Path -Parent))
    [IO.File]::WriteAllText($Path, $Text, [Text.UTF8Encoding]::new($false))
}
function Read-Lf([string]$Path) { if (Test-Path -LiteralPath $Path) { [IO.File]::ReadAllText($Path) -replace "\r", '' } }

# Forward slashes: git, nano and Lua all read them on Windows too.
$cfg = (Join-Path $RepoRoot 'shared/config') -replace '\\', '/'
$xdg = if ($env:XDG_CONFIG_HOME) { $env:XDG_CONFIG_HOME } else { Join-Path $HomeDir '.config' }

# --- git ---------------------------------------------------------------------------
$gitconfig = Join-Path $HomeDir '.gitconfig'
$current = Read-Lf $gitconfig
if (-not ($current -and $current.Contains("path = $cfg/gitconfig"))) {
    Write-Lf $gitconfig ("[include]`n`tpath = $cfg/gitconfig`n" + $current)
    Step "included Nowhere's git settings in $gitconfig"
}

# --- nano --------------------------------------------------------------------------
$nanorc = Join-Path $HomeDir '.nanorc'
$begin = '# >>> nowhere config >>>'; $end = '# <<< nowhere config <<<'
$block = @($begin, "# Written by Nowhere's bootstrap from shared/config/nanorc; replaced on every run.")
$block += @((Read-Lf (Join-Path $RepoRoot 'shared/config/nanorc')).TrimEnd("`n") -split "`n")
# Syntax files: a Linux pwsh finds them in /usr/share/nano; the Windows build
# keeps them next to nano.exe, under share/nano or syntax.
$dirs = @('/usr/share/nano', '/usr/share/nano/extra', '/usr/local/share/nano')
$nano = Get-Command nano -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if ($nano) {
    $base = Split-Path $nano.Source
    $dirs += (Join-Path $base 'share/nano'), (Join-Path $base '../share/nano'), (Join-Path $base 'syntax')
}
foreach ($d in $dirs) {
    if ((Test-Path -LiteralPath $d) -and (Get-ChildItem -LiteralPath $d -Filter '*.nanorc' -File -ErrorAction SilentlyContinue)) {
        $p = ([IO.Path]::GetFullPath($d)) -replace '\\', '/'
        $block += "include `"$p/*.nanorc`""
    }
}
$block += $end
$rest = @()
$skip = $false
foreach ($l in @((Read-Lf $nanorc) -split "`n")) {
    if ($l -eq $begin) { $skip = $true; continue }
    if ($l -eq $end) { $skip = $false; continue }
    if (-not $skip) { $rest += $l }
}
$restText = ($rest -join "`n").TrimEnd("`n")
$want = ($block -join "`n") + "`n" + $(if ($restText) { "$restText`n" })
if ((Read-Lf $nanorc) -ne $want) {
    Write-Lf $nanorc $want
    Step "wrote Nowhere's settings into $nanorc"
}

# --- nvim stub ---------------------------------------------------------------------
if (Get-Command nvim -CommandType Application -ErrorAction SilentlyContinue) {
    if (-not $NvimDir) { $NvimDir = if ($IsWindows) { Join-Path $env:LOCALAPPDATA 'nvim' } else { Join-Path $xdg 'nvim' } }
    $line = "dofile('$cfg/nvim.lua')"
    $init = Join-Path $NvimDir 'init.lua'
    $vim = Join-Path $NvimDir 'init.vim'
    if (Test-Path -LiteralPath $vim) {
        if (-not (Read-Lf $vim).Contains("$cfg/nvim.lua")) {
            Write-Warning "$vim is yours, so it was left alone; add this line to use Nowhere's settings: lua $line"
        }
    } elseif (-not (Test-Path -LiteralPath $init)) {
        Write-Lf $init "-- Nowhere stub (written by bootstrap.ps1). Your own settings go below.`n$line`n"
        Step "wrote $init"
    } elseif (-not (Read-Lf $init).Contains($line)) {
        Write-Warning "$init is yours, so it was left alone; add this line to use Nowhere's settings: $line"
    }
}

# --- btop --------------------------------------------------------------------------
$btop = Get-Command btop4win, btop -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if ($btop) {
    if (-not $BtopDir) { $BtopDir = if ($IsWindows) { Split-Path $btop.Source } else { Join-Path $xdg 'btop' } }
    $conf = Join-Path $BtopDir 'btop.conf'
    $text = Read-Lf $conf
    if ($null -eq $text) {
        Write-Lf $conf "update_ms = 500`n"
        Step "set btop's update interval to 500 ms ($conf)"
    } elseif ($text -match '(?m)^update_ms\s*=\s*2000\s*$') {
        Write-Lf $conf ($text -replace '(?m)^update_ms\s*=.*$', 'update_ms = 500')
        Step "set btop's update interval to 500 ms ($conf)"
    }
}

# --- VS Code extensions (devbox) -----------------------------------------------------
if ($Role -eq 'devbox' -and (Get-Command code -ErrorAction SilentlyContinue)) {
    $have = @(& code --list-extensions 2>$null | ForEach-Object { $_.ToLowerInvariant() })
    foreach ($ext in Get-Content (Join-Path $RepoRoot 'shared/config/vscode-extensions.txt')) {
        $ext, $only = @(($ext -replace '#.*$', '').Trim() -split '\s+')
        if (-not $ext -or $have -contains $ext.ToLowerInvariant()) { continue }
        if ($only -and $only -ne $(if ($IsWindows) { 'windows' } else { 'linux' })) { continue }
        Step "installing the VS Code extension $ext"
        & code --install-extension $ext *> $null
        if ($LASTEXITCODE -ne 0) { Write-Warning "could not install the VS Code extension $ext" }
    }

    # Settings: each key added only while settings.json does not have it.
    $settings = Join-Path $(if ($IsWindows) { Join-Path $env:APPDATA 'Code/User' } else { Join-Path $xdg 'Code/User' }) 'settings.json'
    $want = [ordered]@{}
    foreach ($p in (Read-Lf (Join-Path $RepoRoot 'shared/config/vscode-settings.json') | ConvertFrom-Json).PSObject.Properties) {
        if (-not $p.Name.StartsWith('$')) { $want[$p.Name] = $p.Value }
    }
    $text = Read-Lf $settings
    if (-not $text -or -not $text.Trim()) {
        Write-Lf $settings (($want | ConvertTo-Json) + "`n")
        Step "wrote Nowhere's VS Code settings ($settings)"
    } else {
        $json = $null
        if ($text -notmatch '(?m)^\s*//|/\*') { try { $json = $text | ConvertFrom-Json -AsHashtable } catch { } }
        if ($json -is [System.Collections.IDictionary]) {
            $missing = @($want.Keys | Where-Object { -not $json.Contains($_) })
            if ($missing) {
                foreach ($k in $missing) { $json[$k] = $want[$k] }
                Write-Lf $settings (($json | ConvertTo-Json -Depth 64) + "`n")
                Step "added $($missing -join ', ') to VS Code's settings"
            }
        } else {
            $missing = @($want.Keys | Where-Object { -not $text.Contains("`"$_`"") })
            if ($missing) { Write-Warning "$settings has comments or is not plain JSON, so it was left alone; add from shared/config/vscode-settings.json by hand: $($missing -join ', ')" }
        }
    }
}
