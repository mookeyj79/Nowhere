# Python, through uv: one version as the default python, and the tools that come
# as Python packages (prek on a DevBox, server-motd on a server).
#
# What is already in place is left alone, so Update-System runs this too. A
# failure is reported and the rest still run; the exit code is then 1.
. (Join-Path $PSScriptRoot '../helpers/common.ps1')
. (Join-Path $PSScriptRoot '../helpers/uv-tools.ps1')
$failed = 0
if (-not (Get-Command uv -ErrorAction SilentlyContinue)) { throw 'uv not found (run setup)' }

# --- Python -------------------------------------------------------------------
$version = (Get-ToolsFrom 'python').Version
$python = Join-Path $HomeDir '.local/bin/python.exe'
$installed = if (Test-Path -LiteralPath $python) { "$(& $python --version)" } else { '' }
if ($version -and $installed -ne "Python $version" -and -not $installed.StartsWith("Python $version.")) {
    Step "installing Python $version (uv, default python)"
    # --default is still a preview feature of uv, so it is asked for by name
    & uv python install $version --default --preview-features python-install-default
    if ($LASTEXITCODE -ne 0) { Write-Warning "uv python install $version failed (exit $LASTEXITCODE)"; $failed = 1 }
}

# --- Tools that come as Python packages ------------------------------------------
foreach ($tool in Get-ToolsFrom 'python-tool') {
    $listed = @(& uv tool list --show-version-specifiers)
    if (Test-NowhereUvToolPinned -Spec $tool.Spec -Listed $listed) { continue }
    Step "installing $($tool.Spec) (uv tool)"
    & uv tool install $tool.Spec
    if ($LASTEXITCODE -ne 0) { Write-Warning "uv tool install $($tool.Name) failed (exit $LASTEXITCODE)"; $failed = 1 }
}
exit $failed
