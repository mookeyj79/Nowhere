# =============================================================================
#  theme.ps1  --  Nowhere's theme script for PowerShell. Counterpart of theme.sh.
#
#  theme                     pick a theme: fzf with a preview of its colors, or a
#                            numbered menu when fzf is missing
#  theme <name>              apply a theme to the tools Nowhere installs
#  theme --list              list the themes, the applied one marked *
#  theme default             remove everything this script wrote
#    --editors / --no-editors  theme nvim and nano too, or stop; remembered
#    --force                   replace a theme file this script did not write,
#                              after backing it up (theme.ps1.bak)
#
#  Themes and their pinned sources: shared/themes.json. Each source is a
#  codeload tarball, checked against its sha256 in a temporary directory that
#  is always deleted. A tool takes the theme's own port, else Nowhere's
#  fallback (theme/fallback/) filled from the theme's terminal colors. The new
#  theme is built in a staging directory and swapped in only when every
#  download verified, so a failed or offline run changes nothing.
#
#  Writes ~/.config/nowhere/theme/ and the theme file ~/.config/nowhere/theme.ps1
#  (dot-sourced by profile.ps1). git reads theme/gitconfig through the include
#  in shared/config/gitconfig. server-motd's login hook (conf.d/60-motd.ps1)
#  passes theme/server-motd.toml (a [colors] table) with --colors when it
#  exists. Outside ~/.config/nowhere it touches only btop
#  (themes/nowhere.theme and the color_theme key of btop.conf: btop4win keeps
#  both next to its binary, btop on Linux in ~/.config/btop), carapace
#  (styles.json, only while it has none of its own), k9s (skins/nowhere.yaml,
#  picked by K9S_SKIN, never config.yaml), and with --editors
#  nvim (plugin/nowhere-theme.lua, under %LOCALAPPDATA%\nvim on Windows) and nano
#  (a marked block in ~/.nanorc); 'default' undoes each. Bootstrap and update
#  never run it.
#
#  Internal: --preview <name> draws fzf's preview pane; NOWHERE_THEME_PREVIEW_DIR
#  (set by the picker) keeps its downloads for the apply that follows.
#  Tests only: NOWHERE_THEME_MANIFEST and NOWHERE_THEME_BASE_URL point it at
#  fixture ports instead of shared/themes.json and codeload.github.com.
# =============================================================================
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3

$Self     = $PSCommandPath
$Repo     = Split-Path (Split-Path $Self -Parent) -Parent
$Fallback = Join-Path $Repo 'theme/fallback'
. (Join-Path $Repo 'bootstrap/lib/Fetch.ps1')
$Manifest = if ($env:NOWHERE_THEME_MANIFEST) { $env:NOWHERE_THEME_MANIFEST } else { Join-Path $Repo 'shared/themes.json' }
$BaseUrl  = if ($env:NOWHERE_THEME_BASE_URL) { $env:NOWHERE_THEME_BASE_URL } else { 'https://codeload.github.com' }
$Cfg       = Join-Path $HOME '.config/nowhere'
$ThemeDir  = Join-Path $Cfg 'theme'
$ThemeFile = Join-Path $Cfg 'theme.ps1'
$Xdg       = if ($env:XDG_CONFIG_HOME) { $env:XDG_CONFIG_HOME } else { Join-Path $HOME '.config' }
$Marker    = '# nowhere-theme:'
$Esc       = [string][char]27
$LF        = [string][char]10
$Utf8      = [Text.UTF8Encoding]::new($false)

function Stop-Theme([string]$Message) { throw [InvalidOperationException]::new("theme: $Message") }
function Test-Tool([string]$Name) { [bool](Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue) }
function Write-Text([string]$Path, [string]$Text) {
    $null = [IO.Directory]::CreateDirectory((Split-Path $Path -Parent))
    [IO.File]::WriteAllText($Path, $Text, $Utf8)
}
function Read-Text([string]$Path) { [IO.File]::ReadAllText($Path) -replace "\r", '' }
function Join-Lines([string[]]$Lines) { if ($Lines) { ($Lines -join $LF) + $LF } else { '' } }

# --- Manifest and state -----------------------------------------------------------
$Data = Get-Content -LiteralPath $Manifest -Raw | ConvertFrom-Json
function Get-ThemeNames { @($Data.themes | ForEach-Object name) }
function Get-Theme([string]$Name) { $Data.themes | Where-Object name -eq $Name | Select-Object -First 1 }
function Get-Port($Theme, [string]$Tool) {
    $p = $Theme.ports.PSObject.Properties[$Tool]
    if ($p) { $p.Value } else { $null }
}
# The applied theme: the name in the theme file's marker, if this script wrote it.
function Get-CurrentTheme {
    if (-not (Test-Path -LiteralPath $ThemeFile)) { return '' }
    $first = Get-Content -LiteralPath $ThemeFile -TotalCount 1
    if ($first -and $first.StartsWith("$Marker ")) { $first.Substring($Marker.Length + 1) } else { '' }
}
function Test-Ours { [bool]((Test-Path -LiteralPath $ThemeFile) -and (Get-CurrentTheme)) }
function Get-State([string]$Key) {
    $f = Join-Path $ThemeDir 'state'
    if (-not (Test-Path -LiteralPath $f)) { return '' }
    $line = Get-Content -LiteralPath $f | Where-Object { $_.StartsWith("$Key=") } | Select-Object -First 1
    if ($line) { $line.Substring($Key.Length + 1) } else { '' }
}

# --- Downloads ----------------------------------------------------------------------
$Tmp = Join-Path ([IO.Path]::GetTempPath()) ('nowhere-theme-' + [guid]::NewGuid().ToString('N'))
$null = [IO.Directory]::CreateDirectory($Tmp)
$script:Stage = $null
$script:SrcRoot = Join-Path $Tmp 'src'

