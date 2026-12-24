# =============================================================================
#  UpdateSystem.ps1  (dot-source it)
#
#  Everything Update-System does, kept apart from the admin-only script so it
#  can be tested with fixture text and mocked commands instead of a real
#  machine. Update-System.ps1 only checks for admin, picks the steps and
#  exits with what Invoke-NowhereUpdate returns.
#
#    Resolve-UpdateSteps -Role -Requested -HaveWinget -HaveStore
#      which steps a run performs, in order: Windows, Winget, Store, Tools,
#      WSL, Modules, DiskCleanup. Nothing requested means every step on a devbox; on a
#      user machine every step but WSL (a family computer has no distro to
#      update; -WSL still runs it); on a server, Windows Update, Tools and Modules,
#      plus Winget when winget exists (WSL is not a server feature and
#      cleanmgr needs Desktop Experience). On every role a bare run has Store
#      only when the Microsoft Store app is installed (servers and LTSC
#      editions have none).
#
#    Invoke-NowhereUpdate -Steps -Role -RepoRoot [-HaveWinget] [-HaveStore]
#                         [-PinIds] [-ModuleDir] [-AlreadyFailed]
#      runs the steps in order and carries on past a failed one, then prints
#      "[*] Update complete" or warns "Update finished with errors (<steps>)".
#      Returns one {Step, Ok} per step run; Update-System exits 1 when any
#      is not Ok, as zsh's update-system does. -AlreadyFailed names what failed
#      before the steps (Nowhere's self-update), so the run fails too.
#
#    Update-NowhereClone -RepoRoot
#      self-update (ADR 0031): fast-forwards the clone to its remote's default
#      branch. Returns {Ok, From}: From is the old commit when the clone moved,
#      and Update-System then starts again on the new version. A clone with your
#      own changes or commits, on another branch or commit, or that isn't a git
#      clone, is left alone, which is Ok. A failed fetch is not.
#
#    Show-NowhereUpdateHint -RepoRoot -From -Role
#      after a self-update: says to reload, and names the setup command when
#      setup, its settings or the list of tools changed. It never runs setup.
#
#    The steps each print their own [*] header and return $true (ok) or
#    $false (failed): Invoke-NowhereWindowsUpdate, Invoke-NowhereWingetUpdate,
#    Invoke-NowhereStoreUpdate, Invoke-NowhereToolsUpdate,
#    Invoke-NowhereWslUpdate, Invoke-NowhereModulesStep and
#    Invoke-NowhereDiskCleanup. As in zsh, anything reported as a failure (a
#    package, a pin, a module, a command's exit code) fails its step. The
#    Store agent's fallback (StoreUpdate.ps1 exit 2) is a warning only.
#
#    ConvertFrom-WingetUpgradeTable -Lines
#      `winget upgrade` output (spinner redraws and all) to {Name, Id}, one
#      per upgradable package. winget has no JSON output for `upgrade`, so the
#      table is cut by the header's column positions (names and ids can hold
#      spaces).
#
#    Invoke-NowhereWingetUpdate -PinIds
#      the Winget step, in two passes (ADR 0023): machine-wide packages here,
#      elevated (Update-WingetSource -Scope machine), then the per-user ones
#      as the user signed in to this session's desktop, unelevated
#      (Invoke-NowhereUserWingetPass). With nobody signed in (SSH) the user
#      pass is skipped with a note. Either pass failing fails the step.
#
#    Invoke-NowhereUserWingetPass -User -PinIds
#      runs WingetUserPass.ps1 as -User with a limited token, through a
#      one-off scheduled task, and prints its output as it comes. The task
#      and its folder under ProgramData are removed afterwards.
#
#    Get-WingetFailureReason -Lines -ExitCode
#      $null when one package's upgrade succeeded (or had nothing applicable),
#      else a one-line reason taken from its output.
#
#    Invoke-NowhereToolsUpdate -Role -RepoRoot
#      the Tools step: uv self update and uv python upgrade, then the steps of
#      setup that install tools at the version Nowhere names
#      (Invoke-NowherePinnedTools).
#
#    Invoke-NowhereUpdateModules -Dir
#      the Modules step's runner: each .ps1 in ~/.config/nowhere/update.d, in name
#      order, in its own pwsh. One module is one tool, named by its file name.
#      It checks for a newer version itself and answers with its exit code:
#      0 updated, 100 already the latest, 101 not installed, anything else
#      failed. Its output is shown only when it fails. Returns $false when a
#      module failed.
# =============================================================================

