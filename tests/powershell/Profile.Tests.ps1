#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll { . (Join-Path $PSScriptRoot 'Sandbox.ps1') }

# Role gating and the shared local-override checks (defaults, values win, an
# empty file) are rows of tests/parity.txt, run by Parity.Tests.ps1.

Describe 'local override' {
    It 'is sourced before conf.d, so conf.d reads its values' {
        $local = '$NowhereAnsibleWslDistro = "ubuntu"; $NowhereGotoBookmarks = @{ lab = "/lab" }'
        $r = Invoke-NowhereSession -Role devbox -LocalOverride $local -Probe '"distro=$script:AnsibleWslDistro"; "marks=" + ((goto | Out-String) -match "lab")'
        $r.Output | Should -Contain 'distro=ubuntu'
        $r.Output | Should -Contain 'marks=True'
    }
}

Describe 'theme file' {
    BeforeAll { $script:Core = Get-NowhereCoreToolList }
    It 'is sourced when present' {
        $r = Invoke-NowhereSession -Role devbox -Tools $script:Core -ThemeFile '"theme ran"'
        $r.Errors | Should -BeNullOrEmpty
        $r.Output | Should -Contain 'theme ran'
    }
    It 'loads after conf.d, so a color it sets wins' {
        $theme = 'Set-PSReadLineOption -Colors @{ Comment = "`e[33m" }'
        $probe = '$o = Get-PSReadLineOption; "comment=" + ($o.CommentColor -replace "`e", "ESC"); "string=" + ($o.StringColor -replace "`e", "ESC")'
        $r = Invoke-NowhereSession -Role devbox -ThemeFile $theme -Probe $probe
        $r.Errors | Should -BeNullOrEmpty
        $r.Output | Should -Contain 'comment=ESC[33m'
        $r.Output | Should -Contain 'string=ESC[32m'   # untouched: still the conf.d color
    }
    It 'is optional: a missing file prints nothing' {
        $none  = Invoke-NowhereSession -Role devbox -Tools $script:Core
        $empty = Invoke-NowhereSession -Role devbox -Tools $script:Core -ThemeFile ''
        $none.Errors | Should -BeNullOrEmpty
        $none.ExitCode | Should -Be 0
        $none.Output | Should -Be $empty.Output
    }
}

