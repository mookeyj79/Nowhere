#!/usr/bin/env bash
# =============================================================================
#  configs.sh <role> <repo-root>
#
#  Wires Nowhere's tool settings (shared/config/) into the tools that have no
#  variable the profile could set. Run by bootstrap.sh; safe to re-run. Each
#  tool keeps its own file: Nowhere adds a line or a marked block that points
#  at the clone, and never replaces a file someone else wrote.
#
#    git     an [include] of shared/config/gitconfig at the top of
#            ~/.gitconfig, so anything set further down in it wins
#    nano    a '# >>> nowhere config >>>' block at the top of ~/.nanorc with
#            shared/config/nanorc and the syntax files that exist; replaced
#            each run (nano reads options only from the nanorc itself, never
#            from an included file). The theme script's own block is separate.
#    nvim    ~/.config/nvim/init.lua, a stub that runs shared/config/nvim.lua,
#            only when there is no init.lua or init.vim
#    screen  ~/.screenrc, a stub that sources shared/config/screenrc, only when
#            there is none
#    btop    update_ms = 500 in ~/.config/btop/btop.conf, when the file is
#            missing or still has btop's default (2000)
#    code    on a devbox, the extensions in shared/config/vscode-extensions.txt
#            that are not installed yet (a failure warns and goes on), and the
#            settings in shared/config/vscode-settings.json that settings.json
#            does not have yet (a settings file with comments is left alone,
#            with a note naming the missing keys)
#
#  A stub or block that is already right is left as it is, so a re-run prints
#  nothing. An existing init.lua or .screenrc that is not Nowhere's stub is
#  left alone, with a note on how to use Nowhere's settings from it.
# =============================================================================
set -euo pipefail

ROLE=${1:?usage: configs.sh <role> <repo-root>}
REPO_ROOT=${2:?usage: configs.sh <role> <repo-root>}
CFG=$REPO_ROOT/shared/config
XDG=${XDG_CONFIG_HOME:-$HOME/.config}

step() { echo "==> $*"; }
note() { echo "configs: $*" >&2; }

# --- git ---------------------------------------------------------------------------
gitconfig=$HOME/.gitconfig
if ! { [ -f "$gitconfig" ] && grep -qF -- "path = $CFG/gitconfig" "$gitconfig"; }; then
    {
        printf '[include]\n\tpath = %s/gitconfig\n' "$CFG"
        [ -f "$gitconfig" ] && cat "$gitconfig"
    } > "$gitconfig.nowhere"
    mv "$gitconfig.nowhere" "$gitconfig"
    step "included Nowhere's git settings in $gitconfig"
fi

# --- nano ----------------------------------------------------------------------------
nanorc=$HOME/.nanorc
nano_begin='# >>> nowhere config >>>'
nano_end='# <<< nowhere config <<<'
block=$(
    echo "$nano_begin"
    echo "# Written by Nowhere's bootstrap from shared/config/nanorc; replaced on every run."
    cat "$CFG/nanorc"
    for d in /usr/share/nano /usr/share/nano/extra /usr/local/share/nano; do
        compgen -G "$d/*.nanorc" > /dev/null && echo "include \"$d/*.nanorc\""
    done
    echo "$nano_end"
)
rest=""
[ -f "$nanorc" ] && rest=$(awk -v b="$nano_begin" -v e="$nano_end" '$0 == b { skip = 1; next } $0 == e { skip = 0; next } !skip' "$nanorc")
want=$block${rest:+$'\n'$rest}
if [ ! -f "$nanorc" ] || [ "$(cat "$nanorc")" != "$want" ]; then
    printf '%s\n' "$want" > "$nanorc"
    step "wrote Nowhere's settings into $nanorc"
fi

# --- stubs: nvim, screen -------------------------------------------------------------
# stub <file> <content> <hint>: write the stub when there is no file; leave any
# other file alone and say how to use Nowhere's settings from it.
stub() {
    if [ ! -e "$1" ]; then
        mkdir -p "$(dirname "$1")"
        printf '%s\n' "$2" > "$1"
        step "wrote $1"
    elif ! grep -qF -- "$3" "$1"; then
        note "$1 is yours, so it was left alone; add this line to use Nowhere's settings: $3"
    fi
}
if command -v nvim > /dev/null 2>&1; then
    line="dofile('$CFG/nvim.lua')"
    if [ -e "$XDG/nvim/init.vim" ]; then
        grep -qF -- "$CFG/nvim.lua" "$XDG/nvim/init.vim" ||
            note "$XDG/nvim/init.vim is yours, so it was left alone; add this line to use Nowhere's settings: lua $line"
    else
        stub "$XDG/nvim/init.lua" "-- Nowhere stub (written by bootstrap.sh). Your own settings go below.
$line" "$line"
    fi
fi
if command -v screen > /dev/null 2>&1; then
    line="source \"$CFG/screenrc\""
    stub "$HOME/.screenrc" "# Nowhere stub (written by bootstrap.sh). Your own settings go below.
$line" "$line"
fi

# --- btop ------------------------------------------------------------------------------
if command -v btop > /dev/null 2>&1; then
    conf=$XDG/btop/btop.conf
    if [ ! -f "$conf" ]; then
        mkdir -p "$(dirname "$conf")"
        echo 'update_ms = 500' > "$conf"
        step "set btop's update interval to 500 ms ($conf)"
    elif grep -qE '^update_ms[[:space:]]*=[[:space:]]*2000[[:space:]]*$' "$conf"; then
        sed -i -E 's/^update_ms[[:space:]]*=.*/update_ms = 500/' "$conf"
        step "set btop's update interval to 500 ms ($conf)"
    fi
fi

# --- VS Code extensions (devbox) ----------------------------------------------------------
if [ "$ROLE" = devbox ] && command -v code > /dev/null 2>&1; then
    have=$(code --list-extensions 2> /dev/null | tr '[:upper:]' '[:lower:]') || have=""
    while read -r ext only _; do
        case "$ext" in '#'* | '') continue ;; esac
        [ -z "$only" ] || [ "$only" = linux ] || continue
        grep -qxF -- "${ext,,}" <<< "$have" && continue
        step "installing the VS Code extension $ext"
        code --install-extension "$ext" > /dev/null 2>&1 || note "could not install the VS Code extension $ext"
    done < "$CFG/vscode-extensions.txt"

    # Settings: each key added only while settings.json does not have it.
    settings=$XDG/Code/User/settings.json
    want=$(jq -c 'with_entries(select(.key | startswith("$") | not))' "$CFG/vscode-settings.json")
    if [ ! -s "$settings" ]; then
        mkdir -p "$(dirname "$settings")"
        jq . <<< "$want" > "$settings"
        step "wrote Nowhere's VS Code settings ($settings)"
    elif current=$(jq -c . "$settings" 2> /dev/null); then
        missing=$(jq -c --argjson c "$current" 'with_entries(select(.key as $k | $c | has($k) | not))' <<< "$want")
        if [ "$missing" != '{}' ]; then
            jq --argjson m "$missing" '. + $m' <<< "$current" > "$settings.nowhere" && mv "$settings.nowhere" "$settings"
            step "added $(jq -r 'keys_unsorted | join(", ")' <<< "$missing") to VS Code's settings"
        fi
    else
        missing=""
        while read -r key; do grep -qF "\"$key\"" "$settings" || missing+="${missing:+, }$key"; done < <(jq -r 'keys_unsorted[]' <<< "$want")
        [ -z "$missing" ] ||
            note "$settings has comments or is not plain JSON, so it was left alone; add from $CFG/vscode-settings.json by hand: $missing"
    fi
fi
exit 0
