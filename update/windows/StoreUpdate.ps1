# =============================================================================
#  StoreUpdate.ps1
#
#  The second half of Update-System's Store step: every Microsoft Store app
#  update, found and installed by the Store's own install agent
#  (AppInstallManager.SearchForAllUpdatesAsync, the same search as the Store's
#  "Get updates" button). That covers the apps winget's msstore source cannot
#  match (WhatsApp, To Do, inbox apps such as Photos and Terminal).
#
#  The agent is a WinRT API that PowerShell 7 cannot load, so Update-System runs
#  this file with Windows PowerShell 5.1 (powershell.exe). Keep it 5.1-only
#  syntax.
#
#  Output, per app, once its update has finished:
#    [*] <package name>
#        [!] Error - <reason>      (only when that app fails)
#  Exit codes: 0 done or nothing to update; 1 one or more apps failed or were
#  still running at the timeout; 2 the agent could not be reached, so it asked
#  Windows for an MDM Store update scan instead.
# =============================================================================
param([int]$TimeoutMinutes = 30)
$ErrorActionPreference = 'Stop'

function Write-StoreItem([string]$Name, [string]$Reason) {
    Write-Host -ForegroundColor Green -NoNewline '[*]'
    Write-Host " $Name"
    if ($Reason) {
        Write-Host -ForegroundColor Red -NoNewline '    [!]'
        Write-Host " Error - $Reason"
    }
}

try {
    Add-Type -AssemblyName System.Runtime.WindowsRuntime
    $asTask = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
        $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and
        $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
    } | Select-Object -First 1
    $null = [Windows.ApplicationModel.Store.Preview.InstallControl.AppInstallManager, Windows.ApplicationModel.Store.Preview, ContentType = WindowsRuntime]
    $manager = New-Object Windows.ApplicationModel.Store.Preview.InstallControl.AppInstallManager
    $listType = [System.Collections.Generic.IReadOnlyList[Windows.ApplicationModel.Store.Preview.InstallControl.AppInstallItem]]
    $search = $asTask.MakeGenericMethod($listType).Invoke($null, @($manager.SearchForAllUpdatesAsync()))
    if (-not $search.Wait([TimeSpan]::FromMinutes(5))) { throw 'the update search timed out' }
    $items = @($search.Result)
}
catch {
    Write-Host "  Store install agent failed: $($_.Exception.Message)"
    $scan = Get-CimInstance -Namespace 'root\cimv2\mdm\dmmap' -ClassName 'MDM_EnterpriseModernAppManagement_AppManagement01' |
        Invoke-CimMethod -MethodName UpdateScanMethod
    if ($scan.ReturnValue -ne 0) { Write-Host "  MDM Store update scan returned $($scan.ReturnValue)" }
    exit 2
}

if (-not $items.Count) {
    Write-Host '  No Store updates found'
    exit 0
}
Write-Host "  $($items.Count) Store update(s) queued, waiting for them to finish..."

# The agent installs queued updates on its own; wait until each one ends.
$finished = 'Completed', 'Canceled', 'Error'
$deadline = (Get-Date).AddMinutes($TimeoutMinutes)
do {
    $pending = @($items | Where-Object { "$($_.GetCurrentStatus().InstallState)" -notin $finished })
    if ($pending.Count) { Start-Sleep -Seconds 3 }
} while ($pending.Count -and (Get-Date) -lt $deadline)

$failed = 0
foreach ($item in $items) {
    # Microsoft.WindowsTerminal_8wekyb3d8bbwe -> Microsoft.WindowsTerminal
    $name = $item.PackageFamilyName -replace '_[a-z0-9]{13}$', ''
    if (-not $name) { $name = $item.ProductId }
    $status = $item.GetCurrentStatus()
    $state = "$($status.InstallState)"
    $reason = switch ($state) {
        'Completed' { $null }
        'Error' {
            $hr = if ($status.ErrorCode) { '0x{0:X8}' -f $status.ErrorCode.HResult } else { 'unknown error' }
            "the Store reported $hr"
        }
        'Canceled' { 'canceled' }
        default { "still $state after $TimeoutMinutes minutes; the Store carries on in the background" }
    }
    if ($reason) { $failed++ }
    Write-StoreItem $name $reason
}
if ($failed) { exit 1 }
exit 0