Describe 'tool settings' {
    BeforeAll {
        $script:Probe = '"BAT_CONFIG_PATH","RIPGREP_CONFIG_PATH","LESSOPEN","MANPAGER","FZF_DEFAULT_COMMAND","FZF_CTRL_T_COMMAND","FZF_ALT_C_COMMAND","FZF_CTRL_T_OPTS","FZF_ALT_C_OPTS","FZF_CTRL_R_OPTS" | ForEach-Object { "$_=" + [Environment]::GetEnvironmentVariable($_) }'
        $script:Cfg = Join-Path $script:RepoRoot 'shared/config'
    }
    It 'points bat, ripgrep, less and fzf at their settings' {
        $r = Invoke-NowhereSession -Role server -Tools bat, fd, eza, col -Probe $script:Probe
        $r.Errors | Should -BeNullOrEmpty
        $r.Output | Should -Contain "BAT_CONFIG_PATH=$(Join-Path $script:Cfg 'bat.conf')"
        $r.Output | Should -Contain "RIPGREP_CONFIG_PATH=$(Join-Path $script:Cfg 'ripgreprc')"
        $r.Output | Should -Contain 'LESSOPEN=|bat --color=always --style=plain --paging=never --wrap=never %s'
        $r.Output | Should -Contain "MANPAGER=sh -c 'col -bx | bat --language=man --style=plain'"
        $r.Output | Should -Contain 'FZF_DEFAULT_COMMAND=fd --type f --hidden --exclude .git'
        $r.Output | Should -Contain 'FZF_CTRL_T_COMMAND=fd --type f --hidden --exclude .git'
        $r.Output | Should -Contain 'FZF_ALT_C_COMMAND=fd --type d --hidden --exclude .git'
        $r.Output | Should -Contain "FZF_CTRL_T_OPTS=--layout reverse --border --preview 'bat --color=always --style=numbers --line-range=:300 {}'"
        $r.Output | Should -Contain "FZF_ALT_C_OPTS=--layout reverse --border --preview 'eza --tree --level=2 --color=always --icons {}'"
        $r.Output | Should -Contain 'FZF_CTRL_R_OPTS=--layout reverse --border'
    }
    It 'uses the apt names batcat and fdfind' {
        $r = Invoke-NowhereSession -Role server -Tools batcat, fdfind -Probe $script:Probe
        $r.Errors | Should -BeNullOrEmpty
        $r.Output | Should -Contain 'LESSOPEN=|batcat --color=always --style=plain --paging=never --wrap=never %s'
        $r.Output | Should -Contain 'FZF_DEFAULT_COMMAND=fdfind --type f --hidden --exclude .git'
        $r.Output | Should -Contain "FZF_CTRL_T_OPTS=--layout reverse --border --preview 'batcat --color=always --style=numbers --line-range=:300 {}'"
    }
    It 'sets no tool command when the tool is missing' {
        $r = Invoke-NowhereSession -Role server -Probe $script:Probe
        $r.Errors | Should -BeNullOrEmpty
        $r.Output | Should -Contain "BAT_CONFIG_PATH=$(Join-Path $script:Cfg 'bat.conf')"
        $r.Output | Should -Contain 'LESSOPEN='
        $r.Output | Should -Contain 'MANPAGER='
        $r.Output | Should -Contain 'FZF_DEFAULT_COMMAND='
        $r.Output | Should -Contain 'FZF_CTRL_T_OPTS=--layout reverse --border'
        $r.Output | Should -Contain 'FZF_ALT_C_OPTS=--layout reverse --border'
    }
}

Describe 'line editor keys' {
    BeforeAll {
        $probe = 'Get-PSReadLineKeyHandler -Bound | ForEach-Object { "$($_.Key)=$($_.Function)" }'
        $script:Keys = (Invoke-NowhereSession -Role server -Probe $probe).Output
    }
    It 'Ctrl+x Ctrl+e edits the line in the editor' { $script:Keys | Should -Contain 'Ctrl+x,Ctrl+e=ViEditVisually' }
    It 'Esc Esc toggles sudo in front of the line' { $script:Keys | Should -Contain 'Escape,Escape=SudoToggle' }
}

Describe 'duf' {
    It 'runs with the ansi theme' {
        $r = Invoke-NowhereSession -Role server -Tools duf -Probe 'duf /'
        $r.Errors | Should -BeNullOrEmpty
        $r.Output | Should -Contain 'duf --theme ansi /'
    }
}

Describe 'extract and copypath' {
    It 'extract unpacks a zip into the current directory' {
        $probe = @'
$d = Join-Path ([IO.Path]::GetTempPath()) ('nowhere-x-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path (Join-Path $d 'src') -Force | Out-Null
Set-Content (Join-Path $d 'src/hello.txt') 'hi'
Compress-Archive -Path (Join-Path $d 'src/hello.txt') -DestinationPath (Join-Path $d 'a.zip')
Set-Location $d; extract a.zip
"got=" + (Get-Content (Join-Path $d 'hello.txt'))
Set-Location ~; Remove-Item $d -Recurse -Force
'@
        $r = Invoke-NowhereSession -Role server -Probe $probe
        $r.Errors | Should -BeNullOrEmpty
        $r.Output | Should -Contain 'got=hi'
    }
    It 'extract names a file it cannot unpack' {
        $r = Invoke-NowhereSession -Role server -Probe 'extract nothing-here.zip'
        ($r.Errors -join "`n") | Should -Match 'extract: nothing-here\.zip: no such file'
    }
}
