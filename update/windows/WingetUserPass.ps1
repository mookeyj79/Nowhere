# =============================================================================
#  WingetUserPass.ps1
#
#  The per-user half of Update-System's Winget step (ADR 0023). The elevated
#  Update-System copies this file, UpdateSystem.ps1 and messages.ps1 into a folder the user
#  can write to and runs it there as the user signed in to the desktop, with a
#  limited token (Invoke-NowhereUserWingetPass). It pins the self-updating
#  apps in that user's own pin list, then upgrades the packages installed for
#  that user (winget upgrade --scope user), package by package.
#
#  Its output goes to -Log, one line at a time, in the elevated pass's format:
#    [*] Updating <app>...done.
#    [X] Updating <app>...failed: <reason>
#  When it has finished it writes its result to -Done: 0 every app upgraded
#  (or nothing to do), 1 something failed.
# =============================================================================
param(
    [Parameter(Mandatory)] [string]$Log,
    [Parameter(Mandatory)] [string]$Done,
    [string]$PinIds = ''
)

$env:NOWHERE_LIVE = '0'        # whole lines only: they go to a file
. (Join-Path $PSScriptRoot 'UpdateSystem.ps1')

$ok = $false
$line = ''
try {
    & {
        if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
            Warn 'winget is not installed for this user, so their apps are skipped'
            return $true
        }
        $passOk = Add-WingetPins -PinIds @($PinIds -split ',' | Where-Object { $_ })
        if (-not (Update-WingetSource -Source winget -Scope user)) { $passOk = $false }
        $passOk
    } *>&1 | ForEach-Object {
        if ($_ -is [bool]) { $ok = $_ }
        elseif ($_ -is [System.Management.Automation.InformationRecord] -and
                $_.MessageData -is [System.Management.Automation.HostInformationMessage]) {
            # Write-Host -NoNewline pieces make up one line.
            $line += $_.MessageData.Message
            if (-not $_.MessageData.NoNewLine) { Add-Content -LiteralPath $Log -Value $line; $line = '' }
        }
        elseif ($_ -is [System.Management.Automation.WarningRecord]) { Add-Content -LiteralPath $Log -Value "[!] $($_.Message)" }
        else { Add-Content -LiteralPath $Log -Value "$line$_"; $line = '' }
    }
    if ($line) { Add-Content -LiteralPath $Log -Value $line }
} catch {
    Add-Content -LiteralPath $Log -Value "[X] $_"
    $ok = $false
}
Set-Content -LiteralPath $Done -Value $(if ($ok) { '0' } else { '1' })
