#!/usr/bin/env bash
# What every step shares (sourced, never run): where things are, how to report a
# failure, and how to install an apt package. messages.sh does the printing. Sets no -e: each step picks its own.
#
#   ROLE          devbox, user or server (NOWHERE_ROLE; anything else is server)
#   REPO_ROOT     this clone of Nowhere
#   CONFIG        its config/ folder
#   BIN_DIR       ~/.local/bin, where downloaded tools go
#   SUDO          sudo, or nothing for root
#   TMP           a folder that is deleted when the step ends
#   RUN_DIR       a folder all the steps of one setup run share

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
HELPERS=$REPO_ROOT/setup/linux/helpers
# shellcheck disable=SC2034  # used by the steps
CONFIG=$REPO_ROOT/config
BIN_DIR=$HOME/.local/bin
export PATH="$BIN_DIR:$PATH"

case "${NOWHERE_ROLE:-}" in devbox | user) ROLE=$NOWHERE_ROLE ;; *) ROLE=server ;; esac
SUDO=""
[ "$(id -u)" -eq 0 ] || SUDO=sudo

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
RUN_DIR=${NOWHERE_RUN_DIR:-$TMP}

# shellcheck source=setup/linux/helpers/messages.sh
. "$HELPERS/messages.sh"
die() { error "$*"; exit 1; }
# problem: report a failure and carry on; the step then ends with exit "$FAILED"
FAILED=0
# shellcheck disable=SC2034
problem() { error "$*"; FAILED=1; }

# tools_from <source>: the tools this machine gets from one source, one per
# line. helpers/tool-list.sh lists the sources and each one's fields.
tools_from() {
    local list
    command -v jq > /dev/null 2>&1 || { error "jq not found (run setup)"; return 1; }
    list=$(bash "$HELPERS/tool-list.sh" "$ROLE") || return 1
    awk -F'\t' -v source="$1" '$1 == source' <<< "$list"
}

# apt_install <package>...: install the ones that are missing. apt never asks:
# a dialog from a script under sudo can leave the terminal unable to take input.
apt_install() {
    local pkg
    for pkg in "$@"; do
        dpkg -s "$pkg" > /dev/null 2>&1 || apt_get_newest "Installing $pkg" "$pkg"
    done
}
# apt_upgrade <package>: install it, or bring it to the newest version apt knows
apt_upgrade() {
    if dpkg -s "$1" > /dev/null 2>&1; then apt_get_newest "Upgrading $1" "$1"; else apt_install "$1"; fi
}
apt_get_newest() {
    if [ ! -e "$RUN_DIR/apt-updated" ]; then
        run "Refreshing the package list" $SUDO apt-get update || exit 1
        touch "$RUN_DIR/apt-updated"
    fi
    run "$1" $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y "$2" || exit 1
}
