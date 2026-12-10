#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }
# The theme script, theme/theme.ps1 (ticket #46). The zsh counterparts are in
# tests/zsh/scenarios-theme.sh; the shared index is tests/zsh/scenarios-theme.txt.
#
# The script runs offline against the fixture ports in tests/fixtures/themes:
# New-ThemeSandbox packs each fixture source as a codeload-style tarball under a
# file:// base URL and writes the fixture manifest with their real sha256s.

BeforeAll {
    . (Join-Path $PSScriptRoot 'Sandbox.ps1')
    $script:Fixtures = Join-Path $PSScriptRoot '../fixtures/themes'
    $script:Ports = Join-Path $script:Fixtures 'src/fixture/ports'
    $script:Pwsh = (Get-Process -Id $PID).Path
    $script:Esc = [string][char]27

    # A throwaway HOME, the fixture tarballs and manifest, and shims: btop, nvim,
    # nano, carapace and k9s only exist; bat logs its cache build and makes the target.
    function New-ThemeSandbox {
        $sb = Join-Path ([IO.Path]::GetTempPath()) ('nowhere-theme-test-' + [guid]::NewGuid().ToString('N'))
        $s = [pscustomobject]@{
            Root = $sb; Home = (Join-Path $sb 'home'); Bin = (Join-Path $sb 'bin'); Base = (Join-Path $sb 'base')
            Manifest = (Join-Path $sb 'themes.json')
        }
        $s | Add-Member Cfg (Join-Path $s.Home '.config/nowhere')
        $s | Add-Member BtopDir $(if ($IsWindows) { $s.Bin } else { Join-Path $s.Home '.config/btop' })
        $s | Add-Member CarapaceFile $(if ($IsWindows) { Join-Path $s.Home 'AppData/Roaming/carapace/styles.json' } else { Join-Path $s.Home '.config/carapace/styles.json' })
        $s | Add-Member K9sSkin (Join-Path $s.Home '.config/k9s/skins/nowhere.yaml')
        $s | Add-Member NvimFile $(if ($IsWindows) { Join-Path $s.Home 'AppData/Local/nvim/plugin/nowhere-theme.lua' } else { Join-Path $s.Home '.config/nvim/plugin/nowhere-theme.lua' })
        $null = New-Item -ItemType Directory -Force -Path $s.Cfg, $s.Bin, $s.Base, (Join-Path $s.Home 'AppData/Local')
        $m = Get-Content (Join-Path $script:Fixtures 'themes.json') -Raw | ConvertFrom-Json
        foreach ($p in $m.sources.PSObject.Properties) {
            $src = Join-Path $script:Fixtures "src/$($p.Value.repo)"
            if (-not (Test-Path $src)) { continue }
            $top = ($p.Value.repo -split '/')[1] + '-' + $p.Value.commit
            $pack = Join-Path $sb "pack/$top"
            $null = New-Item -ItemType Directory -Force -Path $pack, (Join-Path $s.Base "$($p.Value.repo)/tar.gz")
            Copy-Item -Path (Join-Path $src '*') -Destination $pack -Recurse
            $tgz = Join-Path $s.Base "$($p.Value.repo)/tar.gz/$($p.Value.commit)"
            & tar -czf $tgz -C (Join-Path $sb 'pack') $top
            $p.Value.sha256 = (Get-FileHash $tgz -Algorithm SHA256).Hash.ToLowerInvariant()
        }
        $m | ConvertTo-Json -Depth 10 | Set-Content $s.Manifest
        $batLog = Join-Path $sb 'bat.log'
        $batPs1 = Join-Path $sb 'bat-shim.ps1'
        Set-Content $batPs1 @(
            ("Add-Content -LiteralPath '$batLog' -Value (" + '$args' + " -join ' ')"),
            '$i = [array]::IndexOf($args, ''--target''); if ($i -ge 0) { $null = New-Item -ItemType Directory -Force $args[$i + 1]; Set-Content (Join-Path $args[$i + 1] ''themes.bin'') x }')
        foreach ($t in 'btop', 'nvim', 'nano', 'carapace', 'k9s', 'bat') {
            if ($IsWindows) {
                $body = if ($t -eq 'bat') { "@""$script:Pwsh"" -NoProfile -File ""$batPs1"" %*" } else { '@exit /b 0' }
                Set-Content (Join-Path $s.Bin "$t.cmd") $body
            } else {
                $body = if ($t -eq 'bat') { "#!/bin/sh" + [char]10 + "exec '$script:Pwsh' -NoProfile -File '$batPs1' " + '"$@"' } else { "#!/bin/sh" + [char]10 + 'exit 0' }
                Set-Content (Join-Path $s.Bin $t) $body
                chmod +x (Join-Path $s.Bin $t)
            }
        }
        $s
    }

    # Invoke-Theme <sandbox> [args] [-Stdin text]: the script in the sandbox; { ExitCode, Output, Text }.
    function Invoke-Theme {
        param($S, [string[]]$Arguments = @(), [string]$Stdin = '', [string]$File = (Join-Path $script:RepoRoot 'theme/theme.ps1'))
        $vars = @{
            HOME = $S.Home; USERPROFILE = $S.Home; LOCALAPPDATA = (Join-Path $S.Home 'AppData/Local'); APPDATA = (Join-Path $S.Home 'AppData/Roaming')
            XDG_CONFIG_HOME = (Join-Path $S.Home '.config')
            PATH = $S.Bin + [IO.Path]::PathSeparator + $env:PATH
            NOWHERE_THEME_BASE_URL = $(if ($IsWindows) { ([Uri]::new($S.Base)).AbsoluteUri } else { 'file://' + $S.Base }); NOWHERE_THEME_MANIFEST = $S.Manifest
        }
        $saved = @{}
        foreach ($k in $vars.Keys) { $saved[$k] = [Environment]::GetEnvironmentVariable($k); [Environment]::SetEnvironmentVariable($k, $vars[$k]) }
        try {
            $out = $Stdin | & $script:Pwsh -NoProfile -NonInteractive -File $File @Arguments 2>&1
            $code = $LASTEXITCODE
        } finally {
            foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k]) }
        }
        $lines = @($out | ForEach-Object { "$_" })
        [pscustomobject]@{ ExitCode = $code; Output = $lines; Text = ($lines -join [char]10) }
    }

    # Invoke-ThemeTool <sandbox> <theme> <tool> [-Editors] [-Port file]: one tool staged
    # alone (the script dot-sourced, so it only defines) into a new directory, with
    # this port file (none: the fallback) in place of the theme's. Invoke-Theme's
    # result plus Dir; Output holds a 'line: ' per theme file line, then
    # "ported=... fallback=...".
    function Invoke-ThemeTool {
        param($S, [string]$Theme, [string]$Tool, [switch]$Editors, [string]$Port = '')
        $dir = Join-Path $S.Root ('stage-' + [guid]::NewGuid().ToString('N'))
        $runner = Join-Path $S.Root 'stage-tool.ps1'
        Set-Content $runner @(
            'param($Script, $Theme, $Tool, $Editors, $Dir, $PortFile)'
            '. $Script'
            'function Get-PortPath { if ($PortFile) { $PortFile } else { $null } }'
            'try {'
            '    $b = New-Build $Theme ($Editors -eq ''1'') $Dir'
            '    $null = [IO.Directory]::CreateDirectory($Dir)'
            '    Invoke-ToolStage $Tool $b'
            '    foreach ($l in $b.Lines) { "line: $l" }'
            '    "ported=$($script:Ported -join '' '') fallback=$($script:Fell -join '' '')"'
            '} catch { [Console]::Error.WriteLine($_.Exception.Message); exit 1 }'
            'finally { Remove-Item -LiteralPath $Tmp -Recurse -Force -ErrorAction SilentlyContinue }')
        $r = Invoke-Theme $S (@((Join-Path $script:RepoRoot 'theme/theme.ps1'), $Theme, $Tool, $(if ($Editors) { '1' } else { '0' }), $dir, $Port)) -File $runner
        $r | Add-Member Dir $dir -PassThru
    }
    # The files staged in a directory, relative and sorted.
    function Get-Staged([string]$Dir) {
        if (-not (Test-Path -LiteralPath $Dir)) { return @() }
        @(Get-ChildItem -LiteralPath $Dir -Recurse -File | ForEach-Object { [IO.Path]::GetRelativePath($Dir, $_.FullName) -replace '\\', '/' } | Sort-Object)
    }

    function Get-ThemeFile($S) { Join-Path $S.Cfg 'theme.ps1' }
    function Get-FirstLine([string]$Path) { Get-Content -LiteralPath $Path -TotalCount 1 }
    function Read-Raw([string]$Path) { ([IO.File]::ReadAllText($Path) -replace "\r", '').TrimEnd([char]10) }
    # Everything under HOME with its hash (but pwsh's own caches), to show a run changed nothing.
    function Get-Snapshot($S) {
        $caches = (Join-Path $S.Home '.cache'), (Join-Path $S.Home 'AppData/Local/Microsoft')
        Get-ChildItem -LiteralPath $S.Home -Recurse -File -Force |
            Where-Object { $f = $_.FullName; -not ($caches | Where-Object { $f.StartsWith([IO.Path]::GetFullPath($_)) }) } | Sort-Object FullName |
            ForEach-Object { "$($_.FullName) $((Get-FileHash $_.FullName -Algorithm SHA256).Hash)" }
    }
}

