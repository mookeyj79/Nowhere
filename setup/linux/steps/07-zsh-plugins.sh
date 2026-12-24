#!/usr/bin/env bash
# The zsh plugins in zsh/plugins.json (suggestions, history search, syntax
# colors), each a git clone at one exact commit, in ~/.local/share/nowhere/plugins.
#
# A plugin already at its commit is left alone, so update-system runs this too.
# A failure is reported and the rest still run; the exit status is then 1.
set -uo pipefail
# shellcheck source=setup/linux/helpers/common.sh
. "$(dirname "$0")/../helpers/common.sh"
PLUGIN_DIR=$HOME/.local/share/nowhere/plugins

plugins=$(tools_from zsh-plugin) || die "cannot read the plugin list"
command -v git > /dev/null 2>&1 || die "git not found, so the zsh plugins are skipped"
mkdir -p "$PLUGIN_DIR"
while IFS=$'\t' read -r _ name repo commit; do
    dir=$PLUGIN_DIR/$name
    [ "$(git -C "$dir" rev-parse HEAD 2> /dev/null)" != "$commit" ] || [ ! -d "$dir/.git" ] || continue
    step "plugin $name @ ${commit:0:12}"
    if [ ! -d "$dir/.git" ]; then
        git clone --quiet "$repo" "$dir" || { problem "clone failed: $name"; continue; }
    fi
    git -C "$dir" cat-file -e "$commit^{commit}" 2> /dev/null || git -C "$dir" fetch --quiet origin
    git -C "$dir" -c advice.detachedHead=false checkout --quiet "$commit" || problem "checkout failed: $name"
done <<< "$plugins"
exit "$FAILED"