# Get-Source <source id>: the source's tarball, checked and unpacked; its directory.
function Get-Source([string]$Id) {
    $out = Join-Path $script:SrcRoot $Id
    if (Test-Path -LiteralPath $out) { return $out }
    $src = $Data.sources.PSObject.Properties[$Id]
    if (-not $src) { Stop-Theme "the manifest has no source $Id" }
    $src = $src.Value
    $dl = Join-Path $Tmp "dl/$Id.tar.gz"
    $null = [IO.Directory]::CreateDirectory((Split-Path $dl -Parent))
    $url = "$BaseUrl/$($src.repo)/tar.gz/$($src.commit)"
    try { Get-NowhereVerifiedFile -Url $url -Sha256 $src.sha256 -Destination $dl }
    catch { Stop-Theme "$($_.Exception.Message); nothing changed" }
    # Unpacked aside and renamed into place whole: fzf kills a preview when the
    # selection moves, and a half-unpacked source must never look downloaded.
    $part = Join-Path $script:SrcRoot ('.part.' + [guid]::NewGuid().ToString('N'))
    $null = [IO.Directory]::CreateDirectory($part)
    & tar -xzf $dl -C $part --strip-components=1 2>$null
    if ($LASTEXITCODE) { Remove-Item -LiteralPath $part -Recurse -Force -ErrorAction SilentlyContinue; Stop-Theme "cannot unpack $($src.repo); nothing changed" }
    # Another preview may have put it in place first: then its copy stays.
    try { [IO.Directory]::Move($part, $out) } catch { Remove-Item -LiteralPath $part -Recurse -Force -ErrorAction SilentlyContinue }
    $out
}
# Get-PortPath <theme> <tool>: the path of the theme's port for a tool, or $null.
function Get-PortPath($Theme, [string]$Tool) {
    $spec = Get-Port $Theme $Tool
    if (-not $spec) { return $null }
    if ("/$($spec.path)/" -match '[\\/]\.\.[\\/]') { Stop-Theme "port path leaves its source: $($spec.path)" }
    $path = Join-Path (Get-Source $spec.source) $spec.path
    if (-not (Test-Path -LiteralPath $path)) { Stop-Theme "port $($spec.path) is missing from its source; nothing changed" }
    $path
}

# --- Terminal colors ----------------------------------------------------------------
# Read-Colors <theme>: @{ bg; fg; c = 16 colors } as #rrggbb, from the theme's terminal port.
function Read-Colors($Theme) {
    $file = Join-Path (Get-Source $Theme.terminal.source) $Theme.terminal.path
    if (-not (Test-Path -LiteralPath $file)) { Stop-Theme "terminal colors $($Theme.terminal.path) are missing from their source" }
    $lines = @((Read-Text $file) -split $LF)
    switch ($Theme.terminal.format) {
        'windows-terminal' {
            try { $s = ($lines | Where-Object { $_ -notmatch '^\s*#' }) -join $LF | ConvertFrom-Json }
            catch { Stop-Theme 'cannot read terminal colors' }
            if ($s.PSObject.Properties['schemes']) { $s = $s.schemes[0] }
            $keys = 'background', 'foreground', 'black', 'red', 'green', 'yellow', 'blue', 'purple', 'cyan', 'white',
                    'brightBlack', 'brightRed', 'brightGreen', 'brightYellow', 'brightBlue', 'brightPurple', 'brightCyan', 'brightWhite'
            $vals = foreach ($k in $keys) { $p = $s.PSObject.Properties[$k]; if ($p) { [string]$p.Value } else { '' } }
        }
        'mintty' {
            $keys = 'BackgroundColour', 'ForegroundColour', 'Black', 'Red', 'Green', 'Yellow', 'Blue', 'Magenta', 'Cyan', 'White',
                    'BoldBlack', 'BoldRed', 'BoldGreen', 'BoldYellow', 'BoldBlue', 'BoldMagenta', 'BoldCyan', 'BoldWhite'
            $vals = foreach ($k in $keys) {
                $m = @($lines | Where-Object { $_ -match "^$k=(\d+),(\d+),(\d+)$" })
                if ($m.Count -and $m[0] -match "^$k=(\d+),(\d+),(\d+)$") { '#{0:x2}{1:x2}{2:x2}' -f [int]$Matches[1], [int]$Matches[2], [int]$Matches[3] } else { '' }
            }
        }
        default { Stop-Theme "unknown terminal color format $($Theme.terminal.format)" }
    }
    $vals = @($vals | ForEach-Object { $_.ToLowerInvariant() })
    foreach ($v in $vals) { if ($v -notmatch '^#[0-9a-f]{6}$') { Stop-Theme "terminal colors: not a #rrggbb color: [$v]" } }
    @{ bg = $vals[0]; fg = $vals[1]; c = @($vals[2..17]) }
}
function Get-Rgb([string]$Hex) { @([Convert]::ToInt32($Hex.Substring(1, 2), 16), [Convert]::ToInt32($Hex.Substring(3, 2), 16), [Convert]::ToInt32($Hex.Substring(5, 2), 16)) }
# The background's lightness picks nvim's 'background'.
function Test-Dark($Colors) { $r, $g, $b = Get-Rgb $Colors.bg; ($r * 299 + $g * 587 + $b * 114) -lt 128000 }

