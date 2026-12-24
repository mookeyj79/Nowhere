#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }
# install.ps1, the fresh-machine one-liner, in a child pwsh with a fake winget
# on PATH, a local "remote" (its setup.ps1 only logs the role) to clone, and
# no host git until the fake winget "installs" it.

BeforeAll {
    $script:RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
    $script:Pwsh = (Get-Process -Id $PID).Path
    $script:RealGit = (Get-Command git -CommandType Application | Select-Object -First 1).Source
    $script:Roots = @()

    # Writes an executable shim: a .cmd on Windows, a sh script elsewhere.
    function New-Shim($Dir, $Name, $Windows, $Unix) {
        if ($IsWindows) { Set-Content (Join-Path $Dir "$Name.cmd") "@echo off`r`n$Windows" }
        else {
            $p = Join-Path $Dir $Name
            Set-Content $p "#!/bin/sh`n$Unix"
            chmod +x $p
        }
    }

    function New-InstallSandbox {
        $root = Join-Path ([IO.Path]::GetTempPath()) ('nowhere-in-' + [guid]::NewGuid().ToString('N'))
        $script:Roots += $root
        $sb = [pscustomobject]@{
            Root = $root; Bin = (Join-Path $root 'fakebin'); Home = (Join-Path $root 'home')
            Remote = (Join-Path $root 'remote'); Host = (Join-Path $root 'host')
        }
        New-Item -ItemType Directory -Path $sb.Bin, $sb.Home, $sb.Host, (Join-Path $sb.Remote 'setup/windows') | Out-Null
        # The host's tools minus git and pwsh (Windows: System32 holds neither).
        if (-not $IsWindows) {
            foreach ($f in Get-ChildItem /usr/bin, /bin -ErrorAction SilentlyContinue) {
                if ($f.Name -in 'git', 'pwsh' -or $f.Name -match '[\[\]*?]') { continue }
                $link = Join-Path $sb.Host $f.Name
                if (-not (Test-Path -LiteralPath $link)) { New-Item -ItemType SymbolicLink -Path $link -Target $f.FullName | Out-Null }
            }
        }
        # winget: logs, and "installs" git by writing a shim to the real one.
        New-Shim $sb.Bin 'winget' `
            "echo winget %*>> `"%~dp0winget.log`"`r`nif `"%3`"==`"Git.Git`" echo @`"$script:RealGit`" %%*> `"%~dp0git.cmd`"" `
            "echo winget `"`$*`" >> `"`$(dirname `"`$0`")/winget.log`"`ncase `"`$3`" in Git.Git) printf '#!/bin/sh\nexec $script:RealGit `"`$@`"\n' > `"`$(dirname `"`$0`")/git`"; chmod +x `"`$(dirname `"`$0`")/git`" ;; esac"
        # The remote's setup only logs its role. (A child pwsh puts its own
        # directory first on PATH, so install.ps1 always finds the real pwsh.)
        Set-Content (Join-Path $sb.Remote 'setup/windows/setup.ps1') "Add-Content '$(Join-Path $sb.Bin 'setup.log')' (@('setup') + `$args -join ' ')"
        & $script:RealGit -C $sb.Remote init -q
        & $script:RealGit -C $sb.Remote add -A
        & $script:RealGit -C $sb.Remote -c user.name=t -c user.email=t@t commit -q -m init
        $sb
    }

    function Invoke-Install($Sb, [string[]]$Arguments) {
        $saved = @{}
        $vars = @{
            PATH = ($Sb.Bin, $(if ($IsWindows) { Join-Path $env:SystemRoot 'System32' } else { $Sb.Host })) -join [IO.Path]::PathSeparator
            HOME = $Sb.Home; USERPROFILE = $Sb.Home; NOWHERE_REPO = $Sb.Remote; NOWHERE_DIR = $null
            GIT_CONFIG_GLOBAL = $(if ($IsWindows) { 'NUL' } else { '/dev/null' }); GIT_CONFIG_NOSYSTEM = '1'
            LOCALAPPDATA = (Join-Path $Sb.Home 'AppData/Local')
        }
        foreach ($k in $vars.Keys) { $saved[$k] = [Environment]::GetEnvironmentVariable($k); [Environment]::SetEnvironmentVariable($k, $vars[$k]) }
        try {
            $out = & $script:Pwsh -NoProfile -NonInteractive -File (Join-Path $script:RepoRoot 'install.ps1') @Arguments 2>&1 | Out-String
            [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = $out }
        }
        finally { foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k]) } }
    }

    function Read-InLog($Sb, $Name) {
        $p = Join-Path $Sb.Bin $Name
        if (Test-Path $p) { @(Get-Content $p | ForEach-Object { $_.Trim() }) } else { @() }
    }
}
AfterAll { foreach ($r in $script:Roots) { Remove-Item $r -Recurse -Force -ErrorAction SilentlyContinue } }

