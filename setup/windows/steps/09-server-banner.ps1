# Server only: a config for the login banner, readable only by you, when there is
# none. The PowerShell profile prints the banner (conf.d/60-motd.ps1).
. (Join-Path $PSScriptRoot '../helpers/common.ps1')

$folder = if ($env:ProgramData) { Join-Path $env:ProgramData 'server-motd' } else { Join-Path $HomeDir '.config/server-motd' }
$file = Join-Path $folder 'config.toml'
if (Copy-OwnerOnly (Join-Path $Config 'server-motd.toml.example') $file) { Say "Wrote $file, readable only by you" }
exit 0
