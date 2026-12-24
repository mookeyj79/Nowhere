#!/usr/bin/env bash
# =============================================================================
#  bootstrap.sh <devbox|user|server> [--infrastructure|--no-infrastructure]
#
#  Readies a Debian, Ubuntu or Linux Mint machine for Nowhere. Safe to re-run: every step
#  checks state first and does nothing when already done.
#
#    On a devbox, first: whether to add the infrastructure tools (kubectl,
#    helm, k9s, Docker CLI, OpenTofu, sops, age, Ansible). The answer is an
#    option, else the one saved in ~/.zshrc by the last run, else asked.
#
#    0. prerequisites (jq, curl, ca-certificates, unzip) via apt, then a UTF-8
#       default locale when the machine has none (lib/locale.sh)
#       Vendor apt repositories an earlier run added are refreshed here too
#       (lib/apt-repo.sh: renewed keys, moved pins)
#    1. apt packages from the install plan (lib/plan.sh: shared/tools.json,
#       core always, dev on devbox; the distro's python3, pip, setuptools and
#       wheel on a devbox or server; nvtop only with a GPU; libcap2-bin for
#       setcap), then the tools that come from a vendor's
#       apt repository (kubectl, docker, gh, and code on a desktop), each repository added
#       with its signing key, checked by fingerprint, and its package's debconf questions
#       answered first; apt-get runs non-interactive, so no package asks
#    2. uv via Astral's official installer, only when not on PATH
#    3. pins (lib/pins.sh --strict): pinned release binaries (starship,
#       carapace, eza, hexyl, bandwhich, on a devbox gitleaks, and with the
#       infrastructure tools helm, k9s, tofu, sops, age) into ~/.local/bin, sha256-checked, bandwhich with the
#       capabilities it needs to see traffic (sudo setcap); uv's Python at
#       the pinned minor version as the default python and python3; on a
#       server, server-motd as a system-wide uv tool; zsh plugins at their
#       pinned SHAs; on a devbox, PowerShell modules at their pins via pwsh
#    4. server only: server-motd config seeded (no overwrite, 600) and the
#       root-owned update-motd.d hook
#    5. ~/.zshrc stub (a different existing stub is backed up), then the
#       tool settings (lib/configs.sh: a block in ~/.nanorc,
#       nvim and screen stubs, btop's update interval, VS Code extensions on a
#       devbox), and on a devbox or user machine with a desktop the pinned Nerd Font,
#       set in the terminals still on their default font (lib/font.sh)
#    6. local override seeded from local.zsh.example if missing, mode 600
#    7. zsh as the login shell, when it is not already (chsh via sudo)
#
#  Everything is rooted at $HOME and the clone this script lives in, so the
#  sandbox tests only need a throwaway HOME and a fake package manager on PATH.
#  NOWHERE_MOTD_DIR, NOWHERE_MOTD_CONFIG_DIR, NOWHERE_UVTOOL_BIN_DIR and
#  NOWHERE_APT_DIR and NOWHERE_ETC_DIR move the
#  root-owned paths for those tests, and
#  NOWHERE_OS_RELEASE stands in for /etc/os-release.
# =============================================================================
set -euo pipefail

usage() { echo "usage: bootstrap.sh <devbox|user|server> [--infrastructure|--no-infrastructure (devbox only)]" >&2; exit 2; }
ANSWER=""
case "$*" in
    devbox | user | server) ROLE=$1 ;;
    "devbox --infrastructure") ROLE=$1 ANSWER=1 ;;
    "devbox --no-infrastructure") ROLE=$1 ANSWER=0 ;;
    *) usage ;;
esac

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
case "$REPO_ROOT" in *"'"*) echo "clone path must not contain a single quote" >&2; exit 1 ;; esac
LIB=$REPO_ROOT/bootstrap/lib
# shellcheck source=bootstrap/lib/fetch.sh
. "$LIB/fetch.sh"
BIN_DIR=$HOME/.local/bin
CONFIG_DIR=$HOME/.config/nowhere
ZSHRC=$HOME/.zshrc

step() { echo "==> $*"; }
die() { echo "bootstrap: $*" >&2; exit 1; }

