#!/usr/bin/env bash
# DevBox only, when VS Code is there: installs the extensions listed in
# config/vscode-extensions.txt that are missing, and adds the settings in
# config/vscode-settings.json (the font) that your settings.json doesn't have.
# Nothing you installed or set is changed. An extension that fails only warns.
set -euo pipefail
# shellcheck source=setup/linux/helpers/common.sh
. "$(dirname "$0")/../helpers/common.sh"
command -v code > /dev/null 2>&1 || exit 0
note() { echo "nowhere: $*" >&2; }

# --- Extensions -------------------------------------------------------------------
installed=$(code --list-extensions 2> /dev/null | tr '[:upper:]' '[:lower:]') || installed=""
while read -r extension only _; do
    case "$extension" in '#'* | '') continue ;; esac
    case "$only" in
        '' | linux) ;;
        infrastructure) [ "${NOWHERE_INFRASTRUCTURE:-}" != 0 ] || continue ;;
        *) continue ;;
    esac
    grep -qxF -- "${extension,,}" <<< "$installed" && continue
    step "installing the VS Code extension $extension"
    code --install-extension "$extension" < /dev/null > /dev/null 2>&1 || note "could not install the VS Code extension $extension"
done < "$CONFIG/vscode-extensions.txt"

# --- Settings ---------------------------------------------------------------------
settings=${XDG_CONFIG_HOME:-$HOME/.config}/Code/User/settings.json
wanted=$(jq -c 'with_entries(select(.key | startswith("$") | not))' "$CONFIG/vscode-settings.json")
if [ ! -s "$settings" ]; then
    mkdir -p "$(dirname "$settings")"
    jq . <<< "$wanted" > "$settings"
    step "wrote Nowhere's VS Code settings ($settings)"
elif current=$(jq -c . "$settings" 2> /dev/null); then
    missing=$(jq -c --argjson current "$current" 'with_entries(select(.key as $key | $current | has($key) | not))' <<< "$wanted")
    [ "$missing" != '{}' ] || exit 0
    jq --argjson missing "$missing" '. + $missing' <<< "$current" > "$TMP/settings.json"
    cat "$TMP/settings.json" > "$settings"        # not mv: it may be a symlink
    step "added $(jq -r 'keys_unsorted | join(", ")' <<< "$missing") to VS Code's settings"
else
    # VS Code allows comments, which a rewrite would lose
    missing=""
    while read -r key; do
        grep -qF "\"$key\"" "$settings" || missing+="${missing:+, }$key"
    done < <(jq -r 'keys_unsorted[]' <<< "$wanted")
    [ -z "$missing" ] ||
        note "$settings has comments or is not plain JSON, so it was left alone; add from $CONFIG/vscode-settings.json by hand: $missing"
fi
