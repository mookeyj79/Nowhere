#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    . (Join-Path $PSScriptRoot 'Setup.Sandbox.ps1')
    $script:Manifest = Get-Content (Join-Path $script:RepoRoot 'tools.json') -Raw -ErrorAction SilentlyContinue | ConvertFrom-Json
}
AfterAll { Remove-SetupSandboxes }

Describe 'role argument' {
    It 'rejects an invalid role and changes nothing' {
        $sb = New-SetupSandbox
        $r = Invoke-Setup $sb -Role laptop
        $r.ExitCode | Should -Not -Be 0
        Test-Path $sb.Profile | Should -BeFalse
        Read-Log $sb 'winget.log' | Should -BeNullOrEmpty
    }
}

Describe 'tool manifest' {
    It 'lists each tool once with a layer and a winget id; btop is btop4win' {
        $names = $script:Manifest.tools.name
        $names | Should -Not -BeNullOrEmpty
        ($names | Group-Object | Where-Object Count -gt 1) | Should -BeNullOrEmpty
        foreach ($t in $script:Manifest.tools) { $t.layer | Should -BeIn 'core', 'dev' }
        ($script:Manifest.tools | Where-Object name -eq 'btop').packages.winget | Should -Be 'aristocratos.btop4win'
    }
}

Describe 'tool install' {
    It 'devbox installs core and dev tools via winget' {
        $sb = New-SetupSandbox
        (Invoke-Setup $sb -Role devbox).ExitCode | Should -Be 0
        $installed = Read-Log $sb 'installed.txt'
        foreach ($t in $script:Manifest.tools | Where-Object { $_.packages.winget }) {
            $installed | Should -Contain $t.packages.winget
        }
    }
    It 'installs each tool machine-wide (ADR 0017)' {
        $sb = New-SetupSandbox
        (Invoke-Setup $sb -Role devbox).ExitCode | Should -Be 0
        $calls = @(Read-Log $sb 'winget.log' | Where-Object { $_ -like 'install *' })
        $calls.Count | Should -BeGreaterThan 0
        foreach ($c in $calls) { $c | Should -Match '--scope machine' }
    }
    It 'falls back to a per-user install when machine-wide fails' {
        $sb = New-SetupSandbox -NoMachineScope
        (Invoke-Setup $sb -Role server).ExitCode | Should -Be 0
        Read-Log $sb 'installed.txt' | Should -Contain 'Starship.Starship'
        @(Read-Log $sb 'winget.log' | Where-Object { $_ -like 'install --id Starship.Starship*' -and $_ -notmatch '--scope' }).Count | Should -Be 1
    }
    It 'server installs core tools only' {
        $sb = New-SetupSandbox
        (Invoke-Setup $sb -Role server).ExitCode | Should -Be 0
        $installed = Read-Log $sb 'installed.txt'
        $installed | Should -Contain 'Starship.Starship'
        $installed | Should -Not -Contain 'Kubernetes.kubectl'
    }
    It 'user installs core tools only and no server-motd' {
        $sb = New-SetupSandbox -WithUv
        (Invoke-Setup $sb -Role user).ExitCode | Should -Be 0
        $installed = Read-Log $sb 'installed.txt'
        $installed | Should -Contain 'Starship.Starship'
        $installed | Should -Not -Contain 'Kubernetes.kubectl'
        @(Read-Log $sb 'uv.log' | Where-Object { $_ -like 'tool install*' }) | Should -BeNullOrEmpty
        Test-Path $sb.MotdConfig | Should -BeFalse
    }
}

Describe 'pinned modules' {
    It 'the real manifest pins every module to an exact version' {
        $mods = (Get-Content (Join-Path $script:RepoRoot 'powershell/modules.json') -Raw | ConvertFrom-Json).modules
        $mods | Should -Not -BeNullOrEmpty
        foreach ($m in $mods) { $m.version | Should -Match '^\d+(\.\d+){1,3}$' }
    }
    It 'installs each manifest module at its exact version' {
        $sb = New-SetupSandbox
        (Invoke-Setup $sb).ExitCode | Should -Be 0
        $mods = (Get-Content (Join-Path $sb.Clone 'powershell/modules.json') -Raw | ConvertFrom-Json).modules
        $mods | Should -Not -BeNullOrEmpty
        $log = Read-Log $sb 'modules.log'
        foreach ($m in $mods) {
            $log | Should -Contain "$($m.name) $($m.version)"
            Test-Path (Join-Path $sb.Root "modules/$($m.name)/$($m.version)") | Should -BeTrue
        }
    }
}

