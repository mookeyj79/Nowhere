#!/usr/bin/env bash
# =============================================================================
#  bootstrap.sh <devbox|user|server>
#
#  Readies a Debian, Ubuntu or Linux Mint machine for Nowhere. Safe to re-run: every step
#  checks state first and does nothing when already done.
#
#    0. prerequisites (jq, curl, ca-certificates, unzip) via apt
#    1. apt packages from the install plan (lib/plan.sh: shared/tools.json,
#       core always, dev on devbox; the distro's python3, pip, setuptools and
#       wheel on a devbox or server; nvtop only with a GPU; libcap2-bin for
#       setcap), then the tools that come from a vendor's
#       apt repository (kubectl, docker, gh, and code on a desktop), each repository added
#       with its sha256-pinned signing key and its package's debconf questions
#       answered first; apt-get runs non-interactive, so no package asks
#    2. uv via Astral's official installer, only when not on PATH
#    3. pins (lib/pins.sh --strict): pinned release binaries (starship,
#       carapace, gitleaks, eza, hexyl, bandwhich, and on a devbox helm, k9s,
#       tofu, sops, age) into ~/.local/bin, sha256-checked, bandwhich with the
#       capabilities it needs to see traffic (sudo setcap); uv's Python at
#       the pinned minor version as the default python and python3; on a
#       server, server-motd as a system-wide uv tool; zsh plugins at their
#       pinned SHAs
#    4. server only: server-motd config seeded (no overwrite, 600) and the
#       root-owned update-motd.d hook, which passes this user's theme colors
#       (~/.config/nowhere/theme/server-motd.toml) with --colors when they exist
#    5. ~/.zshrc stub (a different existing stub is backed up), then the tool
#       settings (lib/configs.sh: git include, a block in ~/.nanorc, nvim and
#       screen stubs, btop's update interval, VS Code extensions on a devbox),
#       and on a devbox or user machine with a desktop the pinned Nerd Font,
#       set in the terminals still on their default font (lib/font.sh)
#    6. local override seeded from local.zsh.example if missing, mode 600
#    7. git core.hooksPath = .githooks in this clone; skipped when the folder was
#       copied rather than cloned (no .git)
#    8. zsh as the login shell, when it is not already (chsh via sudo)
#
#  Everything is rooted at $HOME and the clone this script lives in, so the
#  sandbox tests only need a throwaway HOME and a fake package manager on PATH.
#  NOWHERE_MOTD_DIR, NOWHERE_MOTD_CONFIG_DIR, NOWHERE_UVTOOL_BIN_DIR and
#  NOWHERE_APT_DIR move the root-owned paths for those tests, and
#  NOWHERE_OS_RELEASE stands in for /etc/os-release.
# =============================================================================
set -euo pipefail

usage() { echo "usage: bootstrap.sh <devbox|user|server>" >&2; exit 2; }
[ $# -eq 1 ] || usage
ROLE=$1
case "$ROLE" in devbox | user | server) ;; *) usage ;; esac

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

# --- 0. Prerequisites (the plan needs jq) ---------------------------------------
apt_ensure jq curl ca-certificates unzip

PLAN=$(bash "$LIB/plan.sh" "$ROLE") || die "cannot read the install plan"
# planned <kind>: the first field after the kind, one line per planned action
planned() { awk -F'\t' -v k="$1" '$1 == k { print $2 }' <<< "$PLAN"; }

# --- 1. apt packages ------------------------------------------------------------
mapfile -t APT_IDS < <(planned apt)
# setcap, for a release binary that carries capabilities (bandwhich)
awk -F'\t' '$1 == "release" && $9 != "-" { found = 1 } END { exit !found }' <<< "$PLAN" && APT_IDS+=(libcap2-bin)
apt_ensure "${APT_IDS[@]}"