Describe 'install.ps1' {
    It 'on a fresh machine installs Git with winget (PowerShell 7 when missing), clones, and sets up the role' {
        $sb = New-InstallSandbox
        $r = Invoke-Install $sb devbox
        $r.ExitCode | Should -Be 0 -Because $r.Output
        $log = @(Read-InLog $sb 'winget.log')
        ($log -match 'Microsoft\.PowerShell').Count | Should -Be 0 -Because 'pwsh is already on PATH'
        ($log -match 'Git\.Git').Count | Should -Be 1
        Test-Path (Join-Path $sb.Home '.nowhere/.git') | Should -BeTrue
        Read-InLog $sb 'setup.log' | Should -Be @('setup devbox')
    }
    It 'on a re-run fast-forwards the clone and installs nothing' {
        $sb = New-InstallSandbox
        (Invoke-Install $sb user).ExitCode | Should -Be 0
        Remove-Item (Join-Path $sb.Bin 'winget.log')
        Set-Content (Join-Path $sb.Remote 'README') 'more'
        & $script:RealGit -C $sb.Remote add -A
        & $script:RealGit -C $sb.Remote -c user.name=t -c user.email=t@t commit -q -m next
        $r = Invoke-Install $sb user
        $r.ExitCode | Should -Be 0 -Because $r.Output
        (& $script:RealGit -C (Join-Path $sb.Home '.nowhere') rev-parse HEAD) | Should -Be (& $script:RealGit -C $sb.Remote rev-parse HEAD)
        Read-InLog $sb 'winget.log' | Should -BeNullOrEmpty
        (Read-InLog $sb 'setup.log').Count | Should -Be 2
    }
    It 'refuses a bad role or a non-clone directory before installing or cloning anything' {
        $sb = New-InstallSandbox
        (Invoke-Install $sb laptop).ExitCode | Should -Not -Be 0
        Read-InLog $sb 'winget.log' | Should -BeNullOrEmpty
        Test-Path (Join-Path $sb.Home '.nowhere') | Should -BeFalse
        New-Item -ItemType Directory (Join-Path $sb.Home '.nowhere') | Out-Null
        Set-Content (Join-Path $sb.Home '.nowhere/notes.txt') 'x'
        $r = Invoke-Install $sb server
        $r.ExitCode | Should -Not -Be 0
        $r.Output | Should -Match '\[X\] .* is not a git clone'
        Read-InLog $sb 'setup.log' | Should -BeNullOrEmpty
    }
    It 'hands its options to setup, and tells an install from a preview and a no' {
        $sb = New-InstallSandbox
        $r = Invoke-Install $sb @('devbox', '-NoInfrastructure', '-Yes')
        $r.ExitCode | Should -Be 0 -Because $r.Output
        Read-InLog $sb 'setup.log' | Should -Be @('setup devbox -NoInfrastructure -Yes')
        # setup says how it went, so install.ps1 doesn't
        $r.Output.Trim() | Should -Match 'Downloading Nowhere to .*\.nowhere\.\.\.done\.$'
        $r = Invoke-Install $sb @('server', '-Preview')
        $r.ExitCode | Should -Be 0 -Because $r.Output
        Set-Content (Join-Path $sb.Remote 'setup/windows/setup.ps1') 'exit 3'
        & $script:RealGit -C $sb.Remote -c user.name=t -c user.email=t@t commit -qam no
        $r = Invoke-Install $sb server
        $r.ExitCode | Should -Be 0 -Because $r.Output
        $r.Output | Should -Match 'not set up'
        # only a devbox has the infrastructure choice
        $sb = New-InstallSandbox
        (Invoke-Install $sb @('server', '-Infrastructure')).ExitCode | Should -Not -Be 0
        Test-Path (Join-Path $sb.Home '.nowhere') | Should -BeFalse
    }
}
