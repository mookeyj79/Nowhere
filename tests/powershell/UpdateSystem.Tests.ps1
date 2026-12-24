#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }
# The decisions inside Update-System (update/windows/UpdateSystem.ps1),
# tested without admin rights, a real winget or a real machine.

BeforeAll {
    $script:RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
    . (Join-Path $script:RepoRoot 'update/windows/UpdateSystem.ps1')

    # A `winget upgrade` table as winget prints it: spinner redraws joined by
    # carriage returns, columns cut at the header's positions, names with spaces.
    $row = { param($n, $i, $v, $a) '{0,-30}{1,-30}{2,-13}{3,-13}{4}' -f $n, $i, $v, $a, 'winget' }
    $script:Table = @(
        "   - `r   \ `r" + (& $row 'Name' 'Id' 'Version' 'Available')
        ('-' * 92)
        (& $row 'Git' 'Git.Git' '2.44.0' '2.45.1')
        (& $row 'Microsoft Visual Studio Code' 'Microsoft.VisualStudioCode' '1.88.0' '1.89.0')
        '2 upgrades available.'
        ''
        (& $row 'Pinned Thing' 'Pinned.Thing' '1.0' '2.0')
    )
}

Describe 'Resolve-UpdateSteps' {
    It 'a bare Update-System on a devbox runs every step, in order' {
        Resolve-UpdateSteps -Role devbox | Should -Be @('Windows', 'Winget', 'Store', 'Tools', 'WSL', 'Modules', 'DiskCleanup')
    }
    It 'a bare Update-System on a user machine runs every step but WSL' {
        Resolve-UpdateSteps -Role user | Should -Be @('Windows', 'Winget', 'Store', 'Tools', 'Modules', 'DiskCleanup')
    }
    It 'a bare Update-System on a server runs Windows Update, winget, Tools and Modules' {
        Resolve-UpdateSteps -Role server -HaveWinget $true -HaveStore $false | Should -Be @('Windows', 'Winget', 'Tools', 'Modules')
    }
    It 'a server without winget skips the winget step' {
        Resolve-UpdateSteps -Role server -HaveWinget $false -HaveStore $false | Should -Be @('Windows', 'Tools', 'Modules')
    }
    It 'a bare Update-System runs Store only when the Microsoft Store is installed' {
        Resolve-UpdateSteps -Role devbox -HaveStore $false | Should -Be @('Windows', 'Winget', 'Tools', 'WSL', 'Modules', 'DiskCleanup')
        Resolve-UpdateSteps -Role user -HaveStore $false | Should -Be @('Windows', 'Winget', 'Tools', 'Modules', 'DiskCleanup')
        Resolve-UpdateSteps -Role server -HaveStore $true | Should -Be @('Windows', 'Winget', 'Store', 'Tools', 'Modules')
    }
    It 'explicit switches pick exactly those steps on any role' {
        Resolve-UpdateSteps -Role server -Requested 'WSL' | Should -Be @('WSL')
        Resolve-UpdateSteps -Role user -Requested 'WSL' | Should -Be @('WSL')
        Resolve-UpdateSteps -Role devbox -Requested 'Tools', 'Windows' | Should -Be @('Windows', 'Tools')
        Resolve-UpdateSteps -Role server -Requested 'Store' -HaveStore $false | Should -Be @('Store')
    }
}

Describe 'StoreUpdate.ps1' {
    It 'parses as Windows PowerShell 5.1 script with no errors' {
        $errors = $null
        [void][System.Management.Automation.Language.Parser]::ParseFile(
            (Join-Path $script:RepoRoot 'update/windows/StoreUpdate.ps1'), [ref]$null, [ref]$errors)
        $errors | Should -BeNullOrEmpty
    }
    It 'uses no PowerShell 7-only operators' {
        $text = Get-Content (Join-Path $script:RepoRoot 'update/windows/StoreUpdate.ps1') -Raw
        $text | Should -Not -Match '\?\?|\?\.|\s&&\s|\s\|\|\s'
    }
}

Describe 'ConvertFrom-WingetUpgradeTable' {
    It 'reads name and id by column, names with spaces included' {
        $pkgs = @(ConvertFrom-WingetUpgradeTable -Lines $script:Table)
        $pkgs.Count | Should -Be 2
        $pkgs[0].Name | Should -Be 'Git'
        $pkgs[0].Id | Should -Be 'Git.Git'
        $pkgs[1].Name | Should -Be 'Microsoft Visual Studio Code'
        $pkgs[1].Id | Should -Be 'Microsoft.VisualStudioCode'
    }
    It 'stops at the summary line, before pinned packages' {
        (ConvertFrom-WingetUpgradeTable -Lines $script:Table).Id | Should -Not -Contain 'Pinned.Thing'
    }
    It 'returns nothing when there is no table' {
        @(ConvertFrom-WingetUpgradeTable -Lines @('No installed package found matching input criteria.')).Count | Should -Be 0
        @(ConvertFrom-WingetUpgradeTable -Lines @()).Count | Should -Be 0
    }
}

