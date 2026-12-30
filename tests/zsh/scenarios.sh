#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034,SC2010
# Scenario implementations. Each scenario_<id> runs in its own subshell; the id
# list and the pwsh counterparts live in tests/scenarios.txt. A failed assert_*
# ends the scenario.

# Role gating, the local override, tool guards and the missing-tools hint are
# rows of tests/parity.txt (scenario_parity), shared with Pester.

# --- profile: local override -----------------------------------------------------
scenario_local_nowhere_home() {
    reset_session; SESSION_TOOLS="git"
    SESSION_LOCAL='export NOWHERE_HOME=/custom/clone'
    session server 'echo "home=$NOWHERE_HOME"'
    assert_line "$OUT" home=/custom/clone
    reset_session; SESSION_TOOLS="git"
    session server 'echo "home=$NOWHERE_HOME"'
    assert_line "$OUT" "home=$REPO_ROOT"
}

# --- profile: clean start ---------------------------------------------------------
# A complete install with silent shims prints nothing at startup.
silent_shim() { printf "#!/bin/sh\n" > "$1"; }
scenario_clean_start() {
    reset_session; SESSION_TOOLS=$CORE_TOOLS; SESSION_PLUGINS=$ALL_PLUGINS; SESSION_SHIM=silent_shim
    session devbox
    assert_eq "$CODE" 0 'exit code'
    assert_empty "$ERR"
    assert_empty "$OUT" 'a clean start printed something'
}

# --- profile: plugin directory convention ----------------------------------------
scenario_plugin_skip() {
    reset_session; SESSION_TOOLS="$CORE_TOOLS"
    session devbox 'echo "ok"'
    assert_empty "$ERR"; assert_line "$OUT" ok
    assert_eq "$(count_matching "$OUT" 'run setup')" 1 'one hint for missing plugins'
}
scenario_plugin_load() {
    reset_session; SESSION_TOOLS="$CORE_TOOLS"
    SESSION_PLUGINS="zsh-autosuggestions:zsh-autosuggestions.zsh:AS_LOADED zsh-history-substring-search:zsh-history-substring-search.zsh:HS_LOADED zsh-syntax-highlighting:zsh-syntax-highlighting.zsh:SYNTAX_LOADED"
    session server 'echo "syntax=$SYNTAX_LOADED order=$ORDER"'
    assert_empty "$ERR"
    assert_line "$OUT" 'syntax=1 order=zsh-autosuggestions,zsh-history-substring-search,zsh-syntax-highlighting,'
    assert_eq "$(count_matching "$OUT" 'run setup')" 0 'no hint when plugins present'
}

