#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034
# Scenarios for the ZSH dev layer, zsh/dev/conf.d (ids in scenarios-dev.txt).
# Dev tools are shims that echo their name and argv, so an alias or function can
# be run and its expansion observed.

ALL_DEV_SHIMS="kubectl helm docker tofu"
DEV_ALIASES="k kgp kgs kgd kgn kga kd kl kex kctx h dc dcup dcdn dcl dcr dcps dcb dcpl dce dps to toi topl toa"

scenario_dev_aliases_all() {
    local probe='for a in '"$DEV_ALIASES"'; do echo "$a=${+aliases[$a]}"; done'
    reset_session; SESSION_TOOLS="$ALL_DEV_SHIMS"
    session devbox "$probe"
    assert_empty "$ERR"
    local a
    for a in $DEV_ALIASES; do assert_line "$OUT" "$a=1"; done
    session server "$probe"
    assert_empty "$ERR"
    for a in $DEV_ALIASES; do assert_line "$OUT" "$a=0"; done
}
scenario_dev_aliases_run() {
    reset_session; SESSION_TOOLS="$ALL_DEV_SHIMS"
    session devbox 'eval "topl -x"; eval kgp; eval dcup; eval dps; eval "h ls"'
    assert_empty "$ERR"
    assert_line "$OUT" 'tofu plan -x'
    assert_line "$OUT" 'kubectl get pods'
    assert_line "$OUT" 'docker compose up -d'
    assert_line "$OUT" 'docker ps'
    assert_line "$OUT" 'helm ls'
}
scenario_dev_tool_gating() {
    local probe='echo "k=${+aliases[k]} h=${+aliases[h]} dc=${+aliases[dc]} to=${+aliases[to]} kns=${+functions[kns]}"'
    reset_session; SESSION_TOOLS="tofu"
    session devbox "$probe"
    assert_empty "$ERR"; assert_line "$OUT" 'k=0 h=0 dc=0 to=1 kns=0'
    reset_session; SESSION_TOOLS="kubectl helm"
    session devbox "$probe"
    assert_empty "$ERR"; assert_line "$OUT" 'k=1 h=1 dc=0 to=0 kns=1'
}
scenario_dev_kns() {
    reset_session; SESSION_TOOLS="kubectl"
    session devbox 'kns prod; kns d; kns default'
    assert_empty "$ERR"
    assert_line "$OUT" 'kubectl config set-context --current --namespace=prod'
    assert_eq "$(count_matching "$OUT" 'namespace=default')" 2 'd and default both map to default'
    session server 'echo "kns=${+functions[kns]}"'
    assert_line "$OUT" kns=0
}
scenario_dev_editor() {
    reset_session; SESSION_TOOLS="code"
    session devbox 'echo "editor=$EDITOR"; echo "visual=$VISUAL"'
    assert_line "$OUT" 'editor=code --wait'; assert_line "$OUT" 'visual=code --wait'
    SESSION_TOOLS=""
    session devbox 'echo "editor=$EDITOR"; echo "visual=$VISUAL"'
    assert_line "$OUT" editor=nano; assert_line "$OUT" visual=nano
    SESSION_LOCAL='NowhereEditor=vim'
    session devbox 'echo "editor=$EDITOR"; echo "visual=$VISUAL"'
    assert_line "$OUT" editor=vim; assert_line "$OUT" visual=vim
    reset_session
    session server 'echo "editor=$EDITOR"'
    assert_line "$OUT" editor=nano
}
scenario_dev_boot_tools() {
    local pkgs="kubectl docker-ce-cli gh code"
    new_setup_sandbox
    run_setup devbox; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    local installed p; installed=$(bs_log installed.txt)
    for p in $pkgs; do assert_line "$installed" "$p"; done
    new_setup_sandbox
    run_setup server; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    installed=$(bs_log installed.txt)
    for p in $pkgs; do assert_no_line "$installed" "$p"; done
}
scenario_dev_boot_modules() {
    # a Linux DevBox gets the modules with no platform or with linux, through pwsh
    local log want
    new_setup_sandbox
    run_setup devbox; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    log=$(bs_log pwsh.log)
    for want in $(jq -r '.modules[] | select((.roles // ["devbox"]) | index("devbox")) | select((.platforms // ["linux"]) | index("linux")) | "\(.name):\(.version)"' "$REPO_ROOT/powershell/modules.json"); do
        assert_line "$log" "pwsh -NoProfile -NonInteractive -File $BS_CLONE/setup/linux/helpers/install-module.ps1 ${want%%:*} ${want#*:}"
    done
    assert_no_match "$log" 'PSReadLine'
    # no pwsh: a strict setup stops and says why
    new_setup_sandbox
    rm "$BS_BIN/pwsh"
    run_setup devbox
    assert_eq "$BS_CODE" 1 'setup carried on without pwsh'
    assert_match "$BS_OUT" 'pwsh not found; cannot install module'
    # a server gets none
    new_setup_sandbox
    run_setup server; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    assert_empty "$(bs_log pwsh.log)" 'pwsh run on a server'
}
scenario_dev_boot_repos() {
    new_setup_sandbox
    run_setup devbox; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    local d=$BS_APT_DIR src
    src=$(cat "$d/sources.list.d/nowhere-docker.sources")
    assert_line "$src" 'URIs: https://download.docker.com/linux/ubuntu'
    assert_line "$src" 'Suites: noble'; assert_line "$src" 'Components: stable'
    assert_line "$src" "Signed-By: $d/keyrings/nowhere-docker.gpg"
    assert_line "$src" 'Architectures: amd64'
    src=$(cat "$d/sources.list.d/nowhere-kubectl.sources")
    assert_line "$src" 'Suites: /'; assert_no_line "$src" 'Components: -'
    assert_eq "$(keyring_fprs "$d/keyrings/nowhere-gh.gpg")" "$VENDOR_FPR" "gh's keyring"
    # code's question about adding Microsoft's repository is answered before it installs
    assert_line "$(cat "$BS_BIN/debconf.txt")" 'code code/add-microsoft-repo boolean false'
    # apt-get update runs after the repositories are added, before their packages
    assert_eq "$(grep -B1 -xF 'apt-get install -y kubectl' "$BS_BIN/apt.log" | head -n 1)" 'apt-get update' \
        'kubectl installed without an apt-get update after its repository'
    local fetched1; fetched1=$(bs_fetched)
    run_setup devbox; assert_eq "$BS_CODE" 0 "second setup failed: $BS_OUT"
    assert_eq "$(bs_fetched)" "$fetched1" 'downloaded again on a set-up machine'
    ! grep -q 'Added the .* apt repository' <<< "$BS_OUT" || fail 'repositories rewritten on a set-up machine'
    ! grep -q 'Refreshed the .* apt repository' <<< "$BS_OUT" || fail 'repositories updated on a set-up machine'
}
scenario_dev_boot_repo_refresh() {
    new_setup_sandbox
    run_setup devbox; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    local d=$BS_APT_DIR
    age_docker_repo
    run_setup devbox; assert_eq "$BS_CODE" 0 "second setup failed: $BS_OUT"
    assert_match "$BS_OUT" 'Refreshed the docker apt repository'
    assert_docker_repo_fresh
    assert_eq "$(grep -c 'Refreshed the .* apt' <<< "$BS_OUT")" 1 'a repository that was right already was rewritten'
    run_setup devbox
    assert_no_match "$BS_OUT" 'Refreshed the'
}
# age_docker_repo  docker's repository as an older setup left it: an armored
# .asc key, since expired, and a sources file with no Architectures line
age_docker_repo() {
    local f=$BS_APT_DIR/sources.list.d/nowhere-docker.sources
    rm "$BS_APT_DIR/keyrings/nowhere-docker.gpg"
    cp "$KEYS/vendor-expired.asc" "$BS_APT_DIR/keyrings/nowhere-docker.asc"
    sed -i '/^Architectures:/d; s/nowhere-docker\.gpg/nowhere-docker.asc/' "$f"
}
assert_docker_repo_fresh() {
    local f; f=$(cat "$BS_APT_DIR/sources.list.d/nowhere-docker.sources")
    assert_line "$f" 'Architectures: amd64'
    assert_line "$f" "Signed-By: $BS_APT_DIR/keyrings/nowhere-docker.gpg"
    cmp -s "$BS_APT_DIR/keyrings/nowhere-docker.gpg" "$BS_APT_DIR/keyrings/nowhere-gh.gpg" || fail 'the renewed key is not in place'
    assert_no_file "$BS_APT_DIR/keyrings/nowhere-docker.asc"
}
scenario_dev_boot_repo_debian() {
    new_setup_sandbox
    printf 'ID=debian\nVERSION_CODENAME=trixie\n' > "$BS_OS_RELEASE"
    run_setup devbox; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    local src; src=$(cat "$BS_APT_DIR/sources.list.d/nowhere-docker.sources")
    assert_line "$src" 'URIs: https://download.docker.com/linux/debian'; assert_line "$src" 'Suites: trixie'
}
scenario_dev_boot_repo_held() {
    new_setup_sandbox
    echo docker.io > "$BS_BIN/installed.txt"
    run_setup devbox; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    assert_match "$BS_OUT" "docker: keeping the distro's docker.io"
    assert_no_file "$BS_APT_DIR/sources.list.d/nowhere-docker.sources"
    assert_no_line "$(bs_log installed.txt)" docker-ce-cli
    assert_line "$(bs_log installed.txt)" kubectl
}
scenario_dev_boot_repo_existing() {
    new_setup_sandbox
    echo 'deb [signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu noble stable' > "$BS_APT_DIR/sources.list.d/docker.list"
    run_setup devbox; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    assert_no_file "$BS_APT_DIR/sources.list.d/nowhere-docker.sources"
    assert_line "$(bs_log installed.txt)" docker-ce-cli
}
scenario_dev_boot_repo_upgrades() {
    # git is there already, as on every machine that cloned Nowhere, and is upgraded once
    local src
    new_setup_sandbox
    echo git > "$BS_BIN/installed.txt"
    bs_run setup/linux/setup.sh devbox --infrastructure --preview
    assert_match "$BS_OUT" 'git \(ppa.launchpadcontent.net\)'
    run_setup devbox; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    src=$(cat "$BS_APT_DIR/sources.list.d/nowhere-git.sources")
    assert_line "$src" 'URIs: https://ppa.launchpadcontent.net/git-core/ppa/ubuntu'; assert_line "$src" 'Suites: noble'
    assert_match "$BS_OUT" 'Upgrading git...done'
    assert_eq "$(grep -B1 -xF 'apt-get install -y git' "$BS_BIN/apt.log" | head -n 1)" 'apt-get update' 'git upgraded before its repository was read'
    run_setup devbox; assert_eq "$BS_CODE" 0 "second setup failed: $BS_OUT"
    assert_eq "$(grep -cxF 'apt-get install -y git' "$BS_BIN/apt.log")" 1 'git upgraded again'
    bs_run setup/linux/setup.sh devbox --infrastructure --preview
    assert_no_match "$BS_OUT" 'launchpad'
    # the repository added by hand is used as it is
    new_setup_sandbox
    echo git > "$BS_BIN/installed.txt"
    echo 'deb https://ppa.launchpadcontent.net/git-core/ppa/ubuntu noble main' > "$BS_APT_DIR/sources.list.d/git.list"
    run_setup devbox; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    assert_no_file "$BS_APT_DIR/sources.list.d/nowhere-git.sources"
    # a key that is not pinned: the distro's git, not none
    new_setup_sandbox
    bs_signer git "$KEYS/stranger.asc"
    run_setup devbox; assert_eq "$BS_CODE" 1 'setup succeeded with an untrusted key'
    assert_match "$BS_OUT" "git stays at the distro's version: signing key mismatch"
    assert_no_file "$BS_APT_DIR/sources.list.d/nowhere-git.sources"
    assert_line "$(bs_log installed.txt)" git
}
# keyring_fprs <keyring>: its primary keys' fingerprints, space-separated
keyring_fprs() {
    # shellcheck source=setup/linux/helpers/signing-keys.sh
    . "$REPO_ROOT/setup/linux/helpers/signing-keys.sh"
    GNUPGHOME=$(new_dir) gpg --batch --show-keys --with-colons "$1" 2> /dev/null | nowhere_primary_fprs | paste -sd' '
}
scenario_dev_boot_repo_badkey() {
    new_setup_sandbox
    bs_signer kubectl "$KEYS/stranger.asc"
    run_setup devbox
    assert_eq "$BS_CODE" 1 'setup succeeded with an untrusted key'
    assert_match "$BS_OUT" "kubectl not installed: signing key mismatch for https://pkgs.k8s.io/.* \(expected $VENDOR_FPR, got $STRANGER_FPR\)"
    assert_match "$BS_OUT" 'kubectl.s "fingerprints" in tools.json'
    assert_no_match "$BS_OUT" 'Welcome to Nowhere'
    assert_no_file "$BS_APT_DIR/sources.list.d/nowhere-kubectl.sources"
    assert_no_file "$BS_APT_DIR/keyrings/nowhere-kubectl.gpg"
    assert_no_line "$(bs_log installed.txt)" kubectl
    # everything else is in place: other repositories, the pins, the stub, the login shell
    assert_line "$(bs_log installed.txt)" docker-ce-cli
    assert_line "$(bs_log installed.txt)" gh
    assert_file "$BS_HOME/.local/bin/helm"
    assert_match "$(cat "$BS_HOME/.zshrc")" "NOWHERE_ROLE='devbox'"
    assert_match "$(bs_log chsh.log)" '^chsh '
    # the fingerprint approved, a re-run installs it and succeeds
    bs_signer kubectl "$KEYS/vendor.asc"
    run_setup devbox; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    assert_line "$(bs_log installed.txt)" kubectl
}
scenario_dev_boot_repo_badkey_pwsh() {
    new_setup_sandbox
    bs_signer pwsh "$KEYS/stranger.asc"
    mv "$BS_BIN/pwsh" "$BS_ROOT/pwsh.away"
    run_setup devbox
    assert_eq "$BS_CODE" 1 'setup succeeded with an untrusted key'
    assert_match "$BS_OUT" 'pwsh not installed: signing key mismatch'
    assert_no_match "$BS_OUT" 'cannot install module'
    assert_match "$(cat "$BS_HOME/.zshrc")" "NOWHERE_ROLE='devbox'"
}
scenario_dev_boot_repo_unknown() {
    new_setup_sandbox
    printf 'ID=fedora\nVERSION_ID=41\n' > "$BS_OS_RELEASE"
    run_setup devbox
    [ "$BS_CODE" -ne 0 ] || fail 'an unknown distro should stop setup'
    assert_match "$BS_OUT" 'no apt repository for this distro'
}
