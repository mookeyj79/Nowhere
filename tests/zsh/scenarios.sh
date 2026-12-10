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

# --- profile: theme file -----------------------------------------------------------
# A complete install with silent shims, so that a clean start prints nothing.
theme_silent_shim() { printf "#!/bin/sh\n" > "$1"; }
scenario_theme_file_sourced() {
    reset_session; SESSION_TOOLS=$CORE_TOOLS; SESSION_PLUGINS=$ALL_PLUGINS; SESSION_SHIM=theme_silent_shim
    SESSION_THEME_FILE='echo "theme ran"'
    session devbox
    assert_empty "$ERR"
    assert_eq "$OUT" 'theme ran' 'theme file output'
}
scenario_theme_file_last() {
    reset_session; SESSION_TOOLS=$CORE_TOOLS; SESSION_PLUGINS=$ALL_PLUGINS; SESSION_SHIM=theme_silent_shim
    SESSION_THEME_FILE='ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE=fg=red
ZSH_HIGHLIGHT_STYLES[comment]=fg=yellow'
    session devbox 'echo "ghost=$ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE"; echo "comment=$ZSH_HIGHLIGHT_STYLES[comment]"
        echo "string=$ZSH_HIGHLIGHT_STYLES[single-quoted-argument]"'
    assert_empty "$ERR"
    assert_line "$OUT" 'ghost=fg=red'
    assert_line "$OUT" 'comment=fg=yellow'
    assert_line "$OUT" 'string=fg=green'   # untouched: still the conf.d style
}
scenario_theme_file_absent() {
    reset_session; SESSION_TOOLS=$CORE_TOOLS; SESSION_PLUGINS=$ALL_PLUGINS; SESSION_SHIM=theme_silent_shim
    session devbox
    assert_eq "$CODE" 0 'exit code'
    assert_empty "$ERR"
    assert_empty "$OUT" 'no theme file prints nothing'
}

# --- profile: plugin directory convention ----------------------------------------
scenario_plugin_skip() {
    reset_session; SESSION_TOOLS="$CORE_TOOLS"
    session devbox 'echo "ok"'
    assert_empty "$ERR"; assert_line "$OUT" ok
    assert_eq "$(count_matching "$OUT" bootstrap)" 1 'one hint for missing plugins'
}
scenario_plugin_load() {
    reset_session; SESSION_TOOLS="$CORE_TOOLS"
    SESSION_PLUGINS="zsh-autosuggestions:zsh-autosuggestions.zsh:AS_LOADED zsh-history-substring-search:zsh-history-substring-search.zsh:HS_LOADED zsh-syntax-highlighting:zsh-syntax-highlighting.zsh:SYNTAX_LOADED"
    session server 'echo "syntax=$SYNTAX_LOADED order=$ORDER"'
    assert_empty "$ERR"
    assert_line "$OUT" 'syntax=1 order=zsh-autosuggestions,zsh-history-substring-search,zsh-syntax-highlighting,'
    assert_eq "$(count_matching "$OUT" 'run bootstrap')" 0 'no hint when plugins present'
}