$script:UpdateStepOrder = 'Windows', 'Winget', 'Store', 'Tools', 'WSL', 'Modules', 'DiskCleanup'

function Resolve-UpdateSteps {
    param(
        [ValidateSet('devbox', 'user', 'server')] [string]$Role = 'server',
        [AllowEmptyCollection()] [string[]]$Requested = @(),
        [bool]$HaveWinget = $true,
        [bool]$HaveStore = $true
    )
    if ($Requested.Count) { return @($script:UpdateStepOrder | Where-Object { $_ -in $Requested }) }
    $want = if ($Role -eq 'server') { @('Windows', 'Tools', 'Modules') + @(if ($HaveWinget) { 'Winget' }) }
            elseif ($Role -eq 'user') { @($script:UpdateStepOrder | Where-Object { $_ -ne 'WSL' }) }
            else { $script:UpdateStepOrder }
    $want = @($want | Where-Object { $_ -ne 'Store' }) + @(if ($HaveStore) { 'Store' })
    @($script:UpdateStepOrder | Where-Object { $_ -in $want })
}

# winget redraws its spinner with carriage returns; keep only the final redraw.
function Get-WingetCleanLine([string]$Line) { ($Line -split "`r")[-1].Trim() }

function ConvertFrom-WingetUpgradeTable {
    param([AllowEmptyCollection()] [AllowNull()] [string[]]$Lines = @())
    $clean = @($Lines | ForEach-Object { Get-WingetCleanLine $_ })
    $hdr = $clean | Where-Object { $_ -match '^Name\s+Id\s+Version\s+Available' } | Select-Object -First 1
    if (-not $hdr) { return }
    $idCol = $hdr.IndexOf('Id')
    $verCol = $hdr.IndexOf('Version')
    $slice = {
        param($l, $from, $to)
        if ($l.Length -le $from) { return '' }
        $l.Substring($from, [Math]::Min($to, $l.Length) - $from).Trim()
    }
    $inTable = $false
    foreach ($line in $clean) {
        if ($line -eq $hdr) { $inTable = $true; continue }
        if (-not $inTable -or $line -match '^-+$' -or -not $line) { continue }
        if ($line -match '^\d+ upgrades? available' -or $line -match 'have pins that prevent upgrade') { break }
        $id = & $slice $line $idCol $verCol
        if (-not $id) { continue }
        [pscustomobject]@{ Name = (& $slice $line 0 $idCol); Id = $id }
    }
}

function Get-WingetFailureReason {
    param([AllowEmptyCollection()] [AllowNull()] [string[]]$Lines = @(), [int]$ExitCode)
    # -1978335189 = "no applicable upgrade": --include-unknown version-mismatch
    # noise (e.g. Ubisoft Connect). Not a failure.
    if ($ExitCode -eq 0 -or $ExitCode -eq -1978335189) { return $null }
    [string[]]$out = @($Lines | ForEach-Object { Get-WingetCleanLine $_ } | Where-Object { $_ })
    # The reason starts at the first error-looking line; take it plus up to two
    # following lines and fold them into one (e.g. "An unexpected error occurred...
    # Download request status is not success. 0x80190193 : Forbidden (403).").
    $first = [array]::FindIndex($out, [Predicate[string]] { param($l) $l -match 'fail|error|forbidden|0x[0-9a-f]{8}' })
    if ($first -lt 0) { return "exit code $ExitCode" }
    $out[$first..([Math]::Min($first + 2, $out.Count - 1))] -join ' '
}

