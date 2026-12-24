# Turns Nowhere on:
#   $PROFILE                       the startup file: your role, and a line that loads
#                                  powershell/profile.ps1 from this clone. A different
#                                  profile is backed up beside it first
#   ~\.config\nowhere\local.ps1    your own settings for this machine, readable only
#                                  by you. Written once, never changed again
. (Join-Path $PSScriptRoot '../helpers/common.ps1')

# --- Startup file -------------------------------------------------------------------
$file = if ($env:NOWHERE_TEST_HOME) { Join-Path $HomeDir 'profile.ps1' } else { $PROFILE.CurrentUserCurrentHost }
$lines = @("# Written by Nowhere's setup. Your own settings go in ~\.config\nowhere\local.ps1.", "`$env:NOWHERE_ROLE = '$Role'")
if ($Role -eq 'devbox') { $lines += "`$env:NOWHERE_INFRASTRUCTURE = '$(if ($env:NOWHERE_INFRASTRUCTURE -eq '0') { 0 } else { 1 })'" }
$lines += ". '$((Join-Path $RepoRoot 'powershell/profile.ps1') -replace "'", "''")'"
$wanted = $lines -join "`n"
$current = Read-Text $file
if ($null -eq $current -or $current.TrimEnd() -ne $wanted) {
    if ($null -ne $current) {
        $backup = "$file.bak-$(Get-Date -Format 'yyyyMMddHHmmss')"
        Move-Item -LiteralPath $file -Destination $backup
        Step "existing profile backed up to $backup"
    }
    Write-Text $file "$wanted`n"
    Step "wrote $file"
}

# --- Your own settings ----------------------------------------------------------------
$local = Join-Path $HomeDir '.config/nowhere/local.ps1'
if (Copy-OwnerOnly (Join-Path $RepoRoot 'powershell/local.ps1.example') $local) { Step "seeded $local (owner-only)" }
exit 0