# Format-Template <template> <colors>: {{bg}}, {{fg}}, {{cN}} (and .hex .rgb .sgr .nano .on) filled.
function Format-Template([string]$Template, $Colors) {
    $text = Read-Text (Join-Path $Fallback $Template)
    [regex]::Replace($text, '\{\{(bg|fg|c[0-9]+)(?:\.(hex|rgb|sgr|nano|on))?\}\}', {
        param($m)
        $key = $m.Groups[1].Value
        $hex = switch ($key) { 'bg' { $Colors.bg } 'fg' { $Colors.fg } default { $i = [int]$key.Substring(1); if ($i -lt 16) { $Colors.c[$i] } } }
        if (-not $hex) { Stop-Theme "template $($Template): no color for $($m.Value)" }
        $r, $g, $b = Get-Rgb $hex
        switch ($m.Groups[2].Value) {
            'rgb'   { "$r,$g,$b" }
            'sgr'   { "$r;$g;$b" }
            'nano'  { '#{0:x}{1:x}{2:x}' -f [int][Math]::Floor(($r + 8) / 17), [int][Math]::Floor(($g + 8) / 17), [int][Math]::Floor(($b + 8) / 17) }
            # black or white, whichever has the higher WCAG contrast with the color
            'on'    {
                $lin = foreach ($v in @($r, $g, $b)) { $v = $v / 255; if ($v -le 0.03928) { $v / 12.92 } else { [Math]::Pow(($v + 0.055) / 1.055, 2.4) } }
                $l = 0.2126 * $lin[0] + 0.7152 * $lin[1] + 0.0722 * $lin[2]
                if (($l + 0.05) / 0.05 -ge 1.05 / ($l + 0.05)) { '#000000' } else { '#ffffff' }
            }
            default { $hex }
        }
    })
}
function Get-Pairs([string]$Text) {
    foreach ($l in $Text -split $LF) { if ($l -match '^([^=]+)=(.*)$') { , @($Matches[1], $Matches[2]) } }
}

# --- Theme file lines ---------------------------------------------------------------
# A value goes in single quotes. With -Escapes (template values only, never a
# path: C:\...\theme\eza holds \e too), the two characters \e become the escape
# character when the theme file runs.
function Format-Value([string]$Value, [switch]$Escapes) {
    if ($Value.Contains("'")) { Stop-Theme "a value holds a quote: $Value" }
    if ($Escapes -and $Value.Contains('\e')) { "('$Value' -replace '\\e', [char]27)" } else { "'$Value'" }
}
function Format-Env([string]$Name, [string]$Value, [switch]$Escapes) { '$env:' + $Name + ' = ' + (Format-Value $Value -Escapes:$Escapes) }

# --- Tools ------------------------------------------------------------------------------
# One unit per tool. $Tools is their order: the theme is built, placed and undone
# in it, and the ported and fallback lists name them in it. A tool is a hashtable
# of scriptblocks, the counterparts of theme.sh's tool_<t>_* functions:
#   Port      param($b, $f): stage from the theme's port $f, validating it, or
#             Stop-Theme. A tool without one always takes the fallback.
#   Fallback  param($b): stage Nowhere's template (theme/fallback/), filled.
#   Stage     optional, param($b): staging common to both, after either.
#   Place     optional, param($Name): after the swap, what goes outside ~/.config/nowhere.
#   Undo      optional: take that away again ('theme default').
#   Editors   $true: staged and placed only with --editors, undone without.
# $b is the build: Name, Theme, Colors, Editors, Dir (the staging directory) and
# Lines (the theme file's lines).
$Tools = [ordered]@{}

# Starship: a palette added to a copy of shared/starship.toml; the layout stays.
# Segment text (fg:black on bg:<fill>) becomes fg:on_<fill>, black or white per fill.
$Tools['starship'] = @{
    Fallback = { param($b)
        $layout = (Read-Text (Join-Path $Repo 'shared/starship.toml')) -creplace 'fg:black bg:([a-z]+)', 'fg:on_$1 bg:$1' -creplace 'bg:([a-z]+) fg:black', 'bg:$1 fg:on_$1'
        Write-Text (Join-Path $b.Dir 'starship.toml') ("palette = 'nowhere'" + $LF + $layout + (Format-Template 'starship.toml' $b.Colors))
    }
    Stage = { param($b) $b.Lines.Add((Format-Env STARSHIP_CONFIG (Join-Path $ThemeDir 'starship.toml'))) }
}

# fzf: the --color options of the port's shell file.
$Tools['fzf'] = @{
    Port = { param($b, $f)
        $opts = @([regex]::Matches((Read-Text $f), '--color=[^\s"''\\]+') | ForEach-Object Value) -join ' '
        if (-not $opts) { Stop-Theme 'the fzf port has no --color options' }
        $b.Lines.Add((Format-Env FZF_DEFAULT_OPTS $opts))
    }
    Fallback = { param($b) $b.Lines.Add((Format-Env FZF_DEFAULT_OPTS (Format-Template 'fzf.txt' $b.Colors).Trim())) }
}

# bat: a .tmTheme named after the theme, in a cache of its own.
$Tools['bat'] = @{
    Port     = { param($b, $f) Write-Text (Join-Path $b.Dir "bat/themes/$($b.Name).tmTheme") (Read-Text $f) }
    Fallback = { param($b) Write-Text (Join-Path $b.Dir "bat/themes/$($b.Name).tmTheme") (Format-Template 'bat.tmTheme' $b.Colors) }
    Stage    = { param($b)
        if (-not (Test-Tool bat)) { return }
        & bat cache --build --source (Join-Path $b.Dir 'bat') --target (Join-Path $b.Dir 'bat/cache') *> $null
        if (-not $LASTEXITCODE) {
            $b.Lines.Add((Format-Env BAT_THEME $b.Name))
            $b.Lines.Add((Format-Env BAT_CACHE_PATH (Join-Path $ThemeDir 'bat/cache')))
        } else {
            'theme: bat could not build its theme cache, so bat keeps its own colors'
        }
    }
}