Describe 'uv' {
    It 'runs the official installer when uv is absent' {
        $sb = New-SetupSandbox
        (Invoke-Setup $sb).ExitCode | Should -Be 0
        Read-Log $sb 'irm.log' | Should -Be @('https://astral.sh/uv/install.ps1')
    }
    It 'does nothing when uv is already on PATH' {
        $sb = New-SetupSandbox -WithUv
        (Invoke-Setup $sb).ExitCode | Should -Be 0
        Read-Log $sb 'irm.log' | Should -BeNullOrEmpty
    }
    It 'installs the pinned Python as the default python, on every role' {
        $want = (Get-Content (Join-Path $script:RepoRoot 'tools.json') -Raw | ConvertFrom-Json).python
        $want | Should -Match '^\d+\.\d+$'
        foreach ($role in 'devbox', 'user', 'server') {
            $sb = New-SetupSandbox -WithUv
            (Invoke-Setup $sb -Role $role).ExitCode | Should -Be 0
            Read-Log $sb 'uv.log' | Should -Contain "python install $want --default --preview-features python-install-default"
        }
    }
    It 'finds no uv outside the fake bin' {
        $sb = New-SetupSandbox
        $saved = $env:PATH
        try {
            $env:PATH = Get-SandboxPath $sb
            Get-Command uv -CommandType Application, ExternalScript -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
        } finally { $env:PATH = $saved }
    }
}

Describe 'stub' {
    It 'writes a stub that sets the role and sources the clone profile' {
        $sb = New-SetupSandbox
        (Invoke-Setup $sb -Role server).ExitCode | Should -Be 0
        $stub = Get-Content $sb.Profile -Raw
        $stub | Should -Match "NOWHERE_ROLE = 'server'"
        $stub | Should -Match ([regex]::Escape((Join-Path $sb.Clone 'powershell/profile.ps1')))
    }
    It 'backs up a different existing stub instead of overwriting it' {
        $sb = New-SetupSandbox
        Set-Content $sb.Profile 'my precious profile'
        (Invoke-Setup $sb).ExitCode | Should -Be 0
        $bak = @(Get-ChildItem (Split-Path $sb.Profile) -Filter 'profile.ps1.bak-*')
        $bak | Should -HaveCount 1
        Get-Content $bak[0].FullName -Raw | Should -Match 'my precious profile'
        Get-Content $sb.Profile -Raw | Should -Match 'NOWHERE_ROLE'
    }
}

Describe 'local override' {
    It 'seeds from the example when missing, owner-only' {
        $sb = New-SetupSandbox
        (Invoke-Setup $sb).ExitCode | Should -Be 0
        $f = Join-Path $sb.Config 'local.ps1'
        Get-Content $f -Raw | Should -Be (Get-Content (Join-Path $sb.Clone 'powershell/local.ps1.example') -Raw)
        if ($IsWindows) {
            $acl = Get-Acl $f
            $acl.AreAccessRulesProtected | Should -BeTrue
            $acl.Access | Should -HaveCount 1
            $acl.Access[0].IdentityReference.Value | Should -Be ([Security.Principal.WindowsIdentity]::GetCurrent().Name)
        } else {
            (& stat -c '%a' $f) | Should -Be '600'
        }
    }
    It 'leaves an existing override untouched' {
        $sb = New-SetupSandbox
        New-Item -ItemType Directory $sb.Config -Force | Out-Null
        $f = Join-Path $sb.Config 'local.ps1'
        Set-Content $f '$env:MY_TOKEN = "keep"'
        $before = (Get-Item $f).LastWriteTimeUtc
        # Get-Acl is Windows-only; elsewhere the mode bits stand in for the ACL
        $perms = { if ($IsWindows) { (Get-Acl $f).Sddl } else { & stat -c '%a' $f } }
        $aclBefore = & $perms
        (Invoke-Setup $sb).ExitCode | Should -Be 0
        Get-Content $f -Raw | Should -Match 'keep'
        (Get-Item $f).LastWriteTimeUtc | Should -Be $before
        (& $perms) | Should -Be $aclBefore
    }
}

