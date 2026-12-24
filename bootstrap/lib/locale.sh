#!/usr/bin/env bash
# =============================================================================
#  locale.sh
#
#  Makes sure the machine's default locale is a UTF-8 one, which the prompt's
#  icons need. Safe to re-run. A machine already on any UTF-8 locale is left
#  alone; one with none, or with an ASCII or Latin one, gets LANG=C.UTF-8, which every
#  supported distro has built in. Other lines (LC_*) are kept. New logins pick
#  it up. Which language and which timezone are the owner's choice (ADR 0027).
#
#  NOWHERE_ETC_DIR moves /etc for the sandbox tests.
# =============================================================================
set -euo pipefail

DEFAULT=${NOWHERE_ETC_DIR:-/etc}/default/locale
SUDO=""
[ "$(id -u)" -eq 0 ] || SUDO=sudo

if grep -qiE '^LANG=.*\.utf-?8"?$' "$DEFAULT" 2> /dev/null; then exit 0; fi

rest=$(grep -v '^LANG=' "$DEFAULT" 2> /dev/null || true)
$SUDO mkdir -p "$(dirname "$DEFAULT")"
# tee, not a new file: on some systems this is a link to /etc/locale.conf
printf '%s\n' ${rest:+"$rest"} LANG=C.UTF-8 | $SUDO tee "$DEFAULT" > /dev/null
echo "==> set the default locale to C.UTF-8 (new logins)"
