# =============================================================================
#  download.ps1: verified downloads (dot-sourced, never run). download.sh is its twin.
#
#  Get-NowhereVerifiedFile -Url <url> -Sha256 <sha256> -Destination <file>
#    Downloads <url> to <file> and checks it against the pinned <sha256>.
#    Returns nothing with the file in place, or throws with <file> removed:
#      download failed: <url>
#      sha256 mismatch for <url> (expected <sha256>, got <actual>)
#    A file:// URL is copied (Invoke-WebRequest does not read them; curl does).
#
#  NOWHERE_DOWNLOAD_MIRROR (the tests set it): a directory of files named by
#  their sha256. The file is copied from <mirror>/<sha256> instead of the
#  network and still checked; a missing one is a failed download. Each fetch
#  appends <url> to <mirror>/fetched.log.
# =============================================================================

function Get-NowhereVerifiedFile {
    param(
        [Parameter(Mandatory)] [string]$Url,
        [Parameter(Mandatory)] [string]$Sha256,
        [Parameter(Mandatory)] [string]$Destination
    )
    $mirror = $env:NOWHERE_DOWNLOAD_MIRROR
    try {
        if ($mirror) {
            Add-Content -LiteralPath (Join-Path $mirror 'fetched.log') -Value $Url
            Copy-Item -LiteralPath (Join-Path $mirror $Sha256) -Destination $Destination -ErrorAction Stop
        } elseif ($Url.StartsWith('file://')) {
            Copy-Item -LiteralPath ([Uri]$Url).LocalPath -Destination $Destination -ErrorAction Stop
        } else {
            Invoke-WebRequest -Uri $Url -OutFile $Destination -MaximumRetryCount 2 -UseBasicParsing -ErrorAction Stop | Out-Null
        }
    } catch {
        Remove-Item -LiteralPath $Destination -Force -ErrorAction SilentlyContinue
        throw "download failed: $Url"
    }
    $got = (Get-FileHash -LiteralPath $Destination -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($got -ne $Sha256) {
        Remove-Item -LiteralPath $Destination -Force -ErrorAction SilentlyContinue
        throw "sha256 mismatch for $Url (expected $Sha256, got $got)"
    }
}
