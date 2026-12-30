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
#  --debug also shows what each command prints; that is always in
#  ~/.local/state/nowhere/install.log.
#
#  Safe to re-run. NOWHERE_REPO points it at another remote (the tests use a
#  local one).
# =============================================================================
set -euo pipefail

usage() {
    echo "usage: install.sh <devbox|user|server> [--preview] [--yes] [--debug]" >&2
    echo "       install.sh devbox [--infrastructure|--no-infrastructure] [--preview] [--yes] [--debug]" >&2
    exit 2
}
ROLE=${1:-}
case "$ROLE" in devbox | user | server) ;; *) usage ;; esac
for option in "${@:2}"; do
    case "$ROLE $option" in
        "devbox --infrastructure" | "devbox --no-infrastructure" | *" --yes") ;;
        *" --debug") NOWHERE_DEBUG=1 ;;
        *" --preview") ;;
        *) usage ;;
    esac
done

REPO=${NOWHERE_REPO:-https://github.com/mookeyj79/Nowhere.git}
DIR=${NOWHERE_DIR:-$HOME/.nowhere}

# A short copy of setup/linux/helpers/messages.sh, which isn't here yet
LOG=${XDG_STATE_HOME:-$HOME/.local/state}/nowhere/install.log
{ mkdir -p "${LOG%/*}" && chmod 700 "${LOG%/*}" && (umask 077 && : >> "$LOG"); } 2> /dev/null || LOG=/dev/null
COLOR=""
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then COLOR=1; fi
marker() { if [ -n "$COLOR" ]; then printf '\033[%sm[%s]\033[0m' "$1" "$2"; else printf '[%s]' "$2"; fi; }
say() { echo "[*] $*" >> "$LOG"; echo "$(marker 32 '*') $*"; }
die() { echo "[X] $*" >> "$LOG"; echo "$(marker 31 X) $*" >&2; exit 1; }
# run <text> <command>...: one line; what the command prints goes to the log
run() {
    local text=$1 out rc=0
    shift
    out=$(mktemp)
    if [ "${NOWHERE_DEBUG:-}" = 1 ]; then
        "$@" < /dev/null 2>&1 | tee "$out" >&2 || rc=$?
    else
        "$@" < /dev/null > "$out" 2>&1 || rc=$?
    fi
    { echo "[*] $text..."; sed 's/^/    /' "$out"; } >> "$LOG"
    if [ "$rc" -eq 0 ]; then
        say "$text...done."
    else
        { echo "$(marker 31 X) $text...failed (exit $rc)."; tail -n 10 "$out" | sed 's/^/    /'; echo "    Log: $LOG"; } >&2
    fi
    rm -f "$out"
    return "$rc"
}

command -v apt-get > /dev/null 2>&1 || die "apt-get not found: Nowhere supports Debian 13+, Ubuntu 24.04+ and Linux Mint 22+"
SUDO=""
[ "$(id -u)" -eq 0 ] || SUDO=sudo

# --- 1. git and jq ------------------------------------------------------------------
missing=()
command -v git > /dev/null 2>&1 || missing+=(git ca-certificates)
command -v jq > /dev/null 2>&1 || missing+=(jq)
if [ "${#missing[@]}" -gt 0 ]; then
    if [ -n "$SUDO" ] && ! sudo -n true 2> /dev/null; then
        # Our own question and an empty one from sudo: sudo-rs puts any -p text inside its own
        { printf '%s Password for sudo: ' "$(marker 35 '?')" > /dev/tty; } 2> /dev/null || true
        sudo -v -p '' || die "sudo is needed to install ${missing[*]}"
    fi
    run "Refreshing the package list" $SUDO apt-get update || exit 1
    run "Installing ${missing[*]}" $SUDO apt-get install -y "${missing[@]}" || exit 1
fi

# --- 2. clone -----------------------------------------------------------------------
if [ -d "$DIR/.git" ]; then
    run "Updating $DIR" git -C "$DIR" pull --ff-only || exit 1
elif [ -e "$DIR" ]; then
    die "$DIR exists and is not a git clone; move it or set NOWHERE_DIR"
else
    run "Downloading Nowhere to $DIR" git clone "$REPO" "$DIR" || exit 1
fi

# --- 3. setup -----------------------------------------------------------------------
result=0
bash "$DIR/setup/linux/setup.sh" "$@" || result=$?
case $result in
    0) ;;
    3) say "Nowhere was downloaded to $DIR but not set up. Delete that folder to remove it" ;;
    *) exit 1 ;;            # setup has said why
esac