# eza: theme.yml in a config directory of its own.
$Tools['eza'] = @{
    Port     = { param($b, $f) Write-Text (Join-Path $b.Dir 'eza/theme.yml') (Read-Text $f) }
    Fallback = { param($b) Write-Text (Join-Path $b.Dir 'eza/theme.yml') (Format-Template 'eza.yml' $b.Colors) }
    Stage    = { param($b) $b.Lines.Add((Format-Env EZA_CONFIG_DIR (Join-Path $ThemeDir 'eza'))) }
}

# ripgrep: the --colors lines of the port's ripgreprc.
$Tools['ripgrep'] = @{
    Port = { param($b, $f)
        $rc = @((Read-Text $f) -split $LF | Where-Object { $_ -match '^--colors=' })
        if (-not $rc) { Stop-Theme 'the ripgrep port has no --colors lines' }
        Write-Text (Join-Path $b.Dir 'ripgreprc') (Join-Lines $rc)
    }
    Fallback = { param($b) Write-Text (Join-Path $b.Dir 'ripgreprc') (Format-Template 'ripgreprc' $b.Colors) }
    # ripgrep reads one config file, so the theme's repeats Nowhere's settings first.
    Stage = { param($b)
        Write-Text (Join-Path $b.Dir 'ripgreprc') ((Read-Text (Join-Path $Repo 'shared/config/ripgreprc')) + (Read-Text (Join-Path $b.Dir 'ripgreprc')))
        $b.Lines.Add((Format-Env RIPGREP_CONFIG_PATH (Join-Path $ThemeDir 'ripgreprc')))
    }
}

# less: the port's --use-color options added to LESS, else LESS_TERMCAP_*.
$Tools['less'] = @{
    Port = { param($b, $f)
        $m = [regex]::Match((Read-Text $f), '--use-color( -D[^\s''"]+)*')
        if (-not $m.Success) { Stop-Theme 'the less port has no --use-color options' }
        $b.Lines.Add('$env:LESS = (@($env:LESS, ' + (Format-Value $m.Value) + ') | Where-Object { $_ }) -join '' ''')
    }
    Fallback = { param($b) foreach ($p in Get-Pairs (Format-Template 'less.env' $b.Colors)) { $b.Lines.Add((Format-Env $p[0] $p[1] -Escapes)) } }
}

# hexyl: the port's export HEXYL_COLOR_* lines, and nothing else from it.
$Tools['hexyl'] = @{
    Port = { param($b, $f)
        $pairs = @([regex]::Matches((Read-Text $f), "(?m)^export (HEXYL_COLOR_[A-Z_]*)='(#[0-9a-fA-F]{6})'$") | ForEach-Object { , @($_.Groups[1].Value, $_.Groups[2].Value) })
        if (-not $pairs) { Stop-Theme 'the hexyl port has no HEXYL_COLOR_ lines' }
        foreach ($p in $pairs) { $b.Lines.Add((Format-Env $p[0] $p[1])) }
    }
    Fallback = { param($b) foreach ($p in Get-Pairs (Format-Template 'hexyl.env' $b.Colors)) { $b.Lines.Add((Format-Env $p[0] $p[1])) } }
}

# git: [color] sections in theme/gitconfig, read through the [include] in
# shared/config/gitconfig, so the owner's own [color] settings still win.
$Tools['git'] = @{
    Port = { param($b, $f)
        $text = Read-Text $f
        if ($text -notmatch '(?m)^\[color') { Stop-Theme 'the git port has no [color] sections' }
        Write-Text (Join-Path $b.Dir 'gitconfig') $text
    }
    Fallback = { param($b) Write-Text (Join-Path $b.Dir 'gitconfig') (Format-Template 'gitconfig' $b.Colors) }
}

# gh: the Markdown style of gh's pager, through GLAMOUR_STYLE.
$Tools['gh'] = @{
    Port = { param($b, $f)
        $text = Read-Text $f
        try { $null = $text | ConvertFrom-Json -AsHashtable } catch { Stop-Theme 'the gh port is not a JSON style' }
        Write-Text (Join-Path $b.Dir 'gh-markdown.json') $text
    }
    Fallback = { param($b) Write-Text (Join-Path $b.Dir 'gh-markdown.json') (Format-Template 'gh-markdown.json' $b.Colors) }
    Stage    = { param($b) $b.Lines.Add((Format-Env GLAMOUR_STYLE (Join-Path $ThemeDir 'gh-markdown.json'))) }
}

# Docker: BuildKit's progress colors, the port's BUILDKIT_COLORS line.
$Tools['docker'] = @{
    Port = { param($b, $f)
        $m = [regex]::Match((Read-Text $f), "(?m)^export BUILDKIT_COLORS='([^']*)'$")
        if (-not $m.Success) { Stop-Theme 'the docker port has no BUILDKIT_COLORS line' }
        $b.Lines.Add((Format-Env BUILDKIT_COLORS $m.Groups[1].Value))
    }
    Fallback = { param($b) foreach ($p in Get-Pairs (Format-Template 'docker.env' $b.Colors)) { $b.Lines.Add((Format-Env $p[0] $p[1])) } }
}

