# =============================================================================
#  profile.ps1  --  Nowhere PowerShell entry point
#
#  Reached through a few-line stub at $PROFILE that sets $env:NOWHERE_ROLE
#  (devbox | user | server) and dot-sources this file from the clone.
#
#  Order: local override first (~/.config/nowhere/local.ps1), then core/conf.d
#  merged with dev/conf.d (devbox only) in one filename order, then the theme
#  file (~/.config/nowhere/theme.ps1) if there is one. Every value the
#  override can set is read with a default, so a missing override still works.
# =============================================================================

$global:NowhereProfileDir = $PSScriptRoot
$global:NowhereRepoDir    = Split-Path $PSScriptRoot -Parent
# A missing or unknown role behaves as server.
$global:NowhereRole       = if ($env:NOWHERE_ROLE -in 'devbox', 'user') { $env:NOWHERE_ROLE } else { 'server' }

# --- Local override ---------------------------------------------------------
$_localOverride = Join-Path $HOME '.config/nowhere/local.ps1'
if (Test-Path -LiteralPath $_localOverride) { . $_localOverride }

if (-not $env:NOWHERE_HOME) { $env:NOWHERE_HOME = $global:NowhereRepoDir }

# --- Layers -----------------------------------------------------------------
$_layers = @('core')
if ($global:NowhereRole -eq 'devbox') { $_layers += 'dev' }

foreach ($_layer in $_layers) {
    $_bin = Join-Path $PSScriptRoot "$_layer/bin"
    if (Test-Path $_bin) { $env:PATH = $_bin + [IO.Path]::PathSeparator + $env:PATH }
}

$_files = foreach ($_layer in $_layers) {
    Get-ChildItem (Join-Path $PSScriptRoot "$_layer/conf.d") -Filter '*.ps1' -File -ErrorAction SilentlyContinue
}
foreach ($_file in ($_files | Sort-Object Name)) { . $_file.FullName }

# --- Theme file -------------------------------------------------------------
#  Optional: written by the theme script (theme/theme.ps1) or by hand, never
#  shipped or seeded (PSReadLine colors, tool variables, STARSHIP_CONFIG). Last,
#  so its values win over conf.d.
$_themeFile = Join-Path $HOME '.config/nowhere/theme.ps1'
if (Test-Path -LiteralPath $_themeFile) { . $_themeFile }

Remove-Variable _localOverride, _themeFile, _layers, _layer, _bin, _files, _file -ErrorAction SilentlyContinue
