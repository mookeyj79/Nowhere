#!/usr/bin/env bash
# Sets Nowhere up on Debian, Ubuntu or Linux Mint. Run it again any time: what is
# already in place is left alone.
#
#   setup.sh devbox      a machine you develop on. Asks whether to add the
#                        infrastructure tools (kubectl, Helm, k9s, Docker CLI,
#                        OpenTofu, sops, age, Ansible); --infrastructure or
#                        --no-infrastructure answers ahead
#   setup.sh user        an everyday desktop or laptop
#   setup.sh server      a server; also gets a login banner
#
# It shows what it will do and asks before it changes anything:
#   --preview            show it, and stop there
#   --yes                go ahead without asking
#   --debug              also show what each command prints
#
# What each command prints is in ~/.local/state/nowhere/install.log.
#
# uninstall.sh, beside this file, takes Nowhere off again.
#
# The whole install is the list at the bottom. Each line is one file in steps/,
# and tools.json says which tools the steps install.
set -euo pipefail

usage() {
    echo "usage: setup.sh <devbox|user|server> [--preview] [--yes] [--debug]" >&2
    echo "       setup.sh devbox [--infrastructure|--no-infrastructure] [--preview] [--yes] [--debug]" >&2
    exit 2
}
ROLE=${1:-}
case "$ROLE" in devbox | user | server) shift ;; *) usage ;; esac
answer="" preview=false yes=false
for option in "$@"; do
    case "$ROLE $option" in
        "devbox --infrastructure") answer=1 ;;
        "devbox --no-infrastructure") answer=0 ;;
        *" --preview") preview=true ;;
        *" --yes") yes=true ;;
        *" --debug") export NOWHERE_DEBUG=1 ;;
        *) usage ;;
    esac
done

SETUP=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=setup/linux/helpers/messages.sh
. "$SETUP/helpers/messages.sh"
case "$SETUP" in *"'"*) error "The clone's path must not contain a single quote"; exit 1 ;; esac
# shellcheck source=setup/linux/helpers/ask.sh
. "$SETUP/helpers/ask.sh"

# --- The infrastructure question (devbox) --------------------------------------------
# The answer an earlier run saved in ~/.zshrc. A devbox from before the question
# has none there, and has the tools: that is a yes.
saved_answer() {
    grep -qxF "export NOWHERE_ROLE='devbox'" ~/.zshrc 2> /dev/null || return 0
    if grep -qxF "export NOWHERE_INFRASTRUCTURE='0'" ~/.zshrc; then echo 0; else echo 1; fi
}
# With no terminal the answer is no: the tools can be added any time.
ask_infrastructure() {
    if has_terminal; then
        say "Infrastructure tools: kubectl, helm, k9s, Docker CLI, OpenTofu, sops, age and Ansible" > /dev/tty
    else
        warn "No terminal to ask on, so the infrastructure tools are left out (--infrastructure adds them)"
    fi
    if confirm "Install them on this devbox?"; then echo 1; else echo 0; fi
}
unset NOWHERE_INFRASTRUCTURE
if [ "$ROLE" = devbox ]; then
    [ -n "$answer" ] || answer=$(saved_answer)
    [ -n "$answer" ] || answer=$(ask_infrastructure)
    export NOWHERE_INFRASTRUCTURE=$answer
fi

# --- What it will do, and whether to go ahead ----------------------------------------------
export NOWHERE_ROLE=$ROLE
if ! command -v jq > /dev/null 2>&1; then
    # jq reads tools.json, so without it there is no list to show
    $preview && { error "The preview needs jq: sudo apt-get install jq"; exit 1; }
    $yes || confirm "Setup needs jq to show what it will install. Install jq first?" || { say "Nothing was changed"; exit 3; }
    log_open install "setup $ROLE"
    sudo_open || exit 1
    # shellcheck disable=SC2016  # $1 is the inner shell's
    bash -c '. "$1" && apt_install jq' _ "$SETUP/helpers/common.sh"
fi
bash "$SETUP/helpers/summary.sh"
if $preview; then say "This was a preview: nothing was changed"; exit 0; fi
if ! $yes; then
    has_terminal || { error "No terminal to ask on. To go ahead without asking, add --yes"; exit 1; }
    confirm "Go ahead?" || { say "Nothing was changed"; exit 3; }
fi
log_open install "setup $ROLE"
sudo_open || exit 1

# --- Running the steps ------------------------------------------------------------------
NOWHERE_RUN_DIR=$(mktemp -d)        # what the steps tell each other during this run
export NOWHERE_RUN_DIR
trap 'rm -rf "$NOWHERE_RUN_DIR"' EXIT

step() { run_step "$2" "$SETUP/steps/$1.sh" || { error "Setup stopped at $1. Fix the error above and run it again"; log_show; exit 1; }; }
only_on() { [ "$ROLE" != "$1" ] || step "$2" "$3"; }

step           01-basics              Basics                # jq, curl, unzip, and a UTF-8 locale
step           02-vendor-packages     "Vendor packages"     # gh, VS Code... from their vendors' apt repositories
step           03-system-packages     "System packages"     # zsh, fzf, ripgrep, nano... from your distro
step           04-uv                  uv                    # uv, which manages Python
step           05-downloaded-tools    "Downloaded tools"    # starship, eza... into ~/.local/bin, checked by checksum
step           06-python              Python                # Python, and tools that come as Python packages
step           07-zsh-plugins         "zsh plugins"         # suggestions, history search and syntax colors
only_on devbox 08-powershell-modules  "PowerShell modules"  # for PowerShell on Linux
only_on server 09-server-banner       "Login banner"        # the banner you see when you log in
step           10-tool-settings       "Tool settings"       # nano, nvim, screen, tmux and btop
only_on devbox 11-vscode              "VS Code"             # VS Code's extensions and font
step           12-font                Font                  # the font with the prompt's icons, on a desktop
step           13-shell               Shell                 # ~/.zshrc, your own settings file, and zsh as login shell

if [ -e "$NOWHERE_RUN_DIR/skipped-reasons" ]; then
    error "Not everything could be installed. The rest is set up ($ROLE)"
    sed 's/^/    /' "$NOWHERE_RUN_DIR/skipped-reasons" >&2
    log_show
    exit 1
fi
say "Welcome to Nowhere. This machine is set up ($ROLE)"
say "Open a new terminal to start using it"
log_show
