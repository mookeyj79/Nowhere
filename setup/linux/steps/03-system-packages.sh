#!/usr/bin/env bash
# Tools from your distro's own apt packages: zsh, fzf, ripgrep, nano, btop...
set -euo pipefail
# shellcheck source=setup/linux/helpers/common.sh
. "$(dirname "$0")/../helpers/common.sh"

tools=$(tools_from distro-package) || die "cannot read the tool list"
mapfile -t packages < <(cut -f2 <<< "$tools")
apt_install "${packages[@]}"
