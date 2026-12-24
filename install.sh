#!/usr/bin/env bash
# =============================================================================
#  install.sh <devbox|user|server> [options]
#
#  The one-line install for a fresh Debian, Ubuntu or Linux Mint machine:
#
#    curl -fsSL https://raw.githubusercontent.com/mookeyj79/Nowhere/main/install.sh | bash -s -- devbox
#
#    1. git (and ca-certificates) and jq via apt, only when missing: git
#       downloads Nowhere, and jq reads the list of what it would install
#    2. the clone at NOWHERE_DIR (default ~/.nowhere): cloned when absent,
#       fast-forwarded when it is already a clone
#    3. setup/linux/setup.sh <role> from that clone, which lists everything it does
#
#  Setup shows what it will do and asks before it changes anything else. Its
#  options work here too: --preview stops after showing it, --yes skips the
#  question, and on a devbox --infrastructure or --no-infrastructure says whether
#  to add the infrastructure tools (Kubernetes, Docker, OpenTofu, Ansible...).
#
#  Safe to re-run. NOWHERE_REPO points it at another remote (the tests use a
#  local one).
# =============================================================================
set -euo pipefail

usage() {
    echo "usage: install.sh <devbox|user|server> [--preview] [--yes]" >&2
    echo "       install.sh devbox [--infrastructure|--no-infrastructure] [--preview] [--yes]" >&2
    exit 2
}
ROLE=${1:-}
case "$ROLE" in devbox | user | server) ;; *) usage ;; esac
preview=false
for option in "${@:2}"; do
    case "$ROLE $option" in
        "devbox --infrastructure" | "devbox --no-infrastructure" | *" --yes") ;;
        *" --preview") preview=true ;;
        *) usage ;;
    esac
done

REPO=${NOWHERE_REPO:-https://github.com/mookeyj79/Nowhere.git}
DIR=${NOWHERE_DIR:-$HOME/.nowhere}

step() { echo "==> $*"; }
die() { echo "install: $*" >&2; exit 1; }

command -v apt-get > /dev/null 2>&1 || die "apt-get not found: Nowhere supports Debian 13+, Ubuntu 24.04+ and Linux Mint 22+"
SUDO=""
[ "$(id -u)" -eq 0 ] || SUDO=sudo

# --- 1. git and jq ------------------------------------------------------------------
missing=()
command -v git > /dev/null 2>&1 || missing+=(git ca-certificates)
command -v jq > /dev/null 2>&1 || missing+=(jq)
if [ "${#missing[@]}" -gt 0 ]; then
    step "installing ${missing[*]}"
    $SUDO apt-get update
    $SUDO apt-get install -y "${missing[@]}" || die "apt-get failed to install ${missing[*]}"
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

# --- 3. setup -----------------------------------------------------------------------
result=0
bash "$DIR/setup/linux/setup.sh" "$@" || result=$?
case $result in
    0) $preview || step "Nowhere installed ($ROLE) in $DIR; open a new terminal" ;;
    3) step "Nowhere was downloaded to $DIR but not set up. Delete that folder to remove it" ;;
    *) die "setup failed; fix the error above and re-run" ;;
esac
