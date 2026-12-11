# Sandbox seam for bootstrap.ps1: run it in a child pwsh against a throwaway
# HOME and clone, with a faked winget on PATH, a faked Install-Module, a
# faked Invoke-RestMethod and a download mirror (NOWHERE_DOWNLOAD_MIRROR, in
# <bin>/mirror). No network, no admin, no real machine state touched.

$script:RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path

$script:Sandboxes = @()

# Fake uv: records every call, remembers `uv tool install name==ver` or
# `uv tool install "name @ source"` in uvtools.txt and lists it back as
# "name vX [required: <pin>]" like the real `uv tool list --show-version-specifiers`.
$script:FakeUv = @'
$dir = $PSScriptRoot
Add-Content (Join-Path $dir 'uv.log') ($args -join ' ')
$state = Join-Path $dir 'uvtools.txt'
if ($args[0] -eq 'tool' -and $args[1] -eq 'install') {
    if ($args[2] -like '* @ *') {
        $n, $src = $args[2] -split ' @ ', 2
        $line = "$n v0.1.0 [required:  $src]"
    } else {
        $n, $v = $args[2] -split '=='
        $line = "$n v$v [required: ==$v]"
    }
    $kept = if (Test-Path $state) { @(Get-Content $state | Where-Object { $_ -notlike "$n v*" }) } else { @() }
    Set-Content $state (@($kept) + $line)
}
elseif ($args[0] -eq 'tool' -and $args[1] -eq 'list') {
    if (Test-Path $state) { Get-Content $state }
}
exit 0
'@

function Remove-BootstrapSandboxes {
    foreach ($r in $script:Sandboxes) { Remove-Item $r -Recurse -Force -ErrorAction SilentlyContinue }
    if ($IsWindows) { Remove-Item 'HKCU:\Software\NowhereTest' -Recurse -Force -ErrorAction SilentlyContinue }
    $script:Sandboxes = @()
}

