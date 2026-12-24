#!/usr/bin/env bash
# Python, through uv: one version as the default python and python3 in
# ~/.local/bin, and the tools that come as Python packages (prek on a DevBox,
# Ansible with the infrastructure tools, server-motd on a server).
#
# The tools are installed for the whole machine and owned by root: the server
# banner runs as root at login, and must never run a file you could change.
#
# What is already in place is left alone, so update-system runs this too. A
# failure is reported and the rest still run; the exit status is then 1.
set -uo pipefail
# shellcheck source=setup/linux/helpers/common.sh
. "$(dirname "$0")/../helpers/common.sh"
# shellcheck source=setup/linux/helpers/uv-tools.sh
. "$HELPERS/uv-tools.sh"
UVTOOL_DIR=${NOWHERE_UVTOOL_DIR:-/opt/nowhere/uv-tools}
UVTOOL_BIN_DIR=${NOWHERE_UVTOOL_BIN_DIR:-/usr/local/bin}
uv=$(command -v uv) || die "uv not found (run setup)"

# --- Python -------------------------------------------------------------------
version=$(tools_from python | cut -f2) || die "cannot read the tool list"
case "$("$BIN_DIR/python3" --version 2> /dev/null)" in
    "Python $version" | "Python $version".*) ;;
    *)
        step "installing Python $version (uv, default python and python3)"
        # --default is still a preview feature of uv, so it is asked for by name
        uv python install "$version" --default --preview-features python-install-default ||
            problem "uv python install $version failed" ;;
esac

# --- Tools that come as Python packages -----------------------------------------
# uv by its full path: sudo doesn't look in ~/.local/bin
uv_tool() { $SUDO env "UV_TOOL_DIR=$UVTOOL_DIR" "UV_TOOL_BIN_DIR=$UVTOOL_BIN_DIR" "$uv" tool "$@"; }

tools=$(tools_from python-tool) || die "cannot read the tool list"
while IFS=$'\t' read -r _ name spec; do
    [ -n "$name" ] || continue
    installed=$(uv_tool list --show-version-specifiers 2> /dev/null || true)
    uv_pinned "$spec" "$installed" && continue
    step "installing $spec (uv tool, system-wide)"
    uv_tool install "$spec" || problem "uv tool install $name failed"
done <<< "$tools"
exit "$FAILED"
