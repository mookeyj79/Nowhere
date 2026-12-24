#!/usr/bin/env bash
# Server only: the login banner. Seeds server-motd's config, owner-only, when
# there is none, and writes the hook in /etc/update-motd.d that runs it at login.
# The zsh profile never prints it: that would show it twice.
set -euo pipefail
# shellcheck source=setup/linux/helpers/common.sh
. "$(dirname "$0")/../helpers/common.sh"
MOTD_DIR=${NOWHERE_MOTD_DIR:-/etc/update-motd.d}
MOTD_CONFIG=${NOWHERE_MOTD_CONFIG_DIR:-/etc/server-motd}/config.toml
PROGRAM=${NOWHERE_UVTOOL_BIN_DIR:-/usr/local/bin}/server-motd

$SUDO test -x "$PROGRAM" || die "server-motd not found at $PROGRAM after install"
if ! $SUDO test -e "$MOTD_CONFIG"; then
    $SUDO install -D -m 600 "$CONFIG/server-motd.toml.example" "$MOTD_CONFIG"
    say "Wrote $MOTD_CONFIG, readable only by root"
fi

# Login hooks run with almost no environment, so it names the program by its full
# path. It exits quietly when the program is gone: a login must never break.
cat > "$TMP/hook" << HOOK
#!/bin/sh
PATH=/usr/local/bin:/usr/bin:/bin
[ -x '$PROGRAM' ] || exit 0
exec '$PROGRAM'
HOOK
if ! $SUDO cmp -s "$TMP/hook" "$MOTD_DIR/50-server-motd"; then
    $SUDO install -D -m 755 "$TMP/hook" "$MOTD_DIR/50-server-motd"
    say "Wrote $MOTD_DIR/50-server-motd"
fi
