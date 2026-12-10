# =============================================================================
#  60-motd.ps1
#  Windows Server login banner. Runs server-motd (installed by bootstrap via
#  `uv tool install`) only on the server role, only in an interactive login
#  session (never `ssh host cmd`, Ansible, -File scripts or redirected output,
#  whose output it would corrupt), and only when it is on PATH; a missing
#  command does nothing. DevBoxes never show it.
#
#  The theme script writes ~/.config/nowhere/theme/server-motd.toml (a
#  [colors] table); when that file exists it is passed with --colors, so the
#  banner follows the applied theme. config.toml is never edited for it.
#
#  server-motd's own install-profile / uninstall-profile are NOT used on
#  Nowhere machines: this file is the single hook, so the stub keeps one owner.
# =============================================================================

if ($global:NowhereRole -eq 'server' -and (Test-NowhereInteractiveSession) -and (Test-NowhereTool server-motd)) {
    $_motdColors = Join-Path $HOME '.config/nowhere/theme/server-motd.toml'
    if (Test-Path -LiteralPath $_motdColors -PathType Leaf) { server-motd --colors $_motdColors } else { server-motd }
    Remove-Variable _motdColors
}