Describe 'welcome' {
    It 'ends with the welcome line' {
        $sb = New-SetupSandbox
        $r = Invoke-Setup $sb -Role user
        $r.ExitCode | Should -Be 0
        $r.Output[-3] | Should -Match '^\[\*\] Welcome to Nowhere\.'
        $r.Output[-1] | Should -Match '^\[\*\] Log: .*install\.log$'
    }
}

Describe 'asking first' {
    BeforeAll {
        # Every file in the sandbox home, with its contents; PowerShell's own cache is not setup's doing
        function Get-HomeFiles($Sandbox) {
            Get-ChildItem $Sandbox.Home -Recurse -File -Force | Where-Object FullName -notmatch '[\\/]Microsoft[\\/]|[\\/]\.?cache[\\/]|[\\/]powershell[\\/]' |
                ForEach-Object { "$($_.FullName) $((Get-FileHash $_.FullName).Hash)" }
        }
    }
    It 'shows everything and changes nothing with -Preview' {
        $sb = New-SetupSandbox
        Set-Content $sb.Profile 'mine'
        $before = Get-HomeFiles $sb
        $r = Invoke-Setup $sb -Options '-Infrastructure -Preview' -Ask
        $r.ExitCode | Should -Be 0
        Get-HomeFiles $sb | Should -Be $before
        Read-Log $sb 'installed.txt' | Should -BeNullOrEmpty
        Read-Log $sb 'irm.log' | Should -BeNullOrEmpty
        $out = $r.Output -join ' '
        foreach ($name in 'starship', 'kubectl', 'diskgenius', 'astral.sh', 'prek', 'NowhereFakeModA', 'FiraCode Nerd Font', 'yours is kept beside it', 'uninstall.ps1') {
            $out | Should -Match ([regex]::Escape($name))
        }
        $r.Output[-1] | Should -Be '[*] This was a preview: nothing was changed'
        (Invoke-Setup $sb -Role server -Options '-Preview' -Ask).Output -join ' ' | Should -Not -Match 'kubectl|diskgenius'
    }
    It 'does nothing without a yes' {
        # nobody to ask, and not told to go ahead
        $sb = New-SetupSandbox
        $r = Invoke-Setup $sb -Role server -Ask
        $r.ExitCode | Should -Not -Be 0
        ($r.Output -join ' ') | Should -Match 'add -Yes'
        Test-Path $sb.Profile | Should -BeFalse
        Read-Log $sb 'installed.txt' | Should -BeNullOrEmpty
    }
}

Describe 'uninstall' {
    BeforeAll { function Read-Lf($Path) { ([IO.File]::ReadAllText($Path) -replace "\r", '').TrimEnd("`n") } }
    It 'puts everything back but the programs' {
        $sb = New-SetupSandbox
        Set-Content $sb.Profile 'my profile'
        Set-Content (Join-Path $sb.Home '.nanorc') 'set nowrap'
        (Invoke-Setup $sb).ExitCode | Should -Be 0
        $null = Invoke-Configs $sb          # with nvim on PATH
        $init = Join-Path $sb.Home '.config/nvim/init.lua'
        Add-Content $init 'vim.o.wrap = false'
        # a second, newer backup, of Nowhere's own file
        Start-Sleep -Seconds 1
        (Invoke-Setup $sb -Options '-NoInfrastructure').ExitCode | Should -Be 0
        Add-Content (Join-Path $sb.Config 'local.ps1') '$env:TOKEN = 1'

        $r = Invoke-Setup $sb -Script uninstall.ps1
        $r.ExitCode | Should -Be 0 -Because ($r.Output -join "`n")
        Read-Lf $sb.Profile | Should -Be 'my profile'
        Read-Lf (Join-Path $sb.Home '.nanorc') | Should -Be 'set nowrap'
        Read-Lf $init | Should -Be 'vim.o.wrap = false'
        Join-Path $sb.Config 'local.ps1' | Should -Not -Exist
        Read-Lf (Join-Path $sb.Config 'local.ps1.old') | Should -Match 'TOKEN'
        # again: nothing left to do, and no error
        (Invoke-Setup $sb -Script uninstall.ps1).ExitCode | Should -Be 0
        Read-Lf $sb.Profile | Should -Be 'my profile'
    }
    It 'keeps lines added to the startup file' {
        $sb = New-SetupSandbox
        (Invoke-Setup $sb -Role server).ExitCode | Should -Be 0
        Add-Content $sb.Profile 'function mine { }'
        (Invoke-Setup $sb -Script uninstall.ps1).ExitCode | Should -Be 0
        $sb.Profile | Should -Not -Exist
        Read-Lf "$($sb.Profile).nowhere-old" | Should -Match 'function mine'
    }
}

