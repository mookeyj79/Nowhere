#!/usr/bin/env bash
# =============================================================================
#  pins.sh <devbox|user|server> [--strict]
#
#  Brings a Linux machine to the pins in its plan (plan.sh):
#    release   binaries at their pinned version and sha256, into ~/.local/bin,
#              with their file capabilities (bandwhich's) via sudo setcap
#    python    uv's Python at the pinned minor version, as the default python
#              and python3 (links in ~/.local/bin)
#    uvtool    uv tools at their pinned spec, machine-wide
#    plugin    zsh plugins at their pinned SHA, in ~/.local/share/nowhere/plugins
#    module    PowerShell modules at exactly their pinned version, for the
#              user, through pwsh (module-pin.ps1; a Linux DevBox only)
#              (none when NOWHERE_SKIP_MODULES is set: bootstrap could not
#              install pwsh and reports that itself)
#  Anything already at its pin is left alone, so it is safe to run any number
#  of times. bootstrap.sh runs it with --strict (stop at the first failure);
#  update-system runs it without (report each failure, carry on, exit 1 at the end).
#
#  uv tools are installed machine-wide and root-owned via sudo: server-motd
#  runs from a root update-motd.d hook, which must never execute a file the
#  user can write. NOWHERE_UVTOOL_DIR and NOWHERE_UVTOOL_BIN_DIR move them
#  (the sandbox tests use these).
# =============================================================================
set -uo pipefail

usage() { echo "usage: pins.sh <devbox|user|server> [--strict]" >&2; exit 2; }
[ $# -ge 1 ] || usage
ROLE=$1; shift
case "$ROLE" in devbox | user | server) ;; *) usage ;; esac
STRICT=false
case "${1:-}" in --strict) STRICT=true ;; "") ;; *) usage ;; esac

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=bootstrap/lib/uvtool-pin.sh
. "$HERE/uvtool-pin.sh"
# shellcheck source=bootstrap/lib/fetch.sh
. "$HERE/fetch.sh"
BIN_DIR=$HOME/.local/bin
PLUGIN_DIR=$HOME/.local/share/nowhere/plugins
UVTOOL_DIR=${NOWHERE_UVTOOL_DIR:-/opt/nowhere/uv-tools}
UVTOOL_BIN_DIR=${NOWHERE_UVTOOL_BIN_DIR:-/usr/local/bin}
FAILED=0

step() { echo "==> $*"; }
# Strict: stop here. Otherwise: report, remember, and let the caller move on.
fail() {
    echo "pins: $*" >&2
    $STRICT && exit 1
    FAILED=1
}

SUDO=""
[ "$(id -u)" -eq 0 ] || SUDO=sudo
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# --- release binaries -----------------------------------------------------------
# Skipped when the installed binary already reports the pinned version. The
# capabilities are checked either way: a replaced binary (a new pin, or one
# put back) has lost them.
pin_release() {
    local name=$1 version=$2 vargs=$7 caps=$8 have
    # shellcheck disable=SC2086  # versionArgs is a space-separated argument list
    have=$("$BIN_DIR/$name" $vargs 2>&1 || true)
    if ! printf '%s\n' "$have" | grep -qE "(^|[^0-9.])${version//./\.}([^0-9.]|\$)"; then
        fetch_release "$@" || return
    fi
    [ "$caps" = - ] || pin_caps "$name" "$caps"
}
fetch_release() {
    local name=$1 version=$2 url=$3 want=$4 archive=$5 member=$6
    [ "$url" != - ] || { fail "no pinned $name release binary for $(uname -m)"; return 1; }
    step "installing $name $version (release binary)"
    mkdir -p "$TMP/$name"
    nowhere_fetch_verified "$url" "$want" "$TMP/$name.$archive" || { fail "$name $version not installed"; return 1; }
    case "$archive" in
        none) { mkdir -p "$TMP/$name/$(dirname "$member")" && mv "$TMP/$name.$archive" "$TMP/$name/$member"; } || { fail "cannot stage $name binary"; return 1; } ;;
        tar.gz) tar -xzf "$TMP/$name.$archive" -C "$TMP/$name" "$member" || { fail "cannot extract $member from $name archive"; return 1; } ;;
        zip) unzip -oq "$TMP/$name.$archive" "$member" -d "$TMP/$name" || { fail "cannot extract $member from $name archive"; return 1; } ;;
        *) fail "unknown archive type $archive for $name"; return 1 ;;
    esac
    mkdir -p "$BIN_DIR"
    install -m 755 "$TMP/$name/$member" "$BIN_DIR/$name" || { fail "cannot install $name into $BIN_DIR"; return 1; }
}
# pin_caps <name> <caps>: grant the capabilities when the binary lacks them
# (setcap -v checks without root). Run as the user, the tool then sees what it
# needs without sudo, whose secure_path would not find ~/.local/bin anyway.
pin_caps() {
    local name=$1 caps=$2 setcap
    setcap=$(PATH="$PATH:/usr/sbin:/sbin" command -v setcap) || { fail "setcap not found, so $name cannot get its capabilities (install libcap2-bin)"; return; }
    "$setcap" -v "$caps" "$BIN_DIR/$name" > /dev/null 2>&1 && return 0
    step "granting $name its capabilities ($caps)"
    $SUDO "$setcap" "$caps" "$BIN_DIR/$name" || fail "setcap failed for $name"
}

