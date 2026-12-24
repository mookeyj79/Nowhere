#!/usr/bin/env bash
# Tools downloaded from their makers' release pages into ~/.local/bin: starship,
# carapace, eza, hexyl, bandwhich, and on a DevBox gitleaks, helm, tofu and more.
# tools.json names one version of each and the checksum its download must have.
#
# A tool already at its version is left alone, so update-system runs this too. A
# failure is reported and the rest still run; the exit status is then 1.
# shellcheck disable=SC2317,SC2329  # functions that run calls by name
set -uo pipefail
# shellcheck source=setup/linux/helpers/common.sh
. "$(dirname "$0")/../helpers/common.sh"
# shellcheck source=setup/linux/helpers/download.sh
. "$HELPERS/download.sh"

# is_at <name> <version> <arguments that print the version>
is_at() {
    local reported
    # shellcheck disable=SC2086  # a space-separated argument list
    reported=$("$BIN_DIR/$1" $3 2>&1 || true)
    grep -qE "(^|[^0-9.])${2//./\\.}([^0-9.]|\$)" <<< "$reported"
}

# Fails with the reason as its output, which run shows.
# install_tool <name> <version> <url> <sha256> <archive type> <path of the program in it>
install_tool() {
    local name=$1 version=$2 url=$3 sha256=$4 archive=$5 member=$6
    local file=$TMP/$name.$archive unpacked=$TMP/$name
    [ "$url" != - ] || { echo "no pinned $name release binary for $(uname -m)"; return 1; }
    mkdir -p "$unpacked/$(dirname "$member")" "$BIN_DIR"
    nowhere_fetch_verified "$url" "$sha256" "$file" || return 1
    case "$archive" in
        none) mv "$file" "$unpacked/$member" ;;
        tar.gz) tar -xzf "$file" -C "$unpacked" "$member" ;;
        zip) unzip -oq "$file" "$member" -d "$unpacked" ;;
        *) echo "unknown archive type $archive for $name"; return 1 ;;
    esac || { echo "cannot extract $member from the $name download"; return 1; }
    install -m 755 "$unpacked/$member" "$BIN_DIR/$name" || { echo "cannot install $name into $BIN_DIR"; return 1; }
}

# grant <name> <capabilities>: let one program do one thing only root can, so it
# runs without sudo (bandwhich sees network traffic). A replaced file loses them.
grant() {
    local setcap
    apt_install libcap2-bin
    setcap=$(PATH="$PATH:/usr/sbin:/sbin" command -v setcap) || { problem "setcap not found, so $1 cannot get its capabilities"; return; }
    "$setcap" -v "$2" "$BIN_DIR/$1" > /dev/null 2>&1 && return
    run "Granting $1 its capabilities" $SUDO "$setcap" "$2" "$BIN_DIR/$1" || FAILED=1
}

tools=$(tools_from download) || die "cannot read the tool list"
while IFS=$'\t' read -r _ name version url sha256 archive member version_arguments capabilities; do
    if ! is_at "$name" "$version" "$version_arguments"; then
        run "Installing $name $version" install_tool "$name" "$version" "$url" "$sha256" "$archive" "$member" ||
            { FAILED=1; continue; }
    fi
    [ "$capabilities" = - ] || grant "$name" "$capabilities"
done <<< "$tools"
exit "$FAILED"
