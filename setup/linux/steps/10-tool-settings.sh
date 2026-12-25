#!/usr/bin/env bash
# Nowhere's settings (config/) for the tools the shell can't pass them to. Each
# tool keeps its own file, and one you wrote is never replaced:
#
#   nano    a marked block at the top of ~/.nanorc, rewritten on every run (nano
#           can't read options from another file)
#   nvim    ~/.config/nvim/init.lua, a line that runs config/nvim.lua, only when
#           you have no init.lua or init.vim
#   screen  ~/.screenrc, a line that reads config/screenrc, only when you have none
#   tmux    ~/.tmux.conf, a line that reads config/tmux.conf, only when you have no
#           file of your own there or in ~/.config/tmux
#   btop    a refresh every 500 ms, only while btop.conf is missing or on
#           btop's default
#
# With nothing to change it prints nothing. docs/settings.md has the lines to add to
# a file of your own.
set -euo pipefail
# shellcheck source=setup/linux/helpers/common.sh
. "$(dirname "$0")/../helpers/common.sh"
XDG=${XDG_CONFIG_HOME:-$HOME/.config}

# --- nano -----------------------------------------------------------------------
nanorc=$HOME/.nanorc
begin='# >>> nowhere config >>>'
end='# <<< nowhere config <<<'
block=$(
    echo "$begin"
    echo "# Written by Nowhere's setup from config/nanorc; replaced on every run."
    cat "$CONFIG/nanorc"
    for dir in /usr/share/nano /usr/share/nano/extra /usr/local/share/nano; do
        ! compgen -G "$dir/*.nanorc" > /dev/null || echo "include \"$dir/*.nanorc\""
    done
    echo "$end"
)
yours=""
[ ! -f "$nanorc" ] || yours=$(awk -v b="$begin" -v e="$end" '$0 == b { skip = 1; next } $0 == e { skip = 0; next } !skip' "$nanorc")
wanted=$block${yours:+$'\n'$yours}
if [ ! -f "$nanorc" ] || [ "$(cat "$nanorc")" != "$wanted" ]; then
    printf '%s\n' "$wanted" > "$nanorc"
    say "Wrote Nowhere's settings into $nanorc"
fi

# --- nvim, screen and tmux --------------------------------------------------------
# point_at <your file> <comment sign> <line>: write a file with the line when
# there is none; leave any other file alone.
point_at() {
    local file=$1 comment=$2 line=$3
    if [ ! -e "$file" ]; then
        mkdir -p "$(dirname "$file")"
        printf '%s\n' "$comment Written by Nowhere's setup. Your own settings go below." "$line" > "$file"
        say "Wrote $file"
        return
    fi
    # These settings used to be in shared/config/
    if grep -qF -- "$REPO_ROOT/shared/config/" "$file"; then
        sed -i "s|$REPO_ROOT/shared/config/|$CONFIG/|" "$file"
        say "Updated the path in $file"
    fi
    grep -qF -- "$line" "$file" ||
        warn "$file is yours, so it was left alone (docs/settings.md has the line to add)"
}
if command -v nvim > /dev/null 2>&1; then
    if [ -e "$XDG/nvim/init.vim" ]; then
        point_at "$XDG/nvim/init.vim" '"' "lua dofile('$CONFIG/nvim.lua')"
    else
        point_at "$XDG/nvim/init.lua" -- "dofile('$CONFIG/nvim.lua')"
    fi
fi
if command -v screen > /dev/null 2>&1; then
    point_at "$HOME/.screenrc" '#' "source \"$CONFIG/screenrc\""
fi

if command -v tmux > /dev/null 2>&1; then
    # tmux reads one of the two, so a new ~/.tmux.conf could hide yours
    if [ -e "$XDG/tmux/tmux.conf" ] && [ ! -e "$HOME/.tmux.conf" ]; then
        point_at "$XDG/tmux/tmux.conf" '#' "source-file \"$CONFIG/tmux.conf\""
    else
        point_at "$HOME/.tmux.conf" '#' "source-file \"$CONFIG/tmux.conf\""
    fi
fi

# --- btop -----------------------------------------------------------------------------
if command -v btop > /dev/null 2>&1; then
    btop=$XDG/btop/btop.conf
    if [ ! -f "$btop" ]; then
        mkdir -p "$(dirname "$btop")"
        echo 'update_ms = 500' > "$btop"
        say "Set btop's update interval to 500 ms ($btop)"
    elif grep -qE '^update_ms[[:space:]]*=[[:space:]]*2000[[:space:]]*$' "$btop"; then
        sed -i -E 's/^update_ms[[:space:]]*=.*/update_ms = 500/' "$btop"
        say "Set btop's update interval to 500 ms ($btop)"
    fi
fi