Describe 'a failed step' {
    It 'stops setup, and names the step' {
        $sb = New-SetupSandbox
        Set-Content (Join-Path $sb.Bin 'uv.ps1') 'exit 1'
        $r = Invoke-Setup $sb
        $r.ExitCode | Should -Not -Be 0
        ($r.Output -join "`n") | Should -Match 'setup stopped at 06-python'
        Test-Path $sb.Profile | Should -BeFalse
    }
}

Describe 'copied folder' {
    It 'completes without a .git' {
        $sb = New-SetupSandbox
        Remove-Item -Recurse -Force (Join-Path $sb.Clone '.git')
        $r = Invoke-Setup $sb
        $r.ExitCode | Should -Be 0
        ($r.Output -join "`n") | Should -Match 'This machine is set up'
    }
}

Describe 'infrastructure tools' {
    It 'leaves them out with nobody to ask, and says how to add them' {
        $sb = New-SetupSandbox
        $r = Invoke-Setup $sb -Options ''
        $r.ExitCode | Should -Be 0
        ($r.Output -join "`n") | Should -Match '-Infrastructure adds them'
        Read-Log $sb 'installed.txt' | Should -Not -Contain 'Kubernetes.kubectl'
        Read-Log $sb 'installed.txt' | Should -Contain 'GitHub.cli'
        Get-Content $sb.Profile | Should -Contain "`$env:NOWHERE_INFRASTRUCTURE = '0'"
    }
    It 'keeps the saved answer, which a switch changes' {
        $sb = New-SetupSandbox
        (Invoke-Setup $sb -Options '-NoInfrastructure').ExitCode | Should -Be 0
        $r = Invoke-Setup $sb -Options ''
        $r.ExitCode | Should -Be 0
        ($r.Output -join "`n") | Should -Not -Match 'nobody to ask'
        Get-Content $sb.Profile | Should -Contain "`$env:NOWHERE_INFRASTRUCTURE = '0'"
        (Invoke-Setup $sb -Options '-Infrastructure').ExitCode | Should -Be 0
        Read-Log $sb 'installed.txt' | Should -Contain 'Kubernetes.kubectl'
        Get-Content $sb.Profile | Should -Contain "`$env:NOWHERE_INFRASTRUCTURE = '1'"
    }
    It 'counts a devbox with no saved answer as yes' {
        $sb = New-SetupSandbox
        Set-Content $sb.Profile "`$env:NOWHERE_ROLE = 'devbox'"
        (Invoke-Setup $sb -Options '').ExitCode | Should -Be 0
        Get-Content $sb.Profile | Should -Contain "`$env:NOWHERE_INFRASTRUCTURE = '1'"
    }
    It 'is a choice for a devbox only' {
        $sb = New-SetupSandbox
        (Invoke-Setup $sb -Role server -Options '-Infrastructure').ExitCode | Should -Not -Be 0
        Test-Path $sb.Profile | Should -BeFalse
        (Invoke-Setup $sb -Role server).ExitCode | Should -Be 0
        Get-Content $sb.Profile -Raw | Should -Not -Match 'INFRASTRUCTURE'
    }
}

