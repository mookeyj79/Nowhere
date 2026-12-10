# =============================================================================
#  40-profile.zsh
#  Profile management: reload, edit, update, show aliases, theme.
# =============================================================================

reload() {
    print -P '%F{cyan}Reloading profile...%f'
    source $NowhereProfileDir/profile.zsh
}

editp() { ${=EDITOR} $NowhereRepoDir }

#  aliases [glob]  list aliases whose name matches the glob
aliases() {
    local k
    for k in ${(ko)aliases}; do
        [[ $k == ${~${1:-*}} ]] && print -r -- "$k -> $aliases[$k]"
    done
}

#  nowhere_run_script <name> <script> [args]: runs a script of the clone through
#  bash, so a clone that lost the execute bit still works.
nowhere_run_script() {
    local name=$1 script=$2
    shift 2
    if [[ ! -e $script ]]; then
        print -u2 "$name: $script not found"
        return 1
    fi
    bash $script "$@"
}

#  update is the script in core/bin (shared name with PowerShell's `update`).
update() { nowhere_run_script update $NowhereProfileDir/core/bin/update "$@" }

#  theme is the theme script in the clone (shared name with PowerShell's
#  `theme`). It runs only when called: bootstrap and update never do.
theme() { nowhere_run_script theme $NowhereRepoDir/theme/theme.sh "$@" }
