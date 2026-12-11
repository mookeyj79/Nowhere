#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }

BeforeAll {
    . (Join-Path $PSScriptRoot 'Bootstrap.Sandbox.ps1')
    $script:Manifest = Get-Content (Join-Path $script:RepoRoot 'shared/tools.json') -Raw -ErrorAction SilentlyContinue | ConvertFrom-Json
}
AfterAll { Remove-BootstrapSandboxes }

Describe 'role argument' {
    It 'rejects an invalid role and changes nothing' {
        $sb = New-BootstrapSandbox
        $r = Invoke-Bootstrap $sb -Role laptop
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
        $sb = New-BootstrapSandbox
        (Invoke-Bootstrap $sb -Role devbox).ExitCode | Should -Be 0
        $installed = Read-Log $sb 'installed.txt'
        foreach ($t in $script:Manifest.tools | Where-Object { $_.packages.winget }) {
            $installed | Should -Contain $t.packages.winget
        }
    }
    It 'installs each tool machine-wide (ADR 0017)' {
        $sb = New-BootstrapSandbox
        (Invoke-Bootstrap $sb -Role devbox).ExitCode | Should -Be 0
        $calls = @(Read-Log $sb 'winget.log' | Where-Object { $_ -like 'install *' })
        $calls.Count | Should -BeGreaterThan 0
        foreach ($c in $calls) { $c | Should -Match '--scope machine' }
    }
    It 'falls back to a per-user install when machine-wide fails' {
        $sb = New-BootstrapSandbox -NoMachineScope
        (Invoke-Bootstrap $sb -Role server).ExitCode | Should -Be 0
        Read-Log $sb 'installed.txt' | Should -Contain 'Starship.Starship'
        @(Read-Log $sb 'winget.log' | Where-Object { $_ -like 'install --id Starship.Starship*' -and $_ -notmatch '--scope' }).Count | Should -Be 1
    }
    It 'server installs core tools only' {
        $sb = New-BootstrapSandbox
        (Invoke-Bootstrap $sb -Role server).ExitCode | Should -Be 0
        $installed = Read-Log $sb 'installed.txt'
        $installed | Should -Contain 'Starship.Starship'
        $installed | Should -Not -Contain 'Kubernetes.kubectl'
    }
    It 'user installs core tools only and no server-motd' {
        $sb = New-BootstrapSandbox -WithUv
        (Invoke-Bootstrap $sb -Role user).ExitCode | Should -Be 0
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
        $sb = New-BootstrapSandbox
        (Invoke-Bootstrap $sb).ExitCode | Should -Be 0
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
        $sb = New-BootstrapSandbox
        (Invoke-Bootstrap $sb).ExitCode | Should -Be 0
        Read-Log $sb 'irm.log' | Should -Be @('https://astral.sh/uv/install.ps1')
    }
    It 'does nothing when uv is already on PATH' {
        $sb = New-BootstrapSandbox -WithUv
        (Invoke-Bootstrap $sb).ExitCode | Should -Be 0
        Read-Log $sb 'irm.log' | Should -BeNullOrEmpty
    }
    It 'installs the pinned Python as the default python, on every role' {
        $want = (Get-Content (Join-Path $script:RepoRoot 'shared/tools.json') -Raw | ConvertFrom-Json).python
        $want | Should -Match '^\d+\.\d+$'
        foreach ($role in 'devbox', 'user', 'server') {
            $sb = New-BootstrapSandbox -WithUv
            (Invoke-Bootstrap $sb -Role $role).ExitCode | Should -Be 0
            Read-Log $sb 'uv.log' | Should -Contain "python install $want --default --preview-features python-install-default"
        }
    }
    It 'finds no uv outside the fake bin' {
        $sb = New-BootstrapSandbox
        $saved = $env:PATH
        try {
            $env:PATH = Get-SandboxPath $sb
            Get-Command uv -CommandType Application, ExternalScript -ErrorAction SilentlyContinue | Should -BeNullOrEmpty
        } finally { $env:PATH = $saved }
    }
}

Describe 'stub' {
    It 'writes a stub that sets the role and sources the clone profile' {
        $sb = New-BootstrapSandbox
        (Invoke-Bootstrap $sb -Role server).ExitCode | Should -Be 0
        $stub = Get-Content $sb.Profile -Raw
        $stub | Should -Match "NOWHERE_ROLE = 'server'"
        $stub | Should -Match ([regex]::Escape((Join-Path $sb.Clone 'powershell/profile.ps1')))
    }
    It 'backs up a different existing stub instead of overwriting it' {
        $sb = New-BootstrapSandbox
        Set-Content $sb.Profile 'my precious profile'
        (Invoke-Bootstrap $sb).ExitCode | Should -Be 0
        $bak = @(Get-ChildItem (Split-Path $sb.Profile) -Filter 'profile.ps1.bak-*')
        $bak | Should -HaveCount 1
        Get-Content $bak[0].FullName -Raw | Should -Match 'my precious profile'
        Get-Content $sb.Profile -Raw | Should -Match 'NOWHERE_ROLE'
    }
}

