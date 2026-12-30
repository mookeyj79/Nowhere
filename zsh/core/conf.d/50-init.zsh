# =============================================================================
#  50-init.zsh
#  Zoxide (smart cd) and Starship (prompt). Must be last: Starship sets the
#  prompt hooks and needs to see all env vars already set.
#
#  Both init scripts are cached by nowhere_cached_init (00-environment.zsh),
#  so a warm start spawns neither.
# =============================================================================

# --- zoxide (frecency-based smart cd) ---------------------------------------------
#  --cmd cd takes over the cd verb so muscle memory works unchanged; `cdi` is
#  the interactive picker.
nowhere_cached_init zoxide-init zoxide init zsh --cmd cd
#  Claude Code runs commands in a copy of this shell that has its functions but
#  not zoxide's hook, so zoxide would warn on every cd that it was set up wrong.
#  The test goes inside the function, since the copy is made without variables.
if (( $+functions[__zoxide_doctor] )); then
    functions[__zoxide_doctor]='[[ -z $CLAUDECODE ]] || return 0
'$functions[__zoxide_doctor]
fi

# --- Starship ------------------------------------------------------------------------
#  Config: the one config/starship.toml in the clone. Warnings
#  (a folder scan that timed out on a sleeping disk) are noise at a prompt;
#  set STARSHIP_LOG in local.zsh to see them.
if nowhere_tool starship; then
    export STARSHIP_LOG=${STARSHIP_LOG:-error}
    [[ -r $NowhereRepoDir/config/starship.toml ]] && export STARSHIP_CONFIG=$NowhereRepoDir/config/starship.toml
    nowhere_cached_init starship-init starship init zsh
fi

# The one setup hint is printed by profile.zsh after the last file.
