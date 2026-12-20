#!/usr/bin/env bash
# =============================================================================
#  locale.sh <devbox|user|server>
#
#  Sets the machine's timezone and default locale. Safe to re-run: each part
#  checks first and changes nothing when already right.
#
#    timezone  America/Chicago on a devbox or user machine, Etc/UTC on a
#              server: /etc/localtime linked to the zone in tzdata, and
#              /etc/timezone rewritten where the distro keeps one (Ubuntu,
#              Mint). Written directly rather than through timedatectl, so it
#              also works without systemd. Skipped in WSL, which sets the
#              distro's zone from Windows at every start.
#    locale    en_US.UTF-8 on every role: enabled in /etc/locale.gen and
#              built with locale-gen when `locale -a` lacks it, then set as
#              LANG in /etc/default/locale (other LC_* lines are kept). New
#              logins pick it up.
#
#  Needs the tzdata and locales packages (bootstrap installs both first).
#  NOWHERE_ETC_DIR and NOWHERE_ZONEINFO_DIR move /etc and /usr/share/zoneinfo
#  for the sandbox tests.
# =============================================================================
set -euo pipefail

ROLE=${1:?usage: locale.sh <devbox|user|server>}
ETC=${NOWHERE_ETC_DIR:-/etc}
ZONEINFO=${NOWHERE_ZONEINFO_DIR:-/usr/share/zoneinfo}
LOCALE=en_US.UTF-8
case "$ROLE" in
    devbox | user) ZONE=America/Chicago ;;
    server) ZONE=Etc/UTC ;;
    *) echo "usage: locale.sh <devbox|user|server>" >&2; exit 2 ;;
esac

SUDO=""
[ "$(id -u)" -eq 0 ] || SUDO=sudo
step() { echo "==> $*"; }
die() { echo "locale.sh: $*" >&2; exit 1; }

# --- Timezone -----------------------------------------------------------------
if [ -n "${WSL_DISTRO_NAME:-}${WSL_INTEROP:-}" ]; then
    step "timezone: WSL follows the Windows timezone, left alone"
else
    [ -e "$ZONEINFO/$ZONE" ] || die "no $ZONEINFO/$ZONE (is tzdata installed?)"
    if [ "$(readlink -f "$ETC/localtime" 2> /dev/null || true)" != "$(readlink -f "$ZONEINFO/$ZONE")" ]; then
        $SUDO ln -sfn "$ZONEINFO/$ZONE" "$ETC/localtime"
        step "set the timezone to $ZONE"
    fi
    if [ -f "$ETC/timezone" ] && [ "$(cat "$ETC/timezone")" != "$ZONE" ]; then
        echo "$ZONE" | $SUDO tee "$ETC/timezone" > /dev/null
    fi
fi

# --- Locale -------------------------------------------------------------------
# locale -a spells it en_US.utf8 (glibc normalizes the codeset name).
if ! locale -a 2> /dev/null | grep -qix 'en_US\.utf-\?8'; then
    GEN=$ETC/locale.gen
    if ! grep -qx "$LOCALE UTF-8" "$GEN" 2> /dev/null; then
        if grep -qx "# *$LOCALE UTF-8" "$GEN" 2> /dev/null; then
            $SUDO sed -i "s/^# *$LOCALE UTF-8\$/$LOCALE UTF-8/" "$GEN"
        else
            echo "$LOCALE UTF-8" | $SUDO tee -a "$GEN" > /dev/null
        fi
    fi
    step "generating the $LOCALE locale"
    # --keep-existing: build only what is missing, never drop what is there
    $SUDO locale-gen --keep-existing > /dev/null || die "locale-gen failed"
fi
DEFAULT=$ETC/default/locale
if ! grep -qxE "LANG=\"?$LOCALE\"?" "$DEFAULT" 2> /dev/null; then
    {
        grep -v '^LANG=' "$DEFAULT" 2> /dev/null || true
        echo "LANG=$LOCALE"
    } > "${TMPDIR:-/tmp}/nowhere-locale.$$"
    $SUDO install -D -m 644 "${TMPDIR:-/tmp}/nowhere-locale.$$" "$DEFAULT"
    rm -f "${TMPDIR:-/tmp}/nowhere-locale.$$"
    step "set the default locale to $LOCALE (new logins)"
fi