# The tools Nowhere names a version of: the same steps setup runs. Each step
# reports what it could not do and exits 1. $true when everything is in place.
function Invoke-NowherePinnedTools {
    param(
        [ValidateSet('devbox', 'user', 'server')] [string]$Role = 'server',
        [Parameter(Mandatory)] [string]$RepoRoot
    )
    $env:NOWHERE_ROLE = $Role      # how a step knows its role
    $steps = @('08-powershell-modules')
    if (Get-Command uv -ErrorAction SilentlyContinue) { $steps = @('06-python') + $steps }
    else { Write-Host 'uv not found, skipping Python (run setup)' }
    $ok = $true
    foreach ($step in $steps) {
        $global:LASTEXITCODE = 0
        try { & (Join-Path $RepoRoot "setup/windows/steps/$step.ps1") | Out-Host }
        catch { Write-Warning "${step}: $_"; $ok = $false }
        if ($LASTEXITCODE -ne 0) { $ok = $false }
    }
    $ok
}

function Invoke-NowhereToolsUpdate {
    param(
        [ValidateSet('devbox', 'user', 'server')] [string]$Role = 'server',
        [Parameter(Mandatory)] [string]$RepoRoot
    )
    $ok = $true
    if (Get-Command uv -CommandType Application -ErrorAction SilentlyContinue) {
        uv self update | Out-Host
        if ($LASTEXITCODE -ne 0) { Write-Warning 'uv self update failed'; $ok = $false }
        uv python upgrade | Out-Host
        if ($LASTEXITCODE -ne 0) { Write-Warning 'uv python upgrade failed'; $ok = $false }
    } else {
        Write-Host 'uv not found, skipping uv self update (run setup)'
    }
    if (-not (Invoke-NowherePinnedTools -Role $Role -RepoRoot $RepoRoot)) { $ok = $false }
    $ok
}

$script:UpdateModuleLatest = 100
$script:UpdateModuleAbsent = 101

function Invoke-NowhereUpdateModules {
    param([string]$Dir = (Join-Path $HOME '.config/nowhere/update.d'))
    if (-not (Test-Path -LiteralPath $Dir -PathType Container)) { return $true }
    $pwsh = (Get-Process -Id $PID).Path
    $ok = $true
    foreach ($mod in Get-ChildItem -LiteralPath $Dir -Filter '*.ps1' -File | Sort-Object Name) {
        Write-Host -ForegroundColor Green -NoNewline '[*]'
        Write-Host -NoNewline " Updating $($mod.BaseName)..."
        $out = & $pwsh -NoProfile -NonInteractive -File $mod.FullName 2>&1 | ForEach-Object { "$_" }
        $rc = $LASTEXITCODE
        if ($rc -eq 0) { Write-Host 'done.' }
        elseif ($rc -eq $script:UpdateModuleLatest) { Write-Host 'Already latest.' }
        elseif ($rc -eq $script:UpdateModuleAbsent) { Write-Host 'Not installed.' }
        else {
            Write-Host "failed (exit $rc)."
            $out | ForEach-Object { Write-Host "    $_" }
            $ok = $false
        }
    }
    $ok
}

# --- Nowhere itself -----------------------------------------------------------

