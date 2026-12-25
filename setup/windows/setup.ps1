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
#   -Debug               also show what each command prints
#
# What each command prints is in %LOCALAPPDATA%\nowhere\install.log.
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
$DebugPreference = 'SilentlyContinue'        # -Debug is ours, not every cmdlet's
$env:NOWHERE_LOG = $null
$env:NOWHERE_DEBUG = if ($PSBoundParameters['Debug']) { '1' }
. (Join-Path $PSScriptRoot 'helpers/messages.ps1')
if (($Infrastructure -or $NoInfrastructure) -and $Role -ne 'devbox') { Fail '-Infrastructure and -NoInfrastructure are for a devbox'; exit 1 }
if ($Infrastructure -and $NoInfrastructure) { Fail 'Pick one of -Infrastructure and -NoInfrastructure'; exit 1 }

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
    Say 'Infrastructure tools: kubectl, helm, k9s, Docker CLI, OpenTofu, sops and age'
    try { if (Confirm-Yes 'Install them on this devbox?') { '1' } else { '0' } }
    catch {
        Warn 'Nobody to ask, so the infrastructure tools are left out (-Infrastructure adds them)'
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
if ($Preview) { Say 'This was a preview: nothing was changed'; exit 0 }
try { $go = $Yes -or (Confirm-Yes 'Go ahead?') } catch { Fail "$_"; exit 1 }
if (-not $go) { Say 'Nothing was changed'; exit 3 }
Open-Log install "setup $Role"

# --- Running the steps ------------------------------------------------------------------

function Step([string]$Name, [string]$Title) {
    try { Invoke-Step $Title (Join-Path $PSScriptRoot "steps/$Name.ps1"); $ok = $LASTEXITCODE -eq 0 }
    catch { Fail "$_"; $ok = $false }
    if (-not $ok) { Fail "Setup stopped at $Name. Fix the error above and run it again"; Show-Log; exit 1 }
}
function Only-On([string]$OneRole, [string]$Name, [string]$Title) { if ($Role -eq $OneRole) { Step $Name $Title } }

# The numbers are the Linux setup's. The ones missing here are Linux only: winget has
# the tools that Linux gets from vendors or as downloads, and zsh has its own plugins.
Step           03-system-packages     'System packages'     # git, Starship, fzf, ripgrep, nano... from winget
Step           04-uv                  uv                    # uv, which manages Python
Step           06-python              Python                # Python, and tools that come as Python packages
Step           08-powershell-modules  'PowerShell modules'  # line editing, fzf keys and Windows Update
Only-On server 09-server-banner       'Login banner'        # the banner you see when you log in
Step           10-tool-settings       'Tool settings'       # nano, nvim and btop
Only-On devbox 11-vscode              'VS Code'             # VS Code's extensions and font
Step           12-font                Font                  # the font with the prompt's icons
Step           13-shell               Shell                 # your PowerShell profile, and your own settings file

Say "Welcome to Nowhere. This machine is set up ($Role)"
Say 'Open a new PowerShell 7 terminal to start using it'
Show-Log
