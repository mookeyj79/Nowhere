#!/usr/bin/env bash
# The zsh plugins in zsh/plugins.json (suggestions, history search, syntax
# colors), each a git clone at one exact commit, in ~/.local/share/nowhere/plugins.
#
# A plugin already at its commit is left alone, so update-system runs this too.
# A failure is reported and the rest still run; the exit status is then 1.
# shellcheck disable=SC2317,SC2329  # functions that run calls by name
set -uo pipefail
# shellcheck source=setup/linux/helpers/common.sh
. "$(dirname "$0")/../helpers/common.sh"
PLUGIN_DIR=$HOME/.local/share/nowhere/plugins

plugins=$(tools_from zsh-plugin) || die "cannot read the plugin list"
command -v git > /dev/null 2>&1 || die "git not found, so the zsh plugins are skipped"
mkdir -p "$PLUGIN_DIR"

# install_plugin <folder> <repo> <commit>
install_plugin() {
    [ -d "$1/.git" ] || git clone --quiet "$2" "$1" || return 1
    git -C "$1" cat-file -e "$3^{commit}" 2> /dev/null || git -C "$1" fetch --quiet origin
    git -C "$1" -c advice.detachedHead=false checkout --quiet "$3"
}

while IFS=$'\t' read -r _ name repo commit; do
    dir=$PLUGIN_DIR/$name
    [ "$(git -C "$dir" rev-parse HEAD 2> /dev/null)" != "$commit" ] || [ ! -d "$dir/.git" ] || continue
    run "Installing $name" install_plugin "$dir" "$repo" "$commit" || FAILED=1
done <<< "$plugins"
exit "$FAILED"
