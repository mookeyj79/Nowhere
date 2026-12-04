# =============================================================================
#  35-helpers.ps1
#  Functions with logic (anything that is not a one-liner alias).
# =============================================================================

# --- git clone then cd into the clone ---------------------------------------
function gcl   {
    git clone @args
    if ($LASTEXITCODE -eq 0) {
        Set-Location (($args[-1] -split '/')[-1] -replace '\.git$', '')
    }
}

# --- Files ------------------------------------------------------------------
function touch {
    param($f)
    if (Test-Path $f) { (Get-Item $f).LastWriteTime = Get-Date }
    else { New-Item -ItemType File -Path $f | Out-Null }
}
function mkcd { param($d) New-Item -ItemType Directory -Path $d -Force | Set-Location }

# --- wget -------------------------------------------------------------------
#  wget <url>            → download to current dir, filename derived from URL
#  wget <url> -O file    → download to a specific filename
#  wget <url> -P dir     → download into a specific directory
Remove-Alias wget -Force -ErrorAction SilentlyContinue
function wget {
    param(
        [Parameter(Mandatory, Position = 0)] [string]$Uri,
        [Alias('O')] [string]$OutFile,
        [Alias('P')] [string]$Directory
    )

    # Derive filename from URL if not specified
    if (-not $OutFile) {
        $OutFile = [System.IO.Path]::GetFileName(([uri]$Uri).LocalPath)
        if ([string]::IsNullOrEmpty($OutFile)) { $OutFile = 'index.html' }
    }

    # Prepend directory if given, creating it if needed
    if ($Directory) {
        $null = New-Item -ItemType Directory -Path $Directory -Force -ErrorAction SilentlyContinue
        $OutFile = Join-Path $Directory $OutFile
    }

    Write-Host "-> $OutFile" -ForegroundColor Cyan
    try {
        Invoke-WebRequest -Uri $Uri -OutFile $OutFile -UseBasicParsing
        $size = (Get-Item $OutFile).Length
        Write-Host "Saved $OutFile ($size bytes)" -ForegroundColor Green
    } catch {
        Write-Error "Download failed: $_"
    }
}

# --- extract: unpack any common archive into the current directory -----------
#  Windows' tar (bsdtar) reads the tar family, 7z and rar; zip goes through
#  Expand-Archive. Elsewhere the same tools as zsh's extract.
function extract {
    if (-not $args.Count) { Write-Error 'Usage: extract <archive>...'; return }
    foreach ($f in $args) {
        if (-not (Test-Path -LiteralPath $f -PathType Leaf)) { Write-Error "extract: ${f}: no such file"; continue }
        $n = "$f".ToLowerInvariant()
        switch -Regex ($n) {
            '\.(zip|jar|whl)$' { Expand-Archive -LiteralPath $f -DestinationPath (Get-Location) -Force; break }
            '\.(tar|tar\.gz|tgz|tar\.bz2|tbz2?|tar\.xz|txz|tar\.zst|tzst)$' { tar -xf $f; break }
            '\.(7z|rar)$' {
                if ($IsWindows) { tar -xf $f }
                elseif ($n.EndsWith('.7z')) { 7z x $f }
                else { unrar x $f }
                break
            }
            '\.gz$'  { gunzip -k $f; break }
            '\.bz2$' { bunzip2 -k $f; break }
            '\.xz$'  { unxz -k $f; break }
            '\.zst$' { unzstd -q $f; break }
            default   { Write-Error "extract: ${f}: unknown archive type" }
        }
    }
}

# --- Clipboard: copypath, copyfile ------------------------------------------
#  copypath [path]  the absolute path of a file or directory (default: here)
#  copyfile <file>  a file's contents
function copypath {
    param([string]$Path = '.')
    $item = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
    if (-not $item) { Write-Error "copypath: ${Path}: no such file or directory"; return }
    Set-Clipboard -Value $item.FullName
    "copied $($item.FullName)"
}
function copyfile {
    param([string]$Path)
    if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { Write-Error 'Usage: copyfile <file>'; return }
    Set-Clipboard -Value (Get-Content -LiteralPath $Path -Raw)
    "copied the contents of $Path"
}

# --- COM Devices ------------------------------------------------------------

if ($IsWindows) {
    function List-COM { Get-PnpDevice -Class Ports -PresentOnly | Select-Object FriendlyName, Status }
}
