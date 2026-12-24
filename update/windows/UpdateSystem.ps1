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
#      "Update complete" or "Update finished with errors (<steps>)".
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

# What it prints and logs. The per-user winget pass has a copy beside this file.
$messages = Join-Path $PSScriptRoot 'messages.ps1'
if (-not (Test-Path -LiteralPath $messages)) { $messages = Join-Path $PSScriptRoot '../../setup/windows/helpers/messages.ps1' }
. $messages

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
    $steps = [ordered]@{}
    if (Get-Command uv -ErrorAction SilentlyContinue) { $steps['06-python'] = 'Python' }
    else { Warn 'uv not found, so Python is skipped (run setup)' }
    $steps['08-powershell-modules'] = 'PowerShell modules'
    $ok = $true
    foreach ($step in $steps.Keys) {
        try { Invoke-Step $steps[$step] (Join-Path $RepoRoot "setup/windows/steps/$step.ps1") }
        catch { Fail "$($steps[$step]): $_"; $ok = $false }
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
        if (-not (Invoke-Logged 'Updating uv' { uv self update })) { $ok = $false }
        if (-not (Invoke-Logged "Updating uv's Python" { uv python upgrade })) { $ok = $false }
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
        if (-not (Invoke-Logged -Module "Updating $($mod.BaseName)" { & $pwsh -NoProfile -NonInteractive -File $mod.FullName })) { $ok = $false }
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
    # the clone itself, not a repository that happens to hold the folder: there,
    # the prefix is the folder's path inside it
    $prefix = 'none'
    if (Get-Command git -CommandType Application -ErrorAction SilentlyContinue) {
        $prefix = "$(git -C $RepoRoot rev-parse --show-prefix 2> $null)"
        if ($LASTEXITCODE -ne 0) { $prefix = 'none' }
    }
    if ($prefix) {
        Warn "Nowhere left as it is: $RepoRoot is not a git clone"
        return & $answer $true
    }
    $upstream = git -C $RepoRoot symbolic-ref --quiet --short refs/remotes/origin/HEAD
    if (-not $upstream) {
        Warn "Nowhere left as it is: $RepoRoot has no default branch to follow"
        return & $answer $true
    }
    $default = $upstream -replace '^origin/', ''
    if ((git -C $RepoRoot symbolic-ref --quiet --short HEAD) -cne $default) {
        Warn "Nowhere left as it is: $RepoRoot is not on $default"
        return & $answer $true
    }
    if (-not (Invoke-NowhereFetch $RepoRoot)) {
        Fail 'Could not check for a newer Nowhere, so this run uses the one you have'
        return & $answer $false
    }
    $count = [int](git -C $RepoRoot rev-list --count "HEAD..$upstream")
    if ($count -eq 0) {
        Say 'Nowhere...Already latest.'
        return & $answer $true
    }
    $ahead = [int](git -C $RepoRoot rev-list --count "$upstream..HEAD")
    git -C $RepoRoot -c core.fileMode=false diff --quiet HEAD --
    if ($LASTEXITCODE -ne 0 -or $ahead -gt 0) {
        Warn "Nowhere left as it is: there is a newer version, but $RepoRoot has your own changes"
        return & $answer $true
    }
    $old = git -C $RepoRoot rev-parse HEAD
    git -C $RepoRoot -c core.fileMode=false merge --ff-only --quiet $upstream | Out-Host
    if ($LASTEXITCODE -ne 0) {
        Fail "Could not update $RepoRoot, so this run uses the version you have"
        return & $answer $false
    }
    $commits = if ($count -eq 1) { '1 commit' } else { "$count commits" }
    Say "Updated Nowhere $(git -C $RepoRoot rev-parse --short $old) -> $(git -C $RepoRoot rev-parse --short HEAD) ($commits)"
    & $answer $true $old
}

function Show-NowhereUpdateHint {
    param(
        [Parameter(Mandatory)] [string]$RepoRoot,
        [Parameter(Mandatory)] [string]$From,
        [ValidateSet('devbox', 'user', 'server')] [string]$Role = 'server'
    )
    Say 'Nowhere was updated: run reload, or open a new terminal'
    $before = @(((git -C $RepoRoot show "${From}:tools.json") -join "`n" | ConvertFrom-Json).tools.name)
    $now = @((Get-Content (Join-Path $RepoRoot 'tools.json') -Raw | ConvertFrom-Json).tools.name)
    git -C $RepoRoot diff --quiet $From HEAD -- setup/windows config
    if ($LASTEXITCODE -ne 0 -or ($now | Where-Object { $_ -notin $before })) {
        Say "Its setup changed too. To get what is new: pwsh -File '$(Join-Path $RepoRoot 'setup/windows/setup.ps1')' $Role"
    }
}

# --- The steps ----------------------------------------------------------------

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

