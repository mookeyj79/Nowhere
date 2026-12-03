#!/usr/bin/env bash
# =============================================================================
#  install.sh <devbox|user|server>
#
#  The one-line install for a fresh Debian, Ubuntu or Linux Mint machine:
#
#    curl -fsSL https://raw.githubusercontent.com/mookeyj79/Nowhere/main/install.sh | bash -s -- devbox
#
#    1. git (and ca-certificates) via apt, only when git is missing
#    2. the clone at NOWHERE_DIR (default ~/Nowhere): cloned when absent,
#       fast-forwarded when it is already a clone
#    3. bootstrap/bootstrap.sh <role> from that clone: the apt packages, pins,
#       stub and local override
#    4. zsh as the login shell, when it is not already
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
DIR=${NOWHERE_DIR:-$HOME/Nowhere}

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

# --- 4. login shell -----------------------------------------------------------------
ZSH_PATH=$(command -v zsh || true)
LOGIN_SHELL=$(getent passwd "$(id -un)" | cut -d: -f7 || true)
if [ -n "$ZSH_PATH" ] && [ "$LOGIN_SHELL" != "$ZSH_PATH" ]; then
    step "setting the login shell to $ZSH_PATH"
    $SUDO chsh -s "$ZSH_PATH" "$(id -un)" || echo "install: could not change the login shell; run chsh -s $ZSH_PATH" >&2
fi

step "Nowhere installed ($ROLE) in $DIR; open a new terminal"