# --- bootstrap --------------------------------------------------------------------
scenario_boot_reject_role() {
    new_bootstrap_sandbox
    run_bootstrap laptop
    [ "$BS_CODE" -ne 0 ] || fail 'invalid role accepted'
    assert_no_file "$BS_HOME/.zshrc"
    assert_empty "$(bs_log apt.log)"
}
scenario_boot_manifest_sane() {
    local m=$REPO_ROOT/shared/tools.json dup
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
    new_bootstrap_sandbox
    run_bootstrap devbox; assert_eq "$BS_CODE" 0 "bootstrap failed: $BS_OUT"
    local installed id
    installed=$(bs_log installed.txt)
    for id in $(jq -r '.tools[] | .packages.apt // empty' "$BS_CLONE/shared/tools.json"); do
        assert_line "$installed" "$id"
    done
    assert_line "$installed" gh
}
scenario_boot_tools_server() {
    new_bootstrap_sandbox
    run_bootstrap server; assert_eq "$BS_CODE" 0 "bootstrap failed: $BS_OUT"
    local installed
    installed=$(bs_log installed.txt)
    assert_line "$installed" zoxide
    assert_no_line "$installed" gh
}
scenario_boot_tools_user() {
    new_bootstrap_sandbox
    run_bootstrap user; assert_eq "$BS_CODE" 0 "bootstrap failed: $BS_OUT"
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
    new_bootstrap_sandbox
    run_bootstrap devbox; assert_eq "$BS_CODE" 0 "bootstrap failed: $BS_OUT"
    assert_eq "$(bs_log curl.log | grep -c astral.sh)" 1 'uv installer runs once'
    assert_file "$BS_BIN/uv"
}
scenario_boot_uv_present() {
    new_bootstrap_sandbox
    printf '#!/bin/sh\n' > "$BS_BIN/uv"; chmod +x "$BS_BIN/uv"
    run_bootstrap devbox; assert_eq "$BS_CODE" 0 "bootstrap failed: $BS_OUT"
    assert_eq "$(bs_log curl.log | grep -c astral.sh)" 0 'uv installer skipped'
}
scenario_boot_uv_sandboxed() {
    new_bootstrap_sandbox
    printf 'command -v uv || true\n' > "$BS_CLONE/probe-uv.sh"
    bs_run probe-uv.sh
    assert_empty "$BS_OUT" 'uv resolves outside the fake bin'
    cp "$BS_BIN/uv.fake" "$BS_BIN/uv"
    bs_run probe-uv.sh
    assert_eq "$BS_OUT" "$BS_BIN/uv" 'uv resolves to the fake'
}
scenario_boot_stub() {
    new_bootstrap_sandbox
    run_bootstrap server; assert_eq "$BS_CODE" 0 "bootstrap failed: $BS_OUT"
    local stub; stub=$(cat "$BS_HOME/.zshrc")
    assert_match "$stub" "NOWHERE_ROLE='server'"
    assert_match "$stub" "source '$BS_CLONE/zsh/profile.zsh'"
}
scenario_boot_stub_backup() {
    new_bootstrap_sandbox
    echo 'my precious zshrc' > "$BS_HOME/.zshrc"
    run_bootstrap devbox; assert_eq "$BS_CODE" 0 "bootstrap failed: $BS_OUT"
    local baks; baks=$(ls -A "$BS_HOME" | grep -c '^\.zshrc\.bak-' || true)
    assert_eq "$baks" 1 'backup count'
    assert_match "$(cat "$BS_HOME"/.zshrc.bak-*)" 'my precious zshrc'
    assert_match "$(cat "$BS_HOME/.zshrc")" NOWHERE_ROLE
}
scenario_boot_local_seed() {
    new_bootstrap_sandbox
    run_bootstrap devbox; assert_eq "$BS_CODE" 0 "bootstrap failed: $BS_OUT"
    local f=$BS_HOME/.config/nowhere/local.zsh
    cmp -s "$f" "$BS_CLONE/zsh/local.zsh.example" || fail 'override differs from example'
    assert_eq "$(stat -c %a "$f")" 600 'override mode'
}
scenario_boot_local_keep() {
    new_bootstrap_sandbox
    mkdir -p "$BS_HOME/.config/nowhere"
    local f=$BS_HOME/.config/nowhere/local.zsh
    echo 'export MY_TOKEN=keep' > "$f"; chmod 644 "$f"
    local before; before=$(cksum < "$f")
    run_bootstrap devbox; assert_eq "$BS_CODE" 0 "bootstrap failed: $BS_OUT"
    assert_eq "$(cksum < "$f")" "$before" 'override changed'
    assert_eq "$(stat -c %a "$f")" 644 'override mode touched'
}
scenario_boot_hooks() {
    new_bootstrap_sandbox
    run_bootstrap devbox; assert_eq "$BS_CODE" 0 "bootstrap failed: $BS_OUT"
    assert_eq "$(git -C "$BS_CLONE" config core.hooksPath)" .githooks
}
scenario_boot_welcome() {
    new_bootstrap_sandbox
    run_bootstrap user; assert_eq "$BS_CODE" 0 "bootstrap failed: $BS_OUT"
    assert_eq "$(tail -n 1 <<< "$BS_OUT")" 'Welcome to Nowhere.'
}
scenario_boot_hooks_copied() {
    new_bootstrap_sandbox
    rm -rf "$BS_CLONE/.git"
    run_bootstrap devbox; assert_eq "$BS_CODE" 0 "bootstrap failed: $BS_OUT"
    assert_match "$BS_OUT" 'secrets hook skipped'
    assert_match "$BS_OUT" 'bootstrap complete'
}
scenario_boot_idempotent() {
    new_bootstrap_sandbox
    run_bootstrap devbox; assert_eq "$BS_CODE" 0 "first run failed: $BS_OUT"
    local apt1 curl1 stub1 over1
    apt1=$(bs_log apt.log); curl1=$(bs_log curl.log)
    stub1=$(stat -c %Y "$BS_HOME/.zshrc"); over1=$(stat -c %Y "$BS_HOME/.config/nowhere/local.zsh")
    sleep 1
    run_bootstrap devbox; assert_eq "$BS_CODE" 0 "second run failed: $BS_OUT"
    assert_eq "$(bs_log apt.log)" "$apt1" 'apt called again'
    assert_eq "$(bs_log curl.log)" "$curl1" 'curl called again'
    assert_eq "$(stat -c %Y "$BS_HOME/.zshrc")" "$stub1" 'stub rewritten'
    assert_eq "$(stat -c %Y "$BS_HOME/.config/nowhere/local.zsh")" "$over1" 'override rewritten'
    assert_eq "$(ls -A "$BS_HOME" | grep -c bak- || true)" 0 'backups made'
}
scenario_boot_gitleaks_release() {
    new_bootstrap_sandbox
    run_bootstrap server; assert_eq "$BS_CODE" 0 "bootstrap failed: $BS_OUT"
    local ver; ver=$(jq -r '.tools[] | select(.name == "gitleaks") | .release.version' "$BS_CLONE/shared/tools.json")
    [ -x "$BS_HOME/.local/bin/gitleaks" ] || fail 'gitleaks not installed'
    assert_eq "$("$BS_HOME/.local/bin/gitleaks" version)" "gitleaks $ver"
    assert_match "$(bs_log curl.log)" "download/v$ver/gitleaks_${ver}_linux_"
    assert_no_line "$(bs_log installed.txt)" gitleaks
    run_bootstrap server
    assert_eq "$(bs_log curl.log | grep -c gitleaks)" 1 'gitleaks downloaded twice'
}
scenario_boot_gitleaks_badsum() {
    new_bootstrap_sandbox
    local zeros; zeros=$(printf '0%.0s' $(seq 64))
    jq --arg z "$zeros" '(.tools[] | select(.release) | .release.sha256[]) |= $z' \
        "$BS_CLONE/shared/tools.json" > "$BS_ROOT/t.json" && mv "$BS_ROOT/t.json" "$BS_CLONE/shared/tools.json"
    run_bootstrap server
    [ "$BS_CODE" -ne 0 ] || fail 'bad checksum accepted'
    assert_match "$BS_OUT" 'checksum'
    assert_no_file "$BS_HOME/.local/bin/gitleaks"
}
scenario_boot_plugins_pinned() {
    new_bootstrap_sandbox
    run_bootstrap server; assert_eq "$BS_CODE" 0 "bootstrap failed: $BS_OUT"
    local name sha dir
    while IFS=$'\t' read -r name sha; do
        dir=$BS_HOME/.local/share/nowhere/plugins/$name
        assert_eq "$(git -C "$dir" rev-parse HEAD)" "$sha" "$name not at pinned SHA"
    done < <(jq -r '.plugins[] | [.name, .sha] | @tsv' "$BS_CLONE/zsh/plugins.json")
    # a plugin drifted off its pin is moved back, not left alone
    local first; first=$(jq -r '.plugins[0].name' "$BS_CLONE/zsh/plugins.json")
    dir=$BS_HOME/.local/share/nowhere/plugins/$first
    git -C "$dir" -c user.name=t -c user.email=t@t commit -q --allow-empty -m drift
    run_bootstrap server; assert_eq "$BS_CODE" 0 "rerun failed: $BS_OUT"
    assert_eq "$(git -C "$dir" rev-parse HEAD)" "$(jq -r '.plugins[0].sha' "$BS_CLONE/zsh/plugins.json")" 'drift not corrected'
}
scenario_boot_release_core() {
    new_bootstrap_sandbox
    run_bootstrap server; assert_eq "$BS_CODE" 0 "bootstrap failed: $BS_OUT"
    local t ver
    for t in starship carapace gitleaks eza hexyl bandwhich; do
        ver=$(jq -r --arg n "$t" '.tools[] | select(.name == $n) | .release.version' "$BS_CLONE/shared/tools.json")
        [ -x "$BS_HOME/.local/bin/$t" ] || fail "$t not installed"
        assert_match "$("$BS_HOME/.local/bin/$t" --version)" "$t $ver"
    done
    assert_no_file "$BS_HOME/.local/bin/helm"
    run_bootstrap server; assert_eq "$BS_CODE" 0 "rerun failed: $BS_OUT"
    for t in starship carapace gitleaks eza hexyl bandwhich; do
        assert_eq "$(bs_log curl.log | grep -c "$t")" 1 "$t downloaded twice"
    done
}
scenario_boot_release_dev() {
    new_bootstrap_sandbox
    run_bootstrap devbox; assert_eq "$BS_CODE" 0 "bootstrap failed: $BS_OUT"
    local t
    for t in helm k9s tofu sops age age-keygen; do
        [ -x "$BS_HOME/.local/bin/$t" ] || fail "$t not installed"
        assert_match "$("$BS_HOME/.local/bin/$t" version)" "^$t "
    done
    [ ! -e "$BS_HOME/.local/bin/terraform" ] || fail 'terraform installed (OpenTofu only)'
}
scenario_boot_release_caps() {
    # bandwhich gets its capabilities once, and again only when it is replaced
    new_bootstrap_sandbox
    local bin=$BS_HOME/.local/bin/bandwhich caps
    caps=$(jq -r '.tools[] | select(.name == "bandwhich") | .release.caps' "$BS_CLONE/shared/tools.json")
    assert_match "$caps" '^cap_[a-z_,]+\+ep$'
    run_bootstrap server; assert_eq "$BS_CODE" 0 "bootstrap failed: $BS_OUT"
    assert_eq "$(bs_log setcap.log)" "setcap $caps $bin"
    assert_line "$(bs_log installed.txt)" libcap2-bin
    run_bootstrap server; assert_eq "$BS_CODE" 0 "rerun failed: $BS_OUT"
    assert_eq "$(bs_log setcap.log | wc -l)" 1 'capabilities granted again'
    # a new pin replaces the binary (the fake archive still prints the old
    # version, which is all this needs): it is granted them again
    jq '(.tools[] | select(.name == "bandwhich") | .release.version) = "0.99.0"' \
        "$BS_CLONE/shared/tools.json" > "$BS_ROOT/t.json" && mv "$BS_ROOT/t.json" "$BS_CLONE/shared/tools.json"
    run_bootstrap server; assert_eq "$BS_CODE" 0 "repin run failed: $BS_OUT"
    assert_eq "$(bs_log setcap.log | wc -l)" 2 'replaced binary not granted its capabilities'
}
scenario_boot_linux_routes() {
    local m=$REPO_ROOT/shared/tools.json miss
    # Every core tool needs an apt id, a pinned release or an installer on Linux.
    miss=$(jq -r '.tools[] | select(.layer == "core") | select((.packages.apt // .release // .installer) | not) | .name' "$m")
    assert_empty "$miss" 'core tools with no Linux route'
    # every release pins a version and a sha256 for both arches
    miss=$(jq -r '.tools[] | select(.release) | select((.release.version | test("^[0-9]+\\.[0-9]+\\.[0-9]+$") | not) or (.release.sha256.x64 | test("^[0-9a-f]{64}$") | not) or (.release.sha256.arm64 | test("^[0-9a-f]{64}$") | not)) | .name' "$m")
    assert_empty "$miss" 'release pins incomplete'
    # every dev tool has a Linux route too (code comes from Microsoft's repository)
    miss=$(jq -r '.tools[] | select(.layer == "dev") | select((.packages.apt // .release // .installer) | not) | .name' "$m")
    assert_empty "$miss" 'dev tools with no Linux route'
    # every vendor repository pins its key and names a package
    miss=$(jq -r '.tools[] | select(.aptRepo) | select((.aptRepo.signer.sha256 | test("^[0-9a-f]{64}$") | not) or (.packages.apt | not) or (.aptRepo.uris | not) or (.aptRepo.suites | not)) | .name' "$m")
    assert_empty "$miss" 'apt repositories incomplete'
}
scenario_boot_login_shell() {
    new_bootstrap_sandbox
    run_bootstrap user; assert_eq "$BS_CODE" 0 "bootstrap failed: $BS_OUT"
    local zsh; zsh=$(PATH="$BS_BIN:$(host_bin)" command -v zsh)
    assert_eq "$(bs_log chsh.log)" "chsh -s $zsh $(id -un)" 'login shell set to zsh'
    run_bootstrap user; assert_eq "$BS_CODE" 0 "second bootstrap failed: $BS_OUT"
    assert_eq "$(bs_log chsh.log | wc -l)" 1 'login shell changed again'
}
scenario_boot_python() {
    local want; want=$(jq -r .python "$REPO_ROOT/shared/tools.json")
    assert_match "$want" '^[0-9]+\.[0-9]+$'
    new_bootstrap_sandbox
    run_bootstrap server; assert_eq "$BS_CODE" 0 "bootstrap failed: $BS_OUT"
    assert_line "$(bs_log uv.log)" "uv python install $want --default --preview-features python-install-default"
    assert_match "$("$BS_HOME/.local/bin/python3" --version)" "^Python $want\."
    run_bootstrap server; assert_eq "$BS_CODE" 0 "second bootstrap failed: $BS_OUT"
    assert_eq "$(bs_log uv.log | grep -c 'python install')" 1 'Python reinstalled at its pin'
}