# carapace: styles.json in its config directory, only while carapace has none
# of its own; the state remembers that the script created it.
$CarapaceFile = Join-Path $(if ($IsWindows) { $env:APPDATA } else { $Xdg }) 'carapace/styles.json'
$Tools['carapace'] = @{
    Port = { param($b, $f)
        $text = Read-Text $f
        try { $null = $text | ConvertFrom-Json -AsHashtable } catch { Stop-Theme 'the carapace port is not a JSON style file' }
        Write-Text (Join-Path $b.Dir 'carapace.json') $text
    }
    Fallback = { param($b) Write-Text (Join-Path $b.Dir 'carapace.json') (Format-Template 'carapace.json' $b.Colors) }
    Place = { param($Name)
        if (-not (Test-Tool carapace)) { return }
        if ((Test-Path -LiteralPath $CarapaceFile) -and (Get-State carapace) -ne 'created') {
            "theme: left $CarapaceFile alone: the theme script did not write it"
            return
        }
        Write-Text $CarapaceFile (Read-Text (Join-Path $ThemeDir 'carapace.json'))
        if (-not (Get-State carapace)) { [IO.File]::AppendAllText((Join-Path $ThemeDir 'state'), 'carapace=created' + $LF, $Utf8) }
    }
    Undo = {
        if ((Get-State carapace) -ne 'created') { return }
        if (Test-Path -LiteralPath $CarapaceFile) { Remove-Item -LiteralPath $CarapaceFile -Force }
        $dir = Split-Path $CarapaceFile -Parent
        if ((Test-Path -LiteralPath $dir) -and -not (Get-ChildItem -LiteralPath $dir -Force)) { Remove-Item -LiteralPath $dir -Force }
    }
}

# k9s: a skin, skins/nowhere.yaml in its config directory, picked by K9S_SKIN
# (never config.yaml) and marked on its first line. One the script did not
# write is left alone. The directory: K9S_CONFIG_DIR, else XDG_CONFIG_HOME,
# else %LOCALAPPDATA% on Windows.
$K9sDir  = if ($env:K9S_CONFIG_DIR) { $env:K9S_CONFIG_DIR } elseif ($env:XDG_CONFIG_HOME) { Join-Path $env:XDG_CONFIG_HOME 'k9s' } elseif ($IsWindows) { Join-Path $env:LOCALAPPDATA 'k9s' } else { Join-Path $HOME '.config/k9s' }
$K9sSkin = Join-Path $K9sDir 'skins/nowhere.yaml'
function Test-K9sOurs {
    if (-not (Test-Path -LiteralPath $K9sSkin)) { return $false }
    $first = Get-Content -LiteralPath $K9sSkin -TotalCount 1
    [bool]($first -and $first.StartsWith("$Marker "))
}
$Tools['k9s'] = @{
    Port = { param($b, $f)
        $text = Read-Text $f
        if ($text -notmatch '(?m)^k9s:') { Stop-Theme 'the k9s port is not a k9s skin' }
        Write-Text (Join-Path $b.Dir 'k9s.yaml') $text
    }
    Fallback = { param($b) Write-Text (Join-Path $b.Dir 'k9s.yaml') (Format-Template 'k9s.yaml' $b.Colors) }
    Stage    = { param($b) $b.Lines.Add((Format-Env K9S_SKIN nowhere)) }
    Place = { param($Name)
        if (-not (Test-Tool k9s)) { return }
        if ((Test-Path -LiteralPath $K9sSkin) -and -not (Test-K9sOurs)) {
            "theme: left $K9sSkin alone: the theme script did not write it"
            return
        }
        Write-Text $K9sSkin ("$Marker $Name" + $LF + (Read-Text (Join-Path $ThemeDir 'k9s.yaml')))
    }
    Undo = {
        if (-not (Test-K9sOurs)) { return }
        Remove-Item -LiteralPath $K9sSkin -Force
        foreach ($dir in (Split-Path $K9sSkin -Parent), $K9sDir) {
            if ((Test-Path -LiteralPath $dir) -and -not (Get-ChildItem -LiteralPath $dir -Force)) { Remove-Item -LiteralPath $dir -Force }
        }
    }
}

# server-motd: a [colors] table in theme/server-motd.toml, which the login
# hooks pass with --colors. Written on every role; config.toml is never touched.
$Tools['server-motd'] = @{
    Port = { param($b, $f)
        $text = Read-Text $f
        if ($text -notmatch '(?m)^\[colors\][ \t]*$') { Stop-Theme 'the server-motd port has no [colors] table' }
        Write-Text (Join-Path $b.Dir 'server-motd.toml') $text
    }
    Fallback = { param($b) Write-Text (Join-Path $b.Dir 'server-motd.toml') (Format-Template 'server-motd.toml' $b.Colors) }
}

# PSReadLine: always the fallback.
$Tools['psreadline'] = @{
    Fallback = { param($b)
        $b.Lines.Add('Set-PSReadLineOption -Colors @{')
        foreach ($p in Get-Pairs (Format-Template 'psreadline.txt' $b.Colors)) { $b.Lines.Add("    $($p[0]) = $(Format-Value $p[1] -Escapes)") }
        $b.Lines.Add('}')
    }
}

