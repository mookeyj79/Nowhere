#!/usr/bin/env bash
# =============================================================================
#  install.sh <devbox|user|server>
#
#  The one-line install for a fresh Debian, Ubuntu or Linux Mint machine:
#
#    curl -fsSL https://raw.githubusercontent.com/mookeyj79/Nowhere/main/install.sh | bash -s -- devbox
#
#    1. git (and ca-certificates) via apt, only when git is missing
#    2. the clone at NOWHERE_DIR (default ~/.nowhere): cloned when absent,
#       fast-forwarded when it is already a clone. A clone at the old
#       default, ~/Nowhere, is moved there first (bootstrap then points the
#       stub at the new place)
#    3. bootstrap/bootstrap.sh <role> from that clone: the apt packages, pins,
#       stub, local override and zsh as the login shell
#
#  Safe to re-run. NOWHERE_REPO points it at another remote (the tests use a
#  local one).
# =============================================================================
set -euo pipefail

usage() { echo "usage: install.sh <devbox|user|server>" >&2; exit 2; }
[ $# -eq 1 ] || usage
ROLE=$1
case "$ROLE" in devbox | user | server) ;; *) usage ;; esac

REPO=${NOWHERE_REPO:-https://github.com/mookeyj79/Nowhere.git}
DIR=${NOWHERE_DIR:-$HOME/.nowhere}

step() { echo "==> $*"; }
die() { echo "install: $*" >&2; exit 1; }

command -v apt-get > /dev/null 2>&1 || die "apt-get not found: Nowhere supports Debian 13+, Ubuntu 24.04+ and Linux Mint 22+"
SUDO=""
[ "$(id -u)" -eq 0 ] || SUDO=sudo

# --- 1. git -------------------------------------------------------------------------
if ! command -v git > /dev/null 2>&1; then
    step "installing git"
    $SUDO apt-get update
    $SUDO apt-get install -y git ca-certificates || die "apt-get failed to install git"
fi

# --- 2. clone -----------------------------------------------------------------------
if [ -z "${NOWHERE_DIR:-}" ] && [ ! -e "$DIR" ] && [ -d "$HOME/Nowhere/.git" ]; then
    step "moving the clone from ~/Nowhere to $DIR"
    mv "$HOME/Nowhere" "$DIR" || die "could not move ~/Nowhere to $DIR"
fi
if [ -d "$DIR/.git" ]; then
    step "updating $DIR"
    git -C "$DIR" pull --ff-only || die "could not fast-forward $DIR; sort it out by hand, then re-run"
elif [ -e "$DIR" ]; then
    die "$DIR exists and is not a git clone; move it or set NOWHERE_DIR"
else
    step "cloning Nowhere into $DIR"
    git clone "$REPO" "$DIR" || die "git clone failed"
fi

# --- 3. bootstrap -------------------------------------------------------------------
bash "$DIR/bootstrap/bootstrap.sh" "$ROLE" || die "bootstrap failed; fix the error above and re-run"

step "Nowhere installed ($ROLE) in $DIR; open a new terminal"
