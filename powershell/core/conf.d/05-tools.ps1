# =============================================================================
#  05-tools.ps1
#  Settings for the tools Nowhere installs, through each tool's own variables.
#  The config files live in the clone (shared/config/), so a pull updates
#  them. The theme file loads last and adds to or replaces these: its BAT_THEME
#  beats the ansi theme in bat.conf, and its ripgreprc repeats
#  shared/config/ripgreprc before the colors. Bootstrap wires the tools that
#  have no variable (git, nano, nvim, btop).
#  Mirrors zsh/core/conf.d/05-tools.zsh.
# =============================================================================

$global:NowhereConfigDir = Join-Path $global:NowhereRepoDir 'shared/config'

# apt names bat batcat and fd fdfind
$global:NowhereBat = if (Test-NowhereTool bat) { 'bat' } elseif (Test-NowhereTool batcat) { 'batcat' }
$global:NowhereFd  = if (Test-NowhereTool fd) { 'fd' } elseif (Test-NowhereTool fdfind) { 'fdfind' }

# --- bat and ripgrep: their config files ---------------------------------------
$env:BAT_CONFIG_PATH     = Join-Path $global:NowhereConfigDir 'bat.conf'
$env:RIPGREP_CONFIG_PATH = Join-Path $global:NowhereConfigDir 'ripgreprc'

# --- less and man: syntax colors through bat ------------------------------------
#  less runs each file it opens through bat; a file bat won't print (binary)
#  gives no output, and less then shows it as it is. man pages go through bat
#  too, once col has removed the overstrikes.
if ($global:NowhereBat) {
    $env:LESSOPEN = "|$global:NowhereBat --color=always --style=plain --paging=never --wrap=never %s"
    if (Test-NowhereTool col) {
        $env:MANPAGER   = "sh -c 'col -bx | $global:NowhereBat --language=man --style=plain'"
        $env:MANROFFOPT = '-c'
    }
}

# --- fzf: fd for the file lists, previews, and a list that reads top-down -----------
if ($global:NowhereFd) {
    $env:FZF_DEFAULT_COMMAND = "$global:NowhereFd --type f --hidden --exclude .git"
    $env:FZF_CTRL_T_COMMAND  = $env:FZF_DEFAULT_COMMAND
    $env:FZF_ALT_C_COMMAND   = "$global:NowhereFd --type d --hidden --exclude .git"
}
$env:FZF_CTRL_R_OPTS = '--layout reverse --border'
$env:FZF_CTRL_T_OPTS = '--layout reverse --border'
$env:FZF_ALT_C_OPTS  = '--layout reverse --border'
if ($global:NowhereBat) { $env:FZF_CTRL_T_OPTS += " --preview '$global:NowhereBat --color=always --style=numbers --line-range=:300 {}'" }
if (Test-NowhereTool eza) { $env:FZF_ALT_C_OPTS += " --preview 'eza --tree --level=2 --color=always --icons {}'" }
