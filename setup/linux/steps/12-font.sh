#!/usr/bin/env bash
# DevBox and User machines with a desktop: the font with the prompt's icons
# (FiraCode Nerd Font, one version and checksum in tools.json), installed for
# your user, and set in GNOME Terminal, Ptyxis, Velocitty and Xfce Terminal while
# they are still on their default font. A font you chose stays; other terminals are
# set by hand.
set -euo pipefail
# shellcheck source=setup/linux/helpers/common.sh
. "$(dirname "$0")/../helpers/common.sh"
# shellcheck source=setup/linux/helpers/download.sh
. "$HELPERS/download.sh"
# shellcheck source=setup/linux/helpers/desktop.sh
. "$HELPERS/desktop.sh"

# A server is reached over SSH: the font that counts is on the machine in front of you
[ "$ROLE" != server ] || exit 0
nowhere_has_desktop || exit 0

font=$(jq -c '.font' "$REPO_ROOT/tools.json")
name=$(jq -r '.name' <<< "$font")
version=$(jq -r '.version' <<< "$font")
url=$(jq -r '.url | gsub("\\{version\\}"; "'"$version"'")' <<< "$font")
sum=$(jq -r '.sha256' <<< "$font")
files=$(jq -r '.files' <<< "$font")
size=$(jq -r '.size' <<< "$font")

# --- The font ---------------------------------------------------------------------
dir=${XDG_DATA_HOME:-$HOME/.local/share}/fonts/nowhere-${name// /-}
if [ "$(cat "$dir/.version" 2> /dev/null || true)" != "$version" ]; then
    run "Downloading $name $version" nowhere_fetch_verified "$url" "$sum" "$TMP/font.zip" || exit 1
    mkdir -p "$TMP/x"
    unzip -q -o "$TMP/font.zip" "$files" -d "$TMP/x" || die "no $files in $url"
    rm -rf "$dir"; mkdir -p "$dir"
    cp "$TMP"/x/* "$dir/"
    echo "$version" > "$dir/.version"
    if command -v fc-cache > /dev/null 2>&1; then fc-cache -f "$dir" > /dev/null 2>&1 || true; fi
    say "Installed $name $version ($dir)"
fi

# --- GNOME Terminal: the default profile, while it uses the system font -------------------
if command -v gsettings > /dev/null 2>&1 &&
    id=$(gsettings get org.gnome.Terminal.ProfilesList default 2> /dev/null); then
    id=${id//\'/}
    schema="org.gnome.Terminal.Legacy.Profile:/org/gnome/terminal/legacy/profiles:/:$id/"
    if [ -n "$id" ] && [ "$(gsettings get "$schema" use-system-font 2> /dev/null || true)" = true ]; then
        gsettings set "$schema" font "$name $size" && gsettings set "$schema" use-system-font false &&
            say "GNOME Terminal now uses $name"
    fi
fi

# --- Ptyxis and Velocitty: while they use the system font ------------------------------------
# <command> <its name> <settings schema> <font key>
while read -r command terminal schema key; do
    command -v gsettings > /dev/null 2>&1 || continue
    command -v "$command" > /dev/null 2>&1 || continue
    [ "$(gsettings get "$schema" use-system-font 2> /dev/null || true)" = true ] || continue
    gsettings set "$schema" "$key" "$name $size" && gsettings set "$schema" use-system-font false &&
        say "$terminal now uses $name"
done << 'TERMINALS'
ptyxis Ptyxis org.gnome.Ptyxis font-name
velocitty Velocitty org.x.velocitty font
TERMINALS

# --- Xfce Terminal: while no font is set ----------------------------------------------------
if command -v xfconf-query > /dev/null 2>&1 && command -v xfce4-terminal > /dev/null 2>&1 &&
    ! xfconf-query -c xfce4-terminal -p /font-name > /dev/null 2>&1; then
    xfconf-query -c xfce4-terminal -p /font-name -n -t string -s "$name $size" &&
        xfconf-query -c xfce4-terminal -p /font-use-system -n -t bool -s false &&
        say "Xfce Terminal now uses $name"
fi