Describe 'theme script' {
    AfterEach { if ($script:S) { Remove-Item -LiteralPath $script:S.Root -Recurse -Force -ErrorAction SilentlyContinue } }

    It 'applies a theme from its ports' {
        $script:S = $s = New-ThemeSandbox
        $null = New-Item -ItemType Directory -Force $s.BtopDir
        Set-Content (Join-Path $s.BtopDir 'btop.conf') @('update_ms = 2000', 'color_theme = "Default"')
        $r = Invoke-Theme $s 'fixture-dark'
        $r.ExitCode | Should -Be 0 -Because $r.Text
        $r.Output[-1] | Should -Be "Terminal colors are not changed: match the terminal with fixture-dark's terminal port, https://example.invalid/fixture-dark-terminal"
        Get-FirstLine (Get-ThemeFile $s) | Should -Be '# nowhere-theme: fixture-dark'
        $d = Join-Path $s.Cfg 'theme'
        $probe = '"fzf=$env:FZF_DEFAULT_OPTS"; "bat=$env:BAT_THEME"; "less=$env:LESS"; "hexyl=$env:HEXYL_COLOR_OFFSET $env:HEXYL_COLOR_NONASCII"; "path=$env:PATH"; "eza=$env:EZA_CONFIG_DIR"; "rg=$env:RIPGREP_CONFIG_PATH"; "starship=$env:STARSHIP_CONFIG"; "glamour=$env:GLAMOUR_STYLE"; "buildkit=$env:BUILDKIT_COLORS"; "k9s=$env:K9S_SKIN"'
        $e = Invoke-NowhereSession -Role server -ThemeFile (Get-Content -Raw (Get-ThemeFile $s)) -Probe $probe
        $e.Errors | Should -BeNullOrEmpty
        $e.Output | Should -Contain 'fzf=--color=bg:#0a0a0a,fg:#f0f0f0 --color=hl:#ff0000'
        # k9s: the port as skins/nowhere.yaml, marked, and picked by K9S_SKIN
        $e.Output | Should -Contain 'k9s=nowhere'
        Read-Raw $s.K9sSkin | Should -Be ('# nowhere-theme: fixture-dark' + [char]10 + (Read-Raw (Join-Path $script:Ports 'k9s/dark.yaml')))
        $e.Output | Should -Contain "glamour=$(Join-Path $d 'gh-markdown.json')"
        Read-Raw (Join-Path $d 'gh-markdown.json') | Should -Be (Read-Raw (Join-Path $script:Ports 'gh/markdown.json'))
        $e.Output | Should -Contain 'buildkit=run=green:error=red'
        Read-Raw (Join-Path $d 'gitconfig') | Should -Be (Read-Raw (Join-Path $script:Ports 'git/gitconfig'))
        # carapace had no styles.json, so it gets the port's
        Read-Raw $s.CarapaceFile | Should -Be (Read-Raw (Join-Path $script:Ports 'carapace/styles.json'))
        $e.Output | Should -Contain 'bat=fixture-dark'
        $e.Output | Should -Contain 'less=-R -F -X -i --use-color -DPWk$ -DSkb$'
        $e.Output | Should -Contain 'hexyl=#808080 #cc00cc'
        $e.Output | Should -Not -Contain 'path=/not/taken'
        $e.Output | Should -Contain "eza=$(Join-Path $d 'eza')"
        $e.Output | Should -Contain "rg=$(Join-Path $d 'ripgreprc')"
        $e.Output | Should -Contain "starship=$(Join-Path $d 'starship.toml')"
        Read-Raw (Join-Path $d 'eza/theme.yml') | Should -Be (Read-Raw (Join-Path $script:Ports 'eza/dark.yml'))
        # server-motd: the port's [colors] table, for the login hooks' --colors
        Read-Raw (Join-Path $d 'server-motd.toml') | Should -Be (Read-Raw (Join-Path $script:Ports 'server-motd/colors.toml'))
        Read-Raw (Join-Path $d 'ripgreprc') | Should -Be ((Read-Raw (Join-Path $script:RepoRoot 'shared/config/ripgreprc')) + "`n--colors=path:fg:1,2,3")
        Join-Path $d 'bat/themes/fixture-dark.tmTheme' | Should -Exist
        Read-Raw (Join-Path $s.Root 'bat.log') | Should -Match '^cache --build --source .*bat --target .*cache$'
        $toml = Get-Content (Join-Path $d 'starship.toml')
        $toml | Should -Contain "palette = 'nowhere'"
        $toml | Should -Contain "blue   = '#142434'"
        # segment text is black or white, whichever contrasts more with its fill
        $toml | Should -Contain "on_blue   = '#ffffff'"
        $toml | Should -Contain 'style             = "bg:blue fg:on_blue"'
        @($toml -match '^\[').Count | Should -Be (@((Get-Content (Join-Path $script:RepoRoot 'shared/starship.toml')) -match '^\[').Count + 1)
        Read-Raw (Join-Path $s.BtopDir 'themes/nowhere.theme') | Should -Be (Read-Raw (Join-Path $script:Ports 'btop/dark.theme'))
        Read-Raw (Join-Path $s.BtopDir 'btop.conf') | Should -Be ('update_ms = 2000' + [char]10 + 'color_theme = "nowhere"')
        $s.NvimFile | Should -Not -Exist
        Join-Path $s.Home '.nanorc' | Should -Not -Exist
        @(Get-ChildItem -LiteralPath $s.Cfg -Force -Filter '.theme-staging*') | Should -BeNullOrEmpty
    }

    It 'fills the fallback from the terminal colors' {
        $script:S = $s = New-ThemeSandbox
        $r = Invoke-Theme $s 'fixture-light'
        $r.ExitCode | Should -Be 0 -Because $r.Text
        $d = Join-Path $s.Cfg 'theme'
        # fixture-light's terminal colors: slot i is (16i, 100, 200), background 250,250,250
        $probe = '"fzf=$env:FZF_DEFAULT_OPTS"; "hexyl=$env:HEXYL_COLOR_OFFSET"; "md=" + ($env:LESS_TERMCAP_md -replace [char]27, "ESC"); $o = Get-PSReadLineOption; foreach ($p in $o.PSObject.Properties) { if ($p.Name -like "*Color") { "ps:$($p.Name)=" + ("$($p.Value)" -replace [char]27, "ESC") } }'
        $e = Invoke-NowhereSession -Role server -ThemeFile (Get-Content -Raw (Get-ThemeFile $s)) -Probe $probe
        $e.Errors | Should -BeNullOrEmpty
        ($e.Output | Where-Object { $_ -like 'fzf=*' }) | Should -Match '^fzf=--color=fg:#0a0a0a,bg:#fafafa,hl:#4064c8,'
        $e.Output | Should -Contain 'hexyl=#8064c8'
        $e.Output | Should -Contain 'md=ESC[1;38;2;64;100;200m'
        Get-Content (Join-Path $d 'ripgreprc') | Should -Contain '--colors=path:fg:80,100,200'
        Read-Raw (Join-Path $d 'eza/theme.yml') | Should -Match 'directory: \{foreground: "#4064c8", is_bold: true\}'
        Get-Content (Join-Path $d 'starship.toml') | Should -Contain "blue   = '#4064c8'"
        Get-Content (Join-Path $d 'gitconfig') | Should -Contain "`told = `"#1064c8`""
        (Get-Content -Raw (Join-Path $d 'gh-markdown.json') | ConvertFrom-Json).document.color | Should -Be '#0a0a0a'
        Get-Content (Get-ThemeFile $s) | Should -Contain ('$' + "env:BUILDKIT_COLORS = 'run=32,100,200:cancel=48,100,200:warning=48,100,200:error=16,100,200'")
        (Get-Content -Raw $s.CarapaceFile | ConvertFrom-Json).carapace.Value | Should -Be '#0a0a0a'
        Get-Content $s.K9sSkin | Should -Contain "    bgColor: '#fafafa'"
        Get-Content $s.K9sSkin | Should -Contain "      cursorBgColor: '#4064c8'"
        # server-motd: statuses keep their meaning (ok green, warn yellow, crit and unavailable red)
        @(Get-Content (Join-Path $d 'server-motd.toml') | Select-Object -Skip 2) | Should -Be @(
            'border = "#8064c8"', 'title = "#0a0a0a"', 'heading = "#0a0a0a"', 'label = "#4064c8"', 'info = "#0a0a0a"',
            'ok = "#2064c8"', 'warn = "#3064c8"', 'crit = "#1064c8"', 'unavailable = "#1064c8"')
        # every token both shells color takes the slot tests/syntax-colors.txt names
        $names = 'black', 'red', 'green', 'yellow', 'blue', 'magenta', 'cyan', 'white'
        foreach ($l in Get-Content (Join-Path $script:RepoRoot 'tests/syntax-colors.txt')) {
            if ($l -match '^\s*(#|$)') { continue }
            $token, $color, $key, $null = $l -split '\|'
            $slot = $names.IndexOf(($color -replace '^bright-', ''))
            if ($color -like 'bright-*') { $slot += 8 }
            $e.Output | Should -Contain "ps:$($key)Color=ESC[38;2;$($slot * 16);100;200m" -Because $token
        }
        $r.Text | Should -Match 'from its ports: none'
    }

    It 'stages one tool from its port or its fallback' {
        $script:S = $s = New-ThemeSandbox
        # from the port: k9s's skin as it is, and its theme file line
        $r = Invoke-ThemeTool $s fixture-light k9s -Port (Join-Path $script:Ports 'k9s/dark.yaml')
        $r.ExitCode | Should -Be 0 -Because $r.Text
        $r.Output | Should -Be @("line: `$env:K9S_SKIN = 'nowhere'", 'ported=k9s fallback=')
        Get-Staged $r.Dir | Should -Be @('k9s.yaml')
        Read-Raw (Join-Path $r.Dir 'k9s.yaml') | Should -Be (Read-Raw (Join-Path $script:Ports 'k9s/dark.yaml'))
        # no port: the fallback, filled from the theme's terminal colors
        $r = Invoke-ThemeTool $s fixture-light k9s
        $r.ExitCode | Should -Be 0 -Because $r.Text
        $r.Output | Should -Be @("line: `$env:K9S_SKIN = 'nowhere'", 'ported= fallback=k9s')
        Get-Staged $r.Dir | Should -Be @('k9s.yaml')
        Get-Content (Join-Path $r.Dir 'k9s.yaml') | Should -Contain "    bgColor: '#fafafa'"
        # a port that fails its tool's check is refused
        $bad = Join-Path $s.Root 'bad.yaml'
        Set-Content $bad 'not: a skin'
        $r = Invoke-ThemeTool $s fixture-light k9s -Port $bad
        $r.ExitCode | Should -Not -Be 0
        $r.Text | Should -Match 'the k9s port is not a k9s skin'
        # an editor tool is staged only with --editors; nano keeps only the port's color lines
        $r = Invoke-ThemeTool $s fixture-light nano -Port (Join-Path $script:Ports 'nano/nanorc')
        $r.Output | Should -Be @('ported= fallback=')
        Get-Staged $r.Dir | Should -BeNullOrEmpty
        $r = Invoke-ThemeTool $s fixture-light nano -Editors -Port (Join-Path $script:Ports 'nano/nanorc')
        $r.Output | Should -Be @('ported=nano fallback=')
        Read-Raw (Join-Path $r.Dir 'nanorc') | Should -Be 'set titlecolor white,blue'
    }

    It 'gives every tool a fallback' {
        $script:S = $s = New-ThemeSandbox
        # every tool has a fallback, so a theme without its port still colors it,
        # and every port the manifest may name belongs to a tool that reads one
        $runner = Join-Path $s.Root 'tools.ps1'
        Set-Content $runner @(
            '. $args[0]'
            'foreach ($k in $Tools.Keys) { if (-not $Tools[$k][''Fallback'']) { "no fallback: $k" } }'
            'foreach ($k in ''fzf'', ''bat'', ''eza'', ''btop'', ''less'', ''hexyl'', ''ripgrep'', ''nano'', ''nvim'', ''git'', ''gh'', ''docker'', ''carapace'', ''k9s'', ''server-motd'') {'
            '    if (-not ($Tools.Contains($k) -and $Tools[$k][''Port''])) { "no port rule: $k" } }'
            'Remove-Item -LiteralPath $Tmp -Recurse -Force')
        $r = Invoke-Theme $s @(Join-Path $script:RepoRoot 'theme/theme.ps1') -File $runner
        $r.ExitCode | Should -Be 0 -Because $r.Text
        $r.Output | Should -BeNullOrEmpty
    }

    It 'switches, removing the previous theme''s files' {
        $script:S = $s = New-ThemeSandbox
        (Invoke-Theme $s 'fixture-dark').ExitCode | Should -Be 0
        (Invoke-Theme $s 'fixture-light').ExitCode | Should -Be 0
        $d = Join-Path $s.Cfg 'theme'
        Get-FirstLine (Get-ThemeFile $s) | Should -Be '# nowhere-theme: fixture-light'
        Join-Path $d 'bat/themes/fixture-dark.tmTheme' | Should -Not -Exist
        Join-Path $d 'bat/themes/fixture-light.tmTheme' | Should -Exist
        Get-Content (Get-ThemeFile $s) | Should -Not -Contain ('$' + "env:HEXYL_COLOR_NONASCII = '#cc00cc'")
    }

    It 'default undoes everything' {
        $script:S = $s = New-ThemeSandbox
        $null = New-Item -ItemType Directory -Force $s.BtopDir
        Set-Content (Join-Path $s.BtopDir 'btop.conf') @('update_ms = 2000', 'color_theme = "Default"')
        $nanorc = Join-Path $s.Home '.nanorc'
        Set-Content $nanorc 'set autoindent'
        (Invoke-Theme $s '--editors', 'fixture-dark').ExitCode | Should -Be 0
        $s.NvimFile | Should -Exist
        Read-Raw $nanorc | Should -Be (@('set autoindent', '# >>> nowhere theme >>>', 'set titlecolor white,blue', '# <<< nowhere theme <<<') -join [char]10)
        (Invoke-Theme $s 'fixture-light').ExitCode | Should -Be 0
        $r = Invoke-Theme $s 'default'
        $r.ExitCode | Should -Be 0 -Because $r.Text
        Read-Raw (Join-Path $s.BtopDir 'btop.conf') | Should -Be ('update_ms = 2000' + [char]10 + 'color_theme = "Default"')
        Join-Path $s.BtopDir 'themes/nowhere.theme' | Should -Not -Exist
        Read-Raw $nanorc | Should -Be 'set autoindent'
        $s.NvimFile | Should -Not -Exist
        Get-ThemeFile $s | Should -Not -Exist
        Join-Path $s.Cfg 'theme/server-motd.toml' | Should -Not -Exist
        Join-Path $s.Cfg 'theme' | Should -Not -Exist
        Split-Path $s.CarapaceFile -Parent | Should -Not -Exist
        Join-Path $s.Home '.config/k9s' | Should -Not -Exist
    }

    It 'leaves carapace''s own styles alone' {
        $script:S = $s = New-ThemeSandbox
        $null = New-Item -ItemType Directory -Force (Split-Path $s.CarapaceFile -Parent)
        Set-Content $s.CarapaceFile '{"carapace": {"Value": "mine"}}'
        $r = Invoke-Theme $s 'fixture-dark'
        $r.ExitCode | Should -Be 0 -Because $r.Text
        $r.Text | Should -Match 'left .*styles.json alone'
        Read-Raw $s.CarapaceFile | Should -Be '{"carapace": {"Value": "mine"}}'
        (Invoke-Theme $s 'default').ExitCode | Should -Be 0
        Read-Raw $s.CarapaceFile | Should -Be '{"carapace": {"Value": "mine"}}'
    }

    It 'leaves a k9s skin of its own name alone' {
        $script:S = $s = New-ThemeSandbox
        $null = New-Item -ItemType Directory -Force (Split-Path $s.K9sSkin -Parent)
        Set-Content $s.K9sSkin 'k9s: {}'
        $r = Invoke-Theme $s 'fixture-dark'
        $r.ExitCode | Should -Be 0 -Because $r.Text
        $r.Text | Should -Match 'left .*nowhere.yaml alone'
        Read-Raw $s.K9sSkin | Should -Be 'k9s: {}'
        (Invoke-Theme $s 'default').ExitCode | Should -Be 0
        Read-Raw $s.K9sSkin | Should -Be 'k9s: {}'
    }

    It 'default removes a btop.conf it created' {
        $script:S = $s = New-ThemeSandbox
        (Invoke-Theme $s 'fixture-dark').ExitCode | Should -Be 0
        Read-Raw (Join-Path $s.BtopDir 'btop.conf') | Should -Be 'color_theme = "nowhere"'
        (Invoke-Theme $s 'default').ExitCode | Should -Be 0
        Join-Path $s.BtopDir 'btop.conf' | Should -Not -Exist
    }

    It 'a failed download changes nothing' {
        $script:S = $s = New-ThemeSandbox
        (Invoke-Theme $s 'fixture-dark').ExitCode | Should -Be 0
        $before = Get-Snapshot $s
        $r = Invoke-Theme $s 'fixture-broken'
        $r.ExitCode | Should -Not -Be 0
        $r.Text | Should -Match 'download failed: .*/fixture/missing/tar.gz/.*nothing changed'
        Get-Snapshot $s | Should -Be $before
        @(Get-ChildItem -LiteralPath $s.Cfg -Force -Filter '.theme-staging*') | Should -BeNullOrEmpty
    }

    It 'a checksum mismatch changes nothing' {
        $script:S = $s = New-ThemeSandbox
        $m = Get-Content $s.Manifest -Raw | ConvertFrom-Json
        $m.sources.'fixture-terminals'.sha256 = '0' * 64
        $m | ConvertTo-Json -Depth 10 | Set-Content $s.Manifest
        $r = Invoke-Theme $s 'fixture-light'
        $r.ExitCode | Should -Not -Be 0
        $r.Text | Should -Match 'sha256 mismatch for .*/fixture/terminals/tar.gz/'
        Get-ThemeFile $s | Should -Not -Exist
        Join-Path $s.Cfg 'theme' | Should -Not -Exist
    }

    It 'refuses a foreign theme file, and --force backs it up' {
        $script:S = $s = New-ThemeSandbox
        Set-Content (Get-ThemeFile $s) '$env:BAT_THEME = "mine"'
        $r = Invoke-Theme $s 'fixture-dark'
        $r.ExitCode | Should -Not -Be 0
        $r.Text | Should -Match 'not written by the theme script.*--force'
        Read-Raw (Get-ThemeFile $s) | Should -Be '$env:BAT_THEME = "mine"'
        Join-Path $s.Cfg 'theme' | Should -Not -Exist
        (Invoke-Theme $s '--force', 'fixture-dark').ExitCode | Should -Be 0
        Read-Raw "$(Get-ThemeFile $s).bak" | Should -Be '$env:BAT_THEME = "mine"'
        Get-FirstLine (Get-ThemeFile $s) | Should -Be '# nowhere-theme: fixture-dark'
    }

    It 'remembers --editors until --no-editors' {
        $script:S = $s = New-ThemeSandbox
        $nanorc = Join-Path $s.Home '.nanorc'
        (Invoke-Theme $s '--editors', 'fixture-light').ExitCode | Should -Be 0
        Get-Content $s.NvimFile | Should -Contain "pcall(vim.cmd.colorscheme, 'nowhere')"
        Get-Content $s.NvimFile | Should -Contain "vim.o.background = 'light'"
        Read-Raw (Join-Path $s.Cfg 'theme/nvim/colors/nowhere.lua') | Should -Match "bg = '#fafafa'"
        Read-Raw $nanorc | Should -Match 'set titlecolor bold,#fff,#46c'
        (Invoke-Theme $s 'fixture-dark').ExitCode | Should -Be 0
        Get-Content $s.NvimFile | Should -Contain "pcall(vim.cmd.colorscheme, 'fixture')"
        Get-Content $s.NvimFile | Should -Contain "vim.o.background = 'dark'"
        Join-Path $s.Cfg 'theme/nvim/colors/fixture.lua' | Should -Exist
        (Invoke-Theme $s '--no-editors').ExitCode | Should -Be 0
        Get-FirstLine (Get-ThemeFile $s) | Should -Be '# nowhere-theme: fixture-dark'
        $s.NvimFile | Should -Not -Exist
        $nanorc | Should -Not -Exist
        (Invoke-Theme $s 'fixture-light').ExitCode | Should -Be 0
        $s.NvimFile | Should -Not -Exist
    }

    It 'lists the themes, the applied one marked' {
        $script:S = $s = New-ThemeSandbox
        (Invoke-Theme $s '--list').Output | Should -Be @('  fixture-dark', '  fixture-light', '  fixture-broken')
        (Invoke-Theme $s 'fixture-light').ExitCode | Should -Be 0
        (Invoke-Theme $s '--list').Output | Should -Be @('  fixture-dark', '* fixture-light', '  fixture-broken')
    }

    It 'offers a numbered menu without fzf' {
        $script:S = $s = New-ThemeSandbox
        $r = Invoke-Theme $s -Stdin '2'
        $r.ExitCode | Should -Be 0 -Because $r.Text
        $r.Output | Should -Contain '  2) fixture-light'
        $r.Output | Should -Contain '  4) default'
        Get-FirstLine (Get-ThemeFile $s) | Should -Be '# nowhere-theme: fixture-light'
        (Invoke-Theme $s -Stdin '4').ExitCode | Should -Be 0
        Get-ThemeFile $s | Should -Not -Exist
        (Invoke-Theme $s -Stdin '9').ExitCode | Should -Not -Be 0
    }

    It 'previews a theme as swatches' {
        $script:S = $s = New-ThemeSandbox
        $r = Invoke-Theme $s '--preview', 'fixture-light'
        $r.ExitCode | Should -Be 0 -Because $r.Text
        $r.Output | Should -Contain 'fixture-light'
        $r.Text | Should -Match '#fafafa  background'
        [regex]::Matches($r.Text, [regex]::Escape($script:Esc) + '\[48;2;[0-9;]*m').Count | Should -Be 18
        $r.Text | Should -Match ([regex]::Escape($script:Esc + '[48;2;240;100;200m'))
    }
}

