# =============================================================================
#  Font.ps1 -Role <role> -RepoRoot <clone>
#
#  Installs the pinned Nerd Font (the 'font' entry of shared/tools.json) for
#  the current user and makes it the font of the terminals that are still on
#  their default font. Run by bootstrap.ps1; safe to re-run. Not on a server:
#  it is reached remotely, where the font that counts is the one on the
#  machine you connect from. The same rules as font.sh on Linux.
#
#    font     the release zip, checked against its sha256; only the 'files'
#             glob is installed, per user (no admin): into
#             %LOCALAPPDATA%\Microsoft\Windows\Fonts, each registered under
#             HKCU\...\Fonts. A .nowhere-<font>.version marker there skips
#             the download next time.
#    Windows Terminal  profiles.defaults.font.face in each settings.json
#             (stable, Preview, unpackaged), when no default font is set. The
#             file is backed up first: rewriting it drops its comments.
#    VS Code  terminal.integrated.fontFamily in the user settings, when the
#             key is not there (a settings file with comments is left alone
#             with a note)
#
#  A terminal whose font was chosen by hand keeps it.
#  NOWHERE_FONT_REGISTRY moves the registry key, for the sandbox tests.
# =============================================================================
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string]$Role,
    [Parameter(Mandatory)] [string]$RepoRoot
)
$ErrorActionPreference = 'Stop'
function Step($msg) { Write-Host "==> $msg" }
if ($Role -eq 'server') { return }

$font = (Get-Content -LiteralPath (Join-Path $RepoRoot 'shared/tools.json') -Raw | ConvertFrom-Json).font
$name = $font.name
$url = $font.url -replace '\{version\}', $font.version
$dash = $name -replace ' ', '-'

# --- The font ---------------------------------------------------------------------
$dir = if ($IsWindows) { Join-Path $env:LOCALAPPDATA 'Microsoft/Windows/Fonts' }
       else { Join-Path $(if ($env:XDG_DATA_HOME) { $env:XDG_DATA_HOME } else { Join-Path $HOME '.local/share' }) "fonts/nowhere-$dash" }
$marker = Join-Path $dir ".nowhere-$dash.version"
$have = if (Test-Path -LiteralPath $marker) { (Get-Content -LiteralPath $marker -Raw).Trim() }
if ($have -ne $font.version) {
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('nowhere-font-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $tmp -Force | Out-Null
    try {
        $zip = Join-Path $tmp 'font.zip'
        Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing
        $got = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($got -ne $font.sha256) { throw "font: $name sha256 mismatch (expected $($font.sha256), got $got)" }
        Expand-Archive -LiteralPath $zip -DestinationPath (Join-Path $tmp 'x') -Force
        $files = @(Get-ChildItem -LiteralPath (Join-Path $tmp 'x') -Filter $font.files -File)
        if (-not $files) { throw "font: no $($font.files) in $url" }
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        $reg = if ($env:NOWHERE_FONT_REGISTRY) { $env:NOWHERE_FONT_REGISTRY } else { 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Fonts' }
        foreach ($f in $files) {
            $dest = Join-Path $dir $f.Name
            Copy-Item -LiteralPath $f.FullName -Destination $dest -Force
            if ($IsWindows) {
                # FiraCodeNerdFont-Regular.ttf -> "FiraCode Nerd Font Regular (TrueType)"
                $style = ($f.BaseName -split '-', 2)[1]
                if (-not (Test-Path $reg)) { New-Item -Path $reg -Force | Out-Null }
                New-ItemProperty -Path $reg -Name "$name $style (TrueType)" -Value $dest -PropertyType String -Force | Out-Null
            }
        }
        Set-Content -LiteralPath $marker -Value $font.version
        Step "installed $name $($font.version) ($dir)"
    } finally {
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# --- Windows Terminal ----------------------------------------------------------------
if ($IsWindows) {
    $wt = @(
        'Packages/Microsoft.WindowsTerminal_8wekyb3d8bbwe/LocalState',
        'Packages/Microsoft.WindowsTerminalPreview_8wekyb3d8bbwe/LocalState',
        'Microsoft/Windows Terminal'
    ) | ForEach-Object { Join-Path $env:LOCALAPPDATA $_ } | Where-Object { Test-Path -LiteralPath $_ }
    foreach ($d in $wt) {
        $settings = Join-Path $d 'settings.json'
        $json = if (Test-Path -LiteralPath $settings) { Get-Content -LiteralPath $settings -Raw | ConvertFrom-Json -AsHashtable } else { @{} }
        if (-not $json) { $json = @{} }
        if ($null -eq $json['profiles']) { $json['profiles'] = @{} }
        $profiles = $json['profiles']
        if ($profiles -isnot [System.Collections.IDictionary]) {
            Write-Warning "$settings keeps its profiles as a list, so it was left alone; set the font to $name in Windows Terminal's settings"
            continue
        }
        if ($null -eq $profiles['defaults']) { $profiles['defaults'] = @{} }
        $defaults = $profiles['defaults']
        if ($defaults['font'] -and $defaults['font']['face']) { continue }
        if ($defaults['fontFace']) { continue }
        if ($null -eq $defaults['font']) { $defaults['font'] = @{} }
        $defaults['font']['face'] = $name
        if (Test-Path -LiteralPath $settings) {
            $bak = "$settings.bak-$(Get-Date -Format 'yyyyMMddHHmmss')"
            Copy-Item -LiteralPath $settings -Destination $bak
            Step "backed up $settings to $bak"
        }
        Set-Content -LiteralPath $settings -Value ($json | ConvertTo-Json -Depth 64)
        Step "Windows Terminal now uses $name ($settings)"
    }
}

# --- VS Code's integrated terminal ----------------------------------------------------
if (Get-Command code -ErrorAction SilentlyContinue) {
    $user = if ($IsWindows) { Join-Path $env:APPDATA 'Code/User' }
            else { Join-Path $(if ($env:XDG_CONFIG_HOME) { $env:XDG_CONFIG_HOME } else { Join-Path $HOME '.config' }) 'Code/User' }
    $settings = Join-Path $user 'settings.json'
    $want = "'$name'"
    $text = if (Test-Path -LiteralPath $settings) { Get-Content -LiteralPath $settings -Raw }
    if (-not $text -or -not $text.Trim()) {
        New-Item -ItemType Directory -Path $user -Force | Out-Null
        Set-Content -LiteralPath $settings -Value (@{ 'terminal.integrated.fontFamily' = $want } | ConvertTo-Json)
        Step "VS Code's terminal now uses $name"
    } elseif ($text -notmatch '"terminal\.integrated\.fontFamily"') {
        $json = $null
        if ($text -notmatch '(?m)^\s*//|/\*') { try { $json = $text | ConvertFrom-Json -AsHashtable } catch { } }
        if ($json -is [System.Collections.IDictionary]) {
            $json['terminal.integrated.fontFamily'] = $want
            Set-Content -LiteralPath $settings -Value ($json | ConvertTo-Json -Depth 64)
            Step "VS Code's terminal now uses $name"
        } else {
            Write-Warning "$settings has comments or is not plain JSON, so it was left alone; set `"terminal.integrated.fontFamily`": `"$want`" there by hand"
        }
    }
}