SUDO=""
[ "$(id -u)" -eq 0 ] || SUDO=sudo
# shellcheck source=bootstrap/lib/apt-repo.sh
. "$LIB/apt-repo.sh"
export PATH="$BIN_DIR:$PATH"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# apt-get never asks: a package's maintainer scripts take their debconf
# defaults or the answers preseeded below (debconf). An interactive dialog
# from a script run under sudo can leave the terminal unable to take input.
APT_UPDATED=""
apt_ensure() {
    local pkg
    for pkg in "$@"; do
        dpkg -s "$pkg" > /dev/null 2>&1 && continue
        if [ -z "$APT_UPDATED" ]; then
            step "apt-get update"
            $SUDO apt-get update
            APT_UPDATED=1
        fi
        step "installing $pkg"
        $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y "$pkg" || die "apt-get failed to install $pkg"
    done
}

# --- Infrastructure tools: yes or no (devbox) ------------------------------------
# saved_infrastructure: the answer in the ~/.zshrc bootstrap wrote, 1 or 0. A
# devbox from before the question has none there, and has the tools: that is a 1.
saved_infrastructure() {
    [ -r "$ZSHRC" ] && grep -qxF "export NOWHERE_ROLE='devbox'" "$ZSHRC" || return 0
    if grep -qxF "export NOWHERE_INFRASTRUCTURE='0'" "$ZSHRC"; then echo 0; else echo 1; fi
}
# Asked on the terminal, not stdin, which is the script itself in the one-line
# install. With no terminal the answer is no: the tools can be added any time.
ask_infrastructure() {
    local reply=""
    if { : < /dev/tty; } 2> /dev/null; then
        {
            echo "Infrastructure tools: kubectl, helm, k9s, Docker CLI, OpenTofu, sops, age and Ansible."
            printf 'Install them on this devbox? [y/N] '
        } > /dev/tty
        read -r reply < /dev/tty || true
    else
        step "no terminal to ask on: leaving out the infrastructure tools (add them with --infrastructure)" >&2
    fi
    case "$reply" in [Yy]*) echo 1 ;; *) echo 0 ;; esac
}
unset NOWHERE_INFRASTRUCTURE
if [ "$ROLE" = devbox ]; then
    [ -n "$ANSWER" ] || ANSWER=$(saved_infrastructure)
    [ -n "$ANSWER" ] || ANSWER=$(ask_infrastructure)
    export NOWHERE_INFRASTRUCTURE=$ANSWER      # read by plan.sh and configs.sh
fi

# --- 0. Prerequisites (the plan needs jq) ---------------------------------------
apt_ensure jq curl ca-certificates unzip
bash "$LIB/locale.sh" || die "could not set a UTF-8 locale"

PLAN=$(bash "$LIB/plan.sh" "$ROLE") || die "cannot read the install plan"
# planned <kind>: the first field after the kind, one line per planned action
planned() { awk -F'\t' -v k="$1" '$1 == k { print $2 }' <<< "$PLAN"; }

# --- 0b. Vendor apt repositories from an earlier run ------------------------------
# Refreshed before anything needs apt-get update, which an expired key would spoil.
SKIPPED=()
nowhere_refresh_repos || SKIPPED+=("${REPO_PROBLEMS[@]}")

# --- 1. apt packages ------------------------------------------------------------
mapfile -t APT_IDS < <(planned apt)
# setcap, for a release binary that carries capabilities (bandwhich)
awk -F'\t' '$1 == "release" && $9 != "-" { found = 1 } END { exit !found }' <<< "$PLAN" && APT_IDS+=(libcap2-bin)
apt_ensure "${APT_IDS[@]}"