# btop: its theme as themes/nowhere.theme and color_theme in btop.conf. The
# first time, the old line (or that there was none, or no file) goes in the state.
# btop4win keeps btop.conf and themes/ next to its binary; btop on Linux in ~/.config/btop.
function Get-BtopDir {
    $b = Get-Command btop4win, btop -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $b) { return $null }
    if (-not $IsWindows) { return Join-Path $Xdg 'btop' }
    $item = Get-Item -LiteralPath $b.Source
    $target = if ($item.LinkType) { $item.ResolveLinkTarget($true).FullName } else { $item.FullName }
    Split-Path $target -Parent
}
function Read-Lines([string]$Path) { @((Read-Text $Path).TrimEnd($LF) -split $LF) }
$Tools['btop'] = @{
    Port     = { param($b, $f) Write-Text (Join-Path $b.Dir 'btop.theme') (Read-Text $f) }
    Fallback = { param($b) Write-Text (Join-Path $b.Dir 'btop.theme') (Format-Template 'btop.theme' $b.Colors) }
    Place = { param($Name)
        $dir = Get-BtopDir
        if (-not $dir) { return }
        $conf = Join-Path $dir 'btop.conf'
        Write-Text (Join-Path $dir 'themes/nowhere.theme') (Read-Text (Join-Path $ThemeDir 'btop.theme'))
        $exists = Test-Path -LiteralPath $conf
        $lines = if ($exists) { Read-Lines $conf } else { @() }
        $old = @($lines | Where-Object { $_ -match '^color_theme\s*=' }) | Select-Object -First 1
        if (-not (Get-State btop)) {
            $was = if (-not $exists) { 'created' } elseif ($old) { $old } else { 'none' }
            [IO.File]::AppendAllText((Join-Path $ThemeDir 'state'), "btop=$was" + $LF, $Utf8)
        }
        $new = 'color_theme = "nowhere"'
        if ($old) { $lines = @($lines | ForEach-Object { if ($_ -match '^color_theme\s*=') { $new } else { $_ } }) }
        else { $lines = @($lines) + $new }
        Write-Text $conf (Join-Lines $lines)
    }
    Undo = {
        $was = Get-State btop
        $dir = Get-BtopDir
        if (-not $dir) { $dir = Join-Path $Xdg 'btop' }
        $theme = Join-Path $dir 'themes/nowhere.theme'
        if (Test-Path -LiteralPath $theme) { Remove-Item -LiteralPath $theme -Force }
        $themes = Join-Path $dir 'themes'
        if ((Test-Path -LiteralPath $themes) -and -not (Get-ChildItem -LiteralPath $themes -Force)) { Remove-Item -LiteralPath $themes -Force }
        $conf = Join-Path $dir 'btop.conf'
        if (-not $was -or -not (Test-Path -LiteralPath $conf)) { return }
        $lines = Read-Lines $conf
        switch ($was) {
            'created' { Remove-Item -LiteralPath $conf -Force ; return }
            'none'    { $lines = @($lines | Where-Object { $_ -ne 'color_theme = "nowhere"' }) }
            default   { $lines = @($lines | ForEach-Object { if ($_ -match '^color_theme\s*=') { $was } else { $_ } }) }
        }
        Write-Text $conf (Join-Lines $lines)
    }
}

# nvim (--editors): the port's colors/, lua/ and autoload/ (or the fallback's
# colors/nowhere.lua) on the runtimepath through plugin/nowhere-theme.lua,
# under %LOCALAPPDATA%\nvim on Windows.
$NvimFile = if ($IsWindows) { Join-Path $env:LOCALAPPDATA 'nvim/plugin/nowhere-theme.lua' } else { Join-Path $Xdg 'nvim/plugin/nowhere-theme.lua' }
$Tools['nvim'] = @{
    Editors = $true
    Port = { param($b, $f)
        $nv = Join-Path $b.Dir 'nvim'
        $null = [IO.Directory]::CreateDirectory($nv)
        foreach ($sub in 'colors', 'lua', 'autoload') {
            if (Test-Path -LiteralPath (Join-Path $f $sub)) { Copy-Item -LiteralPath (Join-Path $f $sub) -Destination $nv -Recurse }
        }
        Write-Text (Join-Path $nv 'colorscheme') ((Get-Port $b.Theme nvim).colorscheme + $LF)
    }
    Fallback = { param($b)
        $nv = Join-Path $b.Dir 'nvim'
        Write-Text (Join-Path $nv 'colors/nowhere.lua') (Format-Template 'nvim.lua' $b.Colors)
        Write-Text (Join-Path $nv 'colorscheme') ('nowhere' + $LF)
    }
    Place = { param($Name)
        if (-not (Test-Tool nvim)) { return }
        $rtp = Join-Path $ThemeDir 'nvim'
        Write-Text $NvimFile (Join-Lines @(
            "-- nowhere-theme: $Name",
            "-- Written by Nowhere's theme script; 'theme --no-editors' or 'theme default' removes it.",
            "vim.opt.runtimepath:prepend([[$rtp]])",
            "vim.o.background = '$((Read-Text (Join-Path $ThemeDir 'background')).Trim())'",
            "pcall(vim.cmd.colorscheme, '$((Read-Text (Join-Path $rtp 'colorscheme')).Trim())')"))
    }
    Undo = {
        if ((Test-Path -LiteralPath $NvimFile) -and (Read-Text $NvimFile).Contains('-- nowhere-theme:')) { Remove-Item -LiteralPath $NvimFile -Force }
    }
}

# nano (--editors): the port's set ...color lines, in a marked block of ~/.nanorc.
$Nanorc    = Join-Path $HOME '.nanorc'
$NanoBegin = '# >>> nowhere theme >>>'
$NanoEnd   = '# <<< nowhere theme <<<'
$Tools['nano'] = @{
    Editors = $true
    Port = { param($b, $f)
        $set = @((Read-Text $f) -split $LF | Where-Object { $_ -match '^set [a-z]+color ' })
        if (-not $set) { Stop-Theme 'the nano port has no set ...color lines' }
        Write-Text (Join-Path $b.Dir 'nanorc') (Join-Lines $set)
    }
    Fallback = { param($b) Write-Text (Join-Path $b.Dir 'nanorc') (Format-Template 'nanorc' $b.Colors) }
    Place = { param($Name)
        if (-not (Test-Tool nano)) { return }
        & $Tools.nano.Undo
        $before = if (Test-Path -LiteralPath $Nanorc) { Join-Lines (Read-Lines $Nanorc) } else { '' }
        Write-Text $Nanorc ($before + (Join-Lines (@($NanoBegin) + (Read-Lines (Join-Path $ThemeDir 'nanorc')) + @($NanoEnd))))
    }
    Undo = {
        if (-not (Test-Path -LiteralPath $Nanorc)) { return }
        $skip = $false
        $kept = @(foreach ($l in Read-Lines $Nanorc) {
            if ($l -eq $NanoBegin) { $skip = $true; continue }
            if ($l -eq $NanoEnd) { $skip = $false; continue }
            if (-not $skip) { $l }
        })
        if (-not ($kept -ne '')) { Remove-Item -LiteralPath $Nanorc -Force } else { Write-Text $Nanorc (Join-Lines $kept) }
    }
}

