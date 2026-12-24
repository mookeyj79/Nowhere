# What every step shares (dot-sourced, never run): where things are. messages.ps1
# does the printing.
#
#   $Role        devbox, user or server (NOWHERE_ROLE; anything else is server)
#   $RepoRoot    this clone of Nowhere
#   $Config      its config folder
#   $HomeDir     your home folder (the tests move it with NOWHERE_TEST_HOME)
#
# A step ends with "exit 0", or "exit 1" when something in it failed.

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path (Split-Path (Split-Path $PSScriptRoot))
$Config = Join-Path $RepoRoot 'config'
$Role = if ($env:NOWHERE_ROLE -in 'devbox', 'user') { $env:NOWHERE_ROLE } else { 'server' }
$HomeDir = if ($env:NOWHERE_TEST_HOME) { $env:NOWHERE_TEST_HOME } else { $HOME }

. (Join-Path $PSScriptRoot 'messages.ps1')

# The tools this machine gets from one source (helpers/tool-list.ps1 lists the sources)
. (Join-Path $PSScriptRoot 'tool-list.ps1')
function Get-ToolsFrom([string]$Source) {
    @(Get-NowhereToolList -Role $Role -RepoRoot $RepoRoot | Where-Object Source -eq $Source)
}

# Settings files as text with plain line endings, whatever Windows made of them
function Read-Text([string]$Path) {
    if (Test-Path -LiteralPath $Path) { [IO.File]::ReadAllText($Path) -replace "\r", '' }
}
function Write-Text([string]$Path, [string]$Text) {
    $null = [IO.Directory]::CreateDirectory((Split-Path $Path -Parent))
    [IO.File]::WriteAllText($Path, $Text, [Text.UTF8Encoding]::new($false))
}

# Your PowerShell profile, which setup makes Nowhere's startup file
function Get-StartupFile {
    if ($env:NOWHERE_TEST_HOME) { Join-Path $HomeDir 'profile.ps1' } else { $PROFILE.CurrentUserCurrentHost }
}
# Is this text a startup file of Nowhere's?
function Test-StartupFile([string]$Text) { $Text -match "(?m)^\. '.*[\\/]powershell[\\/]profile\.ps1'" }

# Copies $From to $To only when $To isn't there, readable only by you. True when it copied.
function Copy-OwnerOnly([string]$From, [string]$To) {
    if (Test-Path -LiteralPath $To) { return $false }
    New-Item -ItemType Directory -Path (Split-Path $To) -Force | Out-Null
    Copy-Item $From $To
    if ($IsWindows) {
        $acl = Get-Acl -LiteralPath $To
        $acl.SetAccessRuleProtection($true, $false)
        foreach ($rule in @($acl.Access)) { [void]$acl.RemoveAccessRule($rule) }
        $me = [Security.Principal.WindowsIdentity]::GetCurrent().Name
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($me, 'FullControl', 'Allow'))
        Set-Acl -LiteralPath $To -AclObject $acl
    } else {
        & chmod 600 $To
    }
    $true
}
