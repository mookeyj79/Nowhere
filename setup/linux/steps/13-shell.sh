#!/usr/bin/env bash
# Turns Nowhere on:
#   ~/.zshrc                       the startup file: your role, and a line that loads
#                                  zsh/profile.zsh from this clone. A different
#                                  ~/.zshrc is backed up beside it first
#   ~/.config/nowhere/local.zsh    your own settings for this machine, readable only
#                                  by you. Written once, never changed again
#   login shell                    zsh. A terminal that is open keeps its shell
set -euo pipefail
# shellcheck source=setup/linux/helpers/common.sh
. "$(dirname "$0")/../helpers/common.sh"

# --- Startup file -------------------------------------------------------------------
zshrc=$HOME/.zshrc
wanted="# Written by Nowhere's setup. Your own settings go in ~/.config/nowhere/local.zsh.
export NOWHERE_ROLE='$ROLE'"
[ "$ROLE" != devbox ] || wanted+="
export NOWHERE_INFRASTRUCTURE='${NOWHERE_INFRASTRUCTURE:-1}'"
wanted+="
source '$REPO_ROOT/zsh/profile.zsh'"
if [ ! -e "$zshrc" ] || [ "$(cat "$zshrc")" != "$wanted" ]; then
    if [ -e "$zshrc" ]; then
        backup=$zshrc.bak-$(date +%Y%m%d%H%M%S)
        mv "$zshrc" "$backup"
        say "Kept your old ~/.zshrc as $backup"
    fi
    printf '%s\n' "$wanted" > "$zshrc"
    say "Wrote $zshrc"
fi

# --- Your own settings ----------------------------------------------------------------
local_settings=$HOME/.config/nowhere/local.zsh
if [ ! -e "$local_settings" ]; then
    mkdir -p "$(dirname "$local_settings")"
    install -m 600 "$REPO_ROOT/zsh/local.zsh.example" "$local_settings"
    say "Wrote $local_settings, readable only by you"
fi

# --- Login shell -------------------------------------------------------------------------
zsh=$(command -v zsh || true)
user=$(id -un)
login_shell=$(getent passwd "$user" | cut -d: -f7 || true)
if [ -n "$zsh" ] && [ "$login_shell" != "$zsh" ]; then
    # for uninstall.sh
    [ -z "$login_shell" ] || echo "$login_shell" > ~/.config/nowhere/previous-login-shell
    run_optional "Making zsh the login shell" $SUDO chsh -s "$zsh" "$user" || warn "To make it your login shell: chsh -s $zsh"
fi
