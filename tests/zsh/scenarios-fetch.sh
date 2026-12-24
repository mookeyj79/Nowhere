#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034
# Scenarios for the verified-download module, setup/linux/helpers/download.sh. Sourced by
# run.sh; ids and pwsh counterparts (tests/powershell/Download.Tests.ps1) live in
# tests/zsh/scenarios-fetch.txt.

# fetch_sandbox  sets FE_SB, a mirror ($FE_SB/mirror) holding one file, and
# FE_SHA, that file's sha256.
fetch_sandbox() {
    FE_SB=$(new_dir)
    mkdir -p "$FE_SB/mirror" "$FE_SB/out"
    echo 'fixture payload' > "$FE_SB/payload"
    FE_SHA=$(sha256sum "$FE_SB/payload" | cut -d' ' -f1)
    cp "$FE_SB/payload" "$FE_SB/mirror/$FE_SHA"
}

# fetch_run <mirror or ''> <url> <sha256> <dest>  nowhere_fetch_verified in a
# clean bash. Sets FE_OUT (stdout and stderr) and FE_CODE.
fetch_run() {
    FE_CODE=0
    FE_OUT=$(env -i PATH="$(host_bin)" NOWHERE_DOWNLOAD_MIRROR="$1" \
        bash -c '. "$1"; nowhere_fetch_verified "$2" "$3" "$4"' sh \
        "$REPO_ROOT/setup/linux/helpers/download.sh" "$2" "$3" "$4" 2>&1) || FE_CODE=$?
}

FE_URL=https://example.invalid/tool.tar.gz

scenario_fetch_good() {
    fetch_sandbox
    fetch_run "$FE_SB/mirror" "$FE_URL" "$FE_SHA" "$FE_SB/out/tool.tar.gz"
    assert_eq "$FE_CODE" 0 "fetch failed: $FE_OUT"
    assert_empty "$FE_OUT"
    assert_eq "$(cat "$FE_SB/out/tool.tar.gz")" 'fixture payload'
    assert_eq "$(cat "$FE_SB/mirror/fetched.log")" "$FE_URL"
}

scenario_fetch_bad_hash() {
    fetch_sandbox
    local want; want=$(printf '0%.0s' $(seq 64))
    cp "$FE_SB/payload" "$FE_SB/mirror/$want"
    fetch_run "$FE_SB/mirror" "$FE_URL" "$want" "$FE_SB/out/tool.tar.gz"
    [ "$FE_CODE" -ne 0 ] || fail 'a mismatched file was accepted'
    assert_eq "$FE_OUT" "sha256 mismatch for $FE_URL (expected $want, got $FE_SHA)"
    assert_no_file "$FE_SB/out/tool.tar.gz"
}

scenario_fetch_mirror_missing() {
    fetch_sandbox
    rm "$FE_SB/mirror/$FE_SHA"
    fetch_run "$FE_SB/mirror" "$FE_URL" "$FE_SHA" "$FE_SB/out/tool.tar.gz"
    [ "$FE_CODE" -ne 0 ] || fail 'a missing mirror file was accepted'
    assert_eq "$FE_OUT" "download failed: $FE_URL"
    assert_no_file "$FE_SB/out/tool.tar.gz"
}

scenario_fetch_download_error() {
    fetch_sandbox
    local url=file://$FE_SB/nowhere.tar.gz
    fetch_run '' "$url" "$FE_SHA" "$FE_SB/out/tool.tar.gz"
    [ "$FE_CODE" -ne 0 ] || fail 'a failed download was accepted'
    assert_eq "$FE_OUT" "download failed: $url"
    assert_no_file "$FE_SB/out/tool.tar.gz"
    # the same network path with a URL that works
    fetch_run '' "file://$FE_SB/payload" "$FE_SHA" "$FE_SB/out/tool.tar.gz"
    assert_eq "$FE_CODE" 0 "fetch failed: $FE_OUT"
    assert_eq "$(cat "$FE_SB/out/tool.tar.gz")" 'fixture payload'
}
