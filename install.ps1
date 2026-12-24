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
#  infrastructure tools (Kubernetes, Docker, OpenTofu...). -Debug also shows what
#  each command prints; that is always in %LOCALAPPDATA%\nowhere\install.log.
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
$DebugPreference = 'SilentlyContinue'        # -Debug is ours, not every cmdlet's
$showOutput = [bool]$PSBoundParameters['Debug']
$bound = $PSBoundParameters

# A short copy of setup/windows/helpers/messages.ps1, which isn't here yet
$log = Join-Path $(if ($env:LOCALAPPDATA) { $env:LOCALAPPDATA } else { Join-Path $HOME '.local/state' }) 'nowhere/install.log'
try { $null = New-Item -ItemType Directory -Path (Split-Path $log) -Force } catch { $log = $null }
function Write-LogText([string]$Text) { if ($log) { try { [IO.File]::AppendAllText($log, "$Text`n") } catch { $null = $_ } } }
function Write-Message([string]$Sign, [string]$Color, [string]$Text) {
    Write-LogText "[$Sign] $Text"
    if ($env:NO_COLOR) { Write-Host -NoNewline "[$Sign]" } else { Write-Host -NoNewline -ForegroundColor $Color "[$Sign]" }
    Write-Host " $Text"
}
function Say([string]$Text) { Write-Message '*' Green $Text }
# One line; what the command prints goes to the log. $true when it worked. -Optional:
# a failure is only a warning.
function Invoke-Logged([string]$Text, [scriptblock]$Command, [switch]$Optional) {
    $lines = New-Object System.Collections.Generic.List[string]
    $global:LASTEXITCODE = 0
    # In 5.1, a program's stderr under Stop would end this script
    $ErrorActionPreference = 'Continue'
    & $Command 2>&1 | ForEach-Object {
        $line = ("$_" -split "`r")[-1].TrimEnd()
        if ($line) { $lines.Add($line); Write-LogText "    $line"; if ($showOutput) { Write-Host "    $line" } }
    }
    if ($LASTEXITCODE -eq 0) { Say "$Text...done."; return $true }
    if ($Optional) { Write-Message '!' Yellow "$Text...failed (exit $LASTEXITCODE)." }
    else { Write-Message 'X' Red "$Text...failed (exit $LASTEXITCODE)." }
    $lines | Select-Object -Last 10 | ForEach-Object { Write-Host "    $_" }
    if ($log) { Write-Host "    Log: $log" }
    $false
}

# A throw ends here. exit would close the window of someone who pasted the one line.
$problem = $null
$said = 'said already'
try {

if (-not $Role) { $Role = Read-Host '[?] Role (devbox, user or server)' }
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
        # Machine-wide when it can be, as setup does (ADR 0017).
        $agree = '--silent', '--accept-package-agreements', '--accept-source-agreements'
        if (Invoke-Logged "Installing $id" { & winget install --id $id --exact --scope machine @agree } -Optional) { continue }
        if (-not (Invoke-Logged "Installing $id for you alone" { & winget install --id $id --exact @agree })) { throw $said }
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
    if (-not (Invoke-Logged "Updating $dir" { & git -C $dir pull --ff-only })) { throw $said }
}
elseif (Test-Path -LiteralPath $dir) {
    throw "$dir exists and is not a git clone; move it or set NOWHERE_DIR"
}
else {
    if (-not (Invoke-Logged "Downloading Nowhere to $dir" { & git clone $repo $dir })) { throw $said }
}

# --- 3. Setup ----------------------------------------------------------------------
$options = foreach ($name in 'Infrastructure', 'NoInfrastructure', 'Preview', 'Yes', 'Debug') { if ($bound[$name]) { "-$name" } }
& pwsh -NoProfile -ExecutionPolicy Bypass -File (Join-Path $dir 'setup/windows/setup.ps1') $Role @options
switch ($LASTEXITCODE) {
    0 { }
    3 { Say "Nowhere was downloaded to $dir but not set up. Delete that folder to remove it" }
    default { throw $said }        # setup has said why
}

} catch { $problem = "$_" }
if ($problem) {
    if ($problem -ne $said) { Write-Message 'X' Red $problem }
    if ($PSCommandPath) { exit 1 }
    $global:LASTEXITCODE = 1
}
