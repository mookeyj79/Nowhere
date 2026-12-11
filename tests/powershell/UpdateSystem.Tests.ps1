#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }
# The decisions inside Update-System (powershell/core/lib/UpdateSystem.ps1),
# tested without admin rights, a real winget or a real machine.

BeforeAll {
    $script:RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
    . (Join-Path $script:RepoRoot 'powershell/core/lib/UpdateSystem.ps1')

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
    It 'a bare update on a devbox runs every step, in order' {
        Resolve-UpdateSteps -Role devbox | Should -Be @('Windows', 'Winget', 'Store', 'Tools', 'WSL', 'Modules', 'DiskCleanup')
    }
    It 'a bare update on a user machine runs every step but WSL' {
        Resolve-UpdateSteps -Role user | Should -Be @('Windows', 'Winget', 'Store', 'Tools', 'Modules', 'DiskCleanup')
    }
    It 'a bare update on a server runs Windows Update, winget, Tools and Modules' {
        Resolve-UpdateSteps -Role server -HaveWinget $true -HaveStore $false | Should -Be @('Windows', 'Winget', 'Tools', 'Modules')
    }
    It 'a server without winget skips the winget step' {
        Resolve-UpdateSteps -Role server -HaveWinget $false -HaveStore $false | Should -Be @('Windows', 'Tools', 'Modules')
    }
    It 'a bare update runs Store only when the Microsoft Store is installed' {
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
            (Join-Path $script:RepoRoot 'powershell/core/lib/StoreUpdate.ps1'), [ref]$null, [ref]$errors)
        $errors | Should -BeNullOrEmpty
    }
    It 'uses no PowerShell 7-only operators' {
        $text = Get-Content (Join-Path $script:RepoRoot 'powershell/core/lib/StoreUpdate.ps1') -Raw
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
        New-Item -ItemType Directory -Path (Join-Path $script:Fx 'shared'), (Join-Path $script:Fx 'powershell'), (Join-Path $script:Fx 'bootstrap') -Force | Out-Null
        Copy-Item (Join-Path $script:RepoRoot 'bootstrap/lib') (Join-Path $script:Fx 'bootstrap/lib') -Recurse
        Copy-Item (Join-Path $script:RepoRoot 'shared/tools.json') (Join-Path $script:Fx 'shared/tools.json')
        # The real cleanup would read this machine's home; this one records that it ran.
        Set-Content (Join-Path $script:Fx 'bootstrap/lib/ThemeCleanup.ps1') ('Set-Content "{0}" ran' -f (Join-Path $script:Fx 'cleanup.ran'))
        Set-Content (Join-Path $script:Fx 'powershell/modules.json') '{"modules":[]}'
        $script:UvDir = Join-Path $script:Fx 'uvbin'
        New-Item -ItemType Directory -Path $script:UvDir | Out-Null
        if ($IsWindows) { Set-Content (Join-Path $script:UvDir 'uv.cmd') "@echo %*>> `"%~dp0uv.log`"" }
        else {
            Set-Content (Join-Path $script:UvDir 'uv') "#!/bin/sh`necho `"`$*`" >> `"`$(dirname `"`$0`")/uv.log`""
            chmod +x (Join-Path $script:UvDir 'uv')
        }
        $script:SavedPath = $env:PATH
        $env:PATH = $script:UvDir + [IO.Path]::PathSeparator + $env:PATH
    }
    AfterEach {
        $env:PATH = $script:SavedPath
        Remove-Item $script:Fx -Recurse -Force -ErrorAction SilentlyContinue
    }
    It 'runs uv self update, then brings the role''s uv tools to their pins' {
        Invoke-NowhereToolsUpdate -Role server -RepoRoot $script:Fx 6> $null
        $log = (Get-Content (Join-Path $script:UvDir 'uv.log')) -join "`n"
        $log | Should -Match 'self update'
        $src = ((Get-Content (Join-Path $script:RepoRoot 'shared/tools.json') -Raw | ConvertFrom-Json).uvTools | Where-Object name -eq 'server-motd').source
        $log | Should -Match ('tool install "?server-motd @ ' + [regex]::Escape($src))
    }
    It 'removes what the old theme script left, after the pins' {
        Invoke-NowhereToolsUpdate -Role server -RepoRoot $script:Fx 6> $null | Should -BeTrue
        Join-Path $script:Fx 'cleanup.ran' | Should -Exist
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
# and admin), uv is a fake on PATH and Sync-Pins.ps1 a fake in a fake clone.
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
        New-Item -ItemType Directory -Path (Join-Path $script:Fx 'bootstrap/lib'), (Join-Path $script:Fx 'uvbin') -Force | Out-Null
        $script:Pins = Join-Path $script:Fx 'bootstrap/lib/Sync-Pins.ps1'
        Set-Content $script:Pins 'param($Role, $RepoRoot) exit 0'
        Set-Content (Join-Path $script:Fx 'bootstrap/lib/ThemeCleanup.ps1') ''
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
        Mock Start-Process { } -ParameterFilter { $FilePath -eq 'cleanmgr.exe' }    }
    AfterEach {
        $env:PATH = $script:SavedPath
        Remove-Item Env:FAKE_UV_EXIT -ErrorAction SilentlyContinue
        Remove-Item $script:Fx -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'all steps ok gives no failures and says the update is complete' {
        $all = @(Invoke-NowhereUpdate -Steps $script:Every -Role server -RepoRoot $script:Fx -ModuleDir $script:Mods -PinIds 'Valve.Steam' 3>&1 6>&1)
        $results = @($all | Where-Object { $_.PSObject.Properties['Step'] })
        $results.Step | Should -Be $script:Every
        & $script:Failed $results | Should -BeNullOrEmpty
        ($all | Where-Object { $_ -is [System.Management.Automation.WarningRecord] }) | Should -BeNullOrEmpty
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
    It 'warns that the update finished with errors, naming the failed steps' {
        Mock wsl.exe { $global:LASTEXITCODE = 1 } -ParameterFilter { $args -contains '--update' }
        Mock Install-WindowsUpdate { throw 'service unavailable' }
        $warnings = @(Invoke-NowhereUpdate -Steps $script:Every -Role server -RepoRoot $script:Fx -ModuleDir $script:Mods 3>&1 6> $null |
            Where-Object { $_ -is [System.Management.Automation.WarningRecord] } | ForEach-Object Message)
        $warnings | Should -Contain 'Update finished with errors (Windows, WSL)'
    }
    It 'a pins failure fails the Tools step' {
        Set-Content $script:Pins 'param($Role, $RepoRoot) Write-Warning "uv tool install server-motd failed"; exit 1'
        $results = & $script:Run
        & $script:Failed $results | Should -Be @('Tools')
    }
    It 'a failed uv self update fails the Tools step, and the pins still run' {
        $env:FAKE_UV_EXIT = '1'
        Set-Content $script:Pins ('param($Role, $RepoRoot) Set-Content "{0}" ran; exit 0' -f (Join-Path $script:Fx 'pins.ran'))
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
    It 'a failed Store app fails the Store step; the agent''s fallback does not' {
        Mock powershell.exe { $global:LASTEXITCODE = 1 }
        & $script:Failed (& $script:Run -Steps 'Store') | Should -Be @('Store')
        Mock powershell.exe { $global:LASTEXITCODE = 2 }
        & $script:Failed (& $script:Run -Steps 'Store') | Should -BeNullOrEmpty
    }
}
