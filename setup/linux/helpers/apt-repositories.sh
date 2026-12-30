#!/usr/bin/env bash
# =============================================================================
#  apt-repositories.sh: the vendor apt repositories Nowhere adds (sourced, never
#  run). The vendor-packages step adds and refreshes them, update-system
#  refreshes them. Callers source messages.sh and
#  define SUDO first.
#
#  A repository is two root-owned files under /etc/apt (NOWHERE_APT_DIR):
#    keyrings/nowhere-<tool>.gpg          its signing keys, checked by signing-keys.sh
#    sources.list.d/nowhere-<tool>.sources
#
#  nowhere_write_repo <tool> <checked keyring> <uris> <suites> <components>
#    Puts both files in place. Returns 0 when it changed either, 1 when both
#    were right already, 2 when a file could not be written.
#
#  nowhere_repo_listed <tool> <uris>
#    Is the address already in a sources file other than Nowhere's own for the tool?
#
#  nowhere_vendor_done <tool> <package> <uris> <upgrades>
#    Is there nothing left to do for the tool? Its package is installed and, when
#    the vendor's takes over from the distro's (upgrades is yes), the repository
#    is there too: from then on apt upgrades it.
#
#  nowhere_refresh_repos
#    Brings every repository Nowhere added to what the manifest says and the
#    vendor serves now: a renewed key, a moved pin, a new distro release. The
#    .sources file is what marks one as Nowhere's; the owner's own repositories
#    are never touched. A key that does not pass leaves both files as they are.
#    Sets REPO_PROBLEMS, one entry per repository not refreshed; returns 1 if any.
# =============================================================================
# shellcheck source=setup/linux/helpers/signing-keys.sh
. "$(dirname "${BASH_SOURCE[0]}")/signing-keys.sh"
APT_DIR=${NOWHERE_APT_DIR:-/etc/apt}
DPKG_ARCH=$(dpkg --print-architecture 2> /dev/null || true)

nowhere_write_repo() {
    local tool=$1 key=$2 uris=$3 suites=$4 comps=$5 new rc=1
    local keyring=$APT_DIR/keyrings/nowhere-$tool.gpg src=$APT_DIR/sources.list.d/nowhere-$tool.sources
    new=$(mktemp) || return 2
    {
        echo "Types: deb"
        echo "URIs: $uris"
        echo "Suites: $suites"
        [ "$comps" = - ] || echo "Components: $comps"
        [ -z "$DPKG_ARCH" ] || echo "Architectures: $DPKG_ARCH"
        echo "Signed-By: $keyring"
    } > "$new"
    # The key first: a sources file must never name a keyring that is not there.
    if ! $SUDO cmp -s "$key" "$keyring"; then
        $SUDO install -D -m 644 "$key" "$keyring" || { rm -f "$new"; return 2; }
        rc=0
    fi
    if ! $SUDO cmp -s "$new" "$src"; then
        $SUDO install -D -m 644 "$new" "$src" || { rm -f "$new"; return 2; }
        rc=0
    fi
    rm -f "$new"
    # before ADR 0026 an armored key was installed as it came, as .asc
    [ ! -e "$APT_DIR/keyrings/nowhere-$tool.asc" ] || $SUDO rm -f "$APT_DIR/keyrings/nowhere-$tool.asc"
    return "$rc"
}

nowhere_repo_listed() {
    local file own=$APT_DIR/sources.list.d/nowhere-$1.sources
    for file in "$APT_DIR"/sources.list "$APT_DIR"/sources.list.d/*; do
        { [ -f "$file" ] && [ "$file" != "$own" ]; } || continue
        grep -qF -- "${2%/}" "$file" && return 0
    done
    return 1
}

nowhere_vendor_done() {
    dpkg -s "$2" > /dev/null 2>&1 || return 1
    [ "$4" != yes ] || [ -e "$APT_DIR/sources.list.d/nowhere-$1.sources" ] || nowhere_repo_listed "$1" "$3"
}

nowhere_install_gpg() {
    $SUDO apt-get install -y gpg || { $SUDO apt-get update; $SUDO apt-get install -y gpg; }
}

nowhere_refresh_repos() {
    local lib plan tool url fprs uris suites comps key err rc
    REPO_PROBLEMS=()
    compgen -G "$APT_DIR/sources.list.d/nowhere-*.sources" > /dev/null || return 0
    lib=$(dirname "${BASH_SOURCE[0]}")
    if ! command -v gpg > /dev/null 2>&1; then
        run "Installing gpg" nowhere_install_gpg ||
            { REPO_PROBLEMS+=("gpg could not be installed, so no signing key was checked"); return 1; }
    fi
    # Every tool with a repository, whatever this machine's role, desktop or
    # infrastructure answer is now.
    plan=$(NOWHERE_GUI=1 NOWHERE_INFRASTRUCTURE=1 bash "$lib/tool-list.sh" devbox) || { REPO_PROBLEMS+=("cannot read the tool list"); return 1; }
    key=$(mktemp) || { REPO_PROBLEMS+=("cannot make a temporary file"); return 1; }
    while IFS=$'\t' read -r _ tool _ url fprs uris suites comps _; do
        { [ -e "$APT_DIR/sources.list.d/nowhere-$tool.sources" ] && [ "$uris" != - ]; } || continue
        if ! err=$(nowhere_fetch_signer "$url" "$fprs" "$key" 2>&1); then
            REPO_PROBLEMS+=("$tool: apt repository not refreshed, its current key kept: $err$(nowhere_signer_hint "$tool" "$err")")
            continue
        fi
        rc=0
        nowhere_write_repo "$tool" "$key" "$uris" "$suites" "$comps" || rc=$?
        case $rc in
            0) say "Refreshed the $tool apt repository" ;;
            1) ;;
            *) REPO_PROBLEMS+=("$tool: could not write its apt repository under $APT_DIR") ;;
        esac
    done < <(awk -F'\t' '$1 == "vendor-package"' <<< "$plan")
    rm -f "$key"
    [ "${#REPO_PROBLEMS[@]}" -eq 0 ]
}
