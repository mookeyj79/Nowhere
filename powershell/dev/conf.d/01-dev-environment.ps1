# =============================================================================
#  01-dev-environment.ps1  (dev layer: devbox only)
#  Dev-machine defaults; local.ps1 values still win.
# =============================================================================

if (-not $NowhereEditor) { $env:EDITOR = 'code --wait' }
$env:VISUAL = $env:EDITOR

# OpenTofu keeps one copy of each provider for every project
if (Test-NowhereTool tofu) {
    $env:TF_PLUGIN_CACHE_DIR = Join-Path $global:NowhereCacheDir 'tofu-plugins'
    if (-not (Test-Path -LiteralPath $env:TF_PLUGIN_CACHE_DIR)) {
        New-Item -ItemType Directory -Path $env:TF_PLUGIN_CACHE_DIR -Force -ErrorAction SilentlyContinue | Out-Null
    }
}
