# =============================================================================
#  01-dev-environment.ps1  (dev layer: devbox only)
#  Dev-machine defaults; local.ps1 values still win.
# =============================================================================

# VS Code waits for the file, when it is here: a headless DevBox has none, so
# EDITOR stays the core default (nano).
if (-not $NowhereEditor -and (Test-NowhereTool code)) { $env:EDITOR = 'code --wait' }
$env:VISUAL = $env:EDITOR

# OpenTofu keeps one copy of each provider for every project
if (Test-NowhereTool tofu) {
    $env:TF_PLUGIN_CACHE_DIR = Join-Path $global:NowhereCacheDir 'tofu-plugins'
    if (-not (Test-Path -LiteralPath $env:TF_PLUGIN_CACHE_DIR)) {
        New-Item -ItemType Directory -Path $env:TF_PLUGIN_CACHE_DIR -Force -ErrorAction SilentlyContinue | Out-Null
    }
}
