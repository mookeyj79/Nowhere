#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034
# Scenarios for apt signing keys, setup/linux/helpers/signing-keys.sh, and the weekly check
# scripts/check-signing-keys.sh. Sourced by run.sh; ids in scenarios-signer.txt.

SI_URL=https://example.invalid/Release.key

# signer_run <key file or ''> <fingerprints>  nowhere_fetch_signer in a clean
# bash, the mirror serving <key file>. Sets SI_OUT, SI_CODE and SI_DEST.
signer_run() {
    local sb; sb=$(new_dir)
    SI_DEST=$sb/key.gpg SI_CODE=0
    mkdir -p "$sb/mirror" "$sb/home"
    [ -z "$1" ] || mirror_signer "$sb/mirror" "$SI_URL" "$1"
    SI_OUT=$(env -i HOME="$sb/home" PATH="$(host_bin)" NOWHERE_DOWNLOAD_MIRROR="$sb/mirror" \
        bash -c '. "$1"; nowhere_fetch_signer "$2" "$3" "$4"' sh \
        "$REPO_ROOT/setup/linux/helpers/signing-keys.sh" "$SI_URL" "$2" "$SI_DEST" 2>&1) || SI_CODE=$?
    assert_no_file "$sb/home/.gnupg"
}

scenario_signer_renewed() {
    local f
    ! cmp -s "$KEYS/vendor.asc" "$KEYS/vendor-expired.asc" || fail 'the renewed key file should differ'
    for f in vendor-expired vendor; do
        signer_run "$KEYS/$f.asc" "$STRANGER_FPR,$VENDOR_FPR"
        assert_eq "$SI_CODE" 0 "$f refused: $SI_OUT"
        assert_empty "$SI_OUT"
        assert_eq "$(keyring_fprs "$SI_DEST")" "$VENDOR_FPR"
    done
}
scenario_signer_stranger() {
    signer_run "$KEYS/stranger.asc" "$VENDOR_FPR"
    assert_eq "$SI_CODE" 1 'a stranger was accepted'
    assert_eq "$SI_OUT" "signing key mismatch for $SI_URL (expected $VENDOR_FPR, got $STRANGER_FPR)"
    assert_no_file "$SI_DEST"
    local both; both=$(new_dir)/both.asc
    cat "$KEYS/vendor.asc" "$KEYS/stranger.asc" > "$both"
    signer_run "$both" "$VENDOR_FPR"
    assert_eq "$SI_CODE" 1 'an extra key was accepted'
    assert_match "$SI_OUT" "$STRANGER_FPR"
    assert_no_file "$SI_DEST"
}
scenario_signer_only_checked() {
    local d; d=$(new_dir)
    gpg --batch --homedir "$(new_dir)" --dearmor < "$KEYS/stranger.asc" > "$d/stranger.gpg" 2> /dev/null
    cat "$KEYS/vendor.asc" "$d/stranger.gpg" > "$d/mixed"
    signer_run "$d/mixed" "$VENDOR_FPR"
    if [ "$SI_CODE" -eq 0 ]; then
        assert_eq "$(keyring_fprs "$SI_DEST")" "$VENDOR_FPR" 'an unchecked key reached the keyring'
        ! grep -qaF 'test stranger' "$SI_DEST" || fail 'unchecked bytes reached the keyring'
    else
        assert_no_file "$SI_DEST"
    fi
}
scenario_signer_unreadable() {
    local f; f=$(new_dir)/page.html
    echo '<html>404</html>' > "$f"
    signer_run "$f" "$VENDOR_FPR"
    assert_eq "$SI_CODE" 1; assert_eq "$SI_OUT" "no readable signing key at $SI_URL"
    assert_no_file "$SI_DEST"
    signer_run '' "$VENDOR_FPR"
    assert_eq "$SI_CODE" 1; assert_eq "$SI_OUT" "download failed: $SI_URL"
    assert_no_file "$SI_DEST"
}
scenario_signer_check() {
    local d out good; d=$(new_dir); mkdir "$d/mirror"
    local repo=https://example.invalid/apt/InRelease
    # check <key file> <fingerprints as JSON> <InRelease file>: the script on a one-tool manifest
    check() {
        mirror_signer "$d/mirror" "$SI_URL" "$1"
        cp "$3" "$d/mirror/inrelease-$(printf %s "$repo" | sha256sum | cut -d' ' -f1)"
        jq -n --arg u "$SI_URL" --argjson f "$2" '{tools: [{name: "t", layer: "dev", packages: {apt: "t"},
            aptRepo: {signer: {url: $u, fingerprints: $f}, uris: "https://example.invalid/apt/", suites: "/"}}]}' > "$d/tools.json"
        NOWHERE_DOWNLOAD_MIRROR=$d/mirror bash "$REPO_ROOT/scripts/check-signing-keys.sh" --tools "$d/tools.json" 2>&1
    }
    good="ok   t: $repo (key expiry: never)"
    out=$(check "$KEYS/vendor.asc" "[\"$VENDOR_FPR\"]" "$KEYS/vendor.InRelease") || fail "a good key failed: $out"
    assert_eq "$out" "$good"
    ! out=$(check "$KEYS/stranger.asc" "[\"$VENDOR_FPR\"]" "$KEYS/vendor.InRelease") || fail 'a stranger passed'
    assert_match "$out" '^FAIL t: signing key mismatch'
    ! out=$(check "$KEYS/vendor-expired.asc" "[\"$VENDOR_FPR\"]" "$KEYS/vendor.InRelease") || fail 'an expired key passed'
    assert_match "$out" 'has expired or been revoked'
    ! out=$(check "$KEYS/vendor.asc" "[\"$VENDOR_FPR\"]" "$KEYS/stranger.InRelease") || fail 'a repository signed by another key passed'
    assert_match "$out" "^FAIL t: $repo is not signed by the key at $SI_URL \(signed by ${STRANGER_FPR: -16}\)"
    cat "$KEYS/vendor-expired.asc" "$KEYS/stranger.asc" > "$d/both.asc"
    out=$(check "$d/both.asc" "[\"$VENDOR_FPR\", \"$STRANGER_FPR\"]" "$KEYS/stranger.InRelease") || fail "a good key beside an expired one failed: $out"
}
