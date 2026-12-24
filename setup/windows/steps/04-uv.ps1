# uv, which manages Python, through its maker's own installer. Skipped when uv is
# already there; Update-System keeps it current.
. (Join-Path $PSScriptRoot '../helpers/common.ps1')

if (Get-Command uv -ErrorAction SilentlyContinue) { exit 0 }
Step 'installing uv (official installer)'
Invoke-RestMethod 'https://astral.sh/uv/install.ps1' | Invoke-Expression
# The installer changes the PATH of new sessions, not this one's
if (-not (Get-Command uv -ErrorAction SilentlyContinue)) {
    $env:PATH = (Join-Path $HomeDir '.local/bin') + [IO.Path]::PathSeparator + $env:PATH
}
exit 0
