# DevBox and User machines: the font with the prompt's icons (FiraCode Nerd Font,
# one version and checksum in tools.json), installed for your user without admin
# rights, and set in Windows Terminal while it is still on its default font. Its
# settings are backed up first, as rewriting them drops their comments. A font
# you chose stays.
. (Join-Path $PSScriptRoot '../helpers/common.ps1')
. (Join-Path $PSScriptRoot '../helpers/download.ps1')

# A server is reached remotely: the font that counts is on the machine in front of you
if ($Role -eq 'server') { exit 0 }

$font = (Get-Content -LiteralPath (Join-Path $RepoRoot 'tools.json') -Raw | ConvertFrom-Json).font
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
        try { Get-NowhereVerifiedFile -Url $url -Sha256 $font.sha256 -Destination $zip }
        catch { throw "$name $($font.version) not installed: $($_.Exception.Message)" }
        Expand-Archive -LiteralPath $zip -DestinationPath (Join-Path $tmp 'x') -Force
        $files = @(Get-ChildItem -LiteralPath (Join-Path $tmp 'x') -Filter $font.files -File)
        if (-not $files) { throw "no $($font.files) in $url" }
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
exit 0
