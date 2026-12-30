#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }
# The Windows tool list and the steps that install pinned tools, against a
# fixture tool list.

BeforeAll {
    $script:RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
    . (Join-Path $script:RepoRoot 'setup/windows/helpers/tool-list.ps1')
    . (Join-Path $script:RepoRoot 'setup/windows/helpers/uv-tools.ps1')
    # Pester mocks only commands that exist; PowerShellGet is not on every host.
    if (-not (Get-Command Install-Module -ErrorAction SilentlyContinue)) {
        function global:Install-Module { param($Name, $RequiredVersion, $Scope, [switch]$Force, [switch]$AllowClobber, [switch]$SkipPublisherCheck) }
        $script:DefinedInstallModule = $true
    }
    if (-not (Get-Command Install-PSResource -ErrorAction SilentlyContinue)) {
        function global:Install-PSResource { param($Name, $Version, $Repository, $Scope, [switch]$TrustRepository) }
        $script:DefinedInstallPSResource = $true
    }
    $script:ModulePin = Join-Path $script:RepoRoot 'setup/linux/helpers/install-module.ps1'

    function New-PlanFixture {
        param([object[]]$Modules = @(@{ name = 'HaveIt'; version = '1.0.0' }, @{ name = 'NeedIt'; version = '2.0.0' }))
        $d = Join-Path ([IO.Path]::GetTempPath()) ('nowhere-plan-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path (Join-Path $d 'powershell') -Force | Out-Null
        Set-Content (Join-Path $d 'tools.json') @'
{ "tools": [
    { "name": "corewg", "layer": "core", "packages": { "winget": "W.Core", "apt": "core" } },
    { "name": "devwg",  "layer": "dev",  "packages": { "winget": "W.Dev" } },
    { "name": "aptonly", "layer": "core", "packages": { "apt": "aptonly" } },
    { "name": "notuser", "layer": "core", "roles": ["devbox", "server"], "packages": { "winget": "W.NotUser" } },
    { "name": "uv",     "layer": "core", "installer": "astral", "packages": {} }
  ],
  "python": "3.12",
  "uvTools": [
    { "name": "bysource",  "source": "git+https://x/y@0123", "roles": ["server"] },
    { "name": "byversion", "version": "0.9.1", "roles": ["server", "devbox"] },
    { "name": "linuxonly", "version": "1.0", "roles": ["devbox"], "platforms": ["linux"] },
    { "name": "winonly",   "version": "2.0", "roles": ["devbox"], "platforms": ["windows"] }
  ] }
'@
        # A step finds the tool list in its own clone, so the fixture has the steps too
        New-Item -ItemType Directory -Path (Join-Path $d 'setup') -Force | Out-Null
        Copy-Item (Join-Path $script:RepoRoot 'setup/windows') (Join-Path $d 'setup/windows') -Recurse
        Set-Content (Join-Path $d 'powershell/modules.json') (@{ modules = $Modules } | ConvertTo-Json -Depth 3)
        $d
    }

    # A uv on PATH that logs its arguments and lists nothing as installed.
    function New-UvShim {
        $d = Join-Path ([IO.Path]::GetTempPath()) ('nowhere-uv-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $d -Force | Out-Null
        if ($IsWindows) { Set-Content (Join-Path $d 'uv.cmd') "@echo %*>> `"%~dp0uv.log`"" }
        else {
            Set-Content (Join-Path $d 'uv') "#!/bin/sh`necho `"`$*`" >> `"`$(dirname `"`$0`")/uv.log`""
            chmod +x (Join-Path $d 'uv')
        }
        $d
    }
}

AfterAll {
    if ($script:DefinedInstallModule) { Remove-Item function:global:Install-Module -ErrorAction SilentlyContinue }
    if ($script:DefinedInstallPSResource) { Remove-Item function:global:Install-PSResource -ErrorAction SilentlyContinue }
}

Describe 'Get-NowhereToolList' {
    BeforeAll { $script:Fx = New-PlanFixture }
    AfterAll { Remove-Item $script:Fx -Recurse -Force -ErrorAction SilentlyContinue }

    It 'layers: core everywhere, dev on a devbox only' {
        $server = Get-NowhereToolList -Role server -RepoRoot $script:Fx
        $devbox = Get-NowhereToolList -Role devbox -RepoRoot $script:Fx
        ($server | Where-Object Source -eq 'winget-package').Id | Should -Be @('W.Core', 'W.NotUser')
        ($devbox | Where-Object Source -eq 'winget-package').Id | Should -Be @('W.Core', 'W.Dev', 'W.NotUser')
    }
    It 'roles narrows a tool to those roles' {
        $user = Get-NowhereToolList -Role user -RepoRoot $script:Fx
        ($user | Where-Object Source -eq 'winget-package').Id | Should -Be @('W.Core')
    }
    It 'plans the uv installer and skips tools with no winget package' {
        $plan = Get-NowhereToolList -Role server -RepoRoot $script:Fx
        ($plan | Where-Object Source -eq 'installer').Installer | Should -Be 'astral'
        $plan.Name | Should -Not -Contain 'aptonly'
    }
    It 'uv tool specs: by role, from source or version' {
        (Get-NowhereToolList -Role server -RepoRoot $script:Fx | Where-Object Source -eq 'python-tool').Spec |
            Should -Be @('bysource @ git+https://x/y@0123', 'byversion==0.9.1')
        # 'platforms' limits a tool to Linux or Windows
        (Get-NowhereToolList -Role devbox -RepoRoot $script:Fx | Where-Object Source -eq 'python-tool').Spec |
            Should -Be @('byversion==0.9.1', 'winonly==2.0')
    }
    It 'plans the default Python on every role' {
        foreach ($role in 'devbox', 'user', 'server') {
            (Get-NowhereToolList -Role $role -RepoRoot $script:Fx | Where-Object Source -eq 'python').Version | Should -Be '3.12'
        }
    }
    It 'leaves out the infrastructure tools when the answer is no' {
        $saved = $env:NOWHERE_INFRASTRUCTURE
        try {
            # no answer (a devbox from before the question) and yes both plan them
            foreach ($answer in $null, '1') {
                $env:NOWHERE_INFRASTRUCTURE = $answer
                (Get-NowhereToolList -Role devbox -RepoRoot $script:RepoRoot).Name | Should -Contain 'kubectl'
            }
            $env:NOWHERE_INFRASTRUCTURE = '0'
            $names = (Get-NowhereToolList -Role devbox -RepoRoot $script:RepoRoot).Name
            foreach ($n in 'kubectl', 'helm', 'k9s', 'docker', 'tofu', 'sops', 'age') { $names | Should -Not -Contain $n }
            foreach ($n in 'gh', 'gitleaks', 'code', 'diskgenius', 'wiztree', 'hxd', 'veracrypt', 'prek') { $names | Should -Contain $n }
        } finally { $env:NOWHERE_INFRASTRUCTURE = $saved }
    }
    It 'plans every pinned module at its version' {
        $m = Get-NowhereToolList -Role devbox -RepoRoot $script:Fx | Where-Object Source -eq 'powershell-module'
        $m | ForEach-Object { "$($_.Name) $($_.Version)" } | Should -Be @('HaveIt 1.0.0', 'NeedIt 2.0.0')
    }
    It 'plans modules by role and platform, with their publisher check' {
        $fx = New-PlanFixture -Modules @(
            @{ name = 'Everywhere'; version = '1.0' },
            @{ name = 'DevOnly'; version = '2.0'; roles = @('devbox'); skipPublisherCheck = $true },
            @{ name = 'LinuxOnly'; version = '3.0'; platforms = @('linux') },
            @{ name = 'WinOnly'; version = '4.0'; platforms = @('windows') })
        try {
            $dev = @(Get-NowhereToolList -Role devbox -RepoRoot $fx | Where-Object Source -eq 'powershell-module')
            $dev.Name | Should -Be @('Everywhere', 'DevOnly', 'WinOnly')
            ($dev | Where-Object Name -eq 'DevOnly').SkipPublisherCheck | Should -BeTrue
            ($dev | Where-Object Name -eq 'Everywhere').SkipPublisherCheck | Should -BeFalse
            (Get-NowhereToolList -Role server -RepoRoot $fx | Where-Object Source -eq 'powershell-module').Name | Should -Be @('Everywhere', 'WinOnly')
        } finally { Remove-Item $fx -Recurse -Force -ErrorAction SilentlyContinue }
    }
    It 'plans the shipped manifests on every role' {
        foreach ($role in 'devbox', 'user', 'server') {
            $plan = @(Get-NowhereToolList -Role $role -RepoRoot $script:RepoRoot)
            $plan.Count | Should -BeGreaterThan 0
            ($plan | Where-Object Source -eq 'powershell-module').Count | Should -BeGreaterThan 0
        }
        (Get-NowhereToolList -Role server -RepoRoot $script:RepoRoot | Where-Object Source -eq 'python-tool').Name | Should -Contain 'server-motd'
    }
}

Describe 'Test-NowhereUvToolPinned' {
    It 'matches a source pin only at that source' {
        $spec = 'tool @ git+https://x/y@aaa'
        Test-NowhereUvToolPinned -Spec $spec -Listed @('tool v0.1.0 [required:  git+https://x/y@aaa]') | Should -BeTrue
        Test-NowhereUvToolPinned -Spec $spec -Listed @('tool v0.1.0 [required:  git+https://x/y@bbb]') | Should -BeFalse
        Test-NowhereUvToolPinned -Spec $spec -Listed @('other v0.1.0 [required:  git+https://x/y@aaa]') | Should -BeFalse
    }
    It 'matches a version pin exactly' {
        Test-NowhereUvToolPinned -Spec 'tool==1.2' -Listed @('tool v1.2 [required: ==1.2]') | Should -BeTrue
        Test-NowhereUvToolPinned -Spec 'tool==1.2' -Listed @('tool v1.2.1 [required: ==1.2.1]') | Should -BeFalse
        Test-NowhereUvToolPinned -Spec 'tool==1.2' -Listed @() | Should -BeFalse
    }
}

Describe 'pinned tool steps' {
    BeforeAll {
        # Run-Step <fixture> <role> <step>: as setup does it
        function Run-Step($Fixture, $Role, $Step) {
            $env:NOWHERE_ROLE = $Role
            $global:LASTEXITCODE = 0
            & (Join-Path $Fixture "setup/windows/steps/$Step.ps1")
        }
    }
    # Every test gets the uv shim first on PATH: the real uv is never reached.
    BeforeEach {
        $script:Fx = New-PlanFixture
        $script:UvDir = New-UvShim
        $script:SavedPath = $env:PATH
        $script:SavedRole = $env:NOWHERE_ROLE
        $env:PATH = $script:UvDir + [IO.Path]::PathSeparator + $env:PATH
    }
    AfterEach {
        $env:PATH = $script:SavedPath
        $env:NOWHERE_ROLE = $script:SavedRole
        Remove-Item $script:Fx, $script:UvDir -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'installs exactly the missing pinned modules, never floating' {
        Mock Get-Module { if ($Name -eq 'HaveIt') { [pscustomobject]@{ Version = [version]'1.0.0' } } }
        Mock Install-Module { }
        Run-Step $script:Fx devbox 08-powershell-modules 6> $null
        Should -Invoke Install-Module -Times 1 -Exactly
        Should -Invoke Install-Module -Times 1 -Exactly -ParameterFilter { $Name -eq 'NeedIt' -and $RequiredVersion -eq '2.0.0' }
    }
    It 'reports a failed install and carries on, exit 1' {
        Mock Get-Module { }
        Mock Install-Module { if ($Name -eq 'HaveIt') { throw 'boom' } }
        $warn = Run-Step $script:Fx devbox 08-powershell-modules 6>&1
        $LASTEXITCODE | Should -Be 1
        "$warn" | Should -Match '\[X\].*HaveIt'
        Should -Invoke Install-Module -Times 1 -Exactly -ParameterFilter { $Name -eq 'NeedIt' }
    }
    It 'skips the publisher check only for a module that asks for it' {
        $fx = New-PlanFixture -Modules @(@{ name = 'Plain'; version = '1.0.0' }, @{ name = 'Inbox'; version = '2.0.0'; skipPublisherCheck = $true })
        Mock Get-Module { }
        Mock Install-Module { }
        try { Run-Step $fx devbox 08-powershell-modules 6> $null } finally { Remove-Item $fx -Recurse -Force -ErrorAction SilentlyContinue }
        Should -Invoke Install-Module -Times 1 -Exactly -ParameterFilter { $Name -eq 'Inbox' -and $SkipPublisherCheck }
        Should -Invoke Install-Module -Times 1 -Exactly -ParameterFilter { $Name -eq 'Plain' -and -not $SkipPublisherCheck }
    }
    Context 'uv tools' {
        BeforeEach {
            Mock Get-Module { [pscustomobject]@{ Version = [version]'1.0.0' } }
            Mock Install-Module { }
        }
        It 'installs each planned uv tool for the role' {
            Run-Step $script:Fx server 06-python 6> $null
            $log = Get-Content (Join-Path $script:UvDir 'uv.log')
            ($log -join "`n") | Should -Match 'tool install "?bysource @ git\+https://x/y@0123'
            ($log -join "`n") | Should -Match 'tool install "?byversion==0\.9\.1'
        }
        It 'says so when uv is absent' {
            $env:PATH = @($script:SavedPath -split [IO.Path]::PathSeparator | Where-Object {
                    $_ -and -not (Test-Path (Join-Path $_ 'uv.exe')) -and -not (Test-Path (Join-Path $_ 'uv'))
                }) -join [IO.Path]::PathSeparator
            { Run-Step $script:Fx server 06-python } | Should -Throw 'uv not found*'
        }
    }
}

Describe 'install-module.ps1 (Linux)' {
    It 'installs exactly the pinned version when it is missing' {
        Mock Get-Module { [pscustomobject]@{ Version = [version]'1.9.0' } }
        Mock Install-PSResource { }
        & $script:ModulePin -Name Tool -Version 2.0.0 6> $null
        $LASTEXITCODE | Should -Be 0
        Should -Invoke Install-PSResource -Times 1 -Exactly -ParameterFilter { $Name -eq 'Tool' -and $Version -eq '[2.0.0]' -and $Scope -eq 'CurrentUser' }
    }
    It 'does nothing when the pinned version is installed' {
        Mock Get-Module { [pscustomobject]@{ Version = [version]'2.0.0' } }
        Mock Install-PSResource { }
        & $script:ModulePin -Name Tool -Version 2.0.0 6> $null
        $LASTEXITCODE | Should -Be 0
        Should -Invoke Install-PSResource -Times 0 -Exactly
    }
    It 'exits 1 when the install fails' {
        Mock Get-Module { }
        Mock Install-PSResource { throw 'boom' }
        & $script:ModulePin -Name Tool -Version 2.0.0 2> $null 6> $null
        $LASTEXITCODE | Should -Be 1
    }
}