# --- 1b. Vendor apt repositories --------------------------------------------------
# Tools the distro does not package, or packages too old, come from their
# vendor's repository: its signing key (sha256-pinned) in keyrings/, a deb822
# sources file signed by it, then the package. A tool whose distro package
# (replaces) is installed is left alone: removing it could take more with it
# (docker-cli takes docker.io, the engine). A repository whose URI another
# sources file already lists keeps the owner's setup, since apt refuses two
# entries for one URI with different keys. Each sources file names this
# machine's architecture: with a foreign one enabled (i386 for Steam or Wine),
# apt would otherwise ask every vendor for it and note that most have none.
APT_DIR=${NOWHERE_APT_DIR:-/etc/apt}
DPKG_ARCH=$(dpkg --print-architecture 2> /dev/null || true)
repo_listed() {
    local f
    for f in "$APT_DIR"/sources.list "$APT_DIR"/sources.list.d/*; do
        { [ -f "$f" ] && [ "$f" != "$1" ]; } || continue
        grep -qF -- "${2%/}" "$f" && return 0
    done
    return 1
}
# write_sources <file>: the deb822 sources file for the current tool
write_sources() {
    {
        echo "Types: deb"
        echo "URIs: $uris"
        echo "Suites: $suites"
        [ "$comps" = - ] || echo "Components: $comps"
        [ -z "$DPKG_ARCH" ] || echo "Architectures: $DPKG_ARCH"
        echo "Signed-By: $keyring"
    } > "$1"
}
while IFS=$'\t' read -r _ tool pkg key_url key_sha uris suites comps replaces debconf; do
    src=$APT_DIR/sources.list.d/nowhere-$tool.sources
    # Installed already: bring the sources file Nowhere wrote for it up to date
    # (an older bootstrap's lacks Architectures) with the keyring it names, and
    # download nothing. Any other install is left alone.
    if dpkg -s "$pkg" > /dev/null 2>&1; then
        { [ -f "$src" ] && [ "$uris" != - ]; } || continue
        keyring=$(sed -n 's/^Signed-By: //p' "$src")
        [ -n "$keyring" ] || continue
        write_sources "$TMP/$tool.sources"
        if ! cmp -s "$TMP/$tool.sources" "$src"; then
            $SUDO install -m 644 "$TMP/$tool.sources" "$src"
            step "updated the $tool apt repository ($src)"
        fi
        continue
    fi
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
        nowhere_fetch_verified "$key_url" "$key_sha" "$TMP/$tool.key" || die "$tool: no signing key, so no apt repository"
        ext=gpg
        grep -q -- '-----BEGIN PGP PUBLIC KEY BLOCK-----' "$TMP/$tool.key" && ext=asc
        keyring=$APT_DIR/keyrings/nowhere-$tool.$ext
        write_sources "$TMP/$tool.sources"
        if ! $SUDO cmp -s "$TMP/$tool.key" "$keyring" || ! $SUDO cmp -s "$TMP/$tool.sources" "$src"; then
            $SUDO install -D -m 644 "$TMP/$tool.key" "$keyring"
            $SUDO install -D -m 644 "$TMP/$tool.sources" "$src"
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
bash "$LIB/pins.sh" "$ROLE" --strict || die "could not bring every pin into place"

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
    # The banner follows the bootstrapping user's theme: the hook passes their
    # theme/server-motd.toml with --colors when it exists. Root only reads it
    # as data: server-motd parses it as TOML and takes #rrggbb values (ADR 0018).
    MOTD_COLORS=$CONFIG_DIR/theme/server-motd.toml
    case "$MOTD_COLORS" in *"'"*) die "home path must not contain a single quote" ;; esac
    printf '#!/bin/sh\nPATH=/usr/local/bin:/usr/bin:/bin\n[ -x '"'%s'"' ] || exit 0\n[ -f '"'%s'"' ] && exec '"'%s'"' --colors '"'%s'"'\nexec '"'%s'"'\n' \
        "$MOTD_BIN" "$MOTD_COLORS" "$MOTD_BIN" "$MOTD_COLORS" "$MOTD_BIN" > "$TMP/50-server-motd"
    if ! $SUDO cmp -s "$TMP/50-server-motd" "$MOTD_DIR/50-server-motd"; then
        $SUDO install -D -m 755 "$TMP/50-server-motd" "$MOTD_DIR/50-server-motd"
        step "wrote $MOTD_DIR/50-server-motd"
    fi
fi

# --- 5. Stub -----------------------------------------------------------------
STUB="# Nowhere stub (written by bootstrap.sh). Logic lives in the clone.
export NOWHERE_ROLE='$ROLE'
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

# --- 7. Secrets hook ---------------------------------------------------------
# Only a git clone can commit, so a copied folder has nothing to guard.
if [ -e "$REPO_ROOT/.git" ]; then
    git -C "$REPO_ROOT" config core.hooksPath .githooks || die "git config core.hooksPath failed"
else
    step "no .git in $REPO_ROOT (a copied folder): secrets hook skipped"
fi

# --- 8. Login shell ----------------------------------------------------------
# The profile only runs in zsh, so the account's login shell must be zsh. A
# terminal that is already open keeps its shell: the change shows in new
# logins (on a desktop, log out and back in).
ZSH_PATH=$(command -v zsh || true)
LOGIN_SHELL=$(getent passwd "$(id -un)" | cut -d: -f7 || true)
if [ -n "$ZSH_PATH" ] && [ "$LOGIN_SHELL" != "$ZSH_PATH" ]; then
    step "setting the login shell to $ZSH_PATH"
    $SUDO chsh -s "$ZSH_PATH" "$(id -un)" || echo "bootstrap: could not change the login shell; run chsh -s $ZSH_PATH" >&2
fi

step "bootstrap complete ($ROLE)"
echo "Welcome to Nowhere."