# Upgrades one winget source package by package, one line for each app:
#   [*] Updating AppName...done.
#   [X] Updating AppName...failed: <reason>
# -Scope (user or machine) limits it to packages
# installed in that scope. $false when any app failed.
function Update-WingetSource {
    param([Parameter(Mandatory)][string]$Source, [ValidateSet('', 'user', 'machine')][string]$Scope = '')
    $ok = $true
    $scopeArgs = @(if ($Scope) { '--scope', $Scope })
    $table = winget upgrade --source $Source @scopeArgs --include-unknown --accept-source-agreements --disable-interactivity 2>$null
    foreach ($pkg in @(ConvertFrom-WingetUpgradeTable -Lines $table)) {
        $upgraded = Invoke-Logged "Updating $($pkg.Name)" {
            winget upgrade --id $pkg.Id --source $Source @scopeArgs --include-unknown `
                --accept-source-agreements --accept-package-agreements --silent --disable-interactivity
        } -Reason { param($Lines, $Code) Get-WingetFailureReason -Lines $Lines -ExitCode $Code }
        if (-not $upgraded) { $ok = $false }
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
        if ($LASTEXITCODE -eq 0) { Say "Pinned $id, which updates itself" } else { Fail "Could not pin $id"; $ok = $false }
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

# Prints the complete lines of the user pass's log from line -From on, as the
# elevated pass prints its own, and returns how many lines are shown.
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
        Show-Line $lines[$i]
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
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'UpdateSystem.ps1'), (Join-Path $PSScriptRoot 'WingetUserPass.ps1'), $messages -Destination $dir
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
                Fail "The per-user winget pass was still running after $TimeoutMinutes minutes; stopped it"
                break
            }
            Start-Sleep -Seconds $PollSeconds
        }
        $shown = Show-UserPassLog -Log $log -From $shown
        if (Test-Path -LiteralPath $done) {
            $ok = (Get-Content -LiteralPath $done -Raw).Trim() -eq '0'
        } elseif ($elapsed -lt $TimeoutMinutes * 60) {
            Fail "The per-user winget pass ended without a result (task result $((Get-ScheduledTaskInfo @task).LastTaskResult))"
        }
    } catch {
        Fail "Could not run the per-user winget pass as ${User}: $_"
        $ok = $false
    } finally {
        Unregister-ScheduledTask @task -Confirm:$false -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
    }
    $ok
}

function Invoke-NowhereWindowsUpdate {
    Invoke-Logged 'Updating Windows' {
        if (-not (Get-Module -ListAvailable PSWindowsUpdate)) {
            Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force | Out-Null
            Set-PSRepository -Name PSGallery -InstallationPolicy Trusted
            Install-Module PSWindowsUpdate -Force -Confirm:$false | Out-Null
        }
        Import-Module PSWindowsUpdate
        Add-WUServiceManager -ServiceID "7971f918-a847-4430-9279-4a52d1efe18d" -Confirm:$false | Out-Null

        $results  = @(Install-WindowsUpdate -MicrosoftUpdate -AcceptAll -IgnoreReboot -Confirm:$false)
        $results += @(Install-WindowsUpdate -MicrosoftUpdate -UpdateType Driver -AcceptAll -IgnoreReboot -Confirm:$false)
        $results | ForEach-Object { "$($_.Result): $($_.Title)" }
        if ($results | Where-Object { "$($_.Result)" -eq 'Failed' }) { throw 'Some Windows updates failed' }
        $global:LASTEXITCODE = 0
    }
}

function Invoke-NowhereWingetUpdate {
    param([string[]]$PinIds = (Get-WingetPinIds))
    $ok = Add-WingetPins -PinIds $PinIds

    # Machine-wide packages, here and elevated.
    if (-not (Update-WingetSource -Source winget -Scope machine)) { $ok = $false }

    # Per-user packages, as their owner and unelevated: an elevated winget
    # skips them, installs a second copy, or meets an installer that refuses
    # to run as admin.
    $user = Get-NowhereDesktopUser
    if (-not $user) {
        Warn "No one is signed in to this session's desktop, skipping per-user apps"
    } else {
        Trace "per-user apps for $user"
        if (-not (Invoke-NowhereUserWingetPass -User $user -PinIds $PinIds)) { $ok = $false }
    }
    $ok
}

function Invoke-NowhereStoreUpdate {
    param([bool]$HaveStore = $true, [bool]$HaveWinget = $true)
    $ok = $true
    if (-not $HaveStore) {
        Warn "The Microsoft Store is not installed, so its apps are skipped"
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
            -File (Join-Path $PSScriptRoot 'StoreUpdate.ps1') | ForEach-Object { Show-Line "$_" }
        if ($LASTEXITCODE -eq 2) { Warn "The Store's install agent is unavailable, so Windows was asked to scan for Store updates instead" }
        elseif ($LASTEXITCODE -ne 0) { $ok = $false }
    }
    $ok
}

function Invoke-NowhereWslUpdate {
    $ok = $true
    if (-not (Invoke-Logged 'Updating WSL' { wsl.exe --update })) { $ok = $false }
    if (-not (Invoke-Logged "Updating the WSL distro's packages" { wsl.exe --user root -- bash -lc "apt update && apt upgrade -y" })) { $ok = $false }
    $ok
}

function Invoke-NowhereModulesStep {
    param([string]$Dir = (Join-Path $HOME '.config/nowhere/update.d'))
    Invoke-NowhereUpdateModules -Dir $Dir
}

function Invoke-NowhereDiskCleanup {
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
    $cleaned = Invoke-Logged 'Cleaning up the disk' {
        foreach ($cat in $categories) {
            $key = "$volCaches\$cat"   # not Join-Path: that fails where there is no HKLM drive
            if (Test-Path -LiteralPath $key) {
                New-ItemProperty -LiteralPath $key -Name $sageName -PropertyType DWord -Value 2 -Force | Out-Null
            }
        }
        Start-Process cleanmgr.exe -ArgumentList "/sagerun:$sageId" -Wait -WindowStyle Hidden
    }
    if (-not $cleaned) { $ok = $false }
    # uv's cache of entries nothing uses any more, as on Linux.
    if (Get-Command uv -ErrorAction SilentlyContinue) {
        if (-not (Invoke-Logged "Clearing uv's old downloads" { uv cache prune })) { $ok = $false }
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
            Fail "$step step failed: $_"
            $ok = $false
        }
        [pscustomobject]@{ Step = $step; Ok = ($ok -eq $true) }
    }
    $failed = @($results | Where-Object { -not $_.Ok } | ForEach-Object Step)
    if ($failed.Count) { Fail "Update finished with errors ($($failed -join ', '))" }
    else { Say 'Update complete' }
    @($results)
}
