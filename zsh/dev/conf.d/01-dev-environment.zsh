# =============================================================================
#  01-dev-environment.zsh  (dev layer: devbox only)
#  Dev-machine defaults; local.zsh values still win.
# =============================================================================

[[ -z $NowhereEditor ]] && export EDITOR='code --wait'
export VISUAL=$EDITOR

# OpenTofu keeps one copy of each provider for every project
if nowhere_tool tofu; then
    export TF_PLUGIN_CACHE_DIR=$NOWHERE_CACHE_DIR/tofu-plugins
    [[ -d $TF_PLUGIN_CACHE_DIR ]] || mkdir -p -- $TF_PLUGIN_CACHE_DIR 2> /dev/null
fi
true