Describe 'idempotence' {
    It 'a second run installs nothing, backs up nothing, rewrites nothing' {
        $sb = New-SetupSandbox
        (Invoke-Setup $sb).ExitCode | Should -Be 0
        $stubTime = (Get-Item $sb.Profile).LastWriteTimeUtc
        $installs = (Read-Log $sb 'installed.txt').Count
        $modInstalls = (Read-Log $sb 'modules.log').Count
        $installs | Should -BeGreaterThan 0
        (Invoke-Setup $sb).ExitCode | Should -Be 0
        (Read-Log $sb 'installed.txt').Count | Should -Be $installs
        (Read-Log $sb 'modules.log').Count | Should -Be $modInstalls
        Read-Log $sb 'irm.log' | Should -HaveCount 1
        (Get-Item $sb.Profile).LastWriteTimeUtc | Should -Be $stubTime
        Get-ChildItem (Split-Path $sb.Profile) -Filter '*.bak-*' | Should -BeNullOrEmpty
    }
}

Describe 'tool settings' {
    BeforeAll {
        function Read-Lf($Path) { ([IO.File]::ReadAllText($Path) -replace "\r", '').TrimEnd("`n") }
    }
    It 'wires every tool on a fresh home' {
        $sb = New-SetupSandbox
        (Invoke-Configs $sb).ExitCode | Should -Be 0
        $cfg = (Join-Path $sb.Clone 'config') -replace '\\', '/'
        Join-Path $sb.Home '.gitconfig' | Should -Not -Exist
        $nano = @((Read-Lf (Join-Path $sb.Home '.nanorc')) -split "`n")
        $nano[0] | Should -Be '# >>> nowhere config >>>'
        $nano | Should -Contain 'set linenumbers'
        $nano[-1] | Should -Be '# <<< nowhere config <<<'
        (Read-Lf (Join-Path $sb.Home '.config/nvim/init.lua')) -split "`n" | Should -Contain "dofile('$cfg/nvim.lua')"
        Read-Lf (Join-Path $sb.Home '.config/btop/btop.conf') | Should -Be 'update_ms = 500'
    }
    It 'keeps what is already there' {
        $sb = New-SetupSandbox
        Set-Content (Join-Path $sb.Home '.nanorc') "set nowrap`n# >>> mine >>>`nset titlecolor red`n# <<< mine <<<`n" -NoNewline
        New-Item -ItemType Directory -Path (Join-Path $sb.Home '.config/nvim'), (Join-Path $sb.Home '.config/btop') -Force | Out-Null
        Set-Content (Join-Path $sb.Home '.config/nvim/init.lua') 'vim.o.number = false'
        Set-Content (Join-Path $sb.Home '.config/btop/btop.conf') "color_theme = `"x`"`nupdate_ms = 1000"
        $r = Invoke-Configs $sb
        $r.ExitCode | Should -Be 0
        $nano = Read-Lf (Join-Path $sb.Home '.nanorc')
        $nano | Should -Match 'set linenumbers'
        $nano | Should -Match "# <<< nowhere config <<<`nset nowrap`n# >>> mine >>>`nset titlecolor red`n# <<< mine <<<$"
        Read-Lf (Join-Path $sb.Home '.config/nvim/init.lua') | Should -Be 'vim.o.number = false'
        ($r.Output -join "`n") | Should -Match 'init.lua is yours, so it was left alone'
        (Read-Lf (Join-Path $sb.Home '.config/btop/btop.conf')) -split "`n" | Should -Contain 'update_ms = 1000'
        Set-Content (Join-Path $sb.Home '.config/btop/btop.conf') 'update_ms = 2000'
        (Invoke-Configs $sb).ExitCode | Should -Be 0
        Read-Lf (Join-Path $sb.Home '.config/btop/btop.conf') | Should -Be 'update_ms = 500'
    }
    It 'follows its settings to config/, where they moved' {
        $sb = New-SetupSandbox
        $clone = $sb.Clone -replace '\\', '/'
        $init = Join-Path $sb.Home '.config/nvim/init.lua'
        New-Item -ItemType Directory -Path (Split-Path $init) -Force | Out-Null
        [IO.File]::WriteAllText($init, "-- mine`ndofile('$clone/shared/config/nvim.lua')`n")
        (Invoke-Configs $sb).ExitCode | Should -Be 0
        Read-Lf $init | Should -Be "-- mine`ndofile('$clone/config/nvim.lua')"
    }
    It 'a second run changes nothing' {
        $sb = New-SetupSandbox
        (Invoke-Configs $sb).ExitCode | Should -Be 0
        # PowerShell keeps its own startup cache under LOCALAPPDATA, which the sandbox puts in its home
        $snap = { Get-ChildItem $sb.Home -Recurse -File | Where-Object FullName -notmatch '[\\/]Microsoft[\\/]PowerShell[\\/]' | ForEach-Object { "$($_.FullName) $((Get-FileHash $_.FullName).Hash)" } }
        $before = & $snap
        $r = Invoke-Configs $sb
        $r.ExitCode | Should -Be 0
        $r.Output | Should -BeNullOrEmpty
        & $snap | Should -Be $before
    }
    It 'installs missing VS Code extensions on a devbox only' {
        $sb = New-SetupSandbox
        (Invoke-Configs $sb -Role server).ExitCode | Should -Be 0
        Read-Log $sb 'code.log' | Should -BeNullOrEmpty
        (Invoke-Configs $sb -Role devbox).ExitCode | Should -Be 0
        $log = Read-Log $sb 'code.log'
        $log | Should -Not -Contain 'code --install-extension ms-python.python'
        $log | Should -Contain 'code --install-extension charliermarsh.ruff'
        $log | Should -Contain 'code --install-extension redhat.ansible'
        $log | Should -Contain 'code --install-extension ms-vscode-remote.remote-ssh'
        # remote-wsl is marked windows: installed there only
        if ($IsWindows) { $log | Should -Contain 'code --install-extension ms-vscode-remote.remote-wsl' }
        else { $log | Should -Not -Contain 'code --install-extension ms-vscode-remote.remote-wsl' }
        $log | Should -Not -Match 'install-extension \S+ '
        # without the infrastructure tools, not their extensions either
        Remove-Item (Join-Path $sb.Bin 'code.log')
        (Invoke-Configs $sb -Role devbox -Infrastructure 0).ExitCode | Should -Be 0
        $log = Read-Log $sb 'code.log'
        $log | Should -Contain 'code --install-extension charliermarsh.ruff'
        $log | Should -Not -Match 'ansible|opentofu|kubernetes|containers|hashicorp'
    }
    It 'adds the VS Code settings that are missing, on a devbox only' {
        $sb = New-SetupSandbox
        $vs = Join-Path $sb.Home $(if ($IsWindows) { 'AppData/Roaming/Code/User/settings.json' } else { '.config/Code/User/settings.json' })
        (Invoke-Configs $sb -Role server).ExitCode | Should -Be 0
        $vs | Should -Not -Exist
        (Invoke-Configs $sb -Role devbox).ExitCode | Should -Be 0
        $j = Get-Content $vs -Raw | ConvertFrom-Json -AsHashtable
        $j['editor.fontFamily'] | Should -Be "'FiraCode Nerd Font', monospace"
        $j['terminal.integrated.fontFamily'] | Should -Be "'FiraCode Nerd Font'"
        $j['editor.fontLigatures'] | Should -BeTrue
        $j.Contains('$comment') | Should -BeFalse
        # a value set by hand stays; a missing key is added
        Set-Content $vs '{ "editor.fontSize": 14, "terminal.integrated.fontFamily": "Hack" }'
        $r = Invoke-Configs $sb -Role devbox
        $r.ExitCode | Should -Be 0
        $j = Get-Content $vs -Raw | ConvertFrom-Json -AsHashtable
        $j['terminal.integrated.fontFamily'] | Should -Be 'Hack'
        $j['editor.fontSize'] | Should -Be 14
        $j['editor.fontLigatures'] | Should -BeTrue
        ($r.Output -join "`n") | Should -Match "added editor.fontFamily, .* to VS Code's settings"
        # a settings file with comments is left alone, with the keys to add
        Set-Content $vs "{`n  // mine`n  `"editor.fontLigatures`": false`n}"
        $r = Invoke-Configs $sb -Role devbox
        $r.ExitCode | Should -Be 0
        ($r.Output -join "`n") | Should -Match 'has comments or is not plain JSON.*Missing: editor.fontFamily'
        ($r.Output -join "`n") | Should -Not -Match 'Missing: .*fontLigatures'
        Get-Content $vs -Raw | Should -Match '// mine'
    }
}

