#!/usr/bin/env bash
# =============================================================================
#  download.sh: verified downloads (sourced, never run). Fetch.ps1 is its twin.
#
#  nowhere_fetch_verified <url> <sha256> <dest>
#    Downloads <url> to <dest> and checks it against the pinned <sha256>.
#    Returns 0 with the file in place, or 1 with <dest> removed and one line
#    on stderr:
#      download failed: <url>
#      sha256 mismatch for <url> (expected <sha256>, got <actual>)
#
#  NOWHERE_DOWNLOAD_MIRROR (the tests set it): a directory of files named by
#  their sha256. The file is copied from <mirror>/<sha256> instead of the
#  network and still checked; a missing one is a failed download. Each fetch
#  appends <url> to <mirror>/fetched.log.
# =============================================================================

nowhere_fetch_verified() {
    local url=$1 want=$2 dest=$3 got
    if [ -n "${NOWHERE_DOWNLOAD_MIRROR:-}" ]; then
        { echo "$url" >> "$NOWHERE_DOWNLOAD_MIRROR/fetched.log"; } 2> /dev/null || true
        cp "$NOWHERE_DOWNLOAD_MIRROR/$want" "$dest" 2> /dev/null
    else
        curl -fsSL --retry 2 -o "$dest" "$url" 2> /dev/null
    fi || { rm -f "$dest"; echo "download failed: $url" >&2; return 1; }
    got=$(sha256sum "$dest" | cut -d' ' -f1)
    if [ "$got" != "$want" ]; then
        rm -f "$dest"
        echo "sha256 mismatch for $url (expected $want, got $got)" >&2
        return 1
    fi
}