# --- 1b. Vendor apt repositories --------------------------------------------------
# Tools the distro does not package, or packages too old, come from their
# vendor's repository: its signing key (pinned by fingerprint, lib/signer.sh) in
# keyrings/, a deb822 sources file signed by it, then the package. A key that
# cannot be downloaded or does not match skips that tool alone: the rest of
# bootstrap runs, then it exits 1 with the reason (ADR 0026). A tool whose distro package
# (replaces) is installed is left alone: removing it could take more with it
# (docker-cli takes docker.io, the engine). A repository whose URI another
# sources file already lists keeps the owner's setup, since apt refuses two
# entries for one URI with different keys. Each sources file names this
# machine's architecture: with a foreign one enabled (i386 for Steam or Wine),
# apt would otherwise ask every vendor for it and note that most have none.
repo_listed() {
    local f
    for f in "$APT_DIR"/sources.list "$APT_DIR"/sources.list.d/*; do
        { [ -f "$f" ] && [ "$f" != "$1" ]; } || continue
        grep -qF -- "${2%/}" "$f" && return 0
    done
    return 1
}
SKIP_MODULES=""
while IFS=$'\t' read -r _ tool pkg key_url key_fprs uris suites comps replaces debconf; do
    src=$APT_DIR/sources.list.d/nowhere-$tool.sources
    # Installed already: a repository Nowhere added for it was refreshed above,
    # and any other install is left alone.
    dpkg -s "$pkg" > /dev/null 2>&1 && continue
    held=""
    if [ "$replaces" != - ]; then
        for r in ${replaces//,/ }; do dpkg -s "$r" > /dev/null 2>&1 && held=$r && break; done
    fi
    if [ -n "$held" ]; then
        step "$tool: keeping the distro's $held (remove it to switch to $uris)"
        continue
    fi
    [ "$uris" != - ] || die "$tool: no apt repository for this distro (supported: Debian, Ubuntu, Linux Mint)"
    if ! repo_listed "$src" "$uris"; then
        command -v gpg > /dev/null 2>&1 || apt_ensure gpg
        if ! err=$(nowhere_fetch_signer "$key_url" "$key_fprs" "$TMP/$tool.key" 2>&1); then
            SKIPPED+=("$tool not installed: $err$(nowhere_signer_hint "$tool" "$err")")
            step "$tool: no trusted signing key, so it is skipped (details at the end)"
            [ "$tool" != pwsh ] || SKIP_MODULES=1
            continue
        fi
        rc=0
        nowhere_write_repo "$tool" "$TMP/$tool.key" "$uris" "$suites" "$comps" || rc=$?
        [ "$rc" -ne 2 ] || die "$tool: could not write its apt repository under $APT_DIR"
        if [ "$rc" -eq 0 ]; then
            step "added the $tool apt repository ($src)"
            APT_UPDATED=""
        fi
    fi
    # The answers the package's maintainer scripts would ask for (debconf):
    # code would ask whether to add Microsoft's repository, already added here.
    if [ "$debconf" != - ] && ! dpkg -s "$pkg" > /dev/null 2>&1; then
        tr ';' '\n' <<< "$debconf" | $SUDO debconf-set-selections || die "$tool: debconf-set-selections failed"
    fi
    apt_ensure "$pkg"
done < <(awk -F'\t' '$1 == "aptrepo"' <<< "$PLAN")

# --- 2. uv (official installer, only when absent) -------------------------------
if grep -qx uv <<< "$(planned installer)" && ! command -v uv > /dev/null 2>&1; then
    step "installing uv (official installer)"
    curl -fsSL -o "$TMP/uv-install.sh" https://astral.sh/uv/install.sh || die "uv installer download failed"
    sh "$TMP/uv-install.sh"
fi

# --- 3. Pins: release binaries, uv tools, zsh plugins ---------------------------
# Without pwsh (skipped above) its modules have nothing to install them.
NOWHERE_SKIP_MODULES=$SKIP_MODULES bash "$LIB/pins.sh" "$ROLE" --strict || die "could not bring every pin into place"

# --- 4. server-motd config and login hook ---------------------------------------
# The banner is printed by a root-owned /etc/update-motd.d hook at login, never
# by the zsh profile (that would print it twice).
if grep -qx server-motd <<< "$(planned uvtool)"; then
    MOTD_DIR=${NOWHERE_MOTD_DIR:-/etc/update-motd.d}
    MOTD_CONFIG_DIR=${NOWHERE_MOTD_CONFIG_DIR:-/etc/server-motd}
    MOTD_BIN=${NOWHERE_UVTOOL_BIN_DIR:-/usr/local/bin}/server-motd
    $SUDO test -x "$MOTD_BIN" || die "server-motd not found at $MOTD_BIN after install"
    if ! $SUDO test -e "$MOTD_CONFIG_DIR/config.toml"; then
        $SUDO install -D -m 600 "$REPO_ROOT/shared/server-motd/config.toml.example" "$MOTD_CONFIG_DIR/config.toml"
        step "seeded $MOTD_CONFIG_DIR/config.toml (owner-only)"
    fi
    # update-motd.d runs with a bare environment (no ~/.local/bin on PATH, no
    # HOME), so the hook calls the binary by absolute path. It exits quietly if
    # the binary is gone, so a broken install can never break a login.
    printf '#!/bin/sh\nPATH=/usr/local/bin:/usr/bin:/bin\n[ -x '"'%s'"' ] || exit 0\nexec '"'%s'"'\n' "$MOTD_BIN" "$MOTD_BIN" > "$TMP/50-server-motd"
    if ! $SUDO cmp -s "$TMP/50-server-motd" "$MOTD_DIR/50-server-motd"; then
        $SUDO install -D -m 755 "$TMP/50-server-motd" "$MOTD_DIR/50-server-motd"
        step "wrote $MOTD_DIR/50-server-motd"
    fi
fi

# --- 5. Stub -----------------------------------------------------------------
STUB="# Nowhere stub (written by bootstrap.sh). Logic lives in the clone.
export NOWHERE_ROLE='$ROLE'"
[ -z "$ANSWER" ] || STUB+="
export NOWHERE_INFRASTRUCTURE='$ANSWER'"
STUB+="
source '$REPO_ROOT/zsh/profile.zsh'"
CURRENT=""
[ -e "$ZSHRC" ] && CURRENT=$(cat "$ZSHRC")
if [ ! -e "$ZSHRC" ] || [ "$CURRENT" != "$STUB" ]; then
    if [ -e "$ZSHRC" ]; then
        BAK="$ZSHRC.bak-$(date +%Y%m%d%H%M%S)"
        mv "$ZSHRC" "$BAK"
        step "existing .zshrc backed up to $BAK"
    fi
    printf '%s\n' "$STUB" > "$ZSHRC"
    step "wrote stub $ZSHRC"
fi

# --- 5b. Tool settings ---------------------------------------------------------
bash "$LIB/configs.sh" "$ROLE" "$REPO_ROOT" || die "could not write the tool settings"
bash "$LIB/font.sh" "$ROLE" "$REPO_ROOT" || die "could not install the font"

# --- 6. Local override -------------------------------------------------------
OVERRIDE=$CONFIG_DIR/local.zsh
if [ ! -e "$OVERRIDE" ]; then
    mkdir -p "$CONFIG_DIR"
    (umask 077 && cp "$REPO_ROOT/zsh/local.zsh.example" "$OVERRIDE")
    chmod 600 "$OVERRIDE"
    step "seeded $OVERRIDE (owner-only)"
fi

# --- 7. Login shell ----------------------------------------------------------
# The profile only runs in zsh, so the account's login shell must be zsh. A
# terminal that is already open keeps its shell: the change shows in new
# logins (on a desktop, log out and back in).
ZSH_PATH=$(command -v zsh || true)
LOGIN_SHELL=$(getent passwd "$(id -un)" | cut -d: -f7 || true)
if [ -n "$ZSH_PATH" ] && [ "$LOGIN_SHELL" != "$ZSH_PATH" ]; then
    step "setting the login shell to $ZSH_PATH"
    $SUDO chsh -s "$ZSH_PATH" "$(id -un)" || echo "bootstrap: could not change the login shell; run chsh -s $ZSH_PATH" >&2
fi

if [ "${#SKIPPED[@]}" -gt 0 ]; then
    step "everything else is set up ($ROLE)"
    printf 'bootstrap: %s\n' "${SKIPPED[@]}" >&2
    exit 1
fi
step "bootstrap complete ($ROLE)"
echo "Welcome to Nowhere."