function New-BootstrapSandbox {
    param([switch]$WithUv, [switch]$NoWinget, [switch]$NoMachineScope)
    $root = Join-Path ([IO.Path]::GetTempPath()) ('nowhere-bs-' + [guid]::NewGuid().ToString('N'))
    $bin  = Join-Path $root 'fakebin'
    $clone = Join-Path $root 'clone'
    New-Item -ItemType Directory -Path $bin, (Join-Path $root 'home'), (Join-Path $root 'modules'), $clone -Force | Out-Null

    # Fake winget: records every call, remembers installs in installed.txt.
    if (-not $NoWinget) { Set-Content (Join-Path $bin 'winget.ps1') @'
$dir = $PSScriptRoot
Add-Content (Join-Path $dir 'winget.log') ($args -join ' ')
$i = [array]::IndexOf($args, '--id')
$id = if ($i -ge 0) { $args[$i + 1] }
$state = Join-Path $dir 'installed.txt'
switch ($args[0]) {
    'list'    { if ((Test-Path $state) -and ((Get-Content $state) -contains $id)) { exit 0 } else { exit 1 } }
    'install' {
        # An unelevated shell: a machine-wide install fails (ADR 0017).
        if ((Test-Path (Join-Path $dir 'no-machine-scope')) -and $args -contains '--scope') { exit 1 }
        Add-Content $state $id; exit 0
    }
    default   { exit 0 }
}
'@ }
    if ($NoMachineScope) { Set-Content (Join-Path $bin 'no-machine-scope') '' }
    if ($WithUv) { Set-Content (Join-Path $bin 'uv.ps1') $script:FakeUv }
    # Fake code: a host VS Code must never install extensions from a test.
    Set-Content (Join-Path $bin 'code.ps1') 'Add-Content (Join-Path $PSScriptRoot ''code.log'') ("code " + ($args -join '' ''))'

    # A minimal clone: the real bootstrap, manifests and example, in a fresh git repo.
    foreach ($p in 'bootstrap', 'shared/tools.json', 'shared/server-motd', 'shared/config', 'powershell/local.ps1.example', 'powershell/modules.json', '.githooks') {
        $src = Join-Path $script:RepoRoot $p
        if (Test-Path $src) {
            $dst = Join-Path $clone $p
            New-Item -ItemType Directory -Path (Split-Path $dst) -Force | Out-Null
            Copy-Item $src $dst -Recurse -Force
        }
    }
    # Swap in fake module names: pwsh always re-adds the real user/system module
    # paths, so real names could already be installed on the test machine.
    Set-Content (Join-Path $clone 'powershell/modules.json') '{"modules":[{"name":"NowhereFakeModA","version":"1.2.3"},{"name":"NowhereFakeModB","version":"4.5.6.7"}]}'
    # The Nerd Font: a fake release zip (a font and a Mono variant that must not
    # be installed), in the download mirror under its sha256 and pinned in the clone.
    $fontSrc = Join-Path $root 'fontsrc'
    New-Item -ItemType Directory -Path $fontSrc -Force | Out-Null
    Set-Content (Join-Path $fontSrc 'FiraCodeNerdFont-Regular.ttf') 'regular'
    Set-Content (Join-Path $fontSrc 'FiraCodeNerdFontMono-Regular.ttf') 'mono'
    $fontZip = Join-Path $root 'FiraCode.zip'
    Compress-Archive -Path (Join-Path $fontSrc '*') -DestinationPath $fontZip
    $fontSum = (Get-FileHash $fontZip -Algorithm SHA256).Hash.ToLowerInvariant()
    $mirror = Join-Path $bin 'mirror'
    New-Item -ItemType Directory -Path $mirror -Force | Out-Null
    Copy-Item $fontZip (Join-Path $mirror $fontSum)
    $tools = Join-Path $clone 'shared/tools.json'
    $text = Get-Content -LiteralPath $tools -Raw
    $real = (Get-Content -LiteralPath $tools -Raw | ConvertFrom-Json).font.sha256
    Set-Content -LiteralPath $tools -Value $text.Replace($real, $fontSum) -NoNewline
    git -C $clone init -q 2>&1 | Out-Null
    $script:Sandboxes += $root
    [pscustomobject]@{ Root = $root; Bin = $bin; Clone = $clone; Home = (Join-Path $root 'home'); Mirror = $mirror; FontSum = $fontSum
                       FontRegistry = "HKCU:\Software\NowhereTest\$(Split-Path $root -Leaf)"
                       Profile = (Join-Path $root 'home/profile.ps1'); MotdConfig = (Join-Path $root 'programdata/server-motd'); Config = (Join-Path $root 'home/.config/nowhere') }
}

# The child's PATH: the fake bin, then pwsh's and git's directories. On Linux
# those are often /usr/bin, which can hold a distro uv that bootstrap would find
# instead of the fake (skipping the installer, running real `uv tool install`s).
# A host directory holding a uv is replaced by a mirror of links to its other
# entries, so the only uv in reach is the fake one.
$script:HostUvNames = 'uv', 'uvx', 'uv.exe', 'uvx.exe', 'uv.cmd', 'uv.ps1'
function Get-SandboxPath {
    param($Sandbox)
    $hostDirs = @((Split-Path (Get-Process -Id $PID).Path), (Split-Path (Get-Command git).Source)) | Select-Object -Unique
    $mirror = Join-Path $Sandbox.Root 'hostbin'
    $dirs = foreach ($d in $hostDirs) {
        if (-not ($script:HostUvNames | Where-Object { Test-Path (Join-Path $d $_) })) { $d; continue }
        if ($IsWindows) { throw "uv found in $d, which the bootstrap sandbox needs on PATH; it would shadow the fake uv" }
        New-Item -ItemType Directory -Path $mirror -Force | Out-Null
        # first link wins on a duplicate name; ln reports it and goes on
        & /bin/sh -c 'ln -s "$1"/* "$2"/ 2> /dev/null; true' sh $d $mirror
        foreach ($n in $script:HostUvNames) { Remove-Item (Join-Path $mirror $n) -Force -ErrorAction SilentlyContinue }
        $mirror
    }
    @($Sandbox.Bin) + @($dirs | Select-Object -Unique) -join [IO.Path]::PathSeparator
}

function Invoke-Bootstrap {
    param($Sandbox, [string]$Role = 'devbox')
    $pwsh = (Get-Process -Id $PID).Path
    $path = Get-SandboxPath $Sandbox
    $modDir = Join-Path $Sandbox.Root 'modules'
    $fakes = @'
function Install-Module {
    param($Name, $RequiredVersion, [switch]$Force, $Scope, [switch]$AllowClobber, $Repository)
    Add-Content (Join-Path $env:FAKE_BIN 'modules.log') "$Name $RequiredVersion"
    $d = Join-Path $env:FAKE_MODULES "$Name/$RequiredVersion"
    New-Item -ItemType Directory -Path $d -Force | Out-Null
    New-ModuleManifest -Path (Join-Path $d "$Name.psd1") -ModuleVersion $RequiredVersion
}
function Invoke-RestMethod {
    param($Uri)
    Add-Content (Join-Path $env:FAKE_BIN 'irm.log') "$Uri"
    Set-Content (Join-Path $env:FAKE_BIN 'uv.ps1') $env:FAKE_UV_BODY
    '$null'
}
'@
    $script = Join-Path $Sandbox.Clone 'bootstrap/bootstrap.ps1'
    $cmd = "$fakes`n& '$script' '$Role' -RepoRoot '$($Sandbox.Clone)' -ProfilePath '$($Sandbox.Profile)' -ConfigDir '$($Sandbox.Config)' -MotdConfigDir '$($Sandbox.MotdConfig)'"
    # XDG_CONFIG_HOME and LOCALAPPDATA too: the tool settings step writes under them.
    $vars = @{ PATH = $path; HOME = $Sandbox.Home; USERPROFILE = $Sandbox.Home; FAKE_BIN = $Sandbox.Bin
               XDG_CONFIG_HOME = (Join-Path $Sandbox.Home '.config'); LOCALAPPDATA = (Join-Path $Sandbox.Home 'AppData/Local')
               APPDATA = (Join-Path $Sandbox.Home 'AppData/Roaming'); XDG_DATA_HOME = (Join-Path $Sandbox.Home '.local/share')
               NOWHERE_FONT_REGISTRY = $Sandbox.FontRegistry; NOWHERE_DOWNLOAD_MIRROR = $Sandbox.Mirror
               FAKE_MODULES = $modDir; FAKE_UV_BODY = $script:FakeUv; PSModulePath = $modDir }
    $saved = @{}
    foreach ($k in $vars.Keys) { $saved[$k] = [Environment]::GetEnvironmentVariable($k); [Environment]::SetEnvironmentVariable($k, $vars[$k]) }
    try {
        $out = & $pwsh -NoProfile -NoLogo -NonInteractive -Command $cmd 2>&1
        $code = $LASTEXITCODE
    } finally {
        foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k]) }
    }
    [pscustomobject]@{ ExitCode = $code; Output = @($out | ForEach-Object { "$_" }) }
}

