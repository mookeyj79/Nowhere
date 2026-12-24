#!/usr/bin/env bash
# =============================================================================
#  theme-cleanup.sh
#
#  Removes what Nowhere's old theme script (gone, ADR 0019) left on a machine
#  where a theme was applied and never taken off with `theme default`. Run by
#  bootstrap.sh and by update-system; safe to re-run, and silent when there is
#  nothing to remove. Counterpart of ThemeCleanup.ps1.
#
#  Only what the script itself wrote, found by its markers:
#    btop     themes/nowhere.theme, and color_theme in btop.conf put back to
#             the line the script recorded in theme/state (only while it still
#             says "nowhere")
#    carapace styles.json, when theme/state says the script created it
#    k9s      skins/nowhere.yaml, when its first line is '# nowhere-theme: '
#    nvim     plugin/nowhere-theme.lua, when it holds '-- nowhere-theme:'
#    nano     the '# >>> nowhere theme >>>' block in ~/.nanorc
#    ~/.config/nowhere/theme/, and theme.zsh or theme.ps1 there when its first
#             line is '# nowhere-theme: <name>' (one the owner wrote is kept)
# =============================================================================
set -euo pipefail

cfg=$HOME/.config/nowhere
theme_dir=$cfg/theme
xdg=${XDG_CONFIG_HOME:-$HOME/.config}
marker='# nowhere-theme: '

said() { echo "==> removed the old theme's $*"; }
first_line_marked() {
    local first=""
    [ -f "$1" ] || return 1
    IFS= read -r first < "$1" || true
    case "$first" in "$marker"*) return 0 ;; *) return 1 ;; esac
}
state_get() {
    [ -f "$theme_dir/state" ] || return 0
    sed -n "s/^$1=//p" "$theme_dir/state" | head -n 1
}
rmdir_empty() { rmdir "$@" 2> /dev/null || true; }

# --- btop -----------------------------------------------------------------------
btop=$xdg/btop
if [ -f "$btop/themes/nowhere.theme" ]; then
    rm -f "$btop/themes/nowhere.theme"; rmdir_empty "$btop/themes"
    said "btop colors ($btop/themes/nowhere.theme)"
fi
was=$(state_get btop)
if [ -n "$was" ] && [ -f "$btop/btop.conf" ] && grep -qx 'color_theme = "nowhere"' "$btop/btop.conf"; then
    case "$was" in
        created | none) sed -i '/^color_theme = "nowhere"$/d' "$btop/btop.conf" ;;
        *) awk -v line="$was" '$0 == "color_theme = \"nowhere\"" { print line; next } { print }' "$btop/btop.conf" > "$btop/btop.conf.nowhere" &&
               cat "$btop/btop.conf.nowhere" > "$btop/btop.conf" && rm -f "$btop/btop.conf.nowhere" ;;
    esac
    [ -s "$btop/btop.conf" ] || rm -f "$btop/btop.conf"
    said "color_theme in $btop/btop.conf"
fi

# --- carapace ---------------------------------------------------------------------
styles=$xdg/carapace/styles.json
if [ "$(state_get carapace)" = created ] && [ -f "$styles" ]; then
    rm -f "$styles"; rmdir_empty "$(dirname "$styles")"
    said "carapace styles ($styles)"
fi

# --- k9s --------------------------------------------------------------------------
skin=${K9S_CONFIG_DIR:-$xdg/k9s}/skins/nowhere.yaml
if first_line_marked "$skin"; then
    rm -f "$skin"; rmdir_empty "$(dirname "$skin")" "$(dirname "$(dirname "$skin")")"
    said "k9s skin ($skin)"
fi

# --- nvim -------------------------------------------------------------------------
nvim_file=$xdg/nvim/plugin/nowhere-theme.lua
if [ -f "$nvim_file" ] && grep -qF -- '-- nowhere-theme:' "$nvim_file"; then
    rm -f "$nvim_file"
    said "nvim colors ($nvim_file)"
fi

# --- nano -------------------------------------------------------------------------
nanorc=$HOME/.nanorc
if [ -f "$nanorc" ] && grep -qx '# >>> nowhere theme >>>' "$nanorc"; then
    awk '$0 == "# >>> nowhere theme >>>" { skip = 1; next } $0 == "# <<< nowhere theme <<<" { skip = 0; next } !skip' "$nanorc" > "$nanorc.nowhere"
    cat "$nanorc.nowhere" > "$nanorc"; rm -f "$nanorc.nowhere"
    [ -s "$nanorc" ] || rm -f "$nanorc"
    said "block in $nanorc"
fi

# --- The theme directory and file -------------------------------------------------
if [ -d "$theme_dir" ]; then
    rm -rf "$theme_dir"
    said "files ($theme_dir)"
fi
for f in "$cfg/theme.zsh" "$cfg/theme.ps1"; do
    if first_line_marked "$f"; then
        rm -f "$f"
        said "file ($f)"
    fi
done
