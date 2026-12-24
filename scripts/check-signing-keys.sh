#!/usr/bin/env bash
# =============================================================================
#  check-signing-keys.sh [--tools FILE]
#
#  Checks every vendor apt repository's live signing key against its pinned
#  fingerprints in tools.json, as setup does (setup/linux/helpers/signing-keys.sh),
#  for each distro release in RELEASES. Fails when a key does not match, when
#  none of a vendor's keys can sign for another 30 days, or when the repository
#  itself (its InRelease file) is not signed by one of them. An expired key beside a good one is fine: vendors keep
#  the old one in the file while they change over. Changes nothing; CI runs it
#  weekly (.github/workflows/signing-keys.yml). Needs gpg, gpgv, jq
#  and curl.
# =============================================================================
set -euo pipefail
REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
TOOLS=$REPO_ROOT/tools.json
# The distro releases to check: add one here when Nowhere supports it.
RELEASES="debian:trixie ubuntu:noble ubuntu:resolute"
case "${1:-}" in
    "") ;;
    --tools) TOOLS=${2:?} ;;
    *) echo "usage: check-signing-keys.sh [--tools FILE]" >&2; exit 2 ;;
esac
# shellcheck source=setup/linux/helpers/signing-keys.sh
. "$REPO_ROOT/setup/linux/helpers/signing-keys.sh"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -m 700 "$TMP/gnupg"
SOON=$(($(date +%s) + 30 * 86400))
FAILED=0
bad() { echo "FAIL $1: $2" >&2; FAILED=1; }

# signs_until <keyring>: the latest expiry (epoch seconds, or never) among the
# keys and subkeys that can sign, or nothing. A subkey lasts no longer than its
# primary; revoked and expired ones (validity r, e) do not count.
signs_until() {
    GNUPGHOME=$TMP/gnupg gpg --batch --no-autostart --show-keys --with-colons "$1" 2> /dev/null | awk -F: '
        $1 == "pub" { dead = ($2 ~ /[re]/); limit = ($7 == "" ? 1e12 : $7) }
        ($1 == "pub" || $1 == "sub") && !dead && $2 !~ /[re]/ && $12 ~ /s/ {
            t = ($7 == "" ? 1e12 : $7); if (t > limit) t = limit
            if (t > best) best = t
        }
        END { if (best >= 1e12) print "never"; else if (best) printf "%d\n", best }'
}

# fetch_inrelease <url> <dest>: from the mirror (inrelease-<sha256 of url>) or the network
fetch_inrelease() {
    if [ -n "${NOWHERE_DOWNLOAD_MIRROR:-}" ]; then
        cp "$NOWHERE_DOWNLOAD_MIRROR/inrelease-$(printf %s "$1" | sha256sum | cut -d' ' -f1)" "$2" 2> /dev/null
    else
        curl -fsSL --retry 2 -o "$2" "$1" 2> /dev/null
    fi
}

# One line per repository, as the plan resolves it: a flat one (kubectl's) is
# the same on every release, and so is any whose URL names no release.
LIST=$(for rel in $RELEASES; do
    NOWHERE_GUI=1 bash "$REPO_ROOT/setup/linux/helpers/tool-list.sh" devbox --arch x64 --distro "${rel%:*}" --codename "${rel#*:}" --tools "$TOOLS"
done | awk -F'\t' '$1 == "vendor-package" { print $2 "\t" $4 "\t" $5 "\t" ($7 == "/" ? $6 "InRelease" : $6 "/dists/" $7 "/InRelease") }' | sort -u)
[ -n "$LIST" ] || { echo "no signing keys in $TOOLS" >&2; exit 1; }

while IFS=$'\t' read -r tool url want repo; do
    if ! err=$(nowhere_fetch_signer "$url" "$want" "$TMP/key.gpg" 2>&1); then
        bad "$tool" "$err"
        continue
    fi
    until=$(signs_until "$TMP/key.gpg")
    if [ -z "$until" ]; then
        bad "$tool" "every signing key at $url has expired or been revoked"
        continue
    elif [ "$until" != never ]; then
        day=$(date -u -d "@$until" +%F)
        [ "$until" -gt "$SOON" ] || { bad "$tool" "the signing key at $url expires on $day"; continue; }
        until=$day
    fi
    if ! fetch_inrelease "$repo" "$TMP/InRelease"; then
        bad "$tool" "download failed: $repo"
    elif sig=$(GNUPGHOME=$TMP/gnupg gpgv --status-fd 1 --keyring "$TMP/key.gpg" "$TMP/InRelease" 2> /dev/null || true); ! grep -q '^\[GNUPG:\] GOODSIG ' <<< "$sig"; then
        bad "$tool" "$repo is not signed by the key at $url (signed by $(awk '$2 == "NO_PUBKEY" || $2 == "ERRSIG" { print $3 }' <<< "$sig" | sort -u | paste -sd, -))"
    else
        echo "ok   $tool: $repo (key expiry: $until)"
    fi
done <<< "$LIST"
exit "$FAILED"
