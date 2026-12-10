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

#  update is the script in core/bin (shared name with PowerShell's `update`).
#  Run through bash, so a clone that lost the execute bit still works.
update() {
    local script=$NowhereProfileDir/core/bin/update
    if [[ -r $script ]]; then
        bash $script "$@"
    else
        print -u2 "update: $script not found"
        return 1
    fi
}

#  theme is the theme script in the clone (shared name with PowerShell's
#  `theme`). It runs only when called: bootstrap and update never do.
theme() {
    local script=$NowhereRepoDir/theme/theme.sh
    if [[ -r $script ]]; then
        bash $script "$@"
    else
        print -u2 "theme: $script not found"
        return 1
    fi
}
