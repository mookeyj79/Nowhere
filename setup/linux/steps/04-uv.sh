#!/usr/bin/env bash
# uv, which manages Python, through its maker's own installer. Skipped when uv
# is already there; update-system keeps it current.
set -euo pipefail
# shellcheck source=setup/linux/helpers/common.sh
. "$(dirname "$0")/../helpers/common.sh"

command -v uv > /dev/null 2>&1 && exit 0
step "installing uv (official installer)"
curl -fsSL -o "$TMP/uv-install.sh" https://astral.sh/uv/install.sh || die "uv installer download failed"
sh "$TMP/uv-install.sh"
command -v uv > /dev/null 2>&1 || die "uv is not on PATH after its installer ran"
