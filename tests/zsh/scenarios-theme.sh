#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034
# Scenarios for the theme script, theme/theme.sh (ticket #46). Sourced by run.sh;
# ids and pwsh counterparts live in tests/zsh/scenarios-theme.txt.
#
# The script runs offline against the fixture ports in tests/fixtures/themes:
# theme_sandbox packs each fixture source as a codeload-style tarball under a
# file:// base URL and writes the fixture manifest with their real sha256s.

# theme_sandbox  sets TH_SB TH_HOME TH_BIN; btop, nvim, nano, carapace and k9s are shims that
# only exist, bat logs its cache build and makes the target.
theme_sandbox() {
    TH_SB=$(new_dir); TH_HOME=$TH_SB/home; TH_BIN=$TH_SB/bin
    mkdir -p "$TH_HOME/.config/nowhere" "$TH_BIN" "$TH_SB/base" "$TH_SB/pack"
    local fx=$REPO_ROOT/tests/fixtures/themes m=$TH_SB/themes.json id repo commit top tgz
    cp "$fx/themes.json" "$m"
    for id in $(jq -r '.sources | keys[]' "$m"); do
        repo=$(jq -r --arg i "$id" '.sources[$i].repo' "$m"); commit=$(jq -r --arg i "$id" '.sources[$i].commit' "$m")
        [ -d "$fx/src/$repo" ] || continue
        top=${repo#*/}-$commit
        mkdir -p "$TH_SB/pack/$top" "$TH_SB/base/$repo/tar.gz"
        cp -r "$fx/src/$repo/." "$TH_SB/pack/$top/"
        tgz=$TH_SB/base/$repo/tar.gz/$commit
        tar -czf "$tgz" -C "$TH_SB/pack" "$top"
        jq --arg i "$id" --arg s "$(sha256sum "$tgz" | cut -d' ' -f1)" '.sources[$i].sha256 = $s' "$m" > "$m.new" && mv "$m.new" "$m"
    done
    local t
    for t in btop nvim nano carapace k9s; do printf '#!/bin/sh\nexit 0\n' > "$TH_BIN/$t"; chmod +x "$TH_BIN/$t"; done
    cat > "$TH_BIN/bat" << EOF
#!/bin/sh
echo "\$*" >> "$TH_SB/bat.log"
prev=""; for a in "\$@"; do [ "\$prev" = --target ] && mkdir -p "\$a" && touch "\$a/themes.bin"; prev=\$a; done
EOF
    chmod +x "$TH_BIN/bat"
}

# theme_run [args...]  the script in the sandbox, stdin from TH_STDIN.
# Sets TH_OUT (stdout and stderr) and TH_CODE.
theme_run() {
    TH_CODE=0
    TH_OUT=$(env -i HOME="$TH_HOME" PATH="$TH_BIN:$(host_bin)" \
        NOWHERE_THEME_BASE_URL="file://$TH_SB/base" NOWHERE_THEME_MANIFEST="$TH_SB/themes.json" \
        bash "$REPO_ROOT/theme/theme.sh" "$@" 2>&1 <<< "${TH_STDIN:-}") || TH_CODE=$?
}

# theme_source <bash code> [args...]  the script sourced (so main does not run) in
# the sandbox, then the code with the args. Sets TH_OUT (stdout and stderr) and TH_CODE.
theme_source() {
    local code=$1; shift
    TH_CODE=0
    TH_OUT=$(env -i HOME="$TH_HOME" PATH="$TH_BIN:$(host_bin)" \
        NOWHERE_THEME_BASE_URL="file://$TH_SB/base" NOWHERE_THEME_MANIFEST="$TH_SB/themes.json" \
        bash -c "s=\$1; shift; . \"\$s\"; $code" theme "$REPO_ROOT/theme/theme.sh" "$@" 2>&1) || TH_CODE=$?
}

# theme_tool <theme> <tool> <editors 0|1> [port file]  one tool staged alone into
# TH_DIR, with this port file (none: the fallback) in place of the theme's.
# TH_OUT ends with "ported=... fallback=...".
theme_tool() {
    TH_DIR=$(new_dir)
    theme_source 'port=$5; port_file() { printf "%s" "$port"; }
        t=$(theme_json "$1"); load_colors "$t"; stage_tool "$2" "$t" "$4" "$3"
        echo "ported=${PORTED[*]} fallback=${FALLBACK[*]}"' "$1" "$2" "$3" "$TH_DIR" "${4:-}"
}
theme_staged() { (cd "$TH_DIR" && find . -type f | sort | tr '\n' ' '); }

# theme_env <probe>  source the theme file in a real zsh session; OUT, ERR, CODE.
theme_env() {
    reset_session; SESSION_THEME_FILE=$(cat "$TH_HOME/.config/nowhere/theme.zsh")
    session server "$1"
}

# A snapshot of everything the script may write, to show a run changed nothing.
theme_snapshot() {
    (cd "$TH_HOME" && find . -type f -print0 | sort -z | xargs -0 sha256sum)
}

TH_CFG='.config/nowhere'
TH_FX=$REPO_ROOT/tests/fixtures/themes/src/fixture/ports

scenario_theme_apply() {
    theme_sandbox
    mkdir -p "$TH_HOME/.config/btop"
    printf 'update_ms = 2000\ncolor_theme = "Default"\n' > "$TH_HOME/.config/btop/btop.conf"
    theme_run fixture-dark
    assert_eq "$TH_CODE" 0 "apply failed: $TH_OUT"
    assert_eq "$(tail -n 1 <<< "$TH_OUT")" "Terminal colors are not changed: match the terminal with fixture-dark's terminal port, https://example.invalid/fixture-dark-terminal"
    local d=$TH_HOME/$TH_CFG/theme
    assert_eq "$(head -n 1 "$TH_HOME/$TH_CFG/theme.zsh")" '# nowhere-theme: fixture-dark'
    theme_env 'print -r -- "fzf=$FZF_DEFAULT_OPTS"; print -r -- "bat=$BAT_THEME"; print -r -- "less=$LESS"
        print -r -- "hexyl=$HEXYL_COLOR_OFFSET $HEXYL_COLOR_NONASCII"; print -r -- "path=$PATH"
        print -r -- "eza=$EZA_CONFIG_DIR"; print -r -- "rg=$RIPGREP_CONFIG_PATH"; print -r -- "starship=$STARSHIP_CONFIG"
        print -r -- "glamour=$GLAMOUR_STYLE"; print -r -- "buildkit=$BUILDKIT_COLORS"; print -r -- "k9s=$K9S_SKIN"'
    assert_empty "$ERR"
    # each tool takes the theme's own port
    assert_line "$OUT" 'fzf=--color=bg:#0a0a0a,fg:#f0f0f0 --color=hl:#ff0000'
    assert_line "$OUT" 'bat=fixture-dark'
    assert_line "$OUT" 'less=-R -F -X -i --use-color -DPWk$ -DSkb$'
    assert_line "$OUT" 'hexyl=#808080 #cc00cc'
    assert_no_line "$OUT" 'path=/not/taken'
    assert_line "$OUT" "eza=$d/eza"
    assert_line "$OUT" "rg=$d/ripgreprc"
    assert_line "$OUT" "starship=$d/starship.toml"
    assert_line "$OUT" "glamour=$d/gh-markdown.json"
    assert_eq "$(cat "$d/gh-markdown.json")" "$(cat "$TH_FX/gh/markdown.json")"
    assert_line "$OUT" 'buildkit=run=green:error=red'
    assert_eq "$(cat "$d/gitconfig")" "$(cat "$TH_FX/git/gitconfig")"
    # git reads it through the include in Nowhere's gitconfig
    assert_eq "$(HOME=$TH_HOME git config --file "$REPO_ROOT/shared/config/gitconfig" --includes --get color.diff.old)" '#aa0000'
    # carapace had no styles.json, so it gets the port's
    assert_eq "$(cat "$TH_HOME/.config/carapace/styles.json")" "$(cat "$TH_FX/carapace/styles.json")"
    # k9s: the port as skins/nowhere.yaml, marked, and picked by K9S_SKIN
    assert_line "$OUT" 'k9s=nowhere'
    assert_eq "$(cat "$TH_HOME/.config/k9s/skins/nowhere.yaml")" "# nowhere-theme: fixture-dark"$'\n'"$(cat "$TH_FX/k9s/dark.yaml")"
    assert_eq "$(cat "$d/eza/theme.yml")" "$(cat "$TH_FX/eza/dark.yml")"
    # server-motd: the port's [colors] table, for the login hooks' --colors
    assert_eq "$(cat "$d/server-motd.toml")" "$(cat "$TH_FX/server-motd/colors.toml")"
    assert_eq "$(cat "$d/ripgreprc")" "$(cat "$REPO_ROOT/shared/config/ripgreprc")"$'\n''--colors=path:fg:1,2,3'
    assert_file "$d/bat/themes/fixture-dark.tmTheme"
    assert_match "$(cat "$TH_SB/bat.log")" "^cache --build --source .*/bat --target .*/bat/cache$"
    # Starship keeps its layout and gains a palette of the terminal colors
    assert_line "$(cat "$d/starship.toml")" "palette = 'nowhere'"
    assert_line "$(cat "$d/starship.toml")" "blue   = '#142434'"
    # segment text is black or white, whichever contrasts more with its fill
    assert_line "$(cat "$d/starship.toml")" "on_blue   = '#ffffff'"
    assert_line "$(cat "$d/starship.toml")" 'style             = "bg:blue fg:on_blue"'
    assert_eq "$(grep -c '^\[' "$d/starship.toml")" "$(($(grep -c '^\[' "$REPO_ROOT/shared/starship.toml") + 1))"
    # btop: the port as nowhere.theme, selected in btop.conf, nothing else changed
    assert_eq "$(cat "$TH_HOME/.config/btop/themes/nowhere.theme")" "$(cat "$TH_FX/btop/dark.theme")"
    assert_eq "$(cat "$TH_HOME/.config/btop/btop.conf")" $'update_ms = 2000\ncolor_theme = "nowhere"'
    # no editors unless asked for
    assert_no_file "$TH_HOME/.config/nvim/plugin/nowhere-theme.lua"
    assert_no_file "$TH_HOME/.nanorc"
    # nothing left behind
    assert_empty "$(find "$TH_HOME/$TH_CFG" -maxdepth 1 -name '.theme-staging*')"
}

scenario_theme_fallback() {
    theme_sandbox
    theme_run fixture-light
    assert_eq "$TH_CODE" 0 "apply failed: $TH_OUT"
    local d=$TH_HOME/$TH_CFG/theme
    # fixture-light's terminal colors: slot i is (16i, 100, 200), background 250,250,250
    theme_env 'print -r -- "fzf=$FZF_DEFAULT_OPTS"; print -r -- "hexyl=$HEXYL_COLOR_OFFSET"
        [[ $LESS_TERMCAP_md == $'"'"'\e[1;38;2;64;100;200m'"'"' ]] && print md-ok
        print -r -- "ghost=$ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE"; print -r -- "buildkit=$BUILDKIT_COLORS"
        zstyle -a ":completion:*" list-colors lc; print -r -- "list=${(j: :)lc}"
        for k in ${(k)ZSH_HIGHLIGHT_STYLES}; do print -r -- "style:$k=$ZSH_HIGHLIGHT_STYLES[$k]"; done'
    assert_empty "$ERR"
    assert_match "$OUT" '^fzf=--color=fg:#0a0a0a,bg:#fafafa,hl:#4064c8,'
    assert_line "$OUT" 'hexyl=#8064c8'
    assert_line "$OUT" md-ok
    assert_line "$(cat "$d/ripgreprc")" '--colors=path:fg:80,100,200'
    assert_match "$(cat "$d/eza/theme.yml")" 'directory: \{foreground: "#4064c8", is_bold: true\}'
    assert_line "$(cat "$d/starship.toml")" "blue   = '#4064c8'"
    assert_line "$(cat "$d/gitconfig")" $'\told = "#1064c8"'
    assert_match "$(cat "$d/gh-markdown.json")" '"color": "#0a0a0a"'
    jq -e . "$d/gh-markdown.json" > /dev/null || fail "the gh fallback is not JSON"
    assert_line "$OUT" 'buildkit=run=32,100,200:cancel=48,100,200:warning=48,100,200:error=16,100,200'
    assert_eq "$(jq -r .carapace.Value "$TH_HOME/.config/carapace/styles.json")" '#0a0a0a'
    assert_line "$(cat "$TH_HOME/.config/k9s/skins/nowhere.yaml")" "    bgColor: '#fafafa'"
    assert_line "$(cat "$TH_HOME/.config/k9s/skins/nowhere.yaml")" "      cursorBgColor: '#4064c8'"
    assert_match "$OUT" '^list=no=38;2;10;10;10 .*di=1;38;2;64;100;200 '
    # server-motd: statuses keep their meaning (ok green, warn yellow, crit and unavailable red)
    assert_eq "$(cat "$d/server-motd.toml")" "$(sed -n 1,2p "$REPO_ROOT/theme/fallback/server-motd.toml")"$'\n''border = "#8064c8"
title = "#0a0a0a"
heading = "#0a0a0a"
label = "#4064c8"
info = "#0a0a0a"
ok = "#2064c8"
warn = "#3064c8"
crit = "#1064c8"
unavailable = "#1064c8"'
    # every token both shells color takes the slot tests/syntax-colors.txt names
    local token color pk zk key slot hex base c
    while IFS='|' read -r token color pk zk; do
        case "$token" in '#'* | '') continue ;; esac
        base=${color#bright-}; slot=0
        for c in black red green yellow blue magenta cyan white; do [ "$c" = "$base" ] && break; slot=$((slot + 1)); done
        [ "$base" = "$color" ] || slot=$((slot + 8))
        hex=$(printf '#%02x64c8' $((slot * 16)))
        for key in ${zk//,/ }; do
            if [ "$key" = ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE ]; then assert_match "$OUT" "^ghost=fg=$hex(,|$)"
            else assert_match "$OUT" "^style:$key=fg=$hex(,|$)"; fi
        done
    done < <(tr -d '\r' < "$REPO_ROOT/tests/syntax-colors.txt")
    assert_match "$TH_OUT" "from its ports: none"
}

scenario_theme_tool_stage() {
    theme_sandbox
    # from the port: k9s's skin as it is, and its theme file line
    theme_tool fixture-light k9s 0 "$TH_FX/k9s/dark.yaml"
    assert_eq "$TH_CODE" 0 "staging failed: $TH_OUT"
    assert_eq "$(tail -n 1 <<< "$TH_OUT")" 'ported=k9s fallback='
    assert_eq "$(theme_staged)" './k9s.yaml ./theme.zsh '
    assert_eq "$(cat "$TH_DIR/k9s.yaml")" "$(cat "$TH_FX/k9s/dark.yaml")"
    assert_eq "$(cat "$TH_DIR/theme.zsh")" "export K9S_SKIN='nowhere'"
    # no port: the fallback, filled from the theme's terminal colors
    theme_tool fixture-light k9s 0
    assert_eq "$TH_CODE" 0 "staging failed: $TH_OUT"
    assert_eq "$(tail -n 1 <<< "$TH_OUT")" 'ported= fallback=k9s'
    assert_eq "$(theme_staged)" './k9s.yaml ./theme.zsh '
    assert_line "$(cat "$TH_DIR/k9s.yaml")" "    bgColor: '#fafafa'"
    assert_eq "$(cat "$TH_DIR/theme.zsh")" "export K9S_SKIN='nowhere'"
    # a port that fails its tool's check is refused
    printf 'not: a skin\n' > "$TH_SB/bad.yaml"
    theme_tool fixture-light k9s 0 "$TH_SB/bad.yaml"
    [ "$TH_CODE" != 0 ] || fail "a bad port was staged"
    assert_match "$TH_OUT" 'the k9s port is not a k9s skin'
    # an editor tool is staged only with --editors; nano keeps only the port's color lines
    theme_tool fixture-light nano 0 "$TH_FX/nano/nanorc"
    assert_eq "$(tail -n 1 <<< "$TH_OUT")" 'ported= fallback='
    assert_empty "$(theme_staged)"
    theme_tool fixture-light nano 1 "$TH_FX/nano/nanorc"
    assert_eq "$(tail -n 1 <<< "$TH_OUT")" 'ported=nano fallback='
    assert_eq "$(cat "$TH_DIR/nanorc")" 'set titlecolor white,blue'
    assert_no_file "$TH_DIR/theme.zsh"
}

scenario_theme_tool_fallbacks() {
    theme_sandbox
    # every tool has a fallback, so a theme without its port still colors it
    theme_source 'for t in "${TOOLS[@]}"; do declare -F "tool_${t//-/_}_fallback" > /dev/null || echo "no fallback: $t"; done'
    assert_eq "$TH_CODE" 0 "$TH_OUT"
    assert_empty "$TH_OUT"
    # and every port the manifest may name belongs to a tool that reads one
    theme_source 'for t in fzf bat eza btop less hexyl ripgrep nano nvim git gh docker carapace k9s server-motd; do
        declare -F "tool_${t//-/_}_port" > /dev/null || echo "no port rule: $t"; done'
    assert_eq "$TH_CODE" 0 "$TH_OUT"
    assert_empty "$TH_OUT"
}

scenario_theme_switch() {
    theme_sandbox
    theme_run fixture-dark; assert_eq "$TH_CODE" 0 "apply failed: $TH_OUT"
    theme_run fixture-light; assert_eq "$TH_CODE" 0 "switch failed: $TH_OUT"
    local d=$TH_HOME/$TH_CFG/theme
    assert_eq "$(head -n 1 "$TH_HOME/$TH_CFG/theme.zsh")" '# nowhere-theme: fixture-light'
    assert_no_file "$d/bat/themes/fixture-dark.tmTheme"
    assert_file "$d/bat/themes/fixture-light.tmTheme"
    assert_no_line "$(cat "$TH_HOME/$TH_CFG/theme.zsh")" "export HEXYL_COLOR_NONASCII='#cc00cc'"
}

scenario_theme_default() {
    theme_sandbox
    mkdir -p "$TH_HOME/.config/btop"
    printf 'update_ms = 2000\ncolor_theme = "Default"\n' > "$TH_HOME/.config/btop/btop.conf"
    printf 'set autoindent\n' > "$TH_HOME/.nanorc"
    theme_run --editors fixture-dark; assert_eq "$TH_CODE" 0 "apply failed: $TH_OUT"
    assert_file "$TH_HOME/.config/nvim/plugin/nowhere-theme.lua"
    assert_eq "$(cat "$TH_HOME/.nanorc")" $'set autoindent\n# >>> nowhere theme >>>\nset titlecolor white,blue\n# <<< nowhere theme <<<'
    theme_run fixture-light; assert_eq "$TH_CODE" 0 "switch failed: $TH_OUT"
    theme_run default; assert_eq "$TH_CODE" 0 "default failed: $TH_OUT"
    assert_eq "$(cat "$TH_HOME/.config/btop/btop.conf")" $'update_ms = 2000\ncolor_theme = "Default"'
    assert_no_file "$TH_HOME/.config/btop/themes/nowhere.theme"
    assert_eq "$(cat "$TH_HOME/.nanorc")" 'set autoindent'
    assert_no_file "$TH_HOME/.config/nvim/plugin/nowhere-theme.lua"
    assert_no_file "$TH_HOME/$TH_CFG/theme.zsh"
    assert_no_file "$TH_HOME/$TH_CFG/theme/server-motd.toml"
    assert_no_file "$TH_HOME/$TH_CFG/theme"
    assert_no_file "$TH_HOME/.config/carapace"
    assert_no_file "$TH_HOME/.config/k9s"
}

scenario_theme_default_btop_created() {
    theme_sandbox
    theme_run fixture-dark; assert_eq "$TH_CODE" 0 "apply failed: $TH_OUT"
    assert_eq "$(cat "$TH_HOME/.config/btop/btop.conf")" 'color_theme = "nowhere"'
    theme_run default; assert_eq "$TH_CODE" 0 "default failed: $TH_OUT"
    assert_no_file "$TH_HOME/.config/btop/btop.conf"
}

scenario_theme_carapace_own() {
    theme_sandbox
    mkdir -p "$TH_HOME/.config/carapace"
    printf '{"carapace": {"Value": "mine"}}\n' > "$TH_HOME/.config/carapace/styles.json"
    theme_run fixture-dark; assert_eq "$TH_CODE" 0 "apply failed: $TH_OUT"
    assert_match "$TH_OUT" 'left .*/carapace/styles.json alone'
    assert_eq "$(cat "$TH_HOME/.config/carapace/styles.json")" '{"carapace": {"Value": "mine"}}'
    theme_run default; assert_eq "$TH_CODE" 0 "default failed: $TH_OUT"
    assert_eq "$(cat "$TH_HOME/.config/carapace/styles.json")" '{"carapace": {"Value": "mine"}}'
}

scenario_theme_k9s_own() {
    theme_sandbox
    mkdir -p "$TH_HOME/.config/k9s/skins"
    printf 'k9s: {}\n' > "$TH_HOME/.config/k9s/skins/nowhere.yaml"
    theme_run fixture-dark; assert_eq "$TH_CODE" 0 "apply failed: $TH_OUT"
    assert_match "$TH_OUT" 'left .*/k9s/skins/nowhere.yaml alone'
    assert_eq "$(cat "$TH_HOME/.config/k9s/skins/nowhere.yaml")" 'k9s: {}'
    theme_run default; assert_eq "$TH_CODE" 0 "default failed: $TH_OUT"
    assert_eq "$(cat "$TH_HOME/.config/k9s/skins/nowhere.yaml")" 'k9s: {}'
}

scenario_theme_failed_download() {
    theme_sandbox
    theme_run fixture-dark; assert_eq "$TH_CODE" 0 "apply failed: $TH_OUT"
    local before; before=$(theme_snapshot)
    theme_run fixture-broken
    [ "$TH_CODE" != 0 ] || fail "a failed download exited 0"
    assert_match "$TH_OUT" 'download failed: .*/fixture/missing/tar.gz/.*nothing changed'
    assert_eq "$(theme_snapshot)" "$before" 'a failed download changed files'
    assert_empty "$(find "$TH_HOME/$TH_CFG" -maxdepth 1 -name '.theme-staging*')"
}

scenario_theme_bad_checksum() {
    theme_sandbox
    jq '.sources["fixture-terminals"].sha256 = ("0" * 64)' "$TH_SB/themes.json" > "$TH_SB/t.json" && mv "$TH_SB/t.json" "$TH_SB/themes.json"
    theme_run fixture-light
    [ "$TH_CODE" != 0 ] || fail "a checksum mismatch exited 0"
    assert_match "$TH_OUT" 'sha256 mismatch for .*/fixture/terminals/tar.gz/'
    assert_no_file "$TH_HOME/$TH_CFG/theme.zsh"
    assert_no_file "$TH_HOME/$TH_CFG/theme"
}

scenario_theme_foreign() {
    theme_sandbox
    printf 'export BAT_THEME=mine\n' > "$TH_HOME/$TH_CFG/theme.zsh"
    theme_run fixture-dark
    [ "$TH_CODE" != 0 ] || fail "replaced a foreign theme file"
    assert_match "$TH_OUT" 'not written by the theme script.*--force'
    assert_eq "$(cat "$TH_HOME/$TH_CFG/theme.zsh")" 'export BAT_THEME=mine'
    assert_no_file "$TH_HOME/$TH_CFG/theme"
    theme_run --force fixture-dark; assert_eq "$TH_CODE" 0 "--force failed: $TH_OUT"
    assert_eq "$(cat "$TH_HOME/$TH_CFG/theme.zsh.bak")" 'export BAT_THEME=mine'
    assert_eq "$(head -n 1 "$TH_HOME/$TH_CFG/theme.zsh")" '# nowhere-theme: fixture-dark'
}

scenario_theme_editors_remembered() {
    theme_sandbox
    theme_run --editors fixture-light; assert_eq "$TH_CODE" 0 "apply failed: $TH_OUT"
    local lua=$TH_HOME/.config/nvim/plugin/nowhere-theme.lua
    assert_line "$(cat "$lua")" "pcall(vim.cmd.colorscheme, 'nowhere')"
    assert_line "$(cat "$lua")" "vim.o.background = 'light'"
    assert_match "$(cat "$TH_HOME/$TH_CFG/theme/nvim/colors/nowhere.lua")" "bg = '#fafafa'"
    assert_match "$(cat "$TH_HOME/.nanorc")" 'set titlecolor bold,#fff,#46c'
    theme_run fixture-dark; assert_eq "$TH_CODE" 0 "switch failed: $TH_OUT"
    assert_line "$(cat "$lua")" "pcall(vim.cmd.colorscheme, 'fixture')"
    assert_line "$(cat "$lua")" "vim.o.background = 'dark'"
    assert_file "$TH_HOME/$TH_CFG/theme/nvim/colors/fixture.lua"
    theme_run --no-editors; assert_eq "$TH_CODE" 0 "--no-editors failed: $TH_OUT"
    assert_eq "$(head -n 1 "$TH_HOME/$TH_CFG/theme.zsh")" '# nowhere-theme: fixture-dark'
    assert_no_file "$lua"; assert_no_file "$TH_HOME/.nanorc"
    theme_run fixture-light; assert_eq "$TH_CODE" 0 "apply failed: $TH_OUT"
    assert_no_file "$lua"
}

scenario_theme_list() {
    theme_sandbox
    theme_run --list
    assert_eq "$TH_OUT" $'  fixture-dark\n  fixture-light\n  fixture-broken'
    theme_run fixture-light; assert_eq "$TH_CODE" 0 "apply failed: $TH_OUT"
    theme_run --list
    assert_eq "$TH_OUT" $'  fixture-dark\n* fixture-light\n  fixture-broken'
}

scenario_theme_menu() {
    theme_sandbox
    TH_STDIN=2 theme_run
    assert_eq "$TH_CODE" 0 "menu failed: $TH_OUT"
    assert_line "$TH_OUT" '  2) fixture-light'
    assert_line "$TH_OUT" '  4) default'
    assert_eq "$(head -n 1 "$TH_HOME/$TH_CFG/theme.zsh")" '# nowhere-theme: fixture-light'
    TH_STDIN=4 theme_run
    assert_eq "$TH_CODE" 0 "menu default failed: $TH_OUT"
    assert_no_file "$TH_HOME/$TH_CFG/theme.zsh"
    TH_STDIN=9 theme_run
    [ "$TH_CODE" != 0 ] || fail "an unknown number exited 0"
}

scenario_theme_preview() {
    theme_sandbox
    theme_run --preview fixture-light
    assert_eq "$TH_CODE" 0 "preview failed: $TH_OUT"
    assert_line "$TH_OUT" fixture-light
    assert_match "$TH_OUT" '#fafafa  background'
    assert_eq "$(grep -o $'\e\[48;2;[0-9;]*m' <<< "$TH_OUT" | wc -l)" 18 'two swatches plus sixteen'
    assert_match "$TH_OUT" $'\e\\[48;2;240;100;200m'
}

scenario_theme_manifest() {
    local m=$REPO_ROOT/shared/themes.json bad
    assert_eq "$(jq -r '[.themes[].name] | join(" ")' "$m")" 'inglenook-day inglenook-night catppuccin-latte catppuccin-frappe catppuccin-macchiato catppuccin-mocha nord tokyo-night tokyo-night-storm tokyo-night-moon tokyo-night-day'
    bad=$(jq -r '.sources | to_entries[] | select((.value.repo | test("^[^/]+/[^/]+$") | not) or (.value.commit | test("^[0-9a-f]{40}$") | not) or (.value.sha256 | test("^[0-9a-f]{64}$") | not)) | .key' "$m")
    assert_empty "$bad" 'sources not pinned by commit and sha256'
    bad=$(jq -r '.sources as $s | .themes[] | select(([.terminal.source] + [.ports[].source]) | any(. as $x | $s | has($x) | not)) | .name' "$m")
    assert_empty "$bad" 'themes naming an unknown source'
    bad=$(jq -r '.themes[] | select((.terminal.format | IN("windows-terminal", "mintty") | not) or (.link | test("^https://") | not) or (.ports | keys | any(IN("fzf", "bat", "eza", "btop", "less", "hexyl", "ripgrep", "nano", "nvim", "git", "gh", "docker", "carapace", "k9s", "server-motd") | not)) or (.ports.nvim and (.ports.nvim.colorscheme | not))) | .name' "$m")
    assert_empty "$bad" 'themes with an unknown format, link or port'
}

scenario_theme_never_automatic() {
    # bootstrap, update and the Ansible role never run the theme script
    assert_empty "$(grep -rl 'theme/theme\.\(sh\|ps1\)' "$REPO_ROOT/bootstrap" "$REPO_ROOT/zsh/core/bin" "$REPO_ROOT/powershell/core/bin" "$REPO_ROOT/powershell/core/lib" 2> /dev/null)"
}