Describe 'themes manifest' {
    BeforeAll { $script:M = Get-Content (Join-Path $script:RepoRoot 'shared/themes.json') -Raw | ConvertFrom-Json }
    It 'has the launch themes' {
        @($script:M.themes.name) | Should -Be @('inglenook-day', 'inglenook-night', 'catppuccin-latte', 'catppuccin-frappe', 'catppuccin-macchiato', 'catppuccin-mocha', 'nord', 'tokyo-night', 'tokyo-night-storm', 'tokyo-night-moon', 'tokyo-night-day')
    }
    It 'pins every source by commit and sha256' {
        foreach ($p in $script:M.sources.PSObject.Properties) {
            $p.Value.repo | Should -Match '^[^/]+/[^/]+$' -Because $p.Name
            $p.Value.commit | Should -Match '^[0-9a-f]{40}$' -Because $p.Name
            $p.Value.sha256 | Should -Match '^[0-9a-f]{64}$' -Because $p.Name
        }
    }
    It 'names only known sources, formats and tools' {
        $ids = @($script:M.sources.PSObject.Properties.Name)
        foreach ($t in $script:M.themes) {
            $t.terminal.format | Should -BeIn 'windows-terminal', 'mintty' -Because $t.name
            $t.link | Should -Match '^https://' -Because $t.name
            $t.terminal.source | Should -BeIn $ids -Because $t.name
            foreach ($p in $t.ports.PSObject.Properties) {
                $p.Name | Should -BeIn 'fzf', 'bat', 'eza', 'btop', 'less', 'hexyl', 'ripgrep', 'nano', 'nvim', 'git', 'gh', 'docker', 'carapace', 'k9s', 'server-motd' -Because $t.name
                $p.Value.source | Should -BeIn $ids -Because "$($t.name) $($p.Name)"
            }
            if ($t.ports.PSObject.Properties['nvim']) { $t.ports.nvim.colorscheme | Should -Not -BeNullOrEmpty -Because $t.name }
        }
    }
}
