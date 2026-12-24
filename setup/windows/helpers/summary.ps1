# summary.ps1: prints what setup would do on this machine, and changes nothing.
# setup.ps1 shows it before asking whether to go ahead.
. (Join-Path $PSScriptRoot 'common.ps1')

# Names as one wrapped, indented list under a heading. Nothing when there are none.
function Show-List([string]$Heading, [string[]]$Names) {
    if (-not $Names) { return }
    Write-Host "  $Heading"
    $line = ''
    foreach ($name in $Names) {
        if ($line.Length + $name.Length -gt 70) { Write-Host "      $line"; $line = '' }
        $line += "$name, "
    }
    Write-Host "      $($line.TrimEnd(', '))"
}

Write-Host "`nNowhere will set this machine up as a $Role machine.`n"
Write-Host "It installs these, if you don't have them:"
Show-List 'From winget, for every user of this machine:' (Get-ToolsFrom 'winget-package').Name
$python = @(if (-not (Get-Command uv -ErrorAction SilentlyContinue)) { "uv (its maker's installer from astral.sh)" }) +
    "Python $((Get-ToolsFrom 'python').Version)" + @((Get-ToolsFrom 'python-tool').Name | Where-Object { $_ })
Show-List 'Python, through uv:' $python
Show-List 'PowerShell modules:' (Get-ToolsFrom 'powershell-module').Name
if ($Role -eq 'devbox') { Write-Host '  VS Code extensions: config\vscode-extensions.txt' }
if ($Role -ne 'server') {
    $font = (Get-Content -LiteralPath (Join-Path $RepoRoot 'tools.json') -Raw | ConvertFrom-Json).font.name
    Write-Host "  $font, and sets it in Windows Terminal while that is on its default font"
}

Write-Host "`nIt changes these files:"
$file = Get-StartupFile
$current = Read-Text $file
$what = if ($null -eq $current) { 'written' }
        elseif (Test-StartupFile $current) { 'already loads Nowhere' }
        else { 'replaced; yours is kept beside it as a .bak file' }
Write-Host "  $file`n                                $what"
Write-Host '  ~\.nanorc                     a marked block at the top'
Write-Host '  nvim and btop                 a settings file, only where you have none'
if ($Role -eq 'devbox') { Write-Host "  VS Code's settings            the font, unless you set one" }
Write-Host "  ~\.config\nowhere\local.ps1   your own settings, if it isn't there yet"
if ($Role -eq 'server') { Write-Host "  server-motd's config.toml     for the login banner, if it isn't there yet" }

Write-Host "`nTo undo it later: pwsh -File $(Join-Path $RepoRoot 'setup\windows\uninstall.ps1')`n"
exit 0