function Read-Log {
    param($Sandbox, $Name)
    $f = Join-Path $Sandbox.Bin $Name
    if (Test-Path $f) { @(Get-Content $f) } else { @() }
}

# Invoke-Configs <sandbox> [-Role]  run bootstrap/lib/Configs.ps1 from the
# sandbox clone in a child pwsh, with shims for nvim and btop and a fake code
# (logging to code.log, listing ms-python.python as installed) first on PATH.
# HomeDir, NvimDir, BtopDir, APPDATA and LOCALAPPDATA all point into the sandbox home.
function Invoke-Configs {
    param($Sandbox, [string]$Role = 'server')
    foreach ($t in 'nvim', 'btop') {
        if ($IsWindows) { Set-Content (Join-Path $Sandbox.Bin "$t.cmd") '@exit /b 0' }
        else { $f = Join-Path $Sandbox.Bin $t; Set-Content $f "#!/bin/sh`nexit 0"; chmod +x $f }
    }
    Set-Content (Join-Path $Sandbox.Bin 'code.ps1') @'
Add-Content (Join-Path $PSScriptRoot 'code.log') ("code " + ($args -join ' '))
if ($args[0] -eq '--list-extensions') { 'ms-python.python' }
'@
    $pwsh = (Get-Process -Id $PID).Path
    $script = Join-Path $Sandbox.Clone 'bootstrap/lib/Configs.ps1'
    $h = $Sandbox.Home
    $cmd = "& '$script' -Role '$Role' -RepoRoot '$($Sandbox.Clone)' -HomeDir '$h' -NvimDir '$(Join-Path $h '.config/nvim')' -BtopDir '$(Join-Path $h '.config/btop')'"
    # APPDATA too: VS Code's settings live under it on Windows, and a test must never write the real one.
    $vars = @{ PATH = (Get-SandboxPath $Sandbox); HOME = $h; USERPROFILE = $h; XDG_CONFIG_HOME = (Join-Path $h '.config')
               APPDATA = (Join-Path $h 'AppData/Roaming'); LOCALAPPDATA = (Join-Path $h 'AppData/Local') }
    $saved = @{}
    foreach ($k in $vars.Keys) { $saved[$k] = [Environment]::GetEnvironmentVariable($k); [Environment]::SetEnvironmentVariable($k, $vars[$k]) }
    try {
        $out = & $pwsh -NoProfile -NoLogo -NonInteractive -Command $cmd 2>&1
        $code = $LASTEXITCODE
    } finally {
        foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k]) }
    }
    [pscustomobject]@{ ExitCode = $code; Output = @($out | ForEach-Object { "$_" }) }
}