# --- uv tools -------------------------------------------------------------------
uv_system_tool() {
    # sudo's secure_path hides ~/.local/bin, so hand it uv by absolute path.
    $SUDO env "UV_TOOL_DIR=$UVTOOL_DIR" "UV_TOOL_BIN_DIR=$UVTOOL_BIN_DIR" "$(command -v uv)" tool "$@"
}
# uv_pinned <spec> <listing>: uvtool-pin.sh, also checked against the real uv
# by tests/uvtools-smoke.sh.
pin_uvtool() {
    local name=$1 spec=$2 listed
    if ! command -v uv > /dev/null 2>&1; then
        if $STRICT; then fail "uv not found; cannot install $name"; else echo "uv not found, skipping $name (run bootstrap)"; fi
        return
    fi
    listed=$(uv_system_tool list --show-version-specifiers 2> /dev/null || true)
    uv_pinned "$spec" "$listed" && return 0
    step "installing $spec (uv tool, system-wide)"
    uv_system_tool install "$spec" || fail "uv tool install $name failed"
}

# --- Python -----------------------------------------------------------------------
# uv's managed Python, linked as python, python3 and python<minor> in ~/.local/bin.
# Skipped when python3 there already is that minor version; update-system moves it to
# the newest patch (uv python upgrade). --default is still a uv preview feature,
# so it is opted into by name instead of printing a warning.
pin_python() {
    local version=$1
    if ! command -v uv > /dev/null 2>&1; then
        if $STRICT; then fail "uv not found; cannot install Python $version"; else echo "uv not found, skipping Python $version (run bootstrap)"; fi
        return
    fi
    case "$("$BIN_DIR/python3" --version 2> /dev/null)" in "Python $version" | "Python $version".*) return 0 ;; esac
    step "installing Python $version (uv, default python and python3)"
    uv python install "$version" --default --preview-features python-install-default || fail "uv python install $version failed"
}

# --- zsh plugins ----------------------------------------------------------------
pin_plugin() {
    local name=$1 repo=$2 sha=$3 dir=$PLUGIN_DIR/$1
    if [ -d "$dir/.git" ] && [ "$(git -C "$dir" rev-parse HEAD 2> /dev/null)" = "$sha" ]; then return 0; fi
    step "plugin $name @ ${sha:0:12}"
    mkdir -p "$PLUGIN_DIR"
    if [ ! -d "$dir/.git" ]; then
        git clone --quiet "$repo" "$dir" || { fail "clone failed: $name"; return; }
    fi
    git -C "$dir" cat-file -e "$sha^{commit}" 2> /dev/null || git -C "$dir" fetch --quiet origin
    git -C "$dir" -c advice.detachedHead=false checkout --quiet "$sha" || fail "checkout failed: $name"
}

# --- PowerShell modules -----------------------------------------------------------
pin_module() {
    local name=$1 version=$2
    if ! command -v pwsh > /dev/null 2>&1; then
        if $STRICT; then fail "pwsh not found; cannot install module $name"; else echo "pwsh not found, skipping module $name (run bootstrap)"; fi
        return
    fi
    pwsh -NoProfile -NonInteractive -File "$HERE/module-pin.ps1" "$name" "$version" || fail "module $name $version not installed"
}
# --- main -----------------------------------------------------------------------
command -v jq > /dev/null 2>&1 || { fail "jq not found (run bootstrap)"; exit 1; }
PLAN=$(bash "$HERE/plan.sh" "$ROLE") || { fail "cannot read the install plan"; exit 1; }
HAVE_GIT=true
command -v git > /dev/null 2>&1 || HAVE_GIT=false

while IFS=$'\t' read -r kind a b c d e f g h; do
    case "$kind" in
        release) pin_release "$a" "$b" "$c" "$d" "$e" "$f" "$g" "$h" ;;
        python) pin_python "$a" ;;
        uvtool) pin_uvtool "$a" "$b" ;;
        module) [ -n "${NOWHERE_SKIP_MODULES:-}" ] || pin_module "$a" "$b" ;;
        plugin)
            if $HAVE_GIT; then pin_plugin "$a" "$b" "$c"; else fail "git not found, skipping plugin $a"; fi ;;
    esac
done <<< "$PLAN"

exit "$FAILED"
