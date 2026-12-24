#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }
# What the Windows scripts print and log (setup/windows/helpers/messages.ps1); the
# zsh suite's scenarios-output.sh checks messages.sh the same way.

BeforeAll {
    $script:Helper = (Resolve-Path (Join-Path $PSScriptRoot '../../setup/windows/helpers/messages.ps1')).Path
    . $script:Helper
    $script:Names = 'LOCALAPPDATA', 'NOWHERE_LOG', 'NOWHERE_LOG_MAX', 'NOWHERE_DEBUG', 'NO_COLOR'
}

Describe 'messages.ps1' {
    BeforeEach {
        $script:Saved = @{}
        foreach ($n in $script:Names) { $script:Saved[$n] = [Environment]::GetEnvironmentVariable($n); [Environment]::SetEnvironmentVariable($n, $null) }
        $script:Dir = Join-Path ([IO.Path]::GetTempPath()) ('nowhere-msg-' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $script:Dir | Out-Null
        $env:LOCALAPPDATA = $script:Dir
        $script:Log = Join-Path $script:Dir 'nowhere/install.log'
    }
    AfterEach {
        foreach ($n in $script:Names) { [Environment]::SetEnvironmentVariable($n, $script:Saved[$n]) }
        Remove-Item $script:Dir -Recurse -Force -ErrorAction SilentlyContinue
    }

    It 'parses as Windows PowerShell 5.1 would: plain ASCII, no newer operators' {
        $text = Get-Content -LiteralPath $script:Helper -Raw
        $text | Should -Not -Match '[^\x00-\x7F]'
        $text | Should -Not -Match '\?\?|\?\.\w|\s&&\s|\s\|\|\s'
    }
    It 'gives each kind of line its marker and color, and only the marker is colored' {
        $all = @(& { Say 'a'; Warn 'b'; Fail 'c'; Trace 'hidden' } 6>&1)
        ($all -join '') | Should -Be '[*] a[!] b[X] c'
        @($all | Where-Object { "$_" -match '^\[.\]$' }).ForEach({ "$($_.MessageData.Message) $($_.MessageData.ForegroundColor)" }) |
            Should -Be @('[*] Green', '[!] Yellow', '[X] Red')
        $env:NO_COLOR = '1'
        @(& { Say 'a' } 6>&1 | Where-Object { "$($_.MessageData.ForegroundColor)" -eq 'Green' }) | Should -BeNullOrEmpty
    }
    It 'runs a command as one line, and logs its output' {
        Open-Log install
        $all = @(Invoke-Logged 'Good' { 'noise' } 6>&1)
        $all[-1] | Should -BeTrue
        ($all[0..($all.Count - 2)] -join '') | Should -Match '\[\*\] Good\.\.\.(\[\*\] Good\.\.\.)?done\.$'
        Get-Content $script:Log | Should -Contain '    noise'
    }
    It 'shows the last 10 lines and the log when a command fails or throws' {
        Open-Log install
        $all = @(Invoke-Logged 'Bad' { 1..15; $global:LASTEXITCODE = 7 } 6>&1)
        $all[-1] | Should -BeFalse
        $lines = @($all | ForEach-Object { "$_" })
        $lines | Should -Contain '    6'; $lines | Should -Not -Contain '    5'
        $lines | Should -Contain "    Log: $env:NOWHERE_LOG"
        ($lines -join '') | Should -Match '\[X\] Bad\.\.\.failed \(exit 7\)\.'
        Get-Content $script:Log | Should -Contain '    1'
        (@(Invoke-Logged 'Thrown' { throw 'no luck' } 6>&1) -join '') | Should -Match 'Thrown\.\.\.failed\.\s+no luck'
    }
    It 'a command keeps the variables of the script it is in' {
        $text = 'mine'; $module = 'mine'; $optional = 'mine'; $reason = 'mine'; $command = 'mine'
        $global:Seen = $null
        $null = Invoke-Logged 'Vars' { $global:Seen = "$text $module $optional $reason $command" } 6>&1
        $global:Seen | Should -Be 'mine mine mine mine mine'
    }
    It 'an optional command''s failure is a warning' {
        (@(Invoke-Logged -Optional 'Maybe' { $global:LASTEXITCODE = 1 } 6>&1) -join '') | Should -Match '\[!\] Maybe\.\.\.failed'
    }
    It 'keeps five old logs, and adds to one that is not full' {
        $env:NOWHERE_LOG_MAX = '1'
        foreach ($i in 1..8) { $env:NOWHERE_LOG = $null; Open-Log install; Say "run$i" 6> $null }
        (Get-ChildItem (Split-Path $script:Log)).Name | Sort-Object | Should -Be @('install.log', 'install.log.1', 'install.log.2', 'install.log.3', 'install.log.4', 'install.log.5')
        Get-Content $script:Log -Raw | Should -Match 'run8'
        Get-Content "$script:Log.5" -Raw | Should -Match 'run3'
        $env:NOWHERE_LOG_MAX = $null; $env:NOWHERE_LOG = $null; Open-Log install
        Get-Content $script:Log -Raw | Should -Match 'run8'
    }
    It 'a log that cannot be written stops nothing' {
        $env:LOCALAPPDATA = Join-Path $script:Dir 'file'; Set-Content $env:LOCALAPPDATA 'x'
        (@(Open-Log install 6>&1) -join '') | Should -Match "\[!\] Can't write"
        @(Invoke-Logged 'Good' { } 6>&1)[-1] | Should -BeTrue
    }
}
