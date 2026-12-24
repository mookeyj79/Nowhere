#!/usr/bin/env bash
# What the other steps need: jq, curl, certificates and unzip, and a default
# locale that is UTF-8, which the prompt's icons need. Any UTF-8 locale you
# already have stays. New logins pick a change up.
set -euo pipefail
# shellcheck source=setup/linux/helpers/common.sh
. "$(dirname "$0")/../helpers/common.sh"

apt_install jq curl ca-certificates unzip

file=${NOWHERE_ETC_DIR:-/etc}/default/locale
if ! grep -qiE '^LANG=.*\.utf-?8"?$' "$file" 2> /dev/null; then
    others=$(grep -v '^LANG=' "$file" 2> /dev/null || true)
    $SUDO mkdir -p "$(dirname "$file")"
    # tee, not a new file: on some systems this is a link to /etc/locale.conf
    printf '%s\n' ${others:+"$others"} LANG=C.UTF-8 | $SUDO tee "$file" > /dev/null
    say "Set the default locale to C.UTF-8, for new logins"
fi