# --- Building a theme -------------------------------------------------------------------
$script:Ported = [Collections.Generic.List[string]]::new()
$script:Fell   = [Collections.Generic.List[string]]::new()

# New-Build <name> <editors> <dir>: the build the tools stage into ($b above).
function New-Build([string]$Name, [bool]$Editors, [string]$Dir) {
    $t = Get-Theme $Name
    [pscustomobject]@{
        Name = $Name; Theme = $t; Colors = (Read-Colors $t); Editors = $Editors; Dir = $Dir
        Lines = [Collections.Generic.List[string]]::new()
    }
}
# Invoke-ToolStage <tool> <build>: the tool's files in the build's Dir and its
# theme file lines in its Lines, from the theme's port or else the fallback.
function Invoke-ToolStage([string]$Tool, $Build) {
    $u = $Tools[$Tool]
    if ($u['Editors'] -and -not $Build.Editors) { return }
    $f = if ($u['Port']) { Get-PortPath $Build.Theme $Tool } else { $null }
    if ($f) { & $u['Port'] $Build $f; $script:Ported.Add($Tool) }
    else { & $u['Fallback'] $Build; $script:Fell.Add($Tool) }
    if ($u['Stage']) { & $u['Stage'] $Build }
}
# Invoke-ToolPlace <name> <editors>: after the swap, each tool's Place (an editor
# tool's Undo without --editors).
function Invoke-ToolPlace([string]$Name, [bool]$Editors) {
    foreach ($u in $Tools.Values) {
        if ($u['Editors'] -and -not $Editors) { if ($u['Undo']) { & $u['Undo'] } }
        elseif ($u['Place']) { & $u['Place'] $Name }
    }
}
function Invoke-ToolUndo { foreach ($u in $Tools.Values) { if ($u['Undo']) { & $u['Undo'] } } }

# Build-Theme <name> <editors> <dir>: every file of the theme in dir; returns the theme file text.
function Build-Theme([string]$Name, [bool]$Editors, [string]$Dir) {
    $b = New-Build $Name $Editors $Dir
    $null = [IO.Directory]::CreateDirectory($Dir)
    $b.Lines.Add("$Marker $Name")
    $b.Lines.Add("# Written by Nowhere's theme script (theme/theme.ps1); 'theme default' removes it.")
    foreach ($tool in $Tools.Keys) { Invoke-ToolStage $tool $b }
    Write-Text (Join-Path $Dir 'state') (Join-Lines @("theme=$Name", "editors=$([int]$Editors)"))
    Write-Text (Join-Path $Dir 'background') ($(if (Test-Dark $b.Colors) { 'dark' } else { 'light' }) + $LF)
    Join-Lines $b.Lines
}

# --- Commands -------------------------------------------------------------------------------
function Test-Foreign { (Test-Path -LiteralPath $ThemeFile) -and -not (Test-Ours) }
function Assert-NotForeign([bool]$Force) {
    if ((Test-Foreign) -and -not $Force) { Stop-Theme "$ThemeFile was not written by the theme script; run with --force to back it up as theme.ps1.bak and replace it" }
}

function Invoke-Apply([string]$Name, [bool]$Editors, [bool]$Force) {
    $t = Get-Theme $Name
    if (-not $t) { Stop-Theme "no theme named $Name; see theme --list" }
    Assert-NotForeign $Force
    # What Place steps recorded the first time (btop's old line, carapace's
    # created) carries over to the new state.
    $state = Join-Path $ThemeDir 'state'
    $kept = @(if (Test-Path -LiteralPath $state) { Get-Content -LiteralPath $state | Where-Object { $_ -and $_ -notmatch '^(theme|editors)=' } })
    $null = [IO.Directory]::CreateDirectory($Cfg)
    $script:Stage = Join-Path $Cfg ('.theme-staging.' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    $text = @(Build-Theme $Name $Editors $script:Stage)
    # Build-Theme's last output is the theme file; anything before it is a note.
    if ($text.Count -gt 1) { $text[0..($text.Count - 2)] }
    $text = $text[-1]
    if ($kept) { [IO.File]::AppendAllText((Join-Path $script:Stage 'state'), (Join-Lines $kept), $Utf8) }

    # Swap: every download verified, so from here the new theme replaces the old.
    if (Test-Foreign) {
        Copy-Item -LiteralPath $ThemeFile -Destination "$ThemeFile.bak" -Force
        "theme: backed up $ThemeFile as theme.ps1.bak"
    }
    $old = "$ThemeDir.old"
    if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Recurse -Force }
    if (Test-Path -LiteralPath $ThemeDir) { Move-Item -LiteralPath $ThemeDir -Destination $old }
    Move-Item -LiteralPath $script:Stage -Destination $ThemeDir; $script:Stage = $null
    if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Recurse -Force }
    Write-Text "$ThemeFile.new" $text
    Move-Item -LiteralPath "$ThemeFile.new" -Destination $ThemeFile -Force

    Invoke-ToolPlace $Name $Editors

    "theme: applied $Name."
    "  from its ports: $(if ($script:Ported.Count) { $script:Ported -join ' ' } else { 'none' })"
    "  from Nowhere's fallback: $($script:Fell -join ' ')"
    'Open a new shell, or run reload, to see it.'
    "Terminal colors are not changed: match the terminal with $Name's terminal port, $($t.link)"
}

