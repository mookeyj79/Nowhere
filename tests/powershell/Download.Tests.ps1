#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.5.0' }
# The verified-download module, setup/windows/helpers/download.ps1. The zsh counterparts
# are in tests/zsh/scenarios-fetch.sh; the shared index is
# tests/zsh/scenarios-fetch.txt.

BeforeAll {
    . (Join-Path $PSScriptRoot '../../setup/windows/helpers/download.ps1')
    $script:Url = 'https://example.invalid/tool.tar.gz'
    function ConvertTo-FileUrl([string]$Path) { if ($IsWindows) { ([Uri]::new($Path)).AbsoluteUri } else { 'file://' + $Path } }
}

Describe 'verified download' {
    BeforeEach {
        $script:SavedMirror = $env:NOWHERE_DOWNLOAD_MIRROR
        $script:Sb = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $script:Mirror = Join-Path $Sb 'mirror'
        $null = New-Item -ItemType Directory -Path $Mirror, (Join-Path $Sb 'out') -Force
        $script:Payload = Join-Path $Sb 'payload'
        [IO.File]::WriteAllText($Payload, "fixture payload`n")
        $script:Sha = (Get-FileHash -LiteralPath $Payload -Algorithm SHA256).Hash.ToLowerInvariant()
        Copy-Item $Payload (Join-Path $Mirror $Sha)
        $script:Dest = Join-Path $Sb 'out/tool.tar.gz'
        $env:NOWHERE_DOWNLOAD_MIRROR = $Mirror
    }
    AfterEach { $env:NOWHERE_DOWNLOAD_MIRROR = $script:SavedMirror }

    It 'copies a mirrored file that matches its sha256' {
        Get-NowhereVerifiedFile -Url $Url -Sha256 $Sha -Destination $Dest | Should -BeNullOrEmpty
        [IO.File]::ReadAllText($Dest) | Should -Be "fixture payload`n"
        Get-Content (Join-Path $Mirror 'fetched.log') | Should -Be $Url
    }
    It 'removes a file that does not match its sha256' {
        $want = '0' * 64
        Copy-Item $Payload (Join-Path $Mirror $want)
        { Get-NowhereVerifiedFile -Url $Url -Sha256 $want -Destination $Dest } |
            Should -Throw -ExpectedMessage "sha256 mismatch for $Url (expected $want, got $Sha)"
        $Dest | Should -Not -Exist
    }
    It 'fails when the mirror lacks the file' {
        Remove-Item (Join-Path $Mirror $Sha)
        { Get-NowhereVerifiedFile -Url $Url -Sha256 $Sha -Destination $Dest } |
            Should -Throw -ExpectedMessage "download failed: $Url"
        $Dest | Should -Not -Exist
    }
    It 'fails on a download error' {
        $env:NOWHERE_DOWNLOAD_MIRROR = $null
        $script:Bad = ConvertTo-FileUrl (Join-Path $Sb 'nowhere.tar.gz')
        { Get-NowhereVerifiedFile -Url $Bad -Sha256 $Sha -Destination $Dest } |
            Should -Throw -ExpectedMessage "download failed: $Bad"
        $Dest | Should -Not -Exist
        # the same network path with a URL that works
        Get-NowhereVerifiedFile -Url (ConvertTo-FileUrl $Payload) -Sha256 $Sha -Destination $Dest
        [IO.File]::ReadAllText($Dest) | Should -Be "fixture payload`n"
    }
}