Describe 'Get-WingetFailureReason' {
    It 'success and "no applicable upgrade" are not failures' {
        Get-WingetFailureReason -Lines @('Successfully installed') -ExitCode 0 | Should -BeNullOrEmpty
        Get-WingetFailureReason -Lines @('No applicable upgrade found.') -ExitCode -1978335189 | Should -BeNullOrEmpty
    }
    It 'folds the first error line and up to two after it into one reason' {
        $out = @(
            'Downloading https://example/app.msi'
            "  ██████  `r  ██████████"
            'An unexpected error occurred while executing the command:'
            'Download request status is not success.'
            '0x80190193 : Forbidden (403).'
            'trailing line'
        )
        Get-WingetFailureReason -Lines $out -ExitCode 1 |
            Should -Be 'An unexpected error occurred while executing the command: Download request status is not success. 0x80190193 : Forbidden (403).'
    }
    It 'falls back to the exit code when nothing looks like an error' {
        Get-WingetFailureReason -Lines @('something odd') -ExitCode 5 | Should -Be 'exit code 5'
    }
}

Describe 'Invoke-NowhereToolsUpdate' {
    BeforeEach {
        $script:Fx = Join-Path ([IO.Path]::GetTempPath()) ('nowhere-tools-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path (Join-Path $script:Fx 'powershell'), (Join-Path $script:Fx 'setup') -Force | Out-Null
        Copy-Item (Join-Path $script:RepoRoot 'setup/windows') (Join-Path $script:Fx 'setup/windows') -Recurse
        Copy-Item (Join-Path $script:RepoRoot 'tools.json') (Join-Path $script:Fx 'tools.json')
        Set-Content (Join-Path $script:Fx 'powershell/modules.json') '{"modules":[]}'
        $script:UvDir = Join-Path $script:Fx 'uvbin'
        New-Item -ItemType Directory -Path $script:UvDir | Out-Null
        if ($IsWindows) { Set-Content (Join-Path $script:UvDir 'uv.cmd') "@echo %*>> `"%~dp0uv.log`"" }
        else {
            Set-Content (Join-Path $script:UvDir 'uv') "#!/bin/sh`necho `"`$*`" >> `"`$(dirname `"`$0`")/uv.log`""
            chmod +x (Join-Path $script:UvDir 'uv')
        }
        $script:SavedPath = $env:PATH
        $script:SavedRole = $env:NOWHERE_ROLE
        $env:PATH = $script:UvDir + [IO.Path]::PathSeparator + $env:PATH
    }
    AfterEach {
        $env:PATH = $script:SavedPath
        $env:NOWHERE_ROLE = $script:SavedRole
        Remove-Item $script:Fx -Recurse -Force -ErrorAction SilentlyContinue
    }
    It 'runs uv self update, then brings the role''s uv tools to their pins' {
        Invoke-NowhereToolsUpdate -Role server -RepoRoot $script:Fx 6> $null
        $log = (Get-Content (Join-Path $script:UvDir 'uv.log')) -join "`n"
        $log | Should -Match 'self update'
        $src = ((Get-Content (Join-Path $script:RepoRoot 'tools.json') -Raw | ConvertFrom-Json).uvTools | Where-Object name -eq 'server-motd').source
        $log | Should -Match ('tool install "?server-motd @ ' + [regex]::Escape($src))
    }
    It 'a devbox gets no server-only uv tools' {
        Invoke-NowhereToolsUpdate -Role devbox -RepoRoot $script:Fx 6> $null
        (Get-Content (Join-Path $script:UvDir 'uv.log')) -join "`n" | Should -Not -Match 'server-motd'
    }
}

Describe 'Invoke-NowhereUpdateModules' {
    BeforeEach {
        $script:Mods = Join-Path ([IO.Path]::GetTempPath()) ('nowhere-mods-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $script:Mods | Out-Null
        $mod = { param($name, $body) Set-Content (Join-Path $script:Mods "$name.ps1") $body }
        & $mod 'Alpha' "Write-Output 'alpha noise'; exit 0"
        & $mod 'Bravo' 'exit 100'
        & $mod 'Charlie' 'exit 101'
        Set-Content (Join-Path $script:Mods 'notes.txt') 'not a module'
    }
    AfterEach { Remove-Item $script:Mods -Recurse -Force -ErrorAction SilentlyContinue }

    It 'reports each module by its exit code, in name order, hiding its output' {
        $out = (Invoke-NowhereUpdateModules -Dir $script:Mods 6>&1 | Where-Object { $_ -isnot [bool] }) -join ''
        $out | Should -Be '[*] Updating Alpha...done.[*] Updating Bravo...Already latest.[*] Updating Charlie...Not installed.'
    }
    It 'returns true when no module failed' {
        Invoke-NowhereUpdateModules -Dir $script:Mods 6> $null | Should -BeTrue
    }
    It 'shows a failed module''s output, runs the rest and returns false' {
        Set-Content (Join-Path $script:Mods 'Able.ps1') "Write-Output 'download refused'; exit 2"
        $all = @(Invoke-NowhereUpdateModules -Dir $script:Mods 6>&1)
        $all[-1] | Should -BeFalse
        $text = ($all | Where-Object { $_ -isnot [bool] }) -join ''
        $text | Should -Match 'Updating Able\.\.\.failed \(exit 2\)\.\s*download refused'
        $text | Should -Match 'Updating Charlie\.\.\.Not installed\.'
    }
    It 'does nothing without a module folder' {
        $all = @(Invoke-NowhereUpdateModules -Dir (Join-Path $script:Mods 'absent') 6>&1)
        $all | Should -Be @($true)
    }
}

# The whole run, every external command mocked: winget, wsl, Windows
# PowerShell, PSWindowsUpdate and cleanmgr are stubs here (they need Windows
# and admin), uv is a fake on PATH and the setup steps are fakes in a fake clone.
Describe 'Invoke-NowhereUpdate' {
    BeforeAll {
        # Mock needs a command to replace; these exist only on Windows.
        foreach ($name in 'winget', 'wsl.exe', 'powershell.exe', 'Add-WUServiceManager', 'Install-WindowsUpdate') {
            if (-not (Get-Command $name -ErrorAction SilentlyContinue)) { Set-Item "function:global:$name" { } }
        }
        $script:Every = 'Windows', 'Winget', 'Store', 'Tools', 'WSL', 'Modules', 'DiskCleanup'
        # Runs the orchestrator quietly and returns its {Step, Ok} results.
        $script:Run = {
            param([string[]]$Steps = $script:Every)
            @(Invoke-NowhereUpdate -Steps $Steps -Role server -RepoRoot $script:Fx -ModuleDir $script:Mods -PinIds 'Valve.Steam' 3> $null 6> $null)
        }
        $script:Failed = { param($results) @($results | Where-Object { -not $_.Ok } | ForEach-Object Step) }
    }
    BeforeEach {
        $script:Fx = Join-Path ([IO.Path]::GetTempPath()) ('nowhere-update-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path (Join-Path $script:Fx 'setup/windows/steps'), (Join-Path $script:Fx 'uvbin') -Force | Out-Null
        $script:Python = Join-Path $script:Fx 'setup/windows/steps/06-python.ps1'
        $script:Modules = Join-Path $script:Fx 'setup/windows/steps/08-powershell-modules.ps1'
        Set-Content $script:Python, $script:Modules 'exit 0'
        $script:Mods = Join-Path $script:Fx 'update.d'
        New-Item -ItemType Directory -Path $script:Mods | Out-Null
        Set-Content (Join-Path $script:Mods 'Alpha.ps1') 'exit 0'
        # A uv that logs its arguments and exits with FAKE_UV_EXIT.
        $uv = Join-Path $script:Fx 'uvbin/uv'
        if ($IsWindows) { Set-Content "$uv.cmd" "@echo %*>> `"%~dp0uv.log`"`r`n@exit /b %FAKE_UV_EXIT%" }
        else {
            Set-Content $uv "#!/bin/sh`necho `"`$*`" >> `"`$(dirname `"`$0`")/uv.log`"`nexit `${FAKE_UV_EXIT:-0}"
            chmod +x $uv
        }
        $script:SavedPath = $env:PATH
        $script:SavedRole = $env:NOWHERE_ROLE
        $env:PATH = (Join-Path $script:Fx 'uvbin') + [IO.Path]::PathSeparator + $env:PATH
        $env:FAKE_UV_EXIT = '0'

        Mock winget {
            $global:LASTEXITCODE = 0
            switch -Regex ("$args") {
                '^pin list' { return }
                '^list ' { $global:LASTEXITCODE = 1 }   # pinned app not installed
                '^upgrade --source' { return }          # nothing to upgrade
            }
        }
        Mock wsl.exe { $global:LASTEXITCODE = 0 }
        Mock powershell.exe { $global:LASTEXITCODE = 0 }
        Mock Get-Module { [pscustomobject]@{ Name = 'PSWindowsUpdate' } } -ParameterFilter { $ListAvailable }
        Mock Import-Module { } -ParameterFilter { "$Name" -eq 'PSWindowsUpdate' }
        Mock Add-WUServiceManager { }
        Mock Install-WindowsUpdate { [pscustomobject]@{ Title = 'Update'; Result = 'Installed' } }
        Mock Start-Process { } -ParameterFilter { $FilePath -eq 'cleanmgr.exe' }
        Mock Get-NowhereDesktopUser { $null }   # no desktop: the per-user pass is skipped
    }
    AfterEach {
        $env:PATH = $script:SavedPath
        $env:NOWHERE_ROLE = $script:SavedRole
        Remove-Item Env:FAKE_UV_EXIT -ErrorAction SilentlyContinue
        Remove-Item $script:Fx -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'all steps ok gives no failures and says the update is complete' {
        $all = @(Invoke-NowhereUpdate -Steps $script:Every -Role server -RepoRoot $script:Fx -ModuleDir $script:Mods -PinIds 'Valve.Steam' 3>&1 6>&1)
        $results = @($all | Where-Object { $_.PSObject.Properties['Step'] })
        $results.Step | Should -Be $script:Every
        & $script:Failed $results | Should -BeNullOrEmpty
        ($all -join '') | Should -Not -Match '\[X\]|\[!\] (?!No one is signed in)'
        ($all | Where-Object { $_ -is [System.Management.Automation.InformationRecord] }) -join '' | Should -Match '\[\*\] Update complete$'
        Should -Invoke Start-Process -Times 1 -Exactly
    }
    It 'a failed step does not stop the rest, and the run fails' {
        Mock wsl.exe { $global:LASTEXITCODE = 1 } -ParameterFilter { $args -contains '--update' }
        $results = & $script:Run
        $results.Step | Should -Be $script:Every
        & $script:Failed $results | Should -Be @('WSL')
        # the WSL step carries on to the apt upgrade after a failed wsl --update
        Should -Invoke wsl.exe -Times 1 -Exactly -ParameterFilter { $args -contains 'root' }
        Should -Invoke Start-Process -Times 1 -Exactly
    }
    It 'says that the update finished with errors, naming the failed steps' {
        Mock wsl.exe { $global:LASTEXITCODE = 1 } -ParameterFilter { $args -contains '--update' }
        Mock Install-WindowsUpdate { throw 'service unavailable' }
        $text = @(Invoke-NowhereUpdate -Steps $script:Every -Role server -RepoRoot $script:Fx -ModuleDir $script:Mods 6>&1) -join ''
        $text | Should -Match '\[X\] Updating Windows\.\.\.failed\.\s+service unavailable'
        $text | Should -Match '\[X\] Update finished with errors \(Windows, WSL\)'
    }
    It 'a failed setup step fails the Tools step' {
        Set-Content $script:Python 'Write-Warning "uv tool install server-motd failed"; exit 1'
        $results = & $script:Run
        & $script:Failed $results | Should -Be @('Tools')
    }
    It 'a failed uv self update fails the Tools step, and the setup steps still run' {
        $env:FAKE_UV_EXIT = '1'
        Set-Content $script:Modules ('Set-Content "{0}" ran; exit 0' -f (Join-Path $script:Fx 'pins.ran'))
        & $script:Failed (& $script:Run -Steps 'Tools') | Should -Be @('Tools')
        Join-Path $script:Fx 'pins.ran' | Should -Exist
    }
    It 'a failed update module fails the run, after the other modules ran' {
        Set-Content (Join-Path $script:Mods 'Able.ps1') "Write-Output 'download refused'; exit 2"
        $results = & $script:Run
        & $script:Failed $results | Should -Be @('Modules')
        $results.Step | Should -Contain 'DiskCleanup'
    }
    It 'a winget package that fails to upgrade fails the Winget step' {
        $row = { param($n, $i, $v, $a) '{0,-30}{1,-30}{2,-13}{3,-13}{4}' -f $n, $i, $v, $a, 'winget' }
        $script:GitTable = @((& $row 'Name' 'Id' 'Version' 'Available'), ('-' * 92), (& $row 'Git' 'Git.Git' '2.44.0' '2.45.1'), '1 upgrade available.')
        Mock winget {
            $global:LASTEXITCODE = 0
            switch -Regex ("$args") {
                '^upgrade --source' { return $script:GitTable }
                '^upgrade --id' { $global:LASTEXITCODE = 1; return 'Installer failed with exit code: 1603' }
                '^list ' { $global:LASTEXITCODE = 1 }
            }
        }
        & $script:Failed (& $script:Run -Steps 'Winget') | Should -Be @('Winget')
    }
    It 'the elevated pass upgrades only machine-wide packages' {
        & $script:Failed (& $script:Run -Steps 'Winget') | Should -BeNullOrEmpty
        Should -Invoke winget -ParameterFilter { "$args" -match '^upgrade --source winget --scope machine' }
        Should -Invoke winget -Times 0 -Exactly -ParameterFilter { "$args" -match '--scope user' }
    }
    It 'runs the per-user pass as the desktop user, with the pins, in the same step' {
        Mock Get-NowhereDesktopUser { 'PC\kid' }
        Mock Invoke-NowhereUserWingetPass { $true }
        & $script:Failed (& $script:Run -Steps 'Winget') | Should -BeNullOrEmpty
        Should -Invoke Invoke-NowhereUserWingetPass -Times 1 -Exactly -ParameterFilter { $User -eq 'PC\kid' -and $PinIds -contains 'Valve.Steam' }
    }
    It 'a failed per-user pass fails the Winget step' {
        Mock Get-NowhereDesktopUser { 'PC\kid' }
        Mock Invoke-NowhereUserWingetPass { $false }
        & $script:Failed (& $script:Run -Steps 'Winget') | Should -Be @('Winget')
    }
    It 'with no desktop user the per-user pass is skipped, not failed' {
        Mock Invoke-NowhereUserWingetPass { $false }
        $text = (Invoke-NowhereUpdate -Steps 'Winget' -Role server -RepoRoot $script:Fx -ModuleDir $script:Mods 6>&1 3> $null |
            Where-Object { $_ -is [System.Management.Automation.InformationRecord] }) -join "`n"
        $text | Should -Match 'skipping per-user apps'
        Should -Invoke Invoke-NowhereUserWingetPass -Times 0 -Exactly
    }
    It 'a failed Store app fails the Store step; the agent''s fallback does not' {
        Mock powershell.exe { $global:LASTEXITCODE = 1 }
        & $script:Failed (& $script:Run -Steps 'Store') | Should -Be @('Store')
        Mock powershell.exe { $global:LASTEXITCODE = 2 }
        & $script:Failed (& $script:Run -Steps 'Store') | Should -BeNullOrEmpty
    }
}

# The per-user pass's runner, with the Task Scheduler mocked: Start-ScheduledTask
# plays the user pass by writing its log and result into the folder.
Describe 'Invoke-NowhereUserWingetPass' {
    BeforeAll {
        # Mock needs a command to replace, with its parameters; these exist only on Windows.
        $stubs = @{
            'New-ScheduledTaskAction'     = { param($Execute, $Argument) }
            'New-ScheduledTaskPrincipal'  = { param($UserId, $LogonType, $RunLevel) }
            'New-ScheduledTaskSettingsSet' = { param([switch]$AllowStartIfOnBatteries, [switch]$DontStopIfGoingOnBatteries, $ExecutionTimeLimit) }
            'Register-ScheduledTask'      = { param($TaskName, $TaskPath, $Action, $Principal, $Settings, [switch]$Force) }
            'Start-ScheduledTask'         = { param($TaskName, $TaskPath) }
            'Stop-ScheduledTask'          = { param($TaskName, $TaskPath) }
            'Get-ScheduledTask'           = { param($TaskName, $TaskPath) }
            'Get-ScheduledTaskInfo'       = { param($TaskName, $TaskPath) }
            'Unregister-ScheduledTask'    = { param($TaskName, $TaskPath, [switch]$Confirm) }
            'icacls'                      = { }
        }
        foreach ($name in $stubs.Keys) {
            if (-not (Get-Command $name -ErrorAction SilentlyContinue)) { Set-Item "function:global:$name" $stubs[$name] }
        }
        $script:PassDir = { @(Get-ChildItem -LiteralPath $script:Root -Directory -Filter 'user-pass-*') }
    }
    BeforeEach {
        $script:Root = Join-Path ([IO.Path]::GetTempPath()) ('nowhere-userpass-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $script:Root | Out-Null
        Mock icacls { $global:LASTEXITCODE = 0 }
        Mock New-ScheduledTaskAction { [pscustomobject]@{ Execute = $Execute; Argument = $Argument } }
        Mock New-ScheduledTaskPrincipal { [pscustomobject]@{ UserId = $UserId; LogonType = $LogonType; RunLevel = $RunLevel } }
        Mock New-ScheduledTaskSettingsSet { [pscustomobject]@{} }
        Mock Register-ScheduledTask { } -RemoveParameterType Action, Principal, Settings   # CimInstance on Windows
        Mock Start-ScheduledTask {
            $dir = (& $script:PassDir)[0].FullName
            Set-Content (Join-Path $dir 'pass.log') "[*] Updating Git...done.`n[X] Updating Spotify...failed: Installer failed with exit code: 1603"
            Set-Content (Join-Path $dir 'pass.done') '1'
        }
        Mock Get-ScheduledTask { [pscustomobject]@{ State = 'Ready' } }
        Mock Get-ScheduledTaskInfo { [pscustomobject]@{ LastTaskResult = 1 } }
        Mock Stop-ScheduledTask { }
        Mock Unregister-ScheduledTask { }
    }
    AfterEach { Remove-Item $script:Root -Recurse -Force -ErrorAction SilentlyContinue }

    It 'runs the pass as the user, interactive and limited, and gives them the folder' {
        Invoke-NowhereUserWingetPass -User 'PC\kid' -PinIds 'Valve.Steam', 'Discord.Discord' -Root $script:Root 6> $null 3> $null
        Should -Invoke New-ScheduledTaskPrincipal -Times 1 -Exactly -ParameterFilter {
            $UserId -eq 'PC\kid' -and $LogonType -eq 'Interactive' -and $RunLevel -eq 'Limited' }
        Should -Invoke New-ScheduledTaskAction -Times 1 -Exactly -ParameterFilter {
            $Argument -match 'WingetUserPass\.ps1' -and $Argument -match '-PinIds "Valve\.Steam,Discord\.Discord"' }
        Should -Invoke icacls -Times 1 -Exactly -ParameterFilter { "$args" -match 'PC\\kid:\(OI\)\(CI\)M' }
    }
    It 'prints the pass''s lines and returns its result' {
        $all = @(Invoke-NowhereUserWingetPass -User 'PC\kid' -Root $script:Root 6>&1 3> $null)
        $all[-1] | Should -BeFalse
        ($all | Where-Object { $_ -is [System.Management.Automation.InformationRecord] }) -join '' |
            Should -Be '[*] Updating Git...done.[X] Updating Spotify...failed: Installer failed with exit code: 1603'
    }
    It 'returns true when the pass succeeded' {
        Mock Start-ScheduledTask { Set-Content (Join-Path (& $script:PassDir)[0].FullName 'pass.done') '0' }
        Invoke-NowhereUserWingetPass -User 'PC\kid' -Root $script:Root 6> $null | Should -BeTrue
    }
    It 'removes the task and the folder afterwards' {
        Invoke-NowhereUserWingetPass -User 'PC\kid' -Root $script:Root 6> $null 3> $null
        Should -Invoke Unregister-ScheduledTask -Times 1 -Exactly
        & $script:PassDir | Should -BeNullOrEmpty
    }
    It 'a task that ends without a result fails the pass' {
        Mock Start-ScheduledTask { }
        Mock Get-Date { [datetime]::new(2026, 1, 1).AddSeconds($script:Tick++ * 20) }
        $script:Tick = 0
        Mock Start-Sleep { }
        $text = @(Invoke-NowhereUserWingetPass -User 'PC\kid' -Root $script:Root 6>&1) -join ''
        $text | Should -Match 'ended without a result \(task result 1\)'
        & $script:PassDir | Should -BeNullOrEmpty
    }
    It 'a task that cannot be registered fails the pass and leaves nothing behind' {
        Mock Register-ScheduledTask { throw 'access denied' } -RemoveParameterType Action, Principal, Settings
        $all = @(Invoke-NowhereUserWingetPass -User 'PC\kid' -Root $script:Root 6>&1)
        $all[-1] | Should -BeFalse
        ($all -join '') | Should -Match 'access denied'
        & $script:PassDir | Should -BeNullOrEmpty
    }
}

# WingetUserPass.ps1 run for real, in its own pwsh, with a fake winget first on PATH.
Describe 'WingetUserPass.ps1' {
    BeforeEach {
        $script:Dir = Join-Path ([IO.Path]::GetTempPath()) ('nowhere-pass-' + [guid]::NewGuid().ToString('N'))
        $script:Bin = Join-Path $script:Dir 'bin'
        $bin = $script:Bin
        New-Item -ItemType Directory -Path $bin | Out-Null
        Copy-Item (Join-Path $script:RepoRoot 'update/windows/UpdateSystem.ps1'), (Join-Path $script:RepoRoot 'update/windows/WingetUserPass.ps1'), (Join-Path $script:RepoRoot 'setup/windows/helpers/messages.ps1') $script:Dir
        # A winget that logs its arguments: Git is upgradable and fails, the pin list is empty, nothing is installed.
        $fake = @'
Add-Content $env:FAKE_WINGET_LOG "$args"
$row = { param($n, $i, $v, $a) '{0,-30}{1,-30}{2,-13}{3,-13}{4}' -f $n, $i, $v, $a, 'winget' }
switch -Regex ("$args") {
    '^upgrade --source' { & $row 'Name' 'Id' 'Version' 'Available'; '-' * 92; & $row 'Git' 'Git.Git' '2.44.0' '2.45.1'; '1 upgrade available.'; exit 0 }
    '^upgrade --id' { 'Installer failed with exit code: 1603'; exit 1 }
    '^list ' { exit 1 }
}
exit 0
'@
        if ($IsWindows) { Set-Content (Join-Path $bin 'winget.ps1') $fake }
        else {
            Set-Content (Join-Path $bin 'winget') ("#!/usr/bin/env pwsh`n" + $fake)
            chmod +x (Join-Path $bin 'winget')
        }
        $script:Log = Join-Path $script:Dir 'pass.log'
        $script:Done = Join-Path $script:Dir 'pass.done'
        $script:Pass = {
            $env:PATH = $script:Bin + [IO.Path]::PathSeparator + $env:PATH
            $env:FAKE_WINGET_LOG = Join-Path $script:Dir 'winget.log'
            & (Get-Process -Id $PID).Path -NoProfile -NonInteractive -File (Join-Path $script:Dir 'WingetUserPass.ps1') `
                -Log $script:Log -Done $script:Done -PinIds 'Valve.Steam,Discord.Discord'
        }
        $script:SavedPath = $env:PATH
        $script:SavedRole = $env:NOWHERE_ROLE
    }
    AfterEach {
        $env:PATH = $script:SavedPath
        $env:NOWHERE_ROLE = $script:SavedRole
        Remove-Item Env:FAKE_WINGET_LOG -ErrorAction SilentlyContinue
        Remove-Item $script:Dir -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'upgrades only per-user packages and logs each app on one line' {
        & $script:Pass
        Get-Content $script:Log | Should -Be @('[X] Updating Git...failed: Installer failed with exit code: 1603')
        (Get-Content $script:Done -Raw).Trim() | Should -Be '1'
        $calls = Get-Content (Join-Path $script:Dir 'winget.log')
        $calls | Where-Object { $_ -match '^upgrade' } | ForEach-Object { $_ | Should -Match '--scope user' }
        $calls | Should -Contain 'pin list --accept-source-agreements'
    }
    It 'writes 0 when nothing needs upgrading' {
        $fakePath = if ($IsWindows) { Join-Path $script:Dir 'bin/winget.ps1' } else { Join-Path $script:Dir 'bin/winget' }
        (Get-Content $fakePath -Raw) -replace "'Git' 'Git.Git'", "'Zzz' ''" | Set-Content $fakePath
        & $script:Pass
        (Get-Content $script:Done -Raw).Trim() | Should -Be '0'
    }
}

# Self-update against real git: a clone one commit behind a bare origin.
Describe 'Update-NowhereClone' {
    BeforeAll {
        $script:Git = { git -C $script:Clone -c user.name=t -c user.email=t@t -c core.autocrlf=false @args 2>&1 | Out-Null
            if ($LASTEXITCODE -ne 0) { throw "git $args failed" } }
        $script:Head = { git -C $script:Clone rev-parse HEAD }
        # commit what changed to origin, and step the clone back
        $script:Publish = {
            & $script:Git add -A; & $script:Git commit -q -m next; & $script:Git push -q origin main
            & $script:Git reset -q --hard HEAD~1
        }
        $script:Update = {
            $all = @(Update-NowhereClone -RepoRoot $script:Clone 3>&1 6>&1)
            $script:Text = "$all"
            $all | Where-Object { $_.PSObject.Properties['From'] }
        }
        # Update-System.ps1 for real, in its own pwsh, without its admin check
        $script:RunScript = {
            $script:Text = & (Get-Process -Id $PID).Path -NoProfile -NonInteractive -File (Join-Path $script:Clone 'update/Update-System.ps1') @args 2>&1 | Out-String
            $LASTEXITCODE
        }
    }
    BeforeEach {
        $script:Fx = Join-Path ([IO.Path]::GetTempPath()) ('nowhere self ' + [guid]::NewGuid().ToString('N'))
        $script:Clone = Join-Path $script:Fx 'clone'
        $script:Origin = Join-Path $script:Fx 'origin.git'
        New-Item -ItemType Directory -Path (Join-Path $script:Clone 'setup/windows/steps'), (Join-Path $script:Clone 'config'), (Join-Path $script:Fx 'bin') -Force | Out-Null
        Copy-Item (Join-Path $script:RepoRoot 'update') $script:Clone -Recurse
        Copy-Item (Join-Path $script:RepoRoot 'setup/windows/helpers') (Join-Path $script:Clone 'setup/windows/helpers') -Recurse
        $script:SavedLocal = $env:LOCALAPPDATA
        $env:LOCALAPPDATA = Join-Path $script:Fx 'local'        # its log
        $entry = Join-Path $script:Clone 'update/Update-System.ps1'
        (Get-Content $entry -Raw) -replace '#Requires -RunAsAdministrator', '' | Set-Content $entry -NoNewline
        Set-Content (Join-Path $script:Clone 'setup/windows/steps/06-python.ps1') 'exit 0'
        Set-Content (Join-Path $script:Clone 'setup/windows/steps/08-powershell-modules.ps1') 'Write-Host "old step"; exit 0'
        Set-Content (Join-Path $script:Clone 'tools.json') '{"tools":[{"name":"one"}]}'
        git init -q -b main $script:Clone
        git init -q --bare -b main $script:Origin
        & $script:Git add -A; & $script:Git commit -q -m one
        & $script:Git remote add origin $script:Origin
        & $script:Git push -q origin main
        & $script:Git remote set-head origin main
        $uv = Join-Path $script:Fx 'bin/uv'
        if ($IsWindows) { Set-Content "$uv.cmd" '@exit /b 0' } else { Set-Content $uv "#!/bin/sh`nexit 0"; chmod +x $uv }
        $script:SavedPath = $env:PATH
        $env:PATH = (Join-Path $script:Fx 'bin') + [IO.Path]::PathSeparator + $env:PATH
    }
    AfterEach {
        $env:LOCALAPPDATA = $script:SavedLocal
        $env:PATH = $script:SavedPath
        Remove-Item $script:Fx -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'fast-forwards the clone and returns the commit it came from' {
        Set-Content (Join-Path $script:Clone 'new.txt') 'new'
        & $script:Publish
        $old = & $script:Head
        $result = & $script:Update
        $result.Ok | Should -BeTrue
        $result.From | Should -Be $old
        $script:Text | Should -Match 'Updated Nowhere \w+ -> \w+ \(1 commit\)'
        Join-Path $script:Clone 'new.txt' | Should -Exist
        (& $script:Update).From | Should -BeNullOrEmpty
        $script:Text | Should -Match 'Nowhere\.\.\.Already latest'
    }
    It 'leaves a clone with <Case> alone, and that is no failure' -ForEach @(
        @{ Case = 'local changes'; Do = { Set-Content (Join-Path $script:Clone 'tools.json') 'mine' }; Says = 'has your own changes' }
        @{ Case = 'its own commits'; Do = { & $script:Git commit -q --allow-empty -m mine }; Says = 'has your own changes' }
        @{ Case = 'another branch'; Do = { & $script:Git checkout -q -b mine }; Says = 'is not on main' }
        @{ Case = 'a fixed commit'; Do = { & $script:Git checkout -q --detach }; Says = 'is not on main' }
    ) {
        Set-Content (Join-Path $script:Clone 'new.txt') 'new'
        & $script:Publish
        & $Do
        $before = & $script:Head
        $result = & $script:Update
        $result.Ok | Should -BeTrue
        $result.From | Should -BeNullOrEmpty
        $script:Text | Should -Match "Left as it is: .*$Says"
        & $script:Head | Should -Be $before
    }
    It 'leaves a copied folder alone' {
        Remove-Item (Join-Path $script:Clone '.git') -Recurse -Force
        (& $script:Update).Ok | Should -BeTrue
        $script:Text | Should -Match 'is not a git clone'
    }
    It 'a failed fetch is not ok' {
        Remove-Item $script:Origin -Recurse -Force
        $result = & $script:Update
        $result.Ok | Should -BeFalse
        $result.From | Should -BeNullOrEmpty
    }

    It 'Update-System -Tools starts again once on the new version' {
        Set-Content (Join-Path $script:Clone 'setup/windows/steps/08-powershell-modules.ps1') 'Write-Host "new step"; exit 0'
        & $script:Publish
        & $script:RunScript -Tools | Should -Be 0 -Because $script:Text
        ([regex]::Matches($script:Text, 'new step')).Count | Should -Be 1
        $script:Text | Should -Not -Match 'old step'
        $script:Text | Should -Match 'run reload'
        $script:Text | Should -Match "pwsh -File '.*setup\.ps1' server"
    }
    It 'names no setup command when only the shell changed' {
        Set-Content (Join-Path $script:Clone 'new.txt') 'new'
        & $script:Publish
        & $script:RunScript -Tools | Should -Be 0 -Because $script:Text
        $script:Text | Should -Match 'run reload'
        $script:Text | Should -Not -Match 'setup changed'
    }
    It 'names the setup command when a tool was added' {
        Set-Content (Join-Path $script:Clone 'tools.json') '{"tools":[{"name":"one"},{"name":"two"}]}'
        & $script:Publish
        & $script:RunScript -Tools | Should -Be 0 -Because $script:Text
        $script:Text | Should -Match 'setup changed'
    }
    It 'the other switches leave the clone alone' {
        Set-Content (Join-Path $script:Clone 'new.txt') 'new'
        & $script:Publish
        $before = & $script:Head
        & $script:RunScript -Modules | Out-Null
        & $script:Head | Should -Be $before
    }
    It 'a failed fetch fails the run, after the steps ran' {
        Remove-Item $script:Origin -Recurse -Force
        & $script:RunScript -Tools | Should -Be 1
        $script:Text | Should -Match 'old step'
        $script:Text | Should -Match 'finished with errors \(Nowhere\)'
    }
}