function Invoke-Default {
    Invoke-ToolUndo
    if (Test-Path -LiteralPath $ThemeDir) { Remove-Item -LiteralPath $ThemeDir -Recurse -Force }
    if (Test-Ours) { Remove-Item -LiteralPath $ThemeFile -Force }
    elseif (Test-Path -LiteralPath $ThemeFile) { "theme: left $ThemeFile alone: the theme script did not write it" }
    'theme: back to the default colors. Open a new shell, or run reload, to see them.'
}

function Show-List {
    $cur = Get-CurrentTheme
    foreach ($n in Get-ThemeNames) { if ($n -eq $cur) { "* $n" } else { "  $n" } }
}

function Get-Swatch([string]$Hex) { $r, $g, $b = Get-Rgb $Hex; "$Esc[48;2;$r;$g;$($b)m    $Esc[0m" }
# --preview <name>: the theme's sixteen colors and background as swatches (fzf's preview pane).
function Show-Preview([string]$Name) {
    if ($Name -eq 'default') { "default: the terminal's own sixteen colors"; return }
    $t = Get-Theme $Name
    if (-not $t) { return }
    if ($env:NOWHERE_THEME_PREVIEW_DIR) { $script:SrcRoot = $env:NOWHERE_THEME_PREVIEW_DIR }
    $c = Read-Colors $t
    $Name; ''
    "$(Get-Swatch $c.bg) $($c.bg)  background"
    "$(Get-Swatch $c.fg) $($c.fg)  foreground"; ''
    foreach ($row in 0, 8) { (($row..($row + 7)) | ForEach-Object { Get-Swatch $c.c[$_] }) -join ' ' }
}

function Invoke-Pick([bool]$Editors, [bool]$Force) {
    $cur = Get-CurrentTheme
    $names = @(Get-ThemeNames) + 'default'
    if ((Test-Tool fzf) -and -not [Console]::IsInputRedirected -and -not [Console]::IsOutputRedirected) {
        # the preview's downloads are kept for the apply
        $env:NOWHERE_THEME_PREVIEW_DIR = Join-Path $Tmp 'preview'
        $script:SrcRoot = $env:NOWHERE_THEME_PREVIEW_DIR
        $pwsh = (Get-Process -Id $PID).Path
        $choice = $names | ForEach-Object { if ($_ -eq $cur) { "$_ *" } else { $_ } } |
            & fzf --prompt='theme> ' --header='* applied' --preview="""$pwsh"" -NoProfile -File ""$Self"" --preview {1}" --preview-window=right,50%
        if (-not $choice) { return }
        $choice = ($choice -split ' ')[0]
    } else {
        for ($i = 0; $i -lt $names.Count; $i++) {
            '{0,3}) {1}{2}' -f ($i + 1), $names[$i], $(if ($names[$i] -eq $cur) { ' *' } else { '' })
        }
        'Theme number: '
        $n = [Console]::In.ReadLine()
        if ($n -notmatch '^\d+$' -or [int]$n -lt 1 -or [int]$n -gt $names.Count) { Stop-Theme 'no theme chosen' }
        $choice = $names[[int]$n - 1]
    }
    if ($choice -eq 'default') { Invoke-Default } else { Invoke-Apply $choice $Editors $Force }
}

function Invoke-Main([string[]]$Arguments) {
    $name = ''; $editors = ''; $force = $false; $flags = $false
    for ($i = 0; $i -lt $Arguments.Count; $i++) {
        $a = $Arguments[$i]
        if ($a -ceq '--list') { Show-List; return }
        if ($a -ceq '--preview') { Show-Preview $(if ($i + 1 -lt $Arguments.Count) { $Arguments[$i + 1] } else { '' }); return }
        if ($a -ceq '--editors') { $editors = '1'; $flags = $true }
        elseif ($a -ceq '--no-editors') { $editors = '0'; $flags = $true }
        elseif ($a -ceq '--force') { $force = $true; $flags = $true }
        elseif ($a -in '-h', '--help') { (Get-Content -LiteralPath $Self | Select-Object -Skip 3 -First 9) -replace '^#  ?', ''; return }
        elseif ($a.StartsWith('-')) { Stop-Theme "unknown option $a; see theme --help" }
        elseif ($name) { Stop-Theme 'one theme at a time' }
        else { $name = $a }
    }
    if ($name -eq 'default') { Invoke-Default; return }
    if (-not $editors) { $editors = Get-State editors }
    $ed = $editors -eq '1'
    # A flag alone re-applies the applied theme with it.
    if (-not $name -and $flags) { $name = Get-CurrentTheme }
    if (-not $name) { Invoke-Pick $ed $force } else { Invoke-Apply $name $ed $force }
}

# Dot-sourced (by the tests), it only defines; run, it runs.
if ($MyInvocation.InvocationName -eq '.') { return }

$code = 0
try {
    Invoke-Main @($args)
} catch {
    $msg = $_.Exception.Message
    [Console]::Error.WriteLine($(if ($msg.StartsWith('theme: ')) { $msg } else { "theme: $msg" }))
    $code = 1
} finally {
    if ($script:Stage -and (Test-Path -LiteralPath $script:Stage)) { Remove-Item -LiteralPath $script:Stage -Recurse -Force -ErrorAction SilentlyContinue }
    Remove-Item -LiteralPath $Tmp -Recurse -Force -ErrorAction SilentlyContinue
}
exit $code
