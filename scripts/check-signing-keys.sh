#!/usr/bin/env bash
# =============================================================================
#  check-signing-keys.sh [--tools FILE]
#
#  Checks every vendor apt repository's live signing key against its pinned
#  fingerprints in shared/tools.json, as bootstrap does (bootstrap/lib/signer.sh).
#  Fails when a key does not match, or when none of a vendor's keys can sign
#  for another 30 days. An expired key beside a good one is fine: vendors keep
#  the old one in the file while they change over. Changes nothing; CI runs it
#  weekly (.github/workflows/signing-keys.yml). Needs gpg, jq and curl.
# =============================================================================
set -euo pipefail
REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
TOOLS=$REPO_ROOT/shared/tools.json
case "${1:-}" in
    "") ;;
    --tools) TOOLS=${2:?} ;;
    *) echo "usage: check-signing-keys.sh [--tools FILE]" >&2; exit 2 ;;
esac
# shellcheck source=bootstrap/lib/signer.sh
. "$REPO_ROOT/bootstrap/lib/signer.sh"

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

# One line per key URL and its pins: tools that share a key are checked together.
LIST=$(jq -r '[.tools[] | select(.aptRepo) | .name as $n | .aptRepo as $r
        | (if ($r.signer.url | contains("{distro}")) then ("debian", "ubuntu") else "" end) as $d
        | { n: $n, u: ($r.signer.url | gsub("\\{version\\}"; $r.version // "") | gsub("\\{distro\\}"; $d)),
            f: ($r.signer.fingerprints | join(",")) }]
    | group_by([.u, .f])[] | [(map(.n) | join(",")), .[0].u, .[0].f] | @tsv' "$TOOLS")
[ -n "$LIST" ] || { echo "no signing keys in $TOOLS" >&2; exit 1; }

while IFS=$'\t' read -r tools url want; do
    if ! err=$(nowhere_fetch_signer "$url" "$want" "$TMP/key.gpg" 2>&1); then
        bad "$tools" "$err"
        continue
    fi
    until=$(signs_until "$TMP/key.gpg")
    if [ -z "$until" ]; then
        bad "$tools" "every signing key at $url has expired or been revoked"
    elif [ "$until" = never ]; then
        echo "ok   $tools: $url (no expiry)"
    elif [ "$until" -le "$SOON" ]; then
        bad "$tools" "the signing key at $url expires on $(date -u -d "@$until" +%F)"
    else
        echo "ok   $tools: $url (expires $(date -u -d "@$until" +%F))"
    fi
done <<< "$LIST"
exit "$FAILED"