# `git fetch` without prompts, given up after 30 seconds. $true when it worked.
function Invoke-NowhereFetch([string]$RepoRoot) {
    $prompt = $env:GIT_TERMINAL_PROMPT
    $git = (Get-Command git -CommandType Application | Select-Object -First 1).Source
    try {
        $env:GIT_TERMINAL_PROMPT = '0'
        $p = Start-Process $git -ArgumentList '-C', "`"$RepoRoot`"", 'fetch', '--quiet', 'origin' -NoNewWindow -PassThru
        $null = $p.Handle   # without this, ExitCode can come back empty
        if ($p.WaitForExit(30000)) { return $p.ExitCode -eq 0 }
        $p.Kill($true)
        $false
    } finally { $env:GIT_TERMINAL_PROMPT = $prompt }
}

function Update-NowhereClone {
    param([Parameter(Mandatory)] [string]$RepoRoot)
    $answer = { param($Ok, $From) [pscustomobject]@{ Ok = $Ok; From = $From } }
    Write-UpdateHeader 'Updating Nowhere...'
    # the clone itself, not a repository that happens to hold the folder: there,
    # the prefix is the folder's path inside it
    $prefix = 'none'
    if (Get-Command git -CommandType Application -ErrorAction SilentlyContinue) {
        $prefix = "$(git -C $RepoRoot rev-parse --show-prefix 2> $null)"
        if ($LASTEXITCODE -ne 0) { $prefix = 'none' }
    }
    if ($prefix) {
        Write-Host "Left as it is: $RepoRoot is not a git clone"
        return & $answer $true
    }
    $upstream = git -C $RepoRoot symbolic-ref --quiet --short refs/remotes/origin/HEAD
    if (-not $upstream) {
        Write-Host "Left as it is: $RepoRoot has no default branch to follow"
        return & $answer $true
    }
    $default = $upstream -replace '^origin/', ''
    if ((git -C $RepoRoot symbolic-ref --quiet --short HEAD) -cne $default) {
        Write-Host "Left as it is: $RepoRoot is not on $default"
        return & $answer $true
    }
    if (-not (Invoke-NowhereFetch $RepoRoot)) {
        Write-Warning 'Could not check for a newer Nowhere, so this run uses the one you have'
        return & $answer $false
    }
    $count = [int](git -C $RepoRoot rev-list --count "HEAD..$upstream")
    if ($count -eq 0) {
        Write-Host 'Already the latest'
        return & $answer $true
    }
    $ahead = [int](git -C $RepoRoot rev-list --count "$upstream..HEAD")
    git -C $RepoRoot -c core.fileMode=false diff --quiet HEAD --
    if ($LASTEXITCODE -ne 0 -or $ahead -gt 0) {
        Write-Host "Left as it is: there is a newer version, but $RepoRoot has your own changes. To update it: git -C '$RepoRoot' pull"
        return & $answer $true
    }
    $old = git -C $RepoRoot rev-parse HEAD
    git -C $RepoRoot -c core.fileMode=false merge --ff-only --quiet $upstream | Out-Host
    if ($LASTEXITCODE -ne 0) {
        Write-Warning "Could not update $RepoRoot, so this run uses the version you have"
        return & $answer $false
    }
    $commits = if ($count -eq 1) { '1 commit' } else { "$count commits" }
    Write-Host "Updated $(git -C $RepoRoot rev-parse --short $old) -> $(git -C $RepoRoot rev-parse --short HEAD) ($commits)"
    & $answer $true $old
}

function Show-NowhereUpdateHint {
    param(
        [Parameter(Mandatory)] [string]$RepoRoot,
        [Parameter(Mandatory)] [string]$From,
        [ValidateSet('devbox', 'user', 'server')] [string]$Role = 'server'
    )
    Write-UpdateHeader 'Nowhere was updated: run reload, or open a new terminal'
    $before = @(((git -C $RepoRoot show "${From}:tools.json") -join "`n" | ConvertFrom-Json).tools.name)
    $now = @((Get-Content (Join-Path $RepoRoot 'tools.json') -Raw | ConvertFrom-Json).tools.name)
    git -C $RepoRoot diff --quiet $From HEAD -- setup/windows config
    if ($LASTEXITCODE -ne 0 -or ($now | Where-Object { $_ -notin $before })) {
        Write-Host "Its setup changed too. To get what is new: pwsh -File '$(Join-Path $RepoRoot 'setup/windows/setup.ps1')' $Role"
    }
}

# --- The steps ----------------------------------------------------------------

function Write-UpdateHeader([string]$Text) {
    Write-Host -ForegroundColor Green -NoNewline '[*]'
    Write-Host " $Text"
}

# The Microsoft Store app is missing on servers and LTSC editions. Get-AppxPackage
# is asked through Windows PowerShell, where the Appx module loads natively.
function Test-MicrosoftStore {
    if (-not (Get-Command powershell.exe -ErrorAction SilentlyContinue)) { return $false }
    & powershell.exe -NoProfile -NonInteractive -Command 'if (Get-AppxPackage -Name Microsoft.WindowsStore) { exit 0 } else { exit 1 }' 2>$null
    $LASTEXITCODE -eq 0
}

# Self-updating apps winget should never touch. Pinned automatically if installed.
# Override without editing: set WINGET_PIN_IDS to a comma-separated list of winget IDs.
function Get-WingetPinIds {
    if ($env:WINGET_PIN_IDS) { return @($env:WINGET_PIN_IDS -split '[,;\s]+' | Where-Object { $_ }) }
    'Valve.Steam', 'EpicGames.EpicGamesLauncher', 'Blizzard.BattleNet', 'Ubisoft.Connect',
    'GOG.Galaxy', 'Discord.Discord', 'SlackTechnologies.Slack'
}

# Upgrades one winget source package by package, printing each app as it is processed:
#   [*] AppName
#       [!] Error - <reason>        (only when that app fails)
# Output is captured per app so a failure is reported right under its own app
# instead of at the end. -Scope (user or machine) limits it to packages
# installed in that scope. $false when any app failed.
function Update-WingetSource {
    param([Parameter(Mandatory)][string]$Source, [ValidateSet('', 'user', 'machine')][string]$Scope = '')
    $ok = $true
    $scopeArgs = @(if ($Scope) { '--scope', $Scope })
    $table = winget upgrade --source $Source @scopeArgs --include-unknown --accept-source-agreements --disable-interactivity 2>$null
    foreach ($pkg in @(ConvertFrom-WingetUpgradeTable -Lines $table)) {
        Write-Host -ForegroundColor Green -NoNewline "[*]"
        Write-Host " $($pkg.Name)"
        $out = winget upgrade --id $pkg.Id --source $Source @scopeArgs --include-unknown `
            --accept-source-agreements --accept-package-agreements --silent --disable-interactivity 2>&1 |
            ForEach-Object { "$_" }
        $reason = Get-WingetFailureReason -Lines $out -ExitCode $LASTEXITCODE
        if ($reason) {
            Write-Host -ForegroundColor Red -NoNewline "    [!]"
            Write-Host " Error - $reason"
            $ok = $false
        }
    }
    $ok
}

# Pins the self-updating apps that are installed, so they drop out of the
# upgrade list. winget keeps pins per user, so each pass pins for itself.
# Silent unless something gets pinned or a pin fails.
function Add-WingetPins {
    param([AllowEmptyCollection()] [string[]]$PinIds = @())
    $ok = $true
    $pinned = winget pin list --accept-source-agreements 2>$null | Out-String
    foreach ($id in $PinIds) {
        if ($pinned -match [regex]::Escape($id)) { continue }
        winget list --id $id --exact --accept-source-agreements 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) { continue }   # not installed
        winget pin add --id $id --exact --accept-source-agreements 2>&1 | Out-Null
        if ($LASTEXITCODE -eq 0) { Write-Host "  Pinned $id" } else { Write-Warning "Could not pin $id"; $ok = $false }
    }
    $ok
}

# The user signed in to the desktop of the session Update-System runs in: the owner of
# that session's explorer.exe, as DOMAIN\user. That is who owns the per-user
# apps, even when elevation went through another (admin) account. $null when
# the session has no desktop (SSH, a service).
function Get-NowhereDesktopUser {
    $session = (Get-Process -Id $PID).SessionId
    $shell = Get-CimInstance Win32_Process -Filter "Name = 'explorer.exe' AND SessionId = $session" -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if (-not $shell) { return $null }
    $owner = Invoke-CimMethod -InputObject $shell -MethodName GetOwner -ErrorAction SilentlyContinue
    if (-not $owner -or $owner.ReturnValue -ne 0 -or -not $owner.User) { return $null }
    if ($owner.Domain) { "$($owner.Domain)\$($owner.User)" } else { $owner.User }
}

# Prints the complete lines of the user pass's log from line -From on, colored
# as the elevated pass colors its own, and returns how many lines are shown.
# The log is read with sharing, as the user pass may be writing to it.
function Show-UserPassLog {
    param([Parameter(Mandatory)][string]$Log, [int]$From = 0)
    if (-not (Test-Path -LiteralPath $Log)) { return $From }
    try {
        $stream = [IO.File]::Open($Log, 'Open', 'Read', 'ReadWrite')
        try { $text = (New-Object IO.StreamReader($stream, [Text.Encoding]::UTF8)).ReadToEnd() }
        finally { $stream.Dispose() }
    } catch { return $From }
    $lines = $text -split "`r?`n"
    $complete = $lines.Count - 1   # the last piece has no newline yet (or is empty)
    for ($i = $From; $i -lt $complete; $i++) {
        $line = $lines[$i]
        if ($line -match '^(\s*)(\[\*\]|\[!\])(.*)$') {
            $color = if ($Matches[2] -eq '[*]') { 'Green' } else { 'Red' }
            Write-Host -NoNewline $Matches[1]
            Write-Host -ForegroundColor $color -NoNewline $Matches[2]
            Write-Host $Matches[3]
        } else { Write-Host $line }
    }
    [Math]::Max($From, $complete)
}

# Runs WingetUserPass.ps1 as -User, unelevated, and waits for it. An elevated
# process can't drop its own rights, so the pass runs as a one-off scheduled
# task with an interactive, limited-rights principal: it starts at once in the
# user's own logon session, needs no password and shows no UAC prompt. The pass
# and its log live in a folder under ProgramData that -User may write to, as
# an admin's own temp folder is out of a standard user's reach.
function Invoke-NowhereUserWingetPass {
    param(
        [Parameter(Mandatory)][string]$User,
        [AllowEmptyCollection()] [string[]]$PinIds = @(),
        [string]$Root = (Join-Path $env:ProgramData 'Nowhere'),
        [int]$TimeoutMinutes = 120,
        [int]$PollSeconds = 1
    )
    $id = [guid]::NewGuid().ToString('N')
    $dir = Join-Path $Root "user-pass-$id"
    $log = Join-Path $dir 'pass.log'
    $done = Join-Path $dir 'pass.done'
    $task = @{ TaskName = "WingetUserPass-$id"; TaskPath = '\Nowhere\' }
    $ok = $false
    try {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'UpdateSystem.ps1'), (Join-Path $PSScriptRoot 'WingetUserPass.ps1') -Destination $dir
        icacls $dir /grant "${User}:(OI)(CI)M" | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "could not let $User write to $dir" }

        $pwsh = (Get-Process -Id $PID).Path
        $argLine = '-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "{0}" -Log "{1}" -Done "{2}" -PinIds "{3}"' -f
            (Join-Path $dir 'WingetUserPass.ps1'), $log, $done, ($PinIds -join ',')
        $action = New-ScheduledTaskAction -Execute $pwsh -Argument $argLine
        $principal = New-ScheduledTaskPrincipal -UserId $User -LogonType Interactive -RunLevel Limited
        $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
            -ExecutionTimeLimit (New-TimeSpan -Minutes $TimeoutMinutes)
        Register-ScheduledTask @task -Action $action -Principal $principal -Settings $settings -Force | Out-Null
        Start-ScheduledTask @task

        $started = Get-Date
        $shown = 0
        $elapsed = 0
        while (-not (Test-Path -LiteralPath $done)) {
            $shown = Show-UserPassLog -Log $log -From $shown
            $elapsed = ((Get-Date) - $started).TotalSeconds
            # A task that is no longer running and wrote no result has died.
            if ($elapsed -ge 15 -and "$((Get-ScheduledTask @task).State)" -notin 'Running', 'Queued') { break }
            if ($elapsed -ge $TimeoutMinutes * 60) {
                Stop-ScheduledTask @task
                Write-Warning "The per-user winget pass was still running after $TimeoutMinutes minutes; stopped it"
                break
            }
            Start-Sleep -Seconds $PollSeconds
        }
        $shown = Show-UserPassLog -Log $log -From $shown
        if (Test-Path -LiteralPath $done) {
            $ok = (Get-Content -LiteralPath $done -Raw).Trim() -eq '0'
        } elseif ($elapsed -lt $TimeoutMinutes * 60) {
            Write-Warning "The per-user winget pass ended without a result (task result $((Get-ScheduledTaskInfo @task).LastTaskResult))"
        }
    } catch {
        Write-Warning "Could not run the per-user winget pass as ${User}: $_"
        $ok = $false
    } finally {
        Unregister-ScheduledTask @task -Confirm:$false -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
    }
    $ok
}

function Invoke-NowhereWindowsUpdate {
    Write-UpdateHeader 'Updating Windows...'
    $ok = $true
    try {
        if (-not (Get-Module -ListAvailable PSWindowsUpdate)) {
            Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force | Out-Null
            Set-PSRepository -Name PSGallery -InstallationPolicy Trusted
            Install-Module PSWindowsUpdate -Force -Confirm:$false | Out-Null
        }
        Import-Module PSWindowsUpdate
        Add-WUServiceManager -ServiceID "7971f918-a847-4430-9279-4a52d1efe18d" -Confirm:$false | Out-Null

        $results  = @(Install-WindowsUpdate -MicrosoftUpdate -AcceptAll -IgnoreReboot -Confirm:$false)
        $results += @(Install-WindowsUpdate -MicrosoftUpdate -UpdateType Driver -AcceptAll -IgnoreReboot -Confirm:$false)
        $results | Select-Object Title, Result | Format-Table -AutoSize | Out-Host
        if ($results | Where-Object { "$($_.Result)" -eq 'Failed' }) { Write-Warning 'Some Windows updates failed'; $ok = $false }
    } catch {
        Write-Warning "Windows Update failed: $_"
        $ok = $false
    }
    Write-Host -NoNewline "`n"
    $ok
}

function Invoke-NowhereWingetUpdate {
    param([string[]]$PinIds = (Get-WingetPinIds))
    Write-UpdateHeader 'Updating Applications...'
    $ok = Add-WingetPins -PinIds $PinIds

    # Preview table: what is about to be updated. The [*] lines below are what is
    # being worked on right now.
    winget upgrade | Out-Host
    Write-Host ""

    # Machine-wide packages, here and elevated.
    if (-not (Update-WingetSource -Source winget -Scope machine)) { $ok = $false }

    # Per-user packages, as their owner and unelevated: an elevated winget
    # skips them, installs a second copy, or meets an installer that refuses
    # to run as admin.
    $user = Get-NowhereDesktopUser
    if (-not $user) {
        Write-Host "  No one is signed in to this session's desktop; skipping per-user apps"
    } else {
        Write-Host "  Per-user apps for ${user}:"
        if (-not (Invoke-NowhereUserWingetPass -User $user -PinIds $PinIds)) { $ok = $false }
    }
    Write-Host -NoNewline "`n"
    $ok
}

function Invoke-NowhereStoreUpdate {
    param([bool]$HaveStore = $true, [bool]$HaveWinget = $true)
    Write-UpdateHeader 'Updating Microsoft Store apps...'
    $ok = $true
    if (-not $HaveStore) {
        Write-Host "  Microsoft Store is not installed, skipping"
    }
    else {
        # winget's msstore source names each app it upgrades, but it only knows
        # the apps it can match to a Store listing.
        if ($HaveWinget -and ((winget source list 2>$null) -match 'msstore')) {
            if (-not (Update-WingetSource -Source msstore)) { $ok = $false }
        }
        # The Store's own install agent finds the rest (WhatsApp, To Do, inbox
        # apps): the same list as the Store's "Get updates" button. It is a
        # WinRT API, so it runs in Windows PowerShell. Exit 2 is its fallback
        # to an MDM scan: a warning, not a failure.
        & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass `
            -File (Join-Path $PSScriptRoot 'StoreUpdate.ps1') | Out-Host
        if ($LASTEXITCODE -eq 2) { Write-Warning "Store install agent unavailable; asked Windows to scan for Store updates instead" }
        elseif ($LASTEXITCODE -ne 0) { $ok = $false }
    }
    Write-Host -NoNewline "`n"
    $ok
}

function Invoke-NowhereWslUpdate {
    Write-UpdateHeader 'Updating WSL...'
    $ok = $true
    wsl.exe --update | Out-Host
    if ($LASTEXITCODE -ne 0) { Write-Warning 'wsl --update failed'; $ok = $false }
    wsl.exe --user root -- bash -lc "apt update && apt upgrade -y" | Out-Host
    if ($LASTEXITCODE -ne 0) { Write-Warning 'WSL apt upgrade failed'; $ok = $false }
    Write-Host -NoNewline "`n"
    $ok
}

# The header shows only when there is a module to run, as in zsh.
function Invoke-NowhereModulesStep {
    param([string]$Dir = (Join-Path $HOME '.config/nowhere/update.d'))
    if (-not (Get-ChildItem -LiteralPath $Dir -Filter '*.ps1' -File -ErrorAction SilentlyContinue)) { return $true }
    Write-UpdateHeader 'Running update modules...'
    $ok = Invoke-NowhereUpdateModules -Dir $Dir
    if (-not $ok) { Write-Warning 'An update module failed' }
    Write-Host -NoNewline "`n"
    $ok
}

function Invoke-NowhereDiskCleanup {
    Write-UpdateHeader 'Cleaning Disk...'
    $ok = $true
    $sageId    = 99
    $sageName  = ('StateFlags{0:0000}' -f $sageId)
    $volCaches = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches'
    # Excludes Downloads, Previous Installations (windows.old), ESD install files,
    # and Recycle Bin - those delete things you probably want kept.
    $categories = @(
        'Active Setup Temp Folders','BranchCache','D3D Shader Cache','Delivery Optimization Files',
        'Diagnostic Data Viewer database files','Downloaded Program Files','Internet Cache Files',
        'Memory Dump Files','Offline Pages Files','Old ChkDsk Files','RetailDemo Offline Content',
        'Setup Log Files','System error memory dump files','System error minidump files',
        'Temporary Files','Temporary Setup Files','Temporary Sync Files','Thumbnail Cache',
        'Update Cleanup','Upgrade Discarded Files','User file versions','Windows Defender',
        'Windows Error Reporting Archive Files','Windows Error Reporting Queue Files',
        'Windows Error Reporting System Archive Files','Windows Error Reporting System Queue Files',
        'Windows Upgrade Log Files'
    )
    try {
        foreach ($cat in $categories) {
            $key = "$volCaches\$cat"   # not Join-Path: that fails where there is no HKLM drive
            if (Test-Path -LiteralPath $key) {
                New-ItemProperty -LiteralPath $key -Name $sageName -PropertyType DWord -Value 2 -Force | Out-Null
            }
        }
        Start-Process cleanmgr.exe -ArgumentList "/sagerun:$sageId" -Wait -WindowStyle Hidden
    } catch {
        Write-Warning "Disk Cleanup failed: $_"
        $ok = $false
    }
    # uv's cache of entries nothing uses any more, as on Linux.
    if (Get-Command uv -ErrorAction SilentlyContinue) {
        uv cache prune | Out-Host
        if ($LASTEXITCODE -ne 0) { Write-Warning 'uv cache prune failed'; $ok = $false }
    }
    $ok
}

# --- The run --------------------------------------------------------------------

function Invoke-NowhereUpdate {
    param(
        [AllowEmptyCollection()] [string[]]$Steps = @(),
        [ValidateSet('devbox', 'user', 'server')] [string]$Role = 'server',
        [Parameter(Mandatory)] [string]$RepoRoot,
        [bool]$HaveWinget = $true,
        [bool]$HaveStore = $true,
        [string[]]$PinIds = (Get-WingetPinIds),
        [string]$ModuleDir = (Join-Path $HOME '.config/nowhere/update.d'),
        [AllowEmptyCollection()] [string[]]$AlreadyFailed = @()
    )
    $run = @{
        Windows     = { Invoke-NowhereWindowsUpdate }
        Winget      = { Invoke-NowhereWingetUpdate -PinIds $PinIds }
        Store       = { Invoke-NowhereStoreUpdate -HaveStore $HaveStore -HaveWinget $HaveWinget }
        Tools       = { Invoke-NowhereToolsUpdate -Role $Role -RepoRoot $RepoRoot }
        WSL         = { Invoke-NowhereWslUpdate }
        Modules     = { Invoke-NowhereModulesStep -Dir $ModuleDir }
        DiskCleanup = { Invoke-NowhereDiskCleanup }
    }
    $results = @($AlreadyFailed | ForEach-Object { [pscustomobject]@{ Step = $_; Ok = $false } })
    $results += foreach ($step in $Steps) {
        # A step answers with one bool; anything else it lets through is shown.
        $ok = $null
        try {
            & $run[$step] | ForEach-Object { if ($_ -is [bool]) { $ok = $_ } else { $_ | Out-Host } }
        } catch {
            Write-Warning "$step step failed: $_"
            $ok = $false
        }
        [pscustomobject]@{ Step = $step; Ok = ($ok -eq $true) }
    }
    $failed = @($results | Where-Object { -not $_.Ok } | ForEach-Object Step)
    if ($failed.Count) { Write-Warning "Update finished with errors ($($failed -join ', '))" }
    else { Write-UpdateHeader 'Update complete' }
    @($results)
}