Describe 'font' {
    It 'installs the pinned font for the user, once' {
        $sb = New-SetupSandbox
        (Invoke-Font $sb).ExitCode | Should -Be 0
        $d = Get-FontDir $sb
        (Get-Content (Join-Path $d 'FiraCodeNerdFont-Regular.ttf')) | Should -Be 'regular'
        Join-Path $d 'FiraCodeNerdFontMono-Regular.ttf' | Should -Not -Exist
        if ($IsWindows) {
            (Get-ItemProperty $sb.FontRegistry).'FiraCode Nerd Font Regular (TrueType)' | Should -Be (Join-Path $d 'FiraCodeNerdFont-Regular.ttf')
        }
        Read-Log $sb 'mirror/fetched.log' | Should -HaveCount 1
        $r = Invoke-Font $sb
        $r.ExitCode | Should -Be 0
        $r.Output | Should -BeNullOrEmpty
        Read-Log $sb 'mirror/fetched.log' | Should -HaveCount 1
    }
    It 'refuses a download that does not match its checksum' {
        $sb = New-SetupSandbox
        Add-Content (Join-Path $sb.Mirror $sb.FontSum) 'tampered'
        $r = Invoke-Font $sb
        $r.ExitCode | Should -Not -Be 0
        ($r.Output -join "`n") | Should -Match 'sha256 mismatch'
        Join-Path (Get-FontDir $sb) 'FiraCodeNerdFont-Regular.ttf' | Should -Not -Exist
    }
    It 'skips a server' {
        $sb = New-SetupSandbox
        (Invoke-Font $sb -Role server).ExitCode | Should -Be 0
        Read-Log $sb 'mirror/fetched.log' | Should -BeNullOrEmpty
    }
    It 'sets it in the terminals still on their default font' {
        $sb = New-SetupSandbox
        $vs = Join-Path $sb.Home $(if ($IsWindows) { 'AppData/Roaming/Code/User/settings.json' } else { '.config/Code/User/settings.json' })
        $wt = Join-Path $sb.Home 'AppData/Local/Microsoft/Windows Terminal/settings.json'
        New-Item -ItemType Directory -Path (Split-Path $wt) -Force | Out-Null
        Set-Content $wt '{ "profiles": { "defaults": {}, "list": [] } }'
        (Invoke-Font $sb).ExitCode | Should -Be 0
        # VS Code's fonts are its settings, written by Configs.ps1
        $vs | Should -Not -Exist
        if ($IsWindows) {
            (Get-Content $wt -Raw | ConvertFrom-Json).profiles.defaults.font.face | Should -Be 'FiraCode Nerd Font'
            Get-ChildItem (Split-Path $wt) -Filter 'settings.json.bak-*' | Should -HaveCount 1
        }

        # Chosen by hand: Windows Terminal's own font stays.
        $sb = New-SetupSandbox
        $wt = Join-Path $sb.Home 'AppData/Local/Microsoft/Windows Terminal/settings.json'
        New-Item -ItemType Directory -Path (Split-Path $wt) -Force | Out-Null
        Set-Content $wt '{ "profiles": { "defaults": { "font": { "face": "Cascadia Code" } }, "list": [] } }'
        (Invoke-Font $sb).ExitCode | Should -Be 0
        (Get-Content $wt -Raw | ConvertFrom-Json).profiles.defaults.font.face | Should -Be 'Cascadia Code'
    }
}
