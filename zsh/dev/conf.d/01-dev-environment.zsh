# =============================================================================
#  01-dev-environment.zsh  (dev layer: devbox only)
#  Dev-machine defaults; local.zsh values still win.
# =============================================================================

# VS Code waits for the file, when it is here: a headless DevBox has none, so
# EDITOR stays the core default (nano). In WSL, `code` is the Windows host's.
[[ -z $NowhereEditor ]] && nowhere_tool code && export EDITOR='code --wait'
export VISUAL=$EDITOR

# OpenTofu keeps one copy of each provider for every project
if nowhere_tool tofu; then
    export TF_PLUGIN_CACHE_DIR=$NOWHERE_CACHE_DIR/tofu-plugins
    [[ -d $TF_PLUGIN_CACHE_DIR ]] || mkdir -p -- $TF_PLUGIN_CACHE_DIR 2> /dev/null
fi
true
