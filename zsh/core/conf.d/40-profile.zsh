# =============================================================================
#  40-profile.zsh
#  Profile management: reload, edit, update, show aliases.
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

#  update-system runs the script in core/bin (PowerShell's Update-System); update is
#  its short name on both shells.
update-system() { nowhere_run_script update-system $NowhereProfileDir/core/bin/update "$@" }
update() { update-system "$@" }
