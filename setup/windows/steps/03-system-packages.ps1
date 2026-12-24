# Tools from winget: git, Starship, fzf, ripgrep, nano... and on a DevBox VS Code,
# gh and more. Each is installed for every user of the machine, so the elevated
# Update-System can upgrade it (ADR 0017). When that fails (this PowerShell isn't
# elevated, or the package can't do it), it is installed for you alone.
. (Join-Path $PSScriptRoot '../helpers/common.ps1')

$tools = Get-ToolsFrom 'winget-package'
if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
    # Windows Server 2022 and older. Everything else in setup still runs.
    Warn "winget not found, so these are not installed (docs/setup.md): $($tools.Name -join ', ')"
    exit 0
}

$agree = '--silent', '--accept-package-agreements', '--accept-source-agreements'
foreach ($tool in $tools) {
    & winget list --id $tool.Id --exact --accept-source-agreements *> $null
    if ($LASTEXITCODE -eq 0) { continue }
    if (Invoke-Logged -Optional "Installing $($tool.Name)" { & winget install --id $tool.Id --exact --scope machine @agree }) { continue }
    # Update-System, which is elevated, can't upgrade one that is yours alone
    if (-not (Invoke-Logged "Installing $($tool.Name) for you alone" { & winget install --id $tool.Id --exact @agree })) { exit 1 }
}
exit 0