# --- setup --------------------------------------------------------------------
scenario_boot_reject_role() {
    new_setup_sandbox
    run_setup laptop
    [ "$BS_CODE" -ne 0 ] || fail 'invalid role accepted'
    assert_no_file "$BS_HOME/.zshrc"
    assert_empty "$(bs_log apt.log)"
}
scenario_boot_manifest_sane() {
    local m=$REPO_ROOT/tools.json dup
    dup=$(jq -r '.tools[].name' "$m" | sort | uniq -d)
    assert_empty "$dup" 'duplicate tool names'
    assert_eq "$(jq '[.tools[] | select(.layer != "core" and .layer != "dev")] | length' "$m")" 0 'bad layer'
    assert_eq "$(jq -r '.tools[] | select(.name == "btop") | .packages.winget' "$m")" aristocratos.btop4win
    # gitleaks: pinned version and a sha256 for each Linux arch
    assert_match "$(jq -r '.tools[] | select(.name == "gitleaks") | .release.version' "$m")" '^[0-9]+\.[0-9]+\.[0-9]+$'
    assert_match "$(jq -r '.tools[] | select(.name == "gitleaks") | .release.sha256.x64' "$m")" '^[0-9a-f]{64}$'
    assert_match "$(jq -r '.tools[] | select(.name == "gitleaks") | .release.sha256.arm64' "$m")" '^[0-9a-f]{64}$'
    # plugins: exact 40-hex SHAs
    assert_eq "$(jq '[.plugins[] | select(.sha | test("^[0-9a-f]{40}$") | not)] | length' "$REPO_ROOT/zsh/plugins.json")" 0 'unpinned plugin'
    assert_eq "$(jq '.plugins | length' "$REPO_ROOT/zsh/plugins.json")" 3 'plugin count'
}
scenario_boot_tools_devbox() {
    new_setup_sandbox
    run_setup devbox; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    local installed id
    installed=$(bs_log installed.txt)
    for id in $(jq -r '.tools[] | .packages.apt // empty' "$BS_CLONE/tools.json"); do
        assert_line "$installed" "$id"
    done
    assert_line "$installed" gh
}
scenario_boot_tools_server() {
    new_setup_sandbox
    run_setup server; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    local installed
    installed=$(bs_log installed.txt)
    assert_line "$installed" zoxide
    assert_no_line "$installed" gh
}
scenario_boot_tools_user() {
    new_setup_sandbox
    run_setup user; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    local installed
    installed=$(bs_log installed.txt)
    assert_line "$installed" zoxide
    assert_no_line "$installed" gh
    assert_no_file "$BS_MOTD_DIR/50-server-motd"
    assert_no_file "$BS_MOTD_CONF/config.toml"
    assert_eq "$(bs_log uv.log | grep -c 'tool install')" 0 'server-motd installed on user'
    assert_match "$(cat "$BS_HOME/.zshrc")" "NOWHERE_ROLE='user'"
}
scenario_boot_uv() {
    new_setup_sandbox
    run_setup devbox; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    assert_eq "$(bs_log curl.log | grep -c astral.sh)" 1 'uv installer runs once'
    assert_file "$BS_BIN/uv"
}
scenario_boot_uv_present() {
    new_setup_sandbox
    printf '#!/bin/sh\n' > "$BS_BIN/uv"; chmod +x "$BS_BIN/uv"
    run_setup devbox; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    assert_eq "$(bs_log curl.log | grep -c astral.sh)" 0 'uv installer skipped'
}
scenario_boot_uv_sandboxed() {
    new_setup_sandbox
    printf 'command -v uv || true\n' > "$BS_CLONE/probe-uv.sh"
    bs_run probe-uv.sh
    assert_empty "$BS_OUT" 'uv resolves outside the fake bin'
    cp "$BS_BIN/uv.fake" "$BS_BIN/uv"
    bs_run probe-uv.sh
    assert_eq "$BS_OUT" "$BS_BIN/uv" 'uv resolves to the fake'
}
scenario_boot_stub() {
    new_setup_sandbox
    run_setup server; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    local stub; stub=$(cat "$BS_HOME/.zshrc")
    assert_match "$stub" "NOWHERE_ROLE='server'"
    assert_match "$stub" "source '$BS_CLONE/zsh/profile.zsh'"
}
scenario_boot_stub_backup() {
    new_setup_sandbox
    echo 'my precious zshrc' > "$BS_HOME/.zshrc"
    run_setup devbox; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    local baks; baks=$(ls -A "$BS_HOME" | grep -c '^\.zshrc\.bak-' || true)
    assert_eq "$baks" 1 'backup count'
    assert_match "$(cat "$BS_HOME"/.zshrc.bak-*)" 'my precious zshrc'
    assert_match "$(cat "$BS_HOME/.zshrc")" NOWHERE_ROLE
}
scenario_boot_local_seed() {
    new_setup_sandbox
    run_setup devbox; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    local f=$BS_HOME/.config/nowhere/local.zsh
    cmp -s "$f" "$BS_CLONE/zsh/local.zsh.example" || fail 'override differs from example'
    assert_eq "$(stat -c %a "$f")" 600 'override mode'
}
scenario_boot_local_keep() {
    new_setup_sandbox
    mkdir -p "$BS_HOME/.config/nowhere"
    local f=$BS_HOME/.config/nowhere/local.zsh
    echo 'export MY_TOKEN=keep' > "$f"; chmod 644 "$f"
    local before; before=$(cksum < "$f")
    run_setup devbox; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    assert_eq "$(cksum < "$f")" "$before" 'override changed'
    assert_eq "$(stat -c %a "$f")" 644 'override mode touched'
}
scenario_boot_welcome() {
    new_setup_sandbox
    run_setup user; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    assert_eq "$(tail -n 2 <<< "$BS_OUT")" "[*] Open a new terminal to start using it
[*] Log: $BS_HOME/.local/state/nowhere/install.log"
    assert_line "$BS_OUT" '[*] Welcome to Nowhere. This machine is set up (user)'
}
scenario_boot_copied() {
    new_setup_sandbox
    rm -rf "$BS_CLONE/.git"
    run_setup devbox; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    assert_match "$BS_OUT" 'This machine is set up'
}
# on_terminal <replies> <script in the clone> [args...]  run it on a terminal of its
# own, typing the replies (space-separated) at its questions in turn. Stdin is
# closed, as a question must not read it (in the one-line install it is the
# script). No replies means no terminal. Sets BS_OUT and BS_CODE.
on_terminal() {
    local replies=$1 script=$2; shift 2
    printf 'exec python3 -I "$@" < /dev/null\n' > "$BS_CLONE/on-tty.sh"
    cat > "$BS_CLONE/on-tty.py" << 'PY'
import os, pty, subprocess, sys
replies, command = sys.argv[1].split(), sys.argv[2:]
if not replies:
    sys.exit(subprocess.run(command, start_new_session=True).returncode)
pid, fd = pty.fork()
if pid == 0:
    null = os.open("/dev/null", os.O_RDONLY)
    os.dup2(null, 0)
    os.execvp(command[0], command)
seen, sent = b"", 0
while True:
    try:
        data = os.read(fd, 4096)
    except OSError:
        break
    if not data:
        break
    seen += data
    while sent < len(replies) and seen.count(b"[y/N]") > sent:
        os.write(fd, replies[sent].encode() + b"\n")
        sent += 1
sys.stdout.write(seen.decode(errors="replace").replace("\r\n", "\n"))
sys.exit(os.waitstatus_to_exitcode(os.waitpid(pid, 0)[1]))
PY
    bs_run on-tty.sh "$BS_CLONE/on-tty.py" "$replies" bash "$BS_CLONE/$script" "$@"
}
# answer_setup <replies>  setup on a devbox, answering its questions; with no
# terminal it goes ahead (--yes)
answer_setup() {
    if [ -n "$1" ]; then on_terminal "$1" setup/linux/setup.sh devbox
    else on_terminal '' setup/linux/setup.sh devbox --yes; fi
    assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
}
scenario_boot_infrastructure_ask() {
    local z=.zshrc
    new_setup_sandbox; answer_setup 'y y'
    assert_match "$BS_OUT" 'Install them on this devbox'
    assert_line "$(cat "$BS_HOME/$z")" "export NOWHERE_INFRASTRUCTURE='1'"
    assert_file "$BS_HOME/.local/bin/helm"
    new_setup_sandbox; answer_setup 'n y'
    assert_line "$(cat "$BS_HOME/$z")" "export NOWHERE_INFRASTRUCTURE='0'"
    assert_no_file "$BS_HOME/.local/bin/helm"
    assert_no_line "$(bs_log installed.txt)" kubectl
    assert_line "$(bs_log installed.txt)" gh
    # nobody to ask: no, and it says how to add them
    new_setup_sandbox; answer_setup ''
    assert_line "$(cat "$BS_HOME/$z")" "export NOWHERE_INFRASTRUCTURE='0'"
    assert_match "$BS_OUT" '--infrastructure adds them'
}
scenario_boot_infrastructure_saved() {
    local z
    new_setup_sandbox; z=$BS_HOME/.zshrc
    run_setup devbox --no-infrastructure; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    # a re-run keeps the saved no without asking; an option changes it
    answer_setup ''
    assert_no_match "$BS_OUT" 'no terminal|Install them'
    assert_line "$(cat "$z")" "export NOWHERE_INFRASTRUCTURE='0'"
    run_setup devbox --infrastructure; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    assert_file "$BS_HOME/.local/bin/helm"
    # a devbox from before the question has no answer: it keeps its tools
    sed -i '/INFRASTRUCTURE/d' "$z"
    answer_setup ''
    assert_line "$(cat "$z")" "export NOWHERE_INFRASTRUCTURE='1'"
    # the choice is a devbox's alone
    run_setup server; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    assert_no_match "$(cat "$z")" INFRASTRUCTURE
    run_setup server --infrastructure
    assert_eq "$BS_CODE" 2 'accepted on a server'
}
# home_and_etc: every file setup could change, with its contents
home_and_etc() { (cd "$BS_ROOT" && find home etc etc-apt update-motd.d etc-server-motd -type f -exec sha256sum {} + 2> /dev/null | sort); cat "$BS_BIN/apt.log" "$BS_BIN/chsh.log" 2> /dev/null; }
scenario_boot_preview() {
    new_setup_sandbox
    echo mine > "$BS_HOME/.zshrc"
    local before; before=$(home_and_etc)
    bs_run setup/linux/setup.sh devbox --infrastructure --preview; assert_eq "$BS_CODE" 0 "$BS_OUT"
    assert_eq "$(home_and_etc)" "$before" 'the preview changed something'
    assert_empty "$(bs_fetched)" 'the preview downloaded something'
    # every tool on the list is named, and what happens to the files
    local flat tool; flat=$(tr -s ' \n' ' ' <<< "$BS_OUT")
    for tool in ripgrep 'gh (cli.github.com)' 'kubectl (pkgs.k8s.io)' starship helm uv prek ansible-core zsh-autosuggestions PSScriptAnalyzer 'FiraCode Nerd Font'; do
        grep -qF -- "$tool" <<< "$flat" || fail "the summary does not name $tool: $BS_OUT"
    done
    assert_match "$BS_OUT" 'yours is kept beside it'
    assert_match "$BS_OUT" 'zsh your login shell'
    assert_line "$BS_OUT" '[*] This was a preview: nothing was changed'
    # a server's summary has no dev tools, and has the banner
    bs_run setup/linux/setup.sh server --preview; assert_eq "$BS_CODE" 0 "$BS_OUT"
    assert_no_match "$BS_OUT" 'helm|github|PowerShell'
    assert_match "$BS_OUT" 'login banner'
    # with everything in place there is nothing left to install
    run_setup server; bs_run setup/linux/setup.sh server --preview
    assert_no_match "$BS_OUT" 'packages:|Downloaded|repositories|plugins:'
}
scenario_boot_ask_first() {
    new_setup_sandbox
    local before; before=$(home_and_etc)
    on_terminal n setup/linux/setup.sh server
    assert_eq "$BS_CODE" 3 "a no: $BS_OUT"
    assert_match "$BS_OUT" 'Go ahead\?.*'
    assert_match "$BS_OUT" 'Nothing was changed'
    # nobody to ask, and not told to go ahead
    on_terminal '' setup/linux/setup.sh server
    assert_eq "$BS_CODE" 1 "$BS_OUT"
    assert_match "$BS_OUT" 'add --yes'
    assert_eq "$(home_and_etc)" "$before" 'something changed without a yes'
}
scenario_uninstall() {
    new_setup_sandbox
    printf 'my zshrc\n' > "$BS_HOME/.zshrc"
    printf 'set nowrap\n' > "$BS_HOME/.nanorc"
    printf '#!/bin/sh\n' > "$BS_BIN/nvim"; printf '#!/bin/sh\n' > "$BS_BIN/screen"; printf '#!/bin/sh\n' > "$BS_BIN/tmux"; chmod +x "$BS_BIN/nvim" "$BS_BIN/screen" "$BS_BIN/tmux"
    run_setup devbox; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    sleep 1; sed -i '/INFRA/d' "$BS_HOME/.zshrc"      # a second, newer backup, of Nowhere's own file
    run_setup devbox; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    echo 'vim.o.wrap = false' >> "$BS_HOME/.config/nvim/init.lua"
    echo 'export TOKEN=1' >> "$BS_HOME/.config/nowhere/local.zsh"
    on_terminal n setup/linux/uninstall.sh
    assert_eq "$BS_CODE" 3 "$BS_OUT"; assert_match "$(cat "$BS_HOME/.zshrc")" NOWHERE_ROLE
    bs_run setup/linux/uninstall.sh --yes; assert_eq "$BS_CODE" 0 "uninstall failed: $BS_OUT"
    assert_eq "$(cat "$BS_HOME/.zshrc")" 'my zshrc'
    assert_eq "$(cat "$BS_HOME/.nanorc")" 'set nowrap'
    assert_eq "$(cat "$BS_HOME/.config/nvim/init.lua")" 'vim.o.wrap = false'
    assert_no_file "$BS_HOME/.screenrc"
    assert_no_file "$BS_HOME/.tmux.conf"
    assert_eq "$(bs_log loginshell)" /bin/bash
    assert_no_file "$BS_HOME/.local/share/nowhere/plugins"
    assert_empty "$(find "$BS_APT_DIR" -name 'nowhere-*')" 'apt files left'
    assert_no_file "$BS_HOME/.config/nowhere/local.zsh"
    assert_match "$(cat "$BS_HOME/.config/nowhere/local.zsh.old")" TOKEN
    # the programs stay, and are named
    assert_file "$BS_HOME/.local/bin/starship"
    assert_match "$BS_OUT" 'In ~/.local/bin: .*starship'
    # again: nothing left to do, and no error
    bs_run setup/linux/uninstall.sh --yes; assert_eq "$BS_CODE" 0 "second run failed: $BS_OUT"
    assert_eq "$(cat "$BS_HOME/.zshrc")" 'my zshrc'
}
scenario_uninstall_server() {
    new_setup_sandbox
    run_setup server; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    echo 'alias mine=ls' >> "$BS_HOME/.zshrc"
    bs_run setup/linux/uninstall.sh --yes; assert_eq "$BS_CODE" 0 "uninstall failed: $BS_OUT"
    assert_no_file "$BS_HOME/.zshrc"
    assert_match "$(cat "$BS_HOME/.zshrc.nowhere-old")" 'alias mine=ls'
    assert_no_file "$BS_MOTD_DIR/50-server-motd"
    assert_file "$BS_MOTD_CONF/config.toml"
}
scenario_boot_idempotent() {
    new_setup_sandbox
    run_setup devbox; assert_eq "$BS_CODE" 0 "first run failed: $BS_OUT"
    local apt1 curl1 fetched1 stub1 over1
    apt1=$(bs_log apt.log); curl1=$(bs_log curl.log); fetched1=$(bs_fetched)
    stub1=$(stat -c %Y "$BS_HOME/.zshrc"); over1=$(stat -c %Y "$BS_HOME/.config/nowhere/local.zsh")
    sleep 1
    run_setup devbox; assert_eq "$BS_CODE" 0 "second run failed: $BS_OUT"
    assert_eq "$(bs_log apt.log)" "$apt1" 'apt called again'
    assert_eq "$(bs_log curl.log)" "$curl1" 'curl called again'
    assert_eq "$(bs_fetched)" "$fetched1" 'downloaded again'
    assert_eq "$(stat -c %Y "$BS_HOME/.zshrc")" "$stub1" 'stub rewritten'
    assert_eq "$(stat -c %Y "$BS_HOME/.config/nowhere/local.zsh")" "$over1" 'override rewritten'
    assert_eq "$(ls -A "$BS_HOME" | grep -c bak- || true)" 0 'backups made'
}
scenario_boot_gitleaks_release() {
    new_setup_sandbox
    run_setup server; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    assert_no_file "$BS_HOME/.local/bin/gitleaks" 'gitleaks on a server'
    new_setup_sandbox
    run_setup devbox; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    local ver; ver=$(jq -r '.tools[] | select(.name == "gitleaks") | .release.version' "$BS_CLONE/tools.json")
    [ -x "$BS_HOME/.local/bin/gitleaks" ] || fail 'gitleaks not installed'
    assert_eq "$("$BS_HOME/.local/bin/gitleaks" version)" "gitleaks $ver"
    assert_match "$(bs_fetched)" "download/v$ver/gitleaks_${ver}_linux_"
    assert_no_line "$(bs_log installed.txt)" gitleaks
    run_setup devbox
    assert_eq "$(bs_fetched | grep -c gitleaks)" 1 'gitleaks downloaded twice'
}
scenario_boot_gitleaks_badsum() {
    new_setup_sandbox
    bs_tamper rel/gitleaks
    run_setup devbox
    [ "$BS_CODE" -ne 0 ] || fail 'bad checksum accepted'
    assert_match "$BS_OUT" 'sha256 mismatch for https://github.com/gitleaks/'
    assert_match "$BS_OUT" '\[X\] Installing gitleaks .*\.\.\.failed'
    assert_no_file "$BS_HOME/.local/bin/gitleaks"
}
scenario_boot_plugins_pinned() {
    new_setup_sandbox
    run_setup server; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    local name sha dir
    while IFS=$'\t' read -r name sha; do
        dir=$BS_HOME/.local/share/nowhere/plugins/$name
        assert_eq "$(git -C "$dir" rev-parse HEAD)" "$sha" "$name not at pinned SHA"
    done < <(jq -r '.plugins[] | [.name, .sha] | @tsv' "$BS_CLONE/zsh/plugins.json")
    # a plugin drifted off its pin is moved back, not left alone
    local first; first=$(jq -r '.plugins[0].name' "$BS_CLONE/zsh/plugins.json")
    dir=$BS_HOME/.local/share/nowhere/plugins/$first
    git -C "$dir" -c user.name=t -c user.email=t@t commit -q --allow-empty -m drift
    run_setup server; assert_eq "$BS_CODE" 0 "rerun failed: $BS_OUT"
    assert_eq "$(git -C "$dir" rev-parse HEAD)" "$(jq -r '.plugins[0].sha' "$BS_CLONE/zsh/plugins.json")" 'drift not corrected'
}
scenario_boot_release_core() {
    new_setup_sandbox
    run_setup server; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    local t ver
    for t in starship carapace eza hexyl bandwhich; do
        ver=$(jq -r --arg n "$t" '.tools[] | select(.name == $n) | .release.version' "$BS_CLONE/tools.json")
        [ -x "$BS_HOME/.local/bin/$t" ] || fail "$t not installed"
        assert_match "$("$BS_HOME/.local/bin/$t" --version)" "$t $ver"
    done
    assert_no_file "$BS_HOME/.local/bin/helm"
    run_setup server; assert_eq "$BS_CODE" 0 "rerun failed: $BS_OUT"
    for t in starship carapace eza hexyl bandwhich; do
        assert_eq "$(bs_fetched | grep -c "$t")" 1 "$t downloaded twice"
    done
}
scenario_boot_release_dev() {
    new_setup_sandbox
    run_setup devbox; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    local t
    for t in helm k9s tofu sops age age-keygen; do
        [ -x "$BS_HOME/.local/bin/$t" ] || fail "$t not installed"
        assert_match "$("$BS_HOME/.local/bin/$t" version)" "^$t "
    done
    [ ! -e "$BS_HOME/.local/bin/terraform" ] || fail 'terraform installed (OpenTofu only)'
}
scenario_boot_release_caps() {
    # bandwhich gets its capabilities once, and again only when it is replaced
    new_setup_sandbox
    local bin=$BS_HOME/.local/bin/bandwhich caps
    caps=$(jq -r '.tools[] | select(.name == "bandwhich") | .release.caps' "$BS_CLONE/tools.json")
    assert_match "$caps" '^cap_[a-z_,]+\+ep$'
    run_setup server; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    assert_eq "$(bs_log setcap.log)" "setcap $caps $bin"
    assert_line "$(bs_log installed.txt)" libcap2-bin
    run_setup server; assert_eq "$BS_CODE" 0 "rerun failed: $BS_OUT"
    assert_eq "$(bs_log setcap.log | wc -l)" 1 'capabilities granted again'
    # a new pin replaces the binary (the fake archive still prints the old
    # version, which is all this needs): it is granted them again
    jq '(.tools[] | select(.name == "bandwhich") | .release.version) = "0.99.0"' \
        "$BS_CLONE/tools.json" > "$BS_ROOT/t.json" && mv "$BS_ROOT/t.json" "$BS_CLONE/tools.json"
    run_setup server; assert_eq "$BS_CODE" 0 "repin run failed: $BS_OUT"
    assert_eq "$(bs_log setcap.log | wc -l)" 2 'replaced binary not granted its capabilities'
}
scenario_boot_package_file() {
    local NOWHERE_GUI=1 version
    new_setup_sandbox
    version=$(jq -r '.tools[] | select(.name == "veracrypt") | .deb.version' "$BS_CLONE/tools.json")
    run_setup devbox; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    assert_line "$BS_OUT" "[*] Installing veracrypt $version...done."
    assert_line "$(bs_log debs.txt)" "veracrypt $version"
    run_setup devbox; assert_eq "$BS_CODE" 0 "rerun failed: $BS_OUT"
    assert_eq "$(bs_log debs.txt | wc -l)" 1 'installed again'
    # an older one is brought to the version Nowhere names, a newer one stays
    echo 'veracrypt 1.0' > "$BS_BIN/debs.txt"
    run_setup devbox; assert_line "$(bs_log debs.txt)" "veracrypt $version"
    echo 'veracrypt 99.0' > "$BS_BIN/debs.txt"
    run_setup devbox; assert_eq "$(bs_log debs.txt)" 'veracrypt 99.0'
    # a download that isn't the pinned one is never installed
    rm "$BS_BIN/debs.txt"; bs_tamper rel/package.deb
    run_setup devbox; assert_eq "$BS_CODE" 1 'a tampered package passed'
    assert_match "$BS_OUT" 'sha256 mismatch'
    assert_empty "$(bs_log debs.txt)" 'a tampered package was installed'
}
scenario_boot_linux_routes() {
    local m=$REPO_ROOT/tools.json miss
    # Every core tool needs an apt id, a pinned release or an installer on Linux.
    miss=$(jq -r '.tools[] | select(.layer == "core") | select((.packages.apt // .release // .installer) | not) | .name' "$m")
    assert_empty "$miss" 'core tools with no Linux route'
    # every release pins a version and a sha256 for both arches
    miss=$(jq -r '.tools[] | select(.release) | select((.release.version | test("^[0-9]+\\.[0-9]+\\.[0-9]+$") | not) or (.release.sha256.x64 | test("^[0-9a-f]{64}$") | not) or (.release.sha256.arm64 | test("^[0-9a-f]{64}$") | not)) | .name' "$m")
    assert_empty "$miss" 'release pins incomplete'
    # every dev tool has a Linux route too, but DiskGenius, WizTree and HxD, which are Windows only (Linux gets GParted, and gdu and hexyl everywhere)
    miss=$(jq -r '.tools[] | select(.layer == "dev") | select(.name != "diskgenius" and .name != "wiztree" and .name != "hxd") | select((.packages.apt // .release // .deb // .installer) | not) | .name' "$m")
    assert_empty "$miss" 'dev tools with no Linux route'
    # every package file pins a version, and a sha256 for each release it is for
    miss=$(jq -r '.tools[] | select(.deb) | select((.deb.package and (.deb.version | test("^[0-9.]+$")) and ([.deb.releases[] | .name and (.sha256.x64 | test("^[0-9a-f]{64}$"))] | length > 0 and all)) | not) | .name' "$m")
    assert_empty "$miss" 'package files incomplete'
    # every vendor repository pins its key and names a package
    miss=$(jq -r '.tools[] | select(.aptRepo) | select(([.aptRepo.signer | ., .releases[]? | (.url and (.fingerprints | length > 0 and all(test("^[0-9A-F]{40}$"))))] | all | not) or (.packages.apt | not) or (.aptRepo.uris | not) or (.aptRepo.suites | not)) | .name' "$m")
    assert_empty "$miss" 'apt repositories incomplete'
}
scenario_boot_login_shell() {
    new_setup_sandbox
    run_setup user; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    local zsh; zsh=$(PATH="$BS_BIN:$(host_bin)" command -v zsh)
    assert_eq "$(bs_log chsh.log)" "chsh -s $zsh $(id -un)" 'login shell set to zsh'
    run_setup user; assert_eq "$BS_CODE" 0 "second setup failed: $BS_OUT"
    assert_eq "$(bs_log chsh.log | wc -l)" 1 'login shell changed again'
}
scenario_boot_python() {
    local want; want=$(jq -r .python "$REPO_ROOT/tools.json")
    assert_match "$want" '^[0-9]+\.[0-9]+$'
    new_setup_sandbox
    run_setup server; assert_eq "$BS_CODE" 0 "setup failed: $BS_OUT"
    assert_line "$(bs_log uv.log)" "uv python install $want --default --preview-features python-install-default"
    assert_match "$("$BS_HOME/.local/bin/python3" --version)" "^Python $want\."
    run_setup server; assert_eq "$BS_CODE" 0 "second setup failed: $BS_OUT"
    assert_eq "$(bs_log uv.log | grep -c 'python install')" 1 'Python reinstalled at its pin'
}
