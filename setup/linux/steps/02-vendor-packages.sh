#!/usr/bin/env bash
# Tools whose own vendor packages them for apt (gh, VS Code, PowerShell, and
# kubectl and the Docker CLI with the infrastructure tools), because the distro
# has no package or an old one. For each: check the vendor's signing key against
# the fingerprint in tools.json, add the vendor's repository, install the package.
#
# git is the distro's on most machines. Where that one is too old for gh, the Git
# project's takes over from it (ADR 0033).
#
# First, the repositories an earlier run added are refreshed: an expired key in
# one would make every apt-get update after this fail.
#
# A key that can't be downloaded or doesn't match skips that tool alone. Setup
# finishes everything else, then says why (ADR 0026).
set -euo pipefail
# shellcheck source=setup/linux/helpers/common.sh
. "$(dirname "$0")/../helpers/common.sh"
# shellcheck source=setup/linux/helpers/apt-repositories.sh
. "$HELPERS/apt-repositories.sh"

# skip <tool> <reason>: setup prints the reasons at the end
skip() {
    echo "$1" >> "$RUN_DIR/skipped-tools"
    echo "$2" >> "$RUN_DIR/skipped-reasons"
}

nowhere_refresh_repos || for reason in "${REPO_PROBLEMS[@]}"; do skip - "$reason"; done

# distro_package_of <a,b,c>: which of these distro packages is installed, if any
distro_package_of() {
    local package
    for package in ${1//,/ }; do
        if dpkg -s "$package" > /dev/null 2>&1; then echo "$package"; return; fi
    done
}

tools=$(tools_from vendor-package) || die "cannot read the tool list"
while IFS=$'\t' read -r _ tool package key_url fingerprints uris suites components replaces answers upgrades; do
    [ -n "$tool" ] || continue
    nowhere_vendor_done "$tool" "$package" "$uris" "$upgrades" && continue

    # Removing the distro's package could take more with it (docker-cli takes
    # docker.io, the engine), so it stays.
    distro_package=$(distro_package_of "${replaces#-}")
    if [ -n "$distro_package" ]; then
        say "$tool: keeping the distro's $distro_package"
        continue
    fi
    [ "$uris" != - ] || die "$tool: no apt repository for this distro (supported: Debian, Ubuntu, Linux Mint)"

    # A repository you added yourself is used as it is: apt refuses two entries
    # for one address with different keys.
    if ! nowhere_repo_listed "$tool" "$uris"; then
        command -v gpg > /dev/null 2>&1 || apt_install gpg
        if ! error=$(nowhere_fetch_signer "$key_url" "$fingerprints" "$TMP/$tool.key" 2>&1); then
            if [ "$upgrades" = yes ]; then
                skip "$tool" "$tool stays at the distro's version: $error$(nowhere_signer_hint "$tool" "$error")"
                warn "$tool: no trusted signing key, so it stays at the distro's version"
                apt_install "$package"
                continue
            fi
            skip "$tool" "$tool not installed: $error$(nowhere_signer_hint "$tool" "$error")"
            warn "$tool: no trusted signing key, so it is skipped"
            continue
        fi
        written=0
        nowhere_write_repo "$tool" "$TMP/$tool.key" "$uris" "$suites" "$components" || written=$?
        [ "$written" -ne 2 ] || die "$tool: could not write its apt repository under $APT_DIR"
        if [ "$written" -eq 0 ]; then
            say "Added the $tool apt repository"
            rm -f "$RUN_DIR/apt-updated"
        fi
    fi

    # Answers to the questions the package would ask: VS Code asks whether to
    # add Microsoft's repository, which is already there.
    if [ "$answers" != - ]; then
        tr ';' '\n' <<< "$answers" | $SUDO debconf-set-selections || die "$tool: debconf-set-selections failed"
    fi
    if [ "$upgrades" = yes ]; then apt_upgrade "$package"; else apt_install "$package"; fi
done <<< "$tools"