# Invoke-ThemeCleanup <sandbox>  run bootstrap/lib/ThemeCleanup.ps1 against the
# sandbox home, with btop's folder at ~/.config/btop on every platform.
function Invoke-ThemeCleanup {
    param($Sandbox)
    $pwsh = (Get-Process -Id $PID).Path
    $h = $Sandbox.Home
    $cmd = "& '$(Join-Path $Sandbox.Clone 'bootstrap/lib/ThemeCleanup.ps1')' -HomeDir '$h' -BtopDir '$(Join-Path $h '.config/btop')'"
    $vars = @{ HOME = $h; USERPROFILE = $h; XDG_CONFIG_HOME = (Join-Path $h '.config'); K9S_CONFIG_DIR = $null
               APPDATA = (Join-Path $h 'AppData/Roaming'); LOCALAPPDATA = (Join-Path $h 'AppData/Local') }
    $saved = @{}
    foreach ($k in $vars.Keys) { $saved[$k] = [Environment]::GetEnvironmentVariable($k); [Environment]::SetEnvironmentVariable($k, $vars[$k]) }
    try {
        $out = & $pwsh -NoProfile -NoLogo -NonInteractive -Command $cmd 2>&1
        $code = $LASTEXITCODE
    } finally {
        foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k]) }
    }
    [pscustomobject]@{ ExitCode = $code; Output = @($out | ForEach-Object { "$_" }) }
}

# Invoke-Font <sandbox> [-Role]  run bootstrap/lib/Font.ps1 from the sandbox
# clone in a child pwsh: the download mirror serves the fake font zip,
# a fake code is on PATH, and LOCALAPPDATA, APPDATA, the XDG folders and the
# font registry key all point into the sandbox.
function Invoke-Font {
    param($Sandbox, [string]$Role = 'devbox')
    Set-Content (Join-Path $Sandbox.Bin 'code.ps1') 'Add-Content (Join-Path $PSScriptRoot ''code.log'') ("code " + ($args -join '' ''))'
    $pwsh = (Get-Process -Id $PID).Path
    $h = $Sandbox.Home
    $cmd = "& '$(Join-Path $Sandbox.Clone 'bootstrap/lib/Font.ps1')' -Role '$Role' -RepoRoot '$($Sandbox.Clone)'"
    $vars = @{ PATH = (Get-SandboxPath $Sandbox); HOME = $h; USERPROFILE = $h; FAKE_BIN = $Sandbox.Bin
               XDG_CONFIG_HOME = (Join-Path $h '.config'); XDG_DATA_HOME = (Join-Path $h '.local/share')
               LOCALAPPDATA = (Join-Path $h 'AppData/Local'); APPDATA = (Join-Path $h 'AppData/Roaming')
               NOWHERE_FONT_REGISTRY = $Sandbox.FontRegistry; NOWHERE_DOWNLOAD_MIRROR = $Sandbox.Mirror }
    $saved = @{}
    foreach ($k in $vars.Keys) { $saved[$k] = [Environment]::GetEnvironmentVariable($k); [Environment]::SetEnvironmentVariable($k, $vars[$k]) }
    try {
        $out = & $pwsh -NoProfile -NoLogo -NonInteractive -Command $cmd 2>&1
        $code = $LASTEXITCODE
    } finally {
        foreach ($k in $saved.Keys) { [Environment]::SetEnvironmentVariable($k, $saved[$k]) }
    }
    [pscustomobject]@{ ExitCode = $code; Output = @($out | ForEach-Object { "$_" }) }
}

# Where Font.ps1 puts the font for the sandbox user.
function Get-FontDir($Sandbox) {
    if ($IsWindows) { Join-Path $Sandbox.Home 'AppData/Local/Microsoft/Windows/Fonts' }
    else { Join-Path $Sandbox.Home '.local/share/fonts/nowhere-FiraCode-Nerd-Font' }
}
