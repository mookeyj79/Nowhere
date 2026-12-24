#!/usr/bin/env bash
# DevBox only: the PowerShell modules in powershell/modules.json, each at one
# exact version, for your user.
#
# A module already at its version is left alone, so update-system runs this too.
# A failure is reported and the rest still run; the exit status is then 1.
# shellcheck disable=SC2317,SC2329  # functions that run calls by name
set -uo pipefail
# shellcheck source=setup/linux/helpers/common.sh
. "$(dirname "$0")/../helpers/common.sh"

# PowerShell itself was skipped (vendor-packages), which setup reports at the end
if grep -qx pwsh "$RUN_DIR/skipped-tools" 2> /dev/null; then exit 0; fi

install_module() { pwsh -NoProfile -NonInteractive -File "$HELPERS/install-module.ps1" "$@"; }
modules=$(tools_from powershell-module) || die "cannot read the module list"
while IFS=$'\t' read -r _ name version; do
    [ -n "$name" ] || continue
    command -v pwsh > /dev/null 2>&1 || die "pwsh not found; cannot install module $name"
    rc=0
    install_module "$name" "$version" -Check < /dev/null > /dev/null 2>&1 || rc=$?
    [ "$rc" -ne 100 ] || continue
    run "Installing the PowerShell module $name $version" install_module "$name" "$version" || FAILED=1
done <<< "$modules"
exit "$FAILED"
