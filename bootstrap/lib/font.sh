#!/usr/bin/env bash
# =============================================================================
#  font.sh <role> <repo-root>
#
#  Installs the pinned Nerd Font (the 'font' entry of shared/tools.json) for
#  the current user and makes it the font of the terminals that are still on
#  their default font. Run by bootstrap.sh; safe to re-run. Only on a devbox or
#  user machine with a desktop (the same check as the install plan; NOWHERE_GUI
#  overrides it): a server is reached over SSH, where the font that counts is
#  the one on the machine you connect from.
#
#    font     the release zip, checked against its sha256, unpacked (only the
#             'files' glob) into ~/.local/share/fonts/nowhere-<name>/, with a
#             .version marker; fc-cache refreshes the font list
#    GNOME Terminal  the default profile, when it uses the system font
#    Xfce Terminal   when no font is set
#    VS Code  terminal.integrated.fontFamily in the user settings, when the
#             key is not there (a settings file jq cannot read, such as one
#             with comments, is left alone with a note)
#
#  A terminal whose font was chosen by hand keeps it. Konsole and other
#  terminals are left as they are; set the font there by hand.
# =============================================================================
set -euo pipefail

ROLE=${1:?usage: font.sh <role> <repo-root>}
REPO_ROOT=${2:?usage: font.sh <role> <repo-root>}

step() { echo "==> $*"; }
note() { echo "font: $*" >&2; }

[ "$ROLE" != server ] || exit 0
case "${NOWHERE_GUI:-}" in
    1) ;;
    0) exit 0 ;;
    *) [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] ||
        [ "$(systemctl get-default 2> /dev/null || true)" = graphical.target ] || exit 0 ;;
esac

font=$(jq -c '.font' "$REPO_ROOT/shared/tools.json")
name=$(jq -r '.name' <<< "$font")
version=$(jq -r '.version' <<< "$font")
url=$(jq -r '.url | gsub("\\{version\\}"; "'"$version"'")' <<< "$font")
sum=$(jq -r '.sha256' <<< "$font")
files=$(jq -r '.files' <<< "$font")
size=$(jq -r '.size' <<< "$font")

# --- The font ---------------------------------------------------------------------
dir=${XDG_DATA_HOME:-$HOME/.local/share}/fonts/nowhere-${name// /-}
if [ "$(cat "$dir/.version" 2> /dev/null || true)" != "$version" ]; then
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    curl -fsSL -o "$tmp/font.zip" "$url" || { echo "font: download failed: $url" >&2; exit 1; }
    got=$(sha256sum "$tmp/font.zip" | cut -d' ' -f1)
    [ "$got" = "$sum" ] || { echo "font: $name sha256 mismatch (expected $sum, got $got)" >&2; exit 1; }
    mkdir -p "$tmp/x"
    unzip -q -o "$tmp/font.zip" "$files" -d "$tmp/x" || { echo "font: no $files in $url" >&2; exit 1; }
    rm -rf "$dir"; mkdir -p "$dir"
    cp "$tmp"/x/* "$dir/"
    echo "$version" > "$dir/.version"
    if command -v fc-cache > /dev/null 2>&1; then fc-cache -f "$dir" > /dev/null 2>&1 || true; fi
    step "installed $name $version ($dir)"
fi

# --- GNOME Terminal: the default profile, while it uses the system font -------------------
if command -v gsettings > /dev/null 2>&1 &&
    id=$(gsettings get org.gnome.Terminal.ProfilesList default 2> /dev/null); then
    id=${id//\'/}
    schema="org.gnome.Terminal.Legacy.Profile:/org/gnome/terminal/legacy/profiles:/:$id/"
    if [ -n "$id" ] && [ "$(gsettings get "$schema" use-system-font 2> /dev/null || true)" = true ]; then
        gsettings set "$schema" font "$name $size" && gsettings set "$schema" use-system-font false &&
            step "GNOME Terminal now uses $name"
    fi
fi

# --- Xfce Terminal: while no font is set ----------------------------------------------------
if command -v xfconf-query > /dev/null 2>&1 && command -v xfce4-terminal > /dev/null 2>&1 &&
    ! xfconf-query -c xfce4-terminal -p /font-name > /dev/null 2>&1; then
    xfconf-query -c xfce4-terminal -p /font-name -n -t string -s "$name $size" &&
        xfconf-query -c xfce4-terminal -p /font-use-system -n -t bool -s false &&
        step "Xfce Terminal now uses $name"
fi

# --- VS Code's integrated terminal ----------------------------------------------------------
if command -v code > /dev/null 2>&1; then
    settings=${XDG_CONFIG_HOME:-$HOME/.config}/Code/User/settings.json
    want="'$name'"
    if [ ! -s "$settings" ]; then
        mkdir -p "$(dirname "$settings")"
        jq -n --arg f "$want" '{"terminal.integrated.fontFamily": $f}' > "$settings"
        step "VS Code's terminal now uses $name"
    elif ! current=$(jq '.' "$settings" 2> /dev/null); then
        grep -q '"terminal.integrated.fontFamily"' "$settings" ||
            note "$settings has comments or is not plain JSON, so it was left alone; set \"terminal.integrated.fontFamily\": \"$want\" there by hand"
    elif ! jq -e 'has("terminal.integrated.fontFamily")' <<< "$current" > /dev/null; then
        jq --arg f "$want" '. + {"terminal.integrated.fontFamily": $f}' <<< "$current" > "$settings.nowhere"
        mv "$settings.nowhere" "$settings"
        step "VS Code's terminal now uses $name"
    fi
fi
exit 0
