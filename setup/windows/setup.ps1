# Sets Nowhere up on Windows. Run it again any time, from an elevated PowerShell 7:
# what is already in place is left alone.
#
#   setup.ps1 devbox     a machine you develop on. Asks whether to add the
#                        infrastructure tools (kubectl, Helm, k9s, Docker CLI,
#                        OpenTofu, sops, age); -Infrastructure or
#                        -NoInfrastructure answers ahead
#   setup.ps1 user       an everyday desktop or laptop
#   setup.ps1 server     a server; also gets a login banner
#
# It shows what it will do and asks before it changes anything:
#   -Preview             show it, and stop there
#   -Yes                 go ahead without asking
#
# uninstall.ps1, beside this file, takes Nowhere off again.
#
# The whole install is the list at the bottom. Each line is one file in steps\, and
# tools.json says which tools the steps install.
[CmdletBinding()]
param(
    [Parameter(Mandatory, Position = 0)]
    [ValidateSet('devbox', 'user', 'server')]
    [string]$Role,
    [switch]$Infrastructure,
    [switch]$NoInfrastructure,
    [switch]$Preview,
    [switch]$Yes
)
$ErrorActionPreference = 'Stop'
if (($Infrastructure -or $NoInfrastructure) -and $Role -ne 'devbox') { throw '-Infrastructure and -NoInfrastructure are for a devbox' }
if ($Infrastructure -and $NoInfrastructure) { throw 'pick one of -Infrastructure and -NoInfrastructure' }

. (Join-Path $PSScriptRoot 'helpers/ask.ps1')

# --- The infrastructure question (devbox) --------------------------------------------
# The answer an earlier run saved in your profile. A devbox from before the
# question has none there, and has the tools: that is a yes.
function Get-SavedAnswer {
    $file = if ($env:NOWHERE_TEST_HOME) { Join-Path $env:NOWHERE_TEST_HOME 'profile.ps1' } else { $PROFILE.CurrentUserCurrentHost }
    if (-not (Test-Path -LiteralPath $file)) { return }
    $lines = @(Get-Content -LiteralPath $file)
    if ($lines -notcontains "`$env:NOWHERE_ROLE = 'devbox'") { return }
    if ($lines -contains "`$env:NOWHERE_INFRASTRUCTURE = '0'") { '0' } else { '1' }
}
# With nobody to ask, the answer is no: the tools can be added any time.
function Read-Answer {
    Write-Host 'Infrastructure tools: kubectl, helm, k9s, Docker CLI, OpenTofu, sops and age.'
    try { if (Confirm-Yes 'Install them on this devbox?') { '1' } else { '0' } }
    catch {
        Write-Host '==> nobody to ask: leaving out the infrastructure tools (add them with -Infrastructure)'
        '0'
    }
}
$answer = $null
if ($Role -eq 'devbox') {
    $answer = if ($Infrastructure) { '1' } elseif ($NoInfrastructure) { '0' } else { Get-SavedAnswer }
    if (-not $answer) { $answer = Read-Answer }
}

$env:NOWHERE_ROLE = $Role
$env:NOWHERE_INFRASTRUCTURE = $answer

# --- What it will do, and whether to go ahead ----------------------------------------------
& (Join-Path $PSScriptRoot 'helpers/summary.ps1')
if ($Preview) { Write-Host 'This was a preview: nothing was changed.'; exit 0 }
if (-not $Yes -and -not (Confirm-Yes 'Go ahead?')) { Write-Host 'Nothing was changed.'; exit 3 }

# --- Running the steps ------------------------------------------------------------------

function Run([string]$Step) {
    $global:LASTEXITCODE = 0
    & (Join-Path $PSScriptRoot "steps/$Step.ps1")
    if ($LASTEXITCODE -ne 0) { throw "setup stopped at $Step; fix the error above and run it again" }
}
function Only-On([string]$OneRole, [string]$Step) { if ($Role -eq $OneRole) { Run $Step } }

# The numbers are the Linux setup's. The ones missing here are Linux only: winget has
# the tools that Linux gets from vendors or as downloads, and zsh has its own plugins.
Run            03-system-packages       # git, Starship, fzf, ripgrep, nano... from winget
Run            04-uv                    # uv, which manages Python
Run            06-python                # Python, and tools that come as Python packages
Run            08-powershell-modules    # line editing, fzf keys and Windows Update
Only-On server 09-server-banner         # the banner you see when you log in
Run            10-tool-settings         # nano, nvim and btop
Only-On devbox 11-vscode                # VS Code's extensions and font
Run            12-font                  # the font with the prompt's icons
Run            13-shell                 # your PowerShell profile, and your own settings file

Write-Host "==> setup complete ($Role)"
Write-Host 'Welcome to Nowhere.'
