#!/usr/bin/env bash
# summary.sh: prints what setup would do on this machine, and changes nothing.
# setup.sh shows it before asking whether to go ahead. Needs jq.
set -euo pipefail
# shellcheck source=setup/linux/helpers/common.sh
. "$(dirname "$0")/common.sh"
# shellcheck source=setup/linux/helpers/desktop.sh
. "$HELPERS/desktop.sh"
# shellcheck source=setup/linux/helpers/apt-repositories.sh
. "$HELPERS/apt-repositories.sh"

installed() { dpkg -s "$1" > /dev/null 2>&1; }
# list <heading>: the lines on stdin as one wrapped, indented list. Nothing when empty.
list() {
    local items
    items=$(paste -sd, - | sed 's/,/, /g')
    [ -n "$items" ] || return 0
    echo "  $1"
    fold -s -w 72 <<< "$items" | sed 's/^/      /'
}

echo
echo "Nowhere will set this machine up as a $ROLE machine."
echo
echo "It installs what is missing, using sudo:"

for package in jq curl ca-certificates unzip $(tools_from distro-package | cut -f2); do
    installed "$package" || echo "$package"
done | sort -u | list "From your distro's packages:"

while IFS=$'\t' read -r _ tool package _ _ address _ _ _ _ upgrades; do
    [ -n "$tool" ] || continue
    nowhere_vendor_done "$tool" "$package" "$address" "$upgrades" || { address=${address#https://}; echo "$tool (${address%%/*})"; }
done <<< "$(tools_from vendor-package)" | list "From their vendors' own apt repositories, which it adds:"

while IFS=$'\t' read -r _ tool version _; do
    [ -x "$BIN_DIR/$tool" ] || echo "$tool $version"
done <<< "$(tools_from download)" | list "Downloaded into ~/.local/bin, each checked against a checksum:"

while IFS=$'\t' read -r _ tool package version _; do
    [ -z "$tool" ] || installed "$package" || echo "$tool $version"
done <<< "$(tools_from package-file)" | list "As a package file from its maker, checked against a checksum:"

{
    command -v uv > /dev/null 2>&1 || echo "uv (its maker's installer from astral.sh)"
    [ -x "$BIN_DIR/python3" ] || echo "Python $(tools_from python | cut -f2)"
    while IFS=$'\t' read -r _ tool _; do
        [ -z "$tool" ] || [ -x "${NOWHERE_UVTOOL_BIN_DIR:-/usr/local/bin}/$tool" ] || echo "$tool"
    done <<< "$(tools_from python-tool)"
} | list "Python, through uv:"

while IFS=$'\t' read -r _ plugin _; do
    [ -d "$HOME/.local/share/nowhere/plugins/$plugin" ] || echo "$plugin"
done <<< "$(tools_from zsh-plugin)" | list "zsh plugins:"

if [ "$ROLE" = devbox ]; then
    tools_from powershell-module | cut -f2 | list "PowerShell modules, if you don't have them:"
    if tools_from vendor-package | cut -f2 | grep -qx code || command -v code > /dev/null 2>&1; then
        echo "  VS Code extensions, if you don't have them: config/vscode-extensions.txt"
    fi
fi
if [ "$ROLE" != server ] && nowhere_has_desktop; then
    echo "  $(jq -r .font.name "$REPO_ROOT/tools.json"), and sets it in terminals still on their default font"
fi

echo
echo "It changes these files:"
if grep -qF "$REPO_ROOT/zsh/profile.zsh" ~/.zshrc 2> /dev/null; then
    echo "  ~/.zshrc                     already loads Nowhere"
elif [ -e ~/.zshrc ]; then
    echo "  ~/.zshrc                     replaced; yours is kept beside it as ~/.zshrc.bak-<time>"
else
    echo "  ~/.zshrc                     written"
fi
echo "  ~/.nanorc                    a marked block at the top"
echo "  nvim, screen, tmux and btop  a settings file, only where you have none"
[ "$ROLE" != devbox ] || echo "  VS Code's settings           the font, unless you set one"
echo "  ~/.config/nowhere/local.zsh  your own settings, if it isn't there yet"
[ "$ROLE" != server ] || echo "  /etc/update-motd.d           a login banner"
grep -qiE '^LANG=.*\.utf-?8"?$' "${NOWHERE_ETC_DIR:-/etc}/default/locale" 2> /dev/null ||
    echo "  /etc/default/locale          C.UTF-8, because yours isn't UTF-8"
case "$(getent passwd "$(id -un)" | cut -d: -f7)" in
    */zsh) ;;
    *) echo; echo "It makes zsh your login shell." ;;
esac
echo
echo "To undo it later: bash $REPO_ROOT/setup/linux/uninstall.sh"
echo
