# =============================================================================
#  uv-tools.ps1  (dot-source it)
#
#  How the python step recognises a uv tool that is already at its version. Kept in
#  its own file so tests/uvtools-smoke.sh can check it against what the real uv
#  prints. The Linux counterpart is setup/linux/helpers/uv-tools.sh.
#
#    Test-NowhereUvToolPinned -Spec <spec> -Listed <lines>
#      does `uv tool list --show-version-specifiers` output show this exact pin?
#        name @ source   a "name v..." line containing " <source>]"
#        name==version   a "name v<version>" line
# =============================================================================

function Test-NowhereUvToolPinned {
    param(
        [Parameter(Mandatory)] [string]$Spec,
        [AllowNull()] [AllowEmptyCollection()] [string[]]$Listed = @()
    )
    if ($Spec -like '* @ *') {
        $name, $source = $Spec -split ' @ ', 2
        $hits = @($Listed | Where-Object { $_ -match ('^' + [regex]::Escape($name) + ' v') -and $_.Contains(" $source]") })
    } else {
        $name, $version = $Spec -split '==', 2
        $hits = @($Listed | Where-Object { $_ -match ('^' + [regex]::Escape($name) + ' v' + [regex]::Escape($version) + '(\s|$)') })
    }
    $hits.Count -gt 0
}
