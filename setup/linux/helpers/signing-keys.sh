#!/usr/bin/env bash
# =============================================================================
#  signing-keys.sh: apt repository signing keys, checked by fingerprint (sourced,
#  never run; Linux only). Needs gpg and curl.
#
#  nowhere_fetch_signer <url> <fingerprints> <dest>
#    Downloads the key file at <url> and writes the keys in it to <dest> as a
#    binary keyring. Every primary key in the file must be one of the
#    comma-separated <fingerprints>; the file need not hold all of them. A
#    vendor renewing its key keeps the fingerprint, so that passes; a new or
#    extra key does not (ADR 0026). <dest> is exported by gpg from the keys it
#    checked, never copied from the download, so it can hold nothing else.
#    Returns 0 with the keyring in place, or 1 with no <dest> and one line on
#    stderr:
#      download failed: <url>
#      no readable signing key at <url>
#      signing key mismatch for <url> (expected <fingerprints>, got <fingerprints>)
#
#  NOWHERE_DOWNLOAD_MIRROR (the tests set it) works as in download.sh, except that
#  a key file is named signer-<sha256 of its url>, since its contents may change,
#  and its URL is logged to signers.log: keys are fetched on every refresh, pinned
#  downloads only once.
# =============================================================================

# nowhere_primary_fprs: the primary keys' fingerprints in a gpg --with-colons
# listing on stdin, one per line (a subkey's fpr line follows its sub line)
nowhere_primary_fprs() {
    awk -F: '$1 == "pub" { p = 1 } $1 == "sub" { p = 0 } $1 == "fpr" && p { print $10; p = 0 }'
}

# nowhere_signer_hint <tool> <error>: for a mismatch, what to do about it
nowhere_signer_hint() {
    case "$2" in *mismatch*) printf '\n  If the vendor has announced a new key, add its fingerprint to %s'"'"'s "fingerprints" in tools.json.' "$1" ;; esac
}

nowhere_fetch_signer() {
    local url=$1 want=$2 dest=$3 work got fpr bad="" name
    rm -f "$dest"
    work=$(mktemp -d) || return 1
    if [ -n "${NOWHERE_DOWNLOAD_MIRROR:-}" ]; then
        { echo "$url" >> "$NOWHERE_DOWNLOAD_MIRROR/signers.log"; } 2> /dev/null || true
        name=signer-$(printf %s "$url" | sha256sum | cut -d' ' -f1)
        cp "$NOWHERE_DOWNLOAD_MIRROR/$name" "$work/key" 2> /dev/null
    else
        curl -fsSL --retry 2 -o "$work/key" "$url" 2> /dev/null
    fi || { rm -rf "$work"; echo "download failed: $url" >&2; return 1; }

    # A throwaway GNUPGHOME: the user's own keyring is neither read nor changed.
    mkdir -m 700 "$work/gnupg"
    if ! GNUPGHOME=$work/gnupg gpg --batch --quiet --no-autostart --import "$work/key" 2> /dev/null; then
        rm -rf "$work"; echo "no readable signing key at $url" >&2; return 1
    fi
    got=$(GNUPGHOME=$work/gnupg gpg --batch --no-autostart --with-colons --list-keys 2> /dev/null | nowhere_primary_fprs)
    [ -n "$got" ] || { rm -rf "$work"; echo "no readable signing key at $url" >&2; return 1; }
    for fpr in $got; do
        case ",$want," in *",$fpr,"*) ;; *) bad=1 ;; esac
    done
    if [ -n "$bad" ]; then
        rm -rf "$work"
        echo "signing key mismatch for $url (expected $want, got ${got//$'\n'/,})" >&2
        return 1
    fi
    if ! GNUPGHOME=$work/gnupg gpg --batch --quiet --no-autostart --export > "$dest" 2> /dev/null || [ ! -s "$dest" ]; then
        rm -rf "$work" "$dest"; echo "no readable signing key at $url" >&2; return 1
    fi
    rm -rf "$work"
}
