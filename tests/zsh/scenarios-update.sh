#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034
# Scenarios for zsh/core/bin/update-system (list: scenarios-update.txt).

# Sandbox: bootstrap sandbox plus the update script and a fake uv, with
# bootstrap already run so every pin is in place.
new_update_sandbox() {
    new_bootstrap_sandbox
    mkdir -p "$BS_CLONE/zsh/core"
    cp -r "$REPO_ROOT/zsh/core/bin" "$BS_CLONE/zsh/core/bin"
    cp "$BS_BIN/uv.fake" "$BS_BIN/uv"
    run_bootstrap server
    [ "$BS_CODE" -eq 0 ] || fail "sandbox bootstrap failed: $BS_OUT"
    rm -f "$BS_BIN/apt.log" "$BS_BIN/uv.log" "$BS_BIN/curl.log" "$BS_MIRROR/fetched.log"
}

run_update() { bs_run zsh/core/bin/update-system; }

plugin_dir() { echo "$BS_HOME/.local/share/nowhere/plugins/$1"; }

scenario_update_apt() {
    new_update_sandbox; run_update
    assert_eq "$BS_CODE" 0 "$BS_OUT"
    assert_line "$(bs_log apt.log)" "apt-get update"
    assert_line "$(bs_log apt.log)" "apt-get upgrade -y --with-new-pkgs"
}
# fake flatpak and snap: log their calls; snap lists one disabled revision.
fake_flatpak_snap() {
    printf '#!/bin/sh\necho "flatpak $*" >> "$FAKE_BIN/flatpak.log"\n' > "$BS_BIN/flatpak"
    cat > "$BS_BIN/snap" << 'EOF'
#!/bin/sh
echo "snap $*" >> "$FAKE_BIN/snap.log"
if [ "$1 $2" = "list --all" ]; then
    printf 'Name  Version  Rev  Tracking  Publisher  Notes\n'
    printf 'core  16-2.61  100  latest    canonical  core\n'
    printf 'core  16-2.60  99   latest    canonical  disabled,core\n'
fi
exit 0
EOF
    chmod +x "$BS_BIN/flatpak" "$BS_BIN/snap"
}
scenario_update_flatpak_snap() {
    new_update_sandbox; fake_flatpak_snap; run_update
    assert_eq "$BS_CODE" 0 "$BS_OUT"
    local f; f=$(bs_log flatpak.log)
    assert_line "$f" 'flatpak update -y --noninteractive --system'
    assert_line "$f" 'flatpak update -y --noninteractive --user'
    assert_line "$(bs_log snap.log)" 'snap refresh'
    # neither installed: no step, no error
    rm "$BS_BIN/flatpak" "$BS_BIN/snap" "$BS_BIN/flatpak.log" "$BS_BIN/snap.log"
    run_update
    assert_eq "$BS_CODE" 0 "$BS_OUT"
    assert_no_match "$BS_OUT" 'Flatpak|Snap'
}
scenario_update_clean() {
    new_update_sandbox; fake_flatpak_snap; run_update
    assert_eq "$BS_CODE" 0 "$BS_OUT"
    local a; a=$(bs_log apt.log)
    assert_line "$a" 'apt-get autoremove --purge -y'
    assert_line "$a" 'apt-get clean'
    assert_line "$(bs_log flatpak.log)" 'flatpak uninstall --unused -y --noninteractive --system'
    assert_line "$(bs_log snap.log)" 'snap remove core --revision=99'
    assert_no_match "$(bs_log snap.log)" 'revision=100'
    assert_line "$(bs_log uv.log)" 'uv cache prune'
    # cleanup comes last, after the upgrades
    assert_eq "$(grep -n . <<< "$a" | grep 'upgrade' | cut -d: -f1)" "$(( $(grep -n 'autoremove' <<< "$a" | cut -d: -f1) - 1 ))"
}
scenario_update_uv() {
    new_update_sandbox; run_update
    assert_line "$(bs_log uv.log)" "uv self update"
    assert_line "$(bs_log uv.log)" "uv python upgrade"
    rm "$BS_BIN/uv"; run_update
    assert_eq "$BS_CODE" 0 "absent uv is not an error: $BS_OUT"
}
scenario_update_plugins_drift() {
    new_update_sandbox
    local d sha
    d=$(plugin_dir zsh-autosuggestions)
    sha=$(git -C "$d" rev-parse HEAD)
    git -C "$d" -c user.name=t -c user.email=t@t commit -q --allow-empty -m drift
    run_update
    assert_eq "$BS_CODE" 0 "$BS_OUT"
    assert_eq "$(git -C "$d" rev-parse HEAD)" "$sha" "plugin returned to pin"
}
scenario_update_plugins_repin() {
    new_update_sandbox
    local n=zsh-autosuggestions src new
    src=$BS_ROOT/plugsrc/$n
    echo more >> "$src/$n.plugin.zsh"
    git -C "$src" -c user.name=t -c user.email=t@t commit -q -am next
    new=$(git -C "$src" rev-parse HEAD)
    jq --arg n "$n" --arg s "$new" '(.plugins[] | select(.name == $n) | .sha) = $s' \
        "$BS_CLONE/zsh/plugins.json" > "$BS_ROOT/p.json" && mv "$BS_ROOT/p.json" "$BS_CLONE/zsh/plugins.json"
    run_update
    assert_eq "$BS_CODE" 0 "$BS_OUT"
    assert_eq "$(git -C "$(plugin_dir $n)" rev-parse HEAD)" "$new" "plugin moved to new pin"
}
scenario_update_plugins_missing() {
    new_update_sandbox
    rm -rf "$(plugin_dir zsh-syntax-highlighting)"
    run_update
    assert_eq "$BS_CODE" 0 "$BS_OUT"
    assert_file "$(plugin_dir zsh-syntax-highlighting)/zsh-syntax-highlighting.plugin.zsh"
}
scenario_update_uvtool_repin() {
    new_update_sandbox
    # the manifest moved server-motd to a new commit: update follows it
    local src=git+https://github.com/mookeyj79/Server-MOTD@1111111111111111111111111111111111111111
    jq --arg s "$src" '(.uvTools[] | select(.name == "server-motd") | .source) = $s' \
        "$BS_CLONE/shared/tools.json" > "$BS_ROOT/t.json" && mv "$BS_ROOT/t.json" "$BS_CLONE/shared/tools.json"
    run_update
    assert_eq "$BS_CODE" 0 "$BS_OUT"
    assert_line "$(bs_log uv.log)" "uv tool install server-motd @ $src"
    run_update
    assert_eq "$(bs_log uv.log | grep -c 'tool install')" 1 'reinstalled when already at the pin'
}
scenario_update_release_missing() {
    new_update_sandbox
    rm -f "$BS_HOME/.local/bin/hexyl"
    run_update
    assert_eq "$BS_CODE" 0 "$BS_OUT"
    [ -x "$BS_HOME/.local/bin/hexyl" ] || fail 'hexyl not reinstalled'
    assert_eq "$(bs_fetched | grep -c hexyl)" 1 'hexyl not downloaded once'
    assert_eq "$(bs_fetched | grep -c starship)" 0 'starship downloaded though at its pin'
}
scenario_update_release_caps() {
    new_update_sandbox
    rm -f "$BS_BIN/setcap.log"
    run_update
    assert_eq "$BS_CODE" 0 "$BS_OUT"
    assert_empty "$(bs_log setcap.log)" 'capabilities granted though bandwhich kept them'
    rm -f "$BS_HOME/.local/bin/bandwhich"
    run_update
    assert_eq "$BS_CODE" 0 "$BS_OUT"
    assert_match "$(bs_log setcap.log)" '^setcap cap_[a-z_,]+\+ep .*/\.local/bin/bandwhich$'
}
scenario_update_continues() {
    new_update_sandbox
    printf '#!/bin/sh\nexit 1\n' > "$BS_BIN/apt-get"
    run_update
    [ "$BS_CODE" -ne 0 ] || fail "failed apt should fail update"
    assert_line "$(bs_log uv.log)" "uv self update"
}
scenario_update_idempotent() {
    new_update_sandbox; run_update
    local before after
    before=$(git -C "$(plugin_dir zsh-autosuggestions)" rev-parse HEAD)
    run_update
    after=$(git -C "$(plugin_dir zsh-autosuggestions)" rev-parse HEAD)
    assert_eq "$BS_CODE" 0 "$BS_OUT"; assert_eq "$after" "$before"
}
# update modules in the sandbox home: name, exit code, and what it prints
add_module() {
    local dir=$BS_HOME/.config/nowhere/update.d
    mkdir -p "$dir"
    printf '#!/bin/sh\necho "%s"\nexit %s\n' "$3" "$2" > "$dir/$1"
    chmod +x "$dir/$1"
}
scenario_update_modules() {
    new_update_sandbox
    add_module Alpha 0 'alpha noise'
    add_module Bravo.sh 100 'bravo noise'
    add_module Charlie 101 ''
    printf 'shared helpers\n' > "$BS_HOME/.config/nowhere/update.d/lib.sh"
    run_update
    assert_eq "$BS_CODE" 0 "$BS_OUT"
    assert_eq "$(grep '^\[\*\]' <<< "$BS_OUT")" '[*] Updating Alpha...done.
[*] Updating Bravo...Already latest.
[*] Updating Charlie...Not installed.'
    assert_no_match "$BS_OUT" 'noise|lib'
}
scenario_update_modules_fail() {
    new_update_sandbox
    add_module Able 2 'download refused'
    add_module Bravo 100 ''
    run_update
    [ "$BS_CODE" -ne 0 ] || fail "a failed module should fail update: $BS_OUT"
    assert_line "$BS_OUT" '[*] Updating Able...failed (exit 2).'
    assert_line "$BS_OUT" '    download refused'
    assert_line "$BS_OUT" '[*] Updating Bravo...Already latest.'
}
scenario_update_modules_none() {
    new_update_sandbox; run_update
    assert_eq "$BS_CODE" 0 "$BS_OUT"
    assert_no_match "$BS_OUT" 'update modules|\[\*\]'
}
# A devbox with its vendor repositories in place, then its logs cleared.
new_update_repos_sandbox() {
    new_update_sandbox
    run_bootstrap devbox; assert_eq "$BS_CODE" 0 "bootstrap failed: $BS_OUT"
    rm -f "$BS_BIN/apt.log"
}
scenario_update_repos() {
    new_update_repos_sandbox
    age_docker_repo
    # the manifest moved kubectl to another Kubernetes release
    local old new own=$BS_APT_DIR/sources.list.d/mine.sources
    old=$(bash "$BS_CLONE/bootstrap/lib/plan.sh" devbox --distro ubuntu --codename noble | awk -F'\t' '$2 == "kubectl" { print $6 }')
    jq '(.tools[] | select(.name == "kubectl") | .aptRepo.version) = "9.99"' \
        "$BS_CLONE/shared/tools.json" > "$BS_ROOT/t.json" && mv "$BS_ROOT/t.json" "$BS_CLONE/shared/tools.json"
    bs_signer kubectl "$KEYS/vendor.asc"
    echo 'URIs: https://example.invalid/mine' > "$own"
    # the key is in place by the time apt-get update runs
    sed -i '2i [ "$1" = update ] \&\& ls "$NOWHERE_APT_DIR/keyrings" > "$FAKE_BIN/keyrings-at-update.txt"' "$BS_BIN/apt-get"
    BS_ROLE=devbox run_update
    assert_eq "$BS_CODE" 0 "$BS_OUT"
    assert_docker_repo_fresh
    assert_line "$(bs_log keyrings-at-update.txt)" nowhere-docker.gpg
    new=$(cat "$BS_APT_DIR/sources.list.d/nowhere-kubectl.sources")
    assert_no_line "$new" "URIs: $old"; assert_match "$new" 'v9\.99'
    assert_eq "$(cat "$own")" 'URIs: https://example.invalid/mine'
    BS_ROLE=devbox run_update
    assert_no_match "$BS_OUT" 'refreshed the'
    # a no to the infrastructure tools doesn't leave their repositories to go stale
    age_docker_repo
    BS_ROLE=devbox BS_INFRA=0 run_update
    assert_eq "$BS_CODE" 0 "$BS_OUT"
    assert_docker_repo_fresh
}
scenario_update_repos_badkey() {
    new_update_repos_sandbox
    local k=$BS_APT_DIR/keyrings/nowhere-kubectl.gpg before
    before=$(cksum < "$k")
    bs_signer kubectl "$KEYS/stranger.asc"
    age_docker_repo
    BS_ROLE=devbox run_update
    assert_eq "$BS_CODE" 1 'update succeeded with an untrusted key'
    assert_match "$BS_OUT" "update-system: kubectl: apt repository not refreshed, its current key kept: signing key mismatch .*$STRANGER_FPR"
    assert_eq "$(cksum < "$k")" "$before" 'the current key was replaced'
    assert_docker_repo_fresh
    assert_line "$(bs_log apt.log)" 'apt-get upgrade -y --with-new-pkgs'
    rm "$BS_MIRROR"/signer-*
    BS_ROLE=devbox run_update
    assert_eq "$BS_CODE" 1 'update succeeded with no key to download'
    assert_match "$BS_OUT" 'docker: apt repository not refreshed, its current key kept: download failed'
    assert_docker_repo_fresh
}
