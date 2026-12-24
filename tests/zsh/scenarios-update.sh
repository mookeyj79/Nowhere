#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034
# Scenarios for update/update-system (list: scenarios-update.txt).

# Sandbox: setup sandbox plus the update script and a fake uv, with
# setup already run so every pin is in place.
new_update_sandbox() {
    new_setup_sandbox
    cp "$BS_BIN/uv.fake" "$BS_BIN/uv"
    run_setup server
    [ "$BS_CODE" -eq 0 ] || fail "sandbox setup failed: $BS_OUT"
    rm -f "$BS_BIN/apt.log" "$BS_BIN/uv.log" "$BS_BIN/curl.log" "$BS_MIRROR/fetched.log"
}

run_update() { bs_run update/update-system; }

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
        "$BS_CLONE/tools.json" > "$BS_ROOT/t.json" && mv "$BS_ROOT/t.json" "$BS_CLONE/tools.json"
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
    assert_eq "$(grep -E 'Alpha|Bravo|Charlie' <<< "$BS_OUT")" '[*] Updating Alpha...done.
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
    assert_line "$BS_OUT" '[X] Updating Able...failed (exit 2).'
    assert_line "$BS_OUT" '    download refused'
    assert_line "$BS_OUT" '[*] Updating Bravo...Already latest.'
}
scenario_update_modules_none() {
    new_update_sandbox; run_update
    assert_eq "$BS_CODE" 0 "$BS_OUT"
    assert_no_match "$BS_OUT" 'update.d'
}
# A devbox with its vendor repositories in place, then its logs cleared.
new_update_repos_sandbox() {
    new_update_sandbox
    run_setup devbox; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    rm -f "$BS_BIN/apt.log"
}
scenario_update_repos() {
    new_update_repos_sandbox
    age_docker_repo
    # the manifest moved kubectl to another Kubernetes release
    local old new own=$BS_APT_DIR/sources.list.d/mine.sources
    old=$(bash "$BS_CLONE/setup/linux/helpers/tool-list.sh" devbox --distro ubuntu --codename noble | awk -F'\t' '$2 == "kubectl" { print $6 }')
    jq '(.tools[] | select(.name == "kubectl") | .aptRepo.version) = "9.99"' \
        "$BS_CLONE/tools.json" > "$BS_ROOT/t.json" && mv "$BS_ROOT/t.json" "$BS_CLONE/tools.json"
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
    assert_no_match "$BS_OUT" 'Refreshed the'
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
    assert_match "$BS_OUT" "\[X\] kubectl: apt repository not refreshed, its current key kept: signing key mismatch .*$STRANGER_FPR"
    assert_eq "$(cksum < "$k")" "$before" 'the current key was replaced'
    assert_docker_repo_fresh
    assert_line "$(bs_log apt.log)" 'apt-get upgrade -y --with-new-pkgs'
    rm "$BS_MIRROR"/signer-*
    BS_ROLE=devbox run_update
    assert_eq "$BS_CODE" 1 'update succeeded with no key to download'
    assert_match "$BS_OUT" 'docker: apt repository not refreshed, its current key kept: download failed'
    assert_docker_repo_fresh
}

# --- self-update: the sandbox clone follows a bare origin, one commit behind it ---
clone_git() { git -C "$BS_CLONE" -c user.name=t -c user.email=t@t "$@"; }
new_self_update_sandbox() {
    new_update_sandbox
    clone_git checkout -q -B main
    clone_git add -A; clone_git commit -q -m one
    git init -q --bare -b main "$BS_ROOT/origin.git"
    clone_git remote add origin "$BS_ROOT/origin.git"
    clone_git push -q origin main
    clone_git remote set-head origin main
}
# publish <message>  commit what changed in the clone to origin, and step the clone back
publish() {
    clone_git add -A; clone_git commit -q -m "$1"; clone_git push -q origin main
    clone_git reset -q --hard HEAD~1
}
scenario_update_self() {
    new_self_update_sandbox
    local old new
    old=$(clone_git rev-parse --short HEAD)
    # shows that the rest ran on the new version
    sed -i 's/"Updating apt packages"/"Updating apt packages, new"/' "$BS_CLONE/update/update-system"
    publish two
    new=$(clone_git rev-parse --short origin/main)
    # lost execute bits are not a change of the owner's
    chmod -x "$BS_CLONE/setup/linux/setup.sh" "$BS_CLONE/update/update-system"
    run_update
    assert_eq "$BS_CODE" 0 "$BS_OUT"
    assert_line "$BS_OUT" "[*] Updated Nowhere $old -> $new (1 commit)"
    assert_line "$BS_OUT" '[*] Updating apt packages, new...done.'
    assert_no_line "$BS_OUT" '[*] Updating apt packages...done.'
    assert_eq "$(bs_log apt.log | grep -c 'upgrade -y')" 1 'the rest did not run exactly once'
    assert_match "$BS_OUT" 'run reload'
    assert_no_match "$BS_OUT" 'setup changed'
    run_update
    assert_line "$BS_OUT" '[*] Nowhere...Already latest.'
    assert_no_match "$BS_OUT" 'run reload'

    local hint="[*] Its setup changed too. To get what is new: bash '$BS_CLONE/setup/linux/setup.sh' server"
    echo '# new' >> "$BS_CLONE/config/nanorc"; publish config; run_update
    assert_line "$BS_OUT" "$hint"
    jq '.tools += [.tools[1] | .name = "brandnew"]' "$BS_CLONE/tools.json" > "$BS_ROOT/t.json" && mv "$BS_ROOT/t.json" "$BS_CLONE/tools.json"
    publish tool; run_update
    assert_line "$BS_OUT" "$hint"
}
scenario_update_self_own_work() {
    new_self_update_sandbox
    echo two > "$BS_CLONE/two"; publish two
    local old; old=$(clone_git rev-parse HEAD)
    left_alone() {
        run_update
        assert_eq "$BS_CODE" 0 "$1: $BS_OUT"
        assert_match "$BS_OUT" "left as it is: .*$2" "$1"
        assert_line "$(bs_log uv.log)" 'uv self update'
    }
    echo mine >> "$BS_CLONE/config/nanorc"
    left_alone 'local changes' 'has your own changes'
    assert_line "$(cat "$BS_CLONE/config/nanorc")" mine
    clone_git commit -q -am mine
    left_alone 'own commit' 'has your own changes'
    clone_git reset -q --hard "$old"
    clone_git checkout -q -b mine
    left_alone 'another branch' 'is not on main'
    clone_git checkout -q --detach
    left_alone 'a fixed commit' 'is not on main'
    assert_eq "$(clone_git rev-parse HEAD)" "$old" 'the clone moved'
    rm -rf "$BS_CLONE/.git"
    left_alone 'a copied folder' 'is not a git clone'
}
scenario_update_self_offline() {
    new_self_update_sandbox
    rm -rf "$BS_ROOT/origin.git"
    run_update
    assert_eq "$BS_CODE" 1 "a failed fetch should fail update: $BS_OUT"
    assert_match "$BS_OUT" 'Could not check for a newer Nowhere'
    assert_line "$(bs_log uv.log)" 'uv self update'
}
