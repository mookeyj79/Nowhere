#!/usr/bin/env bash
# Takes Nowhere off this machine. It says what it will do and asks first; --yes
# goes ahead without asking.
#
# Your shell, your files and apt go back to how they were. The programs setup
# installed stay, since you may use them by now: it lists them at the end.
set -euo pipefail
yes=false
for option in "$@"; do
    case "$option" in
        --yes) yes=true ;;
        --debug) export NOWHERE_DEBUG=1 ;;
        *) echo "usage: uninstall.sh [--yes] [--debug]" >&2; exit 2 ;;
    esac
done
# shellcheck source=setup/linux/helpers/common.sh
. "$(dirname "$0")/helpers/common.sh"
# shellcheck source=setup/linux/helpers/ask.sh
. "$HELPERS/ask.sh"
APT_DIR=${NOWHERE_APT_DIR:-/etc/apt}
MOTD_HOOK=${NOWHERE_MOTD_DIR:-/etc/update-motd.d}/50-server-motd
NOWHERE_CONFIG=$HOME/.config/nowhere
XDG=${XDG_CONFIG_HOME:-$HOME/.config}

cat << SUMMARY

This takes Nowhere off this machine:
  ~/.zshrc                     your own from before Nowhere is put back, if there was one
  login shell                  the one you had before
  ~/.nanorc, nvim, screen, tmux
                               Nowhere's lines are taken out; yours stay
  ~/.config/nowhere/local.zsh  kept, renamed to local.zsh.old
  zsh plugins                  removed
  apt                          the repositories Nowhere added are removed
  login banner                 removed (its config in /etc/server-motd stays)

The programs it installed stay, and so does this folder ($REPO_ROOT).

SUMMARY
if ! $yes; then
    confirm "Go ahead?" || { say "Nothing was changed"; exit 3; }
fi
log_open install uninstall
sudo_open || exit 1

is_nowhere_startup_file() { grep -qE "^source '.*/zsh/profile\.zsh'" "$1" 2> /dev/null; }

# --- ~/.zshrc: the newest backup that isn't an older startup file of Nowhere's ----
if is_nowhere_startup_file ~/.zshrc; then
    before=""
    for backup in ~/.zshrc.bak-*; do
        [ ! -f "$backup" ] || is_nowhere_startup_file "$backup" || before=$backup
    done
    # Lines someone added below Nowhere's own would be lost: keep a copy
    if grep -vE "^(# (Nowhere stub|Written by Nowhere)|export NOWHERE_(ROLE|INFRASTRUCTURE)=|source '.*/zsh/profile\.zsh'|\$)" ~/.zshrc > /dev/null; then
        cp ~/.zshrc ~/.zshrc.nowhere-old
        say "Your ~/.zshrc had lines of its own: kept as ~/.zshrc.nowhere-old"
    fi
    if [ -n "$before" ]; then
        mv "$before" ~/.zshrc
        say "Put back your ~/.zshrc from $before"
    else
        rm ~/.zshrc
        say "Removed ~/.zshrc (you had none before Nowhere)"
    fi
fi

# --- Login shell -------------------------------------------------------------------
if [ -s "$NOWHERE_CONFIG/previous-login-shell" ]; then
    shell=$(cat "$NOWHERE_CONFIG/previous-login-shell")
    if run "Making $shell the login shell again" $SUDO chsh -s "$shell" "$(id -un)"; then rm "$NOWHERE_CONFIG/previous-login-shell"; else FAILED=1; fi
else
    say "Your login shell is left as it is"
fi

# --- Settings files -------------------------------------------------------------------
# without <file> <awk program>: the file without some lines; gone when nothing is left
without() {
    local file=$1 rest
    [ -f "$file" ] || return 0
    rest=$(awk "$2" "$file")
    [ "$rest" != "$(cat "$file")" ] || return 0
    if [ -n "${rest//[[:space:]]/}" ]; then printf '%s\n' "$rest" > "$file"; else rm "$file"; fi
    say "Took Nowhere's lines out of $file"
}
without ~/.nanorc '/^# >>> nowhere config >>>$/ { skip = 1 } !skip; /^# <<< nowhere config <<<$/ { skip = 0 }'
ours='!/^(--|#|") (Nowhere stub|Written by Nowhere)/ && !/\/config\/(nvim\.lua|screenrc|tmux\.conf)/'
without "$XDG/nvim/init.lua" "$ours"
without "$XDG/nvim/init.vim" "$ours"
without ~/.screenrc "$ours"
without ~/.tmux.conf "$ours"
# from versions that had git settings
for path in "$REPO_ROOT/shared/config/gitconfig" "$REPO_ROOT/config/gitconfig"; do
    git config --global --fixed-value --unset-all include.path "$path" 2> /dev/null || true
done

if [ -e "$NOWHERE_CONFIG/local.zsh" ]; then
    mv "$NOWHERE_CONFIG/local.zsh" "$NOWHERE_CONFIG/local.zsh.old"
    say "Your own settings are in $NOWHERE_CONFIG/local.zsh.old"
fi

# --- Plugins, apt repositories, banner ------------------------------------------------------
rm -rf "$HOME/.local/share/nowhere/plugins" "${XDG_CACHE_HOME:-$HOME/.cache}/nowhere"
say "Removed the zsh plugins"
if compgen -G "$APT_DIR/sources.list.d/nowhere-*.sources" > /dev/null; then
    $SUDO rm -f "$APT_DIR"/sources.list.d/nowhere-*.sources "$APT_DIR"/keyrings/nowhere-*.gpg "$APT_DIR"/keyrings/nowhere-*.asc
    say "Removed the apt repositories Nowhere added; packages from them no longer update"
fi
if [ -e "$MOTD_HOOK" ]; then
    $SUDO rm -f "$MOTD_HOOK"
    say "Removed the login banner"
fi

# --- What stays -------------------------------------------------------------------------------
say "Nowhere is off. Open a new terminal. Still installed, in case you use them:"
echo "  In ~/.local/bin:   $(for tool in "$BIN_DIR"/*; do basename "$tool"; done | paste -sd' ' -)"
echo "  apt packages:      sudo apt-get remove <name>"
echo "  Python tools:      ${NOWHERE_UVTOOL_DIR:-/opt/nowhere/uv-tools}"
echo "  VS Code's extensions and font, btop's refresh rate, and the terminal font"
echo "  Nowhere itself:    $REPO_ROOT"
log_show
exit "$FAILED"
