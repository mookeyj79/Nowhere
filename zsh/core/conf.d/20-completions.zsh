# =============================================================================
#  20-completions.zsh
#  Tab completion, mirroring powershell/core/conf.d/20-completions.ps1:
#
#  1. compinit, once per session, with the dump cached: a dump under 24h old is
#     trusted (compinit -C, skips the security scan), an older one is rebuilt
#  2. Carapace    -- covers ~1000 CLIs; its init script is cached (nowhere_cached_init).
#                    Only for commands zsh has no completer of its own for: zsh's
#                    (git, ssh, apt, systemctl, tar, ...) are richer, so they win.
#                    PowerShell has almost none, so there Carapace covers all.
#  3. Native      -- kubectl, helm, gh, docker generate their own zsh completers;
#                    cached by binary mtime, loaded after Carapace so they win
#  4. aws         -- bashcompinit + aws_completer, a live callback with no
#                    startup cost
#
#  A missing tool is skipped silently. A warm cache costs one stat per tool.
#  Generated scripts: $NOWHERE_CACHE_DIR/<name>.zsh; the compinit dump:
#  $NOWHERE_CACHE_DIR/completions.
# =============================================================================

typeset -g NowhereCompletionDir=$NOWHERE_CACHE_DIR/completions
# zsh/files' builtins spare compinit its forks. While loaded they stand in for
# the real chgrp, chmod, chown, ln, mkdir, mv, rm, rmdir and sync, with fewer
# options (chmod +x fails), so the module is unloaded at the end of this file.
# If local.zsh loaded it, even only some builtins (zmodload -F), it is left as it was.
local _files_loaded=0
if zmodload -e zsh/files; then
    _files_loaded=1
else
    zmodload zsh/files 2> /dev/null
fi
mkdir -p $NowhereCompletionDir 2> /dev/null

# --- compinit with a dump cache ---------------------------------------------------
autoload -Uz compinit
typeset -g NowhereCompinitMode=fresh
local _dump=$NowhereCompletionDir/zcompdump
local -a _recent=($_dump(N.mh-24))
if (( $#_recent )); then
    NowhereCompinitMode=cached
    compinit -C -d $_dump
else
    compinit -d $_dump
fi
unset _dump _recent

# Tab opens a selectable menu (Tab/Shift+Tab cycle it; bindings in 10-line-editor.zsh).
zstyle ':completion:*' menu select
# Case-insensitive, and a partial word matches at - _ . boundaries (f-b -> foo-bar)
zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}' 'r:|[._-]=* r:|=*' 'l:|=* r:|=*'
# Grouped and headed by kind, colored like ls, with . and .. offered
zstyle ':completion:*' group-name ''
zstyle ':completion:*:descriptions' format '%F{yellow}-- %d --%f'
zstyle ':completion:*' list-colors ''
zstyle ':completion:*' special-dirs true
# Slow completers (apt, dpkg) cache their lists
zstyle ':completion:*' use-cache yes
zstyle ':completion:*' cache-path $NOWHERE_CACHE_DIR/zcompcache
setopt COMPLETE_IN_WORD ALWAYS_TO_END

# --- Carapace, then the native completers (which override it) -------------------------
#  Each generated script is cached by nowhere_cached_init (00-environment.zsh).
#  Carapace registers itself for every command it knows, so the completers
#  compinit found are put back after it loads: Carapace keeps only the commands
#  zsh had nothing for.
local -A _own_comps=("${(@kv)_comps}")
nowhere_cached_init carapace-init      carapace _carapace zsh
_comps+=("${(@kv)_own_comps}")
unset _own_comps
nowhere_cached_init kubectl-completion kubectl  completion zsh
nowhere_cached_init helm-completion    helm     completion zsh
nowhere_cached_init gh-completion      gh       completion -s zsh
nowhere_cached_init docker-completion  docker   completion zsh

# --- aws: live callback through bashcompinit ---------------------------------------------
if nowhere_tool aws_completer; then
    autoload -Uz bashcompinit && bashcompinit
    complete -C aws_completer aws
fi

(( _files_loaded )) || zmodload -u zsh/files 2> /dev/null
unset _files_loaded
