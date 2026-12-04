# =============================================================================
#  05-tools.zsh
#  Settings for the tools Nowhere installs, through each tool's own variables.
#  The config files live in the clone (shared/config/), so a pull updates
#  them. The theme file loads last and adds to or replaces these: its BAT_THEME
#  beats the ansi theme in bat.conf, and its ripgreprc repeats
#  shared/config/ripgreprc before the colors. Bootstrap wires the tools that
#  have no variable (git, nano, nvim, screen, btop).
#  Mirrors powershell/core/conf.d/05-tools.ps1.
# =============================================================================

typeset -g NowhereConfigDir=$NowhereRepoDir/shared/config

# apt names bat batcat and fd fdfind (30-aliases adds the upstream names)
typeset -g NowhereBat= NowhereFd=
if nowhere_tool bat; then NowhereBat=bat; elif nowhere_tool batcat; then NowhereBat=batcat; fi
if nowhere_tool fd; then NowhereFd=fd; elif nowhere_tool fdfind; then NowhereFd=fdfind; fi

# --- bat and ripgrep: their config files ---------------------------------------
export BAT_CONFIG_PATH=$NowhereConfigDir/bat.conf
export RIPGREP_CONFIG_PATH=$NowhereConfigDir/ripgreprc

# --- less and man: syntax colors through bat ------------------------------------
#  less runs each file it opens through bat; a file bat won't print (binary)
#  gives no output, and less then shows it as it is. man pages go through bat
#  too, once col has removed the overstrikes.
if [[ -n $NowhereBat ]]; then
    export LESSOPEN="|$NowhereBat --color=always --style=plain --paging=never --wrap=never %s"
    if nowhere_tool col; then
        export MANPAGER="sh -c 'col -bx | $NowhereBat --language=man --style=plain'"
        export MANROFFOPT=-c
    fi
fi

# --- fzf: fd for the file lists, previews, and a list that reads top-down -----------
if [[ -n $NowhereFd ]]; then
    export FZF_DEFAULT_COMMAND="$NowhereFd --type f --hidden --exclude .git"
    export FZF_CTRL_T_COMMAND=$FZF_DEFAULT_COMMAND
    export FZF_ALT_C_COMMAND="$NowhereFd --type d --hidden --exclude .git"
fi
export FZF_CTRL_R_OPTS='--layout reverse --border'
export FZF_CTRL_T_OPTS='--layout reverse --border'
export FZF_ALT_C_OPTS='--layout reverse --border'
[[ -n $NowhereBat ]] && FZF_CTRL_T_OPTS+=" --preview '$NowhereBat --color=always --style=numbers --line-range=:300 {}'"
nowhere_tool eza && FZF_ALT_C_OPTS+=" --preview 'eza --tree --level=2 --color=always --icons {}'"
true
