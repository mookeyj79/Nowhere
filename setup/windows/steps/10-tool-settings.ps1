# Nowhere's settings (config/) for the tools the shell can't pass them to. Each
# tool keeps its own file, and one you wrote is never replaced:
#
#   nano    a marked block at the top of ~/.nanorc, rewritten on every run (nano
#           can't read options from another file)
#   nvim    init.lua in %LOCALAPPDATA%\nvim, a line that runs config/nvim.lua,
#           only when you have no init.lua or init.vim
#   btop    a refresh every 500 ms, only while btop.conf (next to btop4win) is
#           missing or on btop's default
#
# With nothing to change it prints nothing. docs/settings.md has the lines to add to
# a file of your own.
. (Join-Path $PSScriptRoot '../helpers/common.ps1')

# Forward slashes: nano and Lua read them on Windows too
$cfg = $Config -replace '\\', '/'
$old = (Join-Path $RepoRoot 'shared/config') -replace '\\', '/'      # where the settings used to be
$xdg = if ($env:XDG_CONFIG_HOME) { $env:XDG_CONFIG_HOME } else { Join-Path $HomeDir '.config' }

# --- nano --------------------------------------------------------------------------
$nanorc = Join-Path $HomeDir '.nanorc'
$begin = '# >>> nowhere config >>>'; $end = '# <<< nowhere config <<<'
$block = @($begin, "# Written by Nowhere's setup from config/nanorc; replaced on every run.")
$block += @((Read-Text "$cfg/nanorc").TrimEnd("`n") -split "`n")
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
foreach ($l in @((Read-Text $nanorc) -split "`n")) {
    if ($l -eq $begin) { $skip = $true; continue }
    if ($l -eq $end) { $skip = $false; continue }
    if (-not $skip) { $rest += $l }
}
$restText = ($rest -join "`n").TrimEnd("`n")
$want = ($block -join "`n") + "`n" + $(if ($restText) { "$restText`n" })
if ((Read-Text $nanorc) -ne $want) {
    Write-Text $nanorc $want
    Say "Wrote Nowhere's settings into $nanorc"
}

# --- nvim --------------------------------------------------------------------------
if (Get-Command nvim -CommandType Application -ErrorAction SilentlyContinue) {
    $folder = if ($IsWindows -and -not $env:NOWHERE_TEST_HOME) { Join-Path $env:LOCALAPPDATA 'nvim' } else { Join-Path $xdg 'nvim' }
    $line = "dofile('$cfg/nvim.lua')"
    $init = Join-Path $folder 'init.lua'
    $vim = Join-Path $folder 'init.vim'
    if (Test-Path -LiteralPath $vim) {
        if (-not (Read-Text $vim).Contains("$cfg/nvim.lua")) {
            Warn "$vim is yours, so it was left alone (docs/settings.md has the line to add)"
        }
    } elseif ((Read-Text $init) -and (Read-Text $init).Contains("$old/nvim.lua")) {
        Write-Text $init (Read-Text $init).Replace($old, $cfg)
        Say "Updated the path in $init"
    } elseif (-not (Test-Path -LiteralPath $init)) {
        Write-Text $init "-- Written by Nowhere's setup. Your own settings go below.`n$line`n"
        Say "Wrote $init"
    } elseif (-not (Read-Text $init).Contains($line)) {
        Warn "$init is yours, so it was left alone (docs/settings.md has the line to add)"
    }
}

# --- btop --------------------------------------------------------------------------
$btop = Get-Command btop4win, btop -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if ($btop) {
    $folder = if ($IsWindows -and -not $env:NOWHERE_TEST_HOME) { Split-Path $btop.Source } else { Join-Path $xdg 'btop' }
    $conf = Join-Path $folder 'btop.conf'
    $text = Read-Text $conf
    if ($null -eq $text) {
        Write-Text $conf "update_ms = 500`n"
        Say "Set btop's update interval to 500 ms ($conf)"
    } elseif ($text -match '(?m)^update_ms\s*=\s*2000\s*$') {
        Write-Text $conf ($text -replace '(?m)^update_ms\s*=.*$', 'update_ms = 500')
        Say "Set btop's update interval to 500 ms ($conf)"
    }
}
exit 0