Describe 'local override' {
    It 'seeds from the example when missing, owner-only' {
        $sb = New-BootstrapSandbox
        (Invoke-Bootstrap $sb).ExitCode | Should -Be 0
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
        $sb = New-BootstrapSandbox
        New-Item -ItemType Directory $sb.Config -Force | Out-Null
        $f = Join-Path $sb.Config 'local.ps1'
        Set-Content $f '$env:MY_TOKEN = "keep"'
        $before = (Get-Item $f).LastWriteTimeUtc
        # Get-Acl is Windows-only; elsewhere the mode bits stand in for the ACL
        $perms = { if ($IsWindows) { (Get-Acl $f).Sddl } else { & stat -c '%a' $f } }
        $aclBefore = & $perms
        (Invoke-Bootstrap $sb).ExitCode | Should -Be 0
        Get-Content $f -Raw | Should -Match 'keep'
        (Get-Item $f).LastWriteTimeUtc | Should -Be $before
        (& $perms) | Should -Be $aclBefore
    }
}

Describe 'welcome' {
    It 'ends with the welcome line' {
        $sb = New-BootstrapSandbox
        $r = Invoke-Bootstrap $sb -Role user
        $r.ExitCode | Should -Be 0
        $r.Output[-1] | Should -Be 'Welcome to Nowhere.'
    }
}

Describe 'git hooks' {
    It 'sets core.hooksPath in the clone' {
        $sb = New-BootstrapSandbox
        (Invoke-Bootstrap $sb).ExitCode | Should -Be 0
        (git -C $sb.Clone config core.hooksPath) | Should -Be '.githooks'
    }
    It 'skips the hook in a copied folder' {
        $sb = New-BootstrapSandbox
        Remove-Item -Recurse -Force (Join-Path $sb.Clone '.git')
        $r = Invoke-Bootstrap $sb
        $r.ExitCode | Should -Be 0
        ($r.Output -join "`n") | Should -Match 'secrets hook skipped'
        ($r.Output -join "`n") | Should -Match 'bootstrap complete'
    }
}

