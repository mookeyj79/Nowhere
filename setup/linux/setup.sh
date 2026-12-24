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
# The whole install is the list at the bottom. Each line is one file in steps/,
# and tools.json says which tools the steps install.
set -euo pipefail

usage() { echo "usage: setup.sh <devbox|user|server> [--infrastructure|--no-infrastructure (devbox only)]" >&2; exit 2; }
answer=""
case "$*" in
    devbox | user | server) ;;
    "devbox --infrastructure") answer=1 ;;
    "devbox --no-infrastructure") answer=0 ;;
    *) usage ;;
esac
ROLE=$1

SETUP=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
case "$SETUP" in *"'"*) echo "nowhere: the clone's path must not contain a single quote" >&2; exit 1 ;; esac

# --- The infrastructure question (devbox) --------------------------------------------
# The answer an earlier run saved in ~/.zshrc. A devbox from before the question
# has none there, and has the tools: that is a yes.
saved_answer() {
    grep -qxF "export NOWHERE_ROLE='devbox'" ~/.zshrc 2> /dev/null || return 0
    if grep -qxF "export NOWHERE_INFRASTRUCTURE='0'" ~/.zshrc; then echo 0; else echo 1; fi
}
# Asked on the terminal, not stdin, which is the script itself in the one-line
# install. With no terminal the answer is no: the tools can be added any time.
ask() {
    local reply=""
    if { : < /dev/tty; } 2> /dev/null; then
        {
            echo "Infrastructure tools: kubectl, helm, k9s, Docker CLI, OpenTofu, sops, age and Ansible."
            printf 'Install them on this devbox? [y/N] '
        } > /dev/tty
        read -r reply < /dev/tty || true
    else
        echo "==> no terminal to ask on: leaving out the infrastructure tools (add them with --infrastructure)" >&2
    fi
    case "$reply" in [Yy]*) echo 1 ;; *) echo 0 ;; esac
}
unset NOWHERE_INFRASTRUCTURE
if [ "$ROLE" = devbox ]; then
    [ -n "$answer" ] || answer=$(saved_answer)
    [ -n "$answer" ] || answer=$(ask)
    export NOWHERE_INFRASTRUCTURE=$answer
fi

# --- Running the steps ------------------------------------------------------------------
export NOWHERE_ROLE=$ROLE
NOWHERE_RUN_DIR=$(mktemp -d)        # what the steps tell each other during this run
export NOWHERE_RUN_DIR
trap 'rm -rf "$NOWHERE_RUN_DIR"' EXIT

run() { bash "$SETUP/steps/$1.sh" || { echo "nowhere: setup stopped at $1; fix the error above and run it again" >&2; exit 1; }; }
only_on() { [ "$ROLE" != "$1" ] || run "$2"; }

run            01-basics                # jq, curl, unzip, and a UTF-8 locale
run            02-vendor-packages       # gh, VS Code... from their vendors' apt repositories
run            03-system-packages       # zsh, fzf, ripgrep, nano... from your distro
run            04-uv                    # uv, which manages Python
run            05-downloaded-tools      # starship, eza... into ~/.local/bin, checked by checksum
run            06-python                # Python, and tools that come as Python packages
run            07-zsh-plugins           # suggestions, history search and syntax colors
only_on devbox 08-powershell-modules    # for PowerShell on Linux
only_on server 09-server-banner         # the banner you see when you log in
run            10-tool-settings         # nano, nvim, screen and btop
only_on devbox 11-vscode                # VS Code's extensions and font
run            12-font                  # the font with the prompt's icons, on a desktop
run            13-shell                 # ~/.zshrc, your own settings file, and zsh as login shell

if [ -e "$NOWHERE_RUN_DIR/skipped-reasons" ]; then
    echo "==> everything else is set up ($ROLE)"
    sed 's/^/nowhere: /' "$NOWHERE_RUN_DIR/skipped-reasons" >&2
    exit 1
fi
echo "==> setup complete ($ROLE)"
echo "Welcome to Nowhere."
