#!/usr/bin/env bash
# uv, which manages Python, through its maker's own installer. Skipped when uv
# is already there; update-system keeps it current.
# shellcheck disable=SC2317,SC2329  # functions that run calls by name
set -euo pipefail
# shellcheck source=setup/linux/helpers/common.sh
. "$(dirname "$0")/../helpers/common.sh"

command -v uv > /dev/null 2>&1 && exit 0
install_uv() { curl -fsSL -o "$TMP/uv-install.sh" https://astral.sh/uv/install.sh && sh "$TMP/uv-install.sh"; }
run "Installing uv" install_uv || exit 1
command -v uv > /dev/null 2>&1 || die "uv is not on PATH after its installer ran"