Describe 'idempotence' {
    It 'a second run installs nothing, backs up nothing, rewrites nothing' {
        $sb = New-BootstrapSandbox
        (Invoke-Bootstrap $sb).ExitCode | Should -Be 0
        $stubTime = (Get-Item $sb.Profile).LastWriteTimeUtc
        $installs = (Read-Log $sb 'installed.txt').Count
        $modInstalls = (Read-Log $sb 'modules.log').Count
        $installs | Should -BeGreaterThan 0
        (Invoke-Bootstrap $sb).ExitCode | Should -Be 0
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
        $sb = New-BootstrapSandbox
        (Invoke-Configs $sb).ExitCode | Should -Be 0
        $cfg = (Join-Path $sb.Clone 'shared/config') -replace '\\', '/'
        (Read-Lf (Join-Path $sb.Home '.gitconfig')) | Should -Be "[include]`n`tpath = $cfg/gitconfig"
        $nano = @((Read-Lf (Join-Path $sb.Home '.nanorc')) -split "`n")
        $nano[0] | Should -Be '# >>> nowhere config >>>'
        $nano | Should -Contain 'set linenumbers'
        $nano[-1] | Should -Be '# <<< nowhere config <<<'
        (Read-Lf (Join-Path $sb.Home '.config/nvim/init.lua')) -split "`n" | Should -Contain "dofile('$cfg/nvim.lua')"
        Read-Lf (Join-Path $sb.Home '.config/btop/btop.conf') | Should -Be 'update_ms = 500'
    }
    It 'keeps what is already there' {
        $sb = New-BootstrapSandbox
        Set-Content (Join-Path $sb.Home '.gitconfig') "[user]`n`tname = Me" -NoNewline
        Set-Content (Join-Path $sb.Home '.nanorc') "set nowrap`n# >>> mine >>>`nset titlecolor red`n# <<< mine <<<`n" -NoNewline
        New-Item -ItemType Directory -Path (Join-Path $sb.Home '.config/nvim'), (Join-Path $sb.Home '.config/btop') -Force | Out-Null
        Set-Content (Join-Path $sb.Home '.config/nvim/init.lua') 'vim.o.number = false'
        Set-Content (Join-Path $sb.Home '.config/btop/btop.conf') "color_theme = `"x`"`nupdate_ms = 1000"
        $r = Invoke-Configs $sb
        $r.ExitCode | Should -Be 0
        (Read-Lf (Join-Path $sb.Home '.gitconfig')) | Should -Match "`n\[user\]`n`tname = Me$"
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
    It 'a second run changes nothing' {
        $sb = New-BootstrapSandbox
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
        $sb = New-BootstrapSandbox
        (Invoke-Configs $sb -Role server).ExitCode | Should -Be 0
        Read-Log $sb 'code.log' | Should -BeNullOrEmpty
        (Invoke-Configs $sb -Role devbox).ExitCode | Should -Be 0
        $log = Read-Log $sb 'code.log'
        $log | Should -Not -Contain 'code --install-extension ms-python.python'
        $log | Should -Contain 'code --install-extension charliermarsh.ruff'
        $log | Should -Contain 'code --install-extension github.vscode-pull-request-github'
        $log | Should -Contain 'code --install-extension ms-vscode-remote.remote-ssh'
        # remote-wsl is marked windows: installed there only
        if ($IsWindows) { $log | Should -Contain 'code --install-extension ms-vscode-remote.remote-wsl' }
        else { $log | Should -Not -Contain 'code --install-extension ms-vscode-remote.remote-wsl' }
        $log | Should -Not -Match 'install-extension \S+ '
    }
    It 'adds the VS Code settings that are missing, on a devbox only' {
        $sb = New-BootstrapSandbox
        $vs = Join-Path $sb.Home $(if ($IsWindows) { 'AppData/Roaming/Code/User/settings.json' } else { '.config/Code/User/settings.json' })
        (Invoke-Configs $sb -Role server).ExitCode | Should -Be 0
        $vs | Should -Not -Exist
        (Invoke-Configs $sb -Role devbox).ExitCode | Should -Be 0
        $j = Get-Content $vs -Raw | ConvertFrom-Json -AsHashtable
        $j['editor.fontFamily'] | Should -Be "'FiraCode Nerd Font', monospace"
        $j['terminal.integrated.fontFamily'] | Should -Be "'FiraCode Nerd Font'"
        $j['editor.linkedEditing'] | Should -BeTrue
        $j.Contains('$comment') | Should -BeFalse
        # a value set by hand stays; a missing key is added
        Set-Content $vs '{ "editor.fontSize": 14, "terminal.integrated.fontFamily": "Hack" }'
        $r = Invoke-Configs $sb -Role devbox
        $r.ExitCode | Should -Be 0
        $j = Get-Content $vs -Raw | ConvertFrom-Json -AsHashtable
        $j['terminal.integrated.fontFamily'] | Should -Be 'Hack'
        $j['editor.fontSize'] | Should -Be 14
        $j['editor.guides.bracketPairs'] | Should -Be 'active'
        ($r.Output -join "`n") | Should -Match "added editor.fontFamily, .* to VS Code's settings"
        # a settings file with comments is left alone, with the keys to add
        Set-Content $vs "{`n  // mine`n  `"editor.linkedEditing`": false`n}"
        $r = Invoke-Configs $sb -Role devbox
        $r.ExitCode | Should -Be 0
        ($r.Output -join "`n") | Should -Match 'has comments or is not plain JSON.*by hand: editor.fontFamily'
        ($r.Output -join "`n") | Should -Not -Match 'by hand: .*linkedEditing'
        Get-Content $vs -Raw | Should -Match '// mine'
    }
}

