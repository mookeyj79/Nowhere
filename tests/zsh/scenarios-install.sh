#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034
# Scenarios for install.sh (list: scenarios-install.txt).

# Sandbox: a throwaway HOME, a local "remote" whose setup only logs its
# role, fake apt-get/sudo/getent/chsh, and the host's tools minus git and zsh
# (apt "installs" git by linking the real one in).
new_install_sandbox() {
    IN_ROOT=$(new_dir); IN_BIN=$IN_ROOT/fakebin; IN_HOME=$IN_ROOT/home; IN_REMOTE=$IN_ROOT/remote
    mkdir -p "$IN_BIN" "$IN_HOME" "$IN_ROOT/host" "$IN_REMOTE/setup/linux"
    local real_git f n
    real_git=$(command -v git)
    for f in /usr/bin/* /bin/*; do
        n=${f##*/}
        case "$n" in git | jq | zsh | apt-get | sudo | getent | chsh) continue ;; esac
        [ -e "$IN_ROOT/host/$n" ] || ln -s "$f" "$IN_ROOT/host/$n"
    done
    cat > "$IN_BIN/apt-get" << EOF
#!/bin/sh
echo "apt-get \$*" >> "$IN_BIN/apt.log"
case " \$* " in *" git "*) ln -sf "$real_git" "$IN_BIN/git"; ln -sf "$(command -v jq)" "$IN_BIN/jq" ;; esac
exit 0
EOF
    printf '#!/bin/sh\n[ "$1" != -n ] || shift\nexec "$@"\n' > "$IN_BIN/sudo"
    printf '#!/bin/sh\necho "$1 $2 $3 $4" >> "%s/chsh.log"\nprintf "%%s\\n" "$2" > "%s/shell"\n' "$IN_BIN" "$IN_BIN" > "$IN_BIN/chsh"
    printf '#!/bin/sh\necho "$2:x:1000:1000::/home/$2:$(cat "%s/shell")"\n' "$IN_BIN" > "$IN_BIN/getent"
    printf '#!/bin/sh\n' > "$IN_BIN/zsh"
    echo /bin/bash > "$IN_BIN/shell"
    chmod +x "$IN_BIN"/*
    printf '#!/usr/bin/env bash\necho "setup $*" >> "%s/setup.log"\n' "$IN_BIN" > "$IN_REMOTE/setup/linux/setup.sh"
    git -C "$IN_REMOTE" init -q
    git -C "$IN_REMOTE" add -A
    git -C "$IN_REMOTE" -c user.name=t -c user.email=t@t commit -q -m init
}

run_install() {
    IN_OUT=$(env -i HOME="$IN_HOME" PATH="$IN_BIN:$IN_ROOT/host" NOWHERE_REPO="$IN_REMOTE" \
        GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 bash "$REPO_ROOT/install.sh" "$@" 2>&1)
    IN_CODE=$?
}

in_log() { cat "$IN_BIN/$1" 2> /dev/null || true; }

scenario_install_fresh() {
    new_install_sandbox; run_install devbox
    assert_eq "$IN_CODE" 0 "$IN_OUT"
    assert_line "$(in_log apt.log)" "apt-get install -y git ca-certificates jq"
    assert_file "$IN_HOME/.nowhere/.git"
    assert_eq "$(in_log setup.log)" "setup devbox" "setup ran once for the role"
    assert_empty "$(in_log chsh.log)" "install changed the login shell (setup's job)"
}
scenario_install_rerun() {
    new_install_sandbox; run_install user
    assert_eq "$IN_CODE" 0 "$IN_OUT"
    rm -f "$IN_BIN/apt.log" "$IN_BIN/chsh.log"
    echo more >> "$IN_REMOTE/README"
    git -C "$IN_REMOTE" add -A
    git -C "$IN_REMOTE" -c user.name=t -c user.email=t@t commit -q -m next
    run_install user
    assert_eq "$IN_CODE" 0 "$IN_OUT"
    assert_eq "$(git -C "$IN_HOME/.nowhere" rev-parse HEAD)" "$(git -C "$IN_REMOTE" rev-parse HEAD)" "clone fast-forwarded"
    assert_empty "$(in_log apt.log)" "git reinstalled"
    assert_eq "$(in_log setup.log | wc -l)" 2 "setup runs on every install"
}
scenario_install_reject() {
    new_install_sandbox; run_install laptop
    assert_eq "$IN_CODE" 2 "bad role: $IN_OUT"
    assert_no_file "$IN_HOME/.nowhere"
    assert_empty "$(in_log apt.log)" "installed something for a bad role"
    mkdir -p "$IN_HOME/.nowhere"; touch "$IN_HOME/.nowhere/notes.txt"
    run_install server
    [ "$IN_CODE" -ne 0 ] || fail "a non-clone directory was accepted: $IN_OUT"
    assert_match "$IN_OUT" 'is not a git clone'
    assert_empty "$(in_log setup.log)" "setup ran"
}
scenario_install_options() {
    new_install_sandbox; run_install devbox --no-infrastructure --yes
    assert_eq "$IN_CODE" 0 "$IN_OUT"
    assert_eq "$(in_log setup.log)" "setup devbox --no-infrastructure --yes"
    # setup says how it went, so install.sh doesn't
    assert_eq "$(tail -n 1 <<< "$IN_OUT")" "[*] Downloading Nowhere to $IN_HOME/.nowhere...done."
    assert_file "$IN_HOME/.local/state/nowhere/install.log"
    run_install server --preview
    assert_eq "$IN_CODE" 0 "$IN_OUT"
    # a no is not a failure
    printf 'exit 3\n' > "$IN_REMOTE/setup/linux/setup.sh"
    git -C "$IN_REMOTE" -c user.name=t -c user.email=t@t commit -qam no
    run_install server
    assert_eq "$IN_CODE" 0 "$IN_OUT"; assert_match "$IN_OUT" 'not set up. Delete that folder'
    # only a devbox has the infrastructure choice
    new_install_sandbox; run_install server --infrastructure
    assert_eq "$IN_CODE" 2 "$IN_OUT"
    assert_no_file "$IN_HOME/.nowhere"
}
