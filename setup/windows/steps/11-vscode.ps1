# DevBox only, when VS Code is there: installs the extensions listed in
# config/vscode-extensions.txt that are missing, and adds the settings in
# config/vscode-settings.json (the font) that your settings.json doesn't have.
# Nothing you installed or set is changed. An extension that fails is reported, and setup goes on.
. (Join-Path $PSScriptRoot '../helpers/common.ps1')
if (-not (Get-Command code -ErrorAction SilentlyContinue)) { exit 0 }
$xdg = if ($env:XDG_CONFIG_HOME) { $env:XDG_CONFIG_HOME } else { Join-Path $HomeDir '.config' }

# --- Extensions ------------------------------------------------------------------
$have = @(& code --list-extensions 2>$null | ForEach-Object { $_.ToLowerInvariant() })
foreach ($ext in Get-Content (Join-Path $Config 'vscode-extensions.txt')) {
    $ext, $only = @(($ext -replace '#.*$', '').Trim() -split '\s+')
    if (-not $ext -or $have -contains $ext.ToLowerInvariant()) { continue }
    if ($only -eq 'infrastructure') { if ($env:NOWHERE_INFRASTRUCTURE -eq '0') { continue } }
    elseif ($only -and $only -ne $(if ($IsWindows) { 'windows' } else { 'linux' })) { continue }
    # A failed one doesn't fail setup: the shell works without it
    $null = Invoke-Logged -Optional "Installing the VS Code extension $ext" { & code --install-extension $ext }
}

# --- Settings --------------------------------------------------------------------
$settings = Join-Path $(if ($IsWindows) { Join-Path $env:APPDATA 'Code/User' } else { Join-Path $xdg 'Code/User' }) 'settings.json'
$want = [ordered]@{}
foreach ($p in (Read-Text (Join-Path $Config 'vscode-settings.json') | ConvertFrom-Json).PSObject.Properties) {
    if (-not $p.Name.StartsWith('$')) { $want[$p.Name] = $p.Value }
}
$text = Read-Text $settings
if (-not $text -or -not $text.Trim()) {
    Write-Text $settings (($want | ConvertTo-Json) + "`n")
    Say "Wrote Nowhere's VS Code settings ($settings)"
} else {
    $json = $null
    if ($text -notmatch '(?m)^\s*//|/\*') { try { $json = $text | ConvertFrom-Json -AsHashtable } catch { } }
    if ($json -is [System.Collections.IDictionary]) {
        $missing = @($want.Keys | Where-Object { -not $json.Contains($_) })
        if ($missing) {
            foreach ($k in $missing) { $json[$k] = $want[$k] }
            Write-Text $settings (($json | ConvertTo-Json -Depth 64) + "`n")
            Say "Added $($missing -join ', ') to VS Code's settings"
        }
    } else {
        $missing = @($want.Keys | Where-Object { -not $text.Contains("`"$_`"") })
        if ($missing) { Warn "$settings has comments or is not plain JSON, so it was left alone. Missing: $($missing -join ', ') (docs/settings.md)" }
    }
}
exit 0