# The old theme script's leftovers (bootstrap/lib/ThemeCleanup.ps1; ADR 0019).
Describe 'old theme cleanup' {
    BeforeAll {
        function Read-Lf($Path) { ([IO.File]::ReadAllText($Path) -replace "\r", '').TrimEnd("`n") }
        # A home where a theme was applied with --editors and never taken off,
        # beside files of the owner's own that must stay.
        function New-Leftovers($Sandbox) {
            $c = Join-Path $Sandbox.Home '.config'
            $paths = @{
                Carapace = Join-Path $(if ($IsWindows) { Join-Path $Sandbox.Home 'AppData/Roaming' } else { $c }) 'carapace/styles.json'
                Nvim     = Join-Path $(if ($IsWindows) { Join-Path $Sandbox.Home 'AppData/Local/nvim' } else { Join-Path $c 'nvim' }) 'plugin/nowhere-theme.lua'
            }
            $files = [ordered]@{
                'nowhere/theme/state'      = "theme=nord`neditors=1`nbtop=color_theme = `"Default`"`ncarapace=created`n"
                'nowhere/theme.ps1'        = "# nowhere-theme: nord`n`$env:BAT_THEME = 'nord'`n"
                'nowhere/theme.zsh'        = "my own colors`n"
                'btop/themes/nowhere.theme' = "theme[main_bg]=`"#000000`"`n"
                'btop/themes/mine.theme'   = "mine`n"
                'btop/btop.conf'           = "color_theme = `"nowhere`"`nupdate_ms = 500`n"
                'k9s/skins/nowhere.yaml'   = "# nowhere-theme: nord`nk9s:`n"
                'k9s/skins/mine.yaml'      = "k9s:`n"
            }
            foreach ($f in $files.Keys) {
                $p = Join-Path $c $f
                New-Item -ItemType Directory -Force -Path (Split-Path $p) | Out-Null
                [IO.File]::WriteAllText($p, $files[$f])
            }
            foreach ($p in $paths.Values) { New-Item -ItemType Directory -Force -Path (Split-Path $p) | Out-Null }
            [IO.File]::WriteAllText($paths.Carapace, "{}`n")
            [IO.File]::WriteAllText($paths.Nvim, "-- nowhere-theme: nord`nvim.cmd.colorscheme('nord')`n")
            [IO.File]::WriteAllText((Join-Path $Sandbox.Home '.nanorc'), "set nowrap`n# >>> nowhere theme >>>`nset titlecolor red`n# <<< nowhere theme <<<`n")
            $paths
        }
    }
    It 'removes only what the theme script wrote' {
        $sb = New-BootstrapSandbox
        $paths = New-Leftovers $sb
        $r = Invoke-ThemeCleanup $sb
        $r.ExitCode | Should -Be 0
        $c = Join-Path $sb.Home '.config'
        Read-Lf (Join-Path $c 'btop/btop.conf') | Should -Be "color_theme = `"Default`"`nupdate_ms = 500"
        Join-Path $c 'btop/themes/nowhere.theme' | Should -Not -Exist
        Join-Path $c 'btop/themes/mine.theme' | Should -Exist
        $paths.Carapace | Should -Not -Exist
        Join-Path $c 'k9s/skins/nowhere.yaml' | Should -Not -Exist
        Join-Path $c 'k9s/skins/mine.yaml' | Should -Exist
        $paths.Nvim | Should -Not -Exist
        Read-Lf (Join-Path $sb.Home '.nanorc') | Should -Be 'set nowrap'
        Join-Path $c 'nowhere/theme' | Should -Not -Exist
        Join-Path $c 'nowhere/theme.ps1' | Should -Not -Exist
        Read-Lf (Join-Path $c 'nowhere/theme.zsh') | Should -Be 'my own colors'
        $out = $r.Output -join "`n"
        $out | Should -Match ([regex]::Escape("removed the old theme's color_theme in $(Join-Path $c 'btop/btop.conf')"))
        @($r.Output | Where-Object { $_ -like '==> removed*' }) | Should -HaveCount 8
    }
    It 'a second run changes nothing' {
        $sb = New-BootstrapSandbox
        $null = New-Leftovers $sb
        (Invoke-ThemeCleanup $sb).ExitCode | Should -Be 0
        $snap = { Get-ChildItem $sb.Home -Recurse -File | Where-Object FullName -notmatch '[\\/]Microsoft[\\/]PowerShell[\\/]' | ForEach-Object { "$($_.FullName) $((Get-FileHash $_.FullName).Hash)" } }
        $before = & $snap
        $r = Invoke-ThemeCleanup $sb
        $r.ExitCode | Should -Be 0
        $r.Output | Should -BeNullOrEmpty
        & $snap | Should -Be $before
    }
}

Describe 'font' {
    It 'installs the pinned font for the user, once' {
        $sb = New-BootstrapSandbox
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
        $sb = New-BootstrapSandbox
        Add-Content (Join-Path $sb.Mirror $sb.FontSum) 'tampered'
        $r = Invoke-Font $sb
        $r.ExitCode | Should -Not -Be 0
        ($r.Output -join "`n") | Should -Match 'sha256 mismatch'
        Join-Path (Get-FontDir $sb) 'FiraCodeNerdFont-Regular.ttf' | Should -Not -Exist
    }
    It 'skips a server' {
        $sb = New-BootstrapSandbox
        (Invoke-Font $sb -Role server).ExitCode | Should -Be 0
        Read-Log $sb 'mirror/fetched.log' | Should -BeNullOrEmpty
    }
    It 'sets it in the terminals still on their default font' {
        $sb = New-BootstrapSandbox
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
        $sb = New-BootstrapSandbox
        $wt = Join-Path $sb.Home 'AppData/Local/Microsoft/Windows Terminal/settings.json'
        New-Item -ItemType Directory -Path (Split-Path $wt) -Force | Out-Null
        Set-Content $wt '{ "profiles": { "defaults": { "font": { "face": "Cascadia Code" } }, "list": [] } }'
        (Invoke-Font $sb).ExitCode | Should -Be 0
        (Get-Content $wt -Raw | ConvertFrom-Json).profiles.defaults.font.face | Should -Be 'Cascadia Code'
    }
}
