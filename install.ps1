# =============================================================================
#  install.ps1 <devbox|user|server> [options]
#
#  The one-line install for a fresh Windows machine. Runs in Windows PowerShell
#  5.1 (what a fresh machine has) or PowerShell 7:
#
#    & ([scriptblock]::Create((irm https://raw.githubusercontent.com/mookeyj79/Nowhere/main/install.ps1))) devbox
#
#    1. PowerShell 7 and Git via winget, each only when missing
#    2. the clone at NOWHERE_DIR (default ~\.nowhere): cloned when absent,
#       fast-forwarded when it is already a clone
#    3. setup/windows/setup.ps1 <role> from that clone, run in PowerShell 7. It
#       lists everything it does
#
#  Setup shows what it will do and asks before it changes anything else. Its
#  options work here too: -Preview stops after showing it, -Yes skips the question,
#  and on a devbox -Infrastructure or -NoInfrastructure says whether to add the
#  infrastructure tools (Kubernetes, Docker, OpenTofu...).
#
#  Safe to re-run. Needs winget (Windows 10/11, Server 2025); on older servers,
#  install PowerShell 7 and Git by hand, clone, and run setup.ps1.
#  NOWHERE_REPO points it at another remote (the tests use a local one).
# =============================================================================
param(
    [Parameter(Position = 0)]
    [string]$Role,
    [switch]$Infrastructure,
    [switch]$NoInfrastructure,
    [switch]$Preview,
    [switch]$Yes
)

$ErrorActionPreference = 'Stop'
function Step($msg) { Write-Host "==> $msg" }

if (-not $Role) { $Role = Read-Host 'Role (devbox, user or server)' }
if ($Role -notin 'devbox', 'user', 'server') { throw "usage: install.ps1 <devbox|user|server> (got '$Role')" }
if (($Infrastructure -or $NoInfrastructure) -and $Role -ne 'devbox') { throw '-Infrastructure and -NoInfrastructure are for a devbox' }
if ($Infrastructure -and $NoInfrastructure) { throw 'pick one of -Infrastructure and -NoInfrastructure' }

$repo = if ($env:NOWHERE_REPO) { $env:NOWHERE_REPO } else { 'https://github.com/mookeyj79/Nowhere.git' }
$dir = if ($env:NOWHERE_DIR) { $env:NOWHERE_DIR } else { Join-Path $HOME '.nowhere' }

# --- 1. PowerShell 7 and Git -----------------------------------------------------
$need = @()
if (-not (Get-Command pwsh -ErrorAction SilentlyContinue)) { $need += 'Microsoft.PowerShell' }
if (-not (Get-Command git -ErrorAction SilentlyContinue)) { $need += 'Git.Git' }
if ($need.Count) {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        throw "winget not found: install $($need -join ' and ') by hand, then re-run"
    }
    foreach ($id in $need) {
        Step "installing $id"
        # Machine-wide when it can be, as setup does (ADR 0017).
        & winget install --id $id --exact --scope machine --silent --accept-package-agreements --accept-source-agreements
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "$id could not be installed machine-wide; installing it for this user"
            & winget install --id $id --exact --silent --accept-package-agreements --accept-source-agreements
        }
        if ($LASTEXITCODE -ne 0) { throw "winget failed to install $id (exit $LASTEXITCODE)" }
    }
    # The installers add themselves to the persistent PATH, not this session's.
    $persistent = @('Machine', 'User' | ForEach-Object { [Environment]::GetEnvironmentVariable('Path', $_) } | Where-Object { $_ })
    if ($persistent.Count) { $env:Path = (@($env:Path) + $persistent) -join [IO.Path]::PathSeparator }
    foreach ($cmd in 'pwsh', 'git') {
        if (-not (Get-Command $cmd -ErrorAction SilentlyContinue)) { throw "$cmd is still not on PATH; open a new terminal and re-run" }
    }
}

# --- 2. Clone ----------------------------------------------------------------------
if (Test-Path -LiteralPath (Join-Path $dir '.git')) {
    Step "updating $dir"
    & git -C $dir pull --ff-only
    if ($LASTEXITCODE -ne 0) { throw "could not fast-forward $dir; sort it out by hand, then re-run" }
}
elseif (Test-Path -LiteralPath $dir) {
    throw "$dir exists and is not a git clone; move it or set NOWHERE_DIR"
}
else {
    Step "cloning Nowhere into $dir"
    & git clone $repo $dir
    if ($LASTEXITCODE -ne 0) { throw 'git clone failed' }
}

# --- 3. Setup ----------------------------------------------------------------------
$options = foreach ($name in 'Infrastructure', 'NoInfrastructure', 'Preview', 'Yes') { if ($PSBoundParameters[$name]) { "-$name" } }
& pwsh -NoProfile -ExecutionPolicy Bypass -File (Join-Path $dir 'setup/windows/setup.ps1') $Role @options
switch ($LASTEXITCODE) {
    0 { if (-not $Preview) { Step "Nowhere installed ($Role) in $dir; open a new PowerShell 7 terminal" } }
    3 { Step "Nowhere was downloaded to $dir but not set up. Delete that folder to remove it" }
    default { throw 'setup failed; fix the error above and re-run' }
}
