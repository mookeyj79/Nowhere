# Tools from winget: git, Starship, fzf, ripgrep, nano... and on a DevBox VS Code,
# gh and more. Each is installed for every user of the machine, so the elevated
# Update-System can upgrade it (ADR 0017). When that fails (this PowerShell isn't
# elevated, or the package can't do it), it is installed for you alone.
. (Join-Path $PSScriptRoot '../helpers/common.ps1')

$tools = Get-ToolsFrom 'winget-package'
if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
    # Windows Server 2022 and older. Everything else in setup still runs.
    Write-Warning "winget not found; skipping tool install. Install by hand: $($tools.Name -join ', ') (Windows Server 2025 ships winget; on 2022 and older install App Installer or use Repair-WinGetPackageManager)."
    exit 0
}

$agree = '--silent', '--accept-package-agreements', '--accept-source-agreements'
foreach ($tool in $tools) {
    & winget list --id $tool.Id --exact --accept-source-agreements *> $null
    if ($LASTEXITCODE -eq 0) { continue }
    Step "installing $($tool.Name) ($($tool.Id))"
    & winget install --id $tool.Id --exact --scope machine @agree
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "$($tool.Id) could not be installed machine-wide (exit $LASTEXITCODE); installing it for this user. Run setup from an elevated PowerShell so Update-System can upgrade it."
        & winget install --id $tool.Id --exact @agree
    }
    if ($LASTEXITCODE -ne 0) { throw "winget failed to install $($tool.Id) (exit $LASTEXITCODE)" }
}
exit 0
