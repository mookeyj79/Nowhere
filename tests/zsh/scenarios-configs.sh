#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034
# Scenarios for bootstrap/lib/configs.sh (list: scenarios-configs.txt). Runs the
# script in the bootstrap sandbox with shims for nvim, screen, btop and code.

# cfg_sandbox: a bootstrap sandbox with the tool shims on PATH. code logs its
# calls to code.log and lists ms-python.python as installed.
cfg_sandbox() {
    new_bootstrap_sandbox
    local t
    for t in nvim screen btop; do printf '#!/bin/sh\nexit 0\n' > "$BS_BIN/$t"; chmod +x "$BS_BIN/$t"; done
    cat > "$BS_BIN/code" << 'SH'
#!/bin/sh
echo "code $*" >> "$FAKE_BIN/code.log"
[ "$1" = --list-extensions ] && echo ms-python.python
exit 0
SH
    chmod +x "$BS_BIN/code"
}
cfg_run() { bs_run bootstrap/lib/configs.sh "${1:-server}" "$BS_CLONE"; assert_eq "$BS_CODE" 0 "configs.sh failed: $BS_OUT"; }

scenario_cfg_write() {
    cfg_sandbox; cfg_run
    local cfg=$BS_CLONE/shared/config
    assert_eq "$(head -n 2 "$BS_HOME/.gitconfig")" "$(printf '[include]\n\tpath = %s/gitconfig' "$cfg")"
    assert_eq "$(GIT_CONFIG_NOSYSTEM=1 HOME=$BS_HOME git config --global --includes init.defaultBranch)" main 'git reads the include'
    local nano; nano=$(cat "$BS_HOME/.nanorc")
    assert_eq "$(head -n 1 <<< "$nano")" '# >>> nowhere config >>>'
    assert_line "$nano" 'set linenumbers'
    assert_eq "$(tail -n 1 <<< "$nano")" '# <<< nowhere config <<<'
    assert_line "$(cat "$BS_HOME/.config/nvim/init.lua")" "dofile('$cfg/nvim.lua')"
    assert_line "$(cat "$BS_HOME/.screenrc")" "source \"$cfg/screenrc\""
    assert_eq "$(cat "$BS_HOME/.config/btop/btop.conf")" 'update_ms = 500'
}

scenario_cfg_keep() {
    cfg_sandbox
    printf '[user]\n\tname = Me\n' > "$BS_HOME/.gitconfig"
    printf 'set nowrap\n# >>> mine >>>\nset titlecolor red\n# <<< mine <<<\n' > "$BS_HOME/.nanorc"
    mkdir -p "$BS_HOME/.config/nvim" "$BS_HOME/.config/btop"
    echo 'vim.o.number = false' > "$BS_HOME/.config/nvim/init.lua"
    echo 'my screen' > "$BS_HOME/.screenrc"
    printf 'color_theme = "x"\nupdate_ms = 1000\n' > "$BS_HOME/.config/btop/btop.conf"
    cfg_run
    assert_eq "$(tail -n 2 "$BS_HOME/.gitconfig")" "$(printf '[user]\n\tname = Me')"
    local nano; nano=$(cat "$BS_HOME/.nanorc")
    assert_line "$nano" 'set linenumbers'
    assert_eq "$(sed -n '/<<< nowhere config <<</,$p' "$BS_HOME/.nanorc" | tail -n +2)" \
        "$(printf 'set nowrap\n# >>> mine >>>\nset titlecolor red\n# <<< mine <<<')"
    assert_eq "$(cat "$BS_HOME/.config/nvim/init.lua")" 'vim.o.number = false'
    assert_match "$BS_OUT" 'init.lua is yours, so it was left alone'
    assert_eq "$(cat "$BS_HOME/.screenrc")" 'my screen'
    assert_line "$(cat "$BS_HOME/.config/btop/btop.conf")" 'update_ms = 1000'
    printf 'update_ms = 2000\n' > "$BS_HOME/.config/btop/btop.conf"
    cfg_run
    assert_eq "$(cat "$BS_HOME/.config/btop/btop.conf")" 'update_ms = 500'
}

scenario_cfg_rerun() {
    cfg_sandbox; cfg_run
    local before; before=$(cd "$BS_HOME" && find . -type f -exec sha256sum {} + | sort)
    cfg_run
    assert_empty "$BS_OUT" 'a second run reported something'
    assert_eq "$(cd "$BS_HOME" && find . -type f -exec sha256sum {} + | sort)" "$before" 'files changed'
}

scenario_cfg_code_ext() {
    cfg_sandbox; cfg_run server
    assert_empty "$(bs_log code.log)" 'code called on a server'
    cfg_run devbox
    local log; log=$(bs_log code.log)
    assert_no_line "$log" 'code --install-extension ms-python.python'
    assert_line "$log" 'code --install-extension charliermarsh.ruff'
    assert_line "$log" 'code --install-extension github.vscode-pull-request-github'
    assert_line "$log" 'code --install-extension ms-vscode-remote.remote-ssh'
    assert_no_line "$log" 'code --install-extension ms-vscode-remote.remote-wsl' 'a Windows-only extension on Linux'
    assert_no_match "$log" 'install-extension (windows|linux)'
}

scenario_cfg_code_settings() {
    cfg_sandbox; cfg_run server
    local vs=$BS_HOME/.config/Code/User/settings.json
    assert_no_file "$vs" 'VS Code settings on a server'
    # none yet: all of Nowhere's, and nothing that is not a setting
    cfg_run devbox
    assert_eq "$(jq -r '."editor.fontFamily"' "$vs")" "'FiraCode Nerd Font', monospace"
    assert_eq "$(jq -r '."terminal.integrated.fontFamily"' "$vs")" "'FiraCode Nerd Font'"
    assert_eq "$(jq -r '."editor.linkedEditing"' "$vs")" true
    assert_eq "$(jq -r 'has("$comment")' "$vs")" false
    # a value set by hand stays; a missing key is added
    printf '{"editor.fontSize": 14, "terminal.integrated.fontFamily": "Hack"}\n' > "$vs"
    cfg_run devbox
    assert_eq "$(jq -r '."terminal.integrated.fontFamily"' "$vs")" Hack
    assert_eq "$(jq -r '."editor.fontSize"' "$vs")" 14
    assert_eq "$(jq -r '."editor.guides.bracketPairs"' "$vs")" active
    assert_match "$BS_OUT" "added editor.fontFamily, .* to VS Code's settings"
    assert_no_match "$BS_OUT" 'terminal.integrated.fontFamily'
    # a settings file with comments is left alone, with the keys to add
    printf '{\n  // mine\n  "editor.linkedEditing": false\n}\n' > "$vs"
    cfg_run devbox
    assert_match "$BS_OUT" 'has comments or is not plain JSON.*by hand: editor.fontFamily'
    assert_no_match "$BS_OUT" 'by hand: .*linkedEditing'
    assert_eq "$(cat "$vs")" "$(printf '{\n  // mine\n  "editor.linkedEditing": false\n}')"
}

# --- the profile's tool settings (zsh/core/conf.d/05-tools.zsh) ----------------------
TOOLS_PROBE='for v in BAT_CONFIG_PATH RIPGREP_CONFIG_PATH LESSOPEN MANPAGER FZF_DEFAULT_COMMAND FZF_CTRL_T_COMMAND FZF_ALT_C_COMMAND FZF_CTRL_T_OPTS FZF_ALT_C_OPTS FZF_CTRL_R_OPTS; do print -r -- "$v=${(P)v}"; done'

scenario_tools_env() {
    reset_session; SESSION_TOOLS="bat fd eza col"
    session server "$TOOLS_PROBE"
    assert_empty "$ERR"
    local cfg=$REPO_ROOT/shared/config
    assert_line "$OUT" "BAT_CONFIG_PATH=$cfg/bat.conf"
    assert_line "$OUT" "RIPGREP_CONFIG_PATH=$cfg/ripgreprc"
    assert_line "$OUT" 'LESSOPEN=|bat --color=always --style=plain --paging=never --wrap=never %s'
    assert_line "$OUT" "MANPAGER=sh -c 'col -bx | bat --language=man --style=plain'"
    assert_line "$OUT" 'FZF_DEFAULT_COMMAND=fd --type f --hidden --exclude .git'
    assert_line "$OUT" 'FZF_CTRL_T_COMMAND=fd --type f --hidden --exclude .git'
    assert_line "$OUT" 'FZF_ALT_C_COMMAND=fd --type d --hidden --exclude .git'
    assert_line "$OUT" "FZF_CTRL_T_OPTS=--layout reverse --border --preview 'bat --color=always --style=numbers --line-range=:300 {}'"
    assert_line "$OUT" "FZF_ALT_C_OPTS=--layout reverse --border --preview 'eza --tree --level=2 --color=always --icons {}'"
    assert_line "$OUT" 'FZF_CTRL_R_OPTS=--layout reverse --border'
}

scenario_tools_env_apt_names() {
    reset_session; SESSION_TOOLS="batcat fdfind"
    session server "$TOOLS_PROBE"
    assert_empty "$ERR"
    assert_line "$OUT" 'LESSOPEN=|batcat --color=always --style=plain --paging=never --wrap=never %s'
    assert_line "$OUT" 'FZF_DEFAULT_COMMAND=fdfind --type f --hidden --exclude .git'
    assert_line "$OUT" "FZF_CTRL_T_OPTS=--layout reverse --border --preview 'batcat --color=always --style=numbers --line-range=:300 {}'"
}

scenario_tools_env_none() {
    reset_session
    session server "$TOOLS_PROBE"
    assert_empty "$ERR"
    assert_line "$OUT" "BAT_CONFIG_PATH=$REPO_ROOT/shared/config/bat.conf"
    assert_line "$OUT" 'LESSOPEN='
    assert_line "$OUT" 'MANPAGER='
    assert_line "$OUT" 'FZF_DEFAULT_COMMAND='
    assert_line "$OUT" 'FZF_CTRL_T_OPTS=--layout reverse --border'
    assert_line "$OUT" 'FZF_ALT_C_OPTS=--layout reverse --border'
}

# --- extract (35-helpers.zsh) ---------------------------------------------------------
scenario_helpers_extract() {
    local d; d=$(new_dir)
    mkdir -p "$d/src" && echo hi > "$d/src/hello.txt" && echo yo > "$d/src/tarred.txt"
    (cd "$d/src" && python3 -I -c 'import zipfile; z = zipfile.ZipFile("../a.zip", "w"); z.write("hello.txt"); z.close()')
    tar -czf "$d/b.tar.gz" -C "$d/src" tarred.txt
    reset_session; SESSION_REAL="unzip tar gzip cat"
    session server "cd '$d' && extract a.zip b.tar.gz && cat hello.txt tarred.txt"
    assert_empty "$ERR"; assert_eq "$CODE" 0
    assert_line "$OUT" hi
    assert_line "$OUT" yo
}
scenario_helpers_extract_missing() {
    reset_session
    session server 'extract nothing-here.zip; echo "code=$?"'
    assert_eq "$ERR" 'extract: nothing-here.zip: no such file'
    assert_line "$OUT" code=1
}

# --- the Nerd Font (bootstrap/lib/font.sh) ------------------------------------------------
FONT_DIR_REL=.local/share/fonts/nowhere-FiraCode-Nerd-Font
font_run() { bs_run bootstrap/lib/font.sh "${1:-devbox}" "$BS_CLONE"; }

scenario_font_install() {
    new_bootstrap_sandbox; font_run
    assert_eq "$BS_CODE" 0 "font.sh failed: $BS_OUT"
    local d=$BS_HOME/$FONT_DIR_REL
    assert_eq "$(cat "$d/FiraCodeNerdFont-Regular.ttf")" regular
    assert_no_file "$d/FiraCodeNerdFontMono-Regular.ttf"
    assert_eq "$(cat "$d/.version")" "$(jq -r .font.version "$BS_CLONE/shared/tools.json")"
    assert_eq "$(count_matching "$(bs_fetched)" FiraCode.zip)" 1
    font_run
    assert_eq "$(count_matching "$(bs_fetched)" FiraCode.zip)" 1 'downloaded again'
    assert_empty "$BS_OUT" 'a second run reported something'
}

scenario_font_badsum() {
    new_bootstrap_sandbox
    bs_tamper rel/FiraCode.zip
    font_run
    [ "$BS_CODE" -ne 0 ] || fail 'a mismatched font was accepted'
    assert_match "$BS_OUT" 'sha256 mismatch'
    assert_no_file "$BS_HOME/$FONT_DIR_REL"
}

scenario_font_skip() {
    new_bootstrap_sandbox
    font_run server; assert_eq "$BS_CODE" 0
    NOWHERE_GUI=0 font_run devbox; assert_eq "$BS_CODE" 0
    NOWHERE_GUI='' BS_WSL=Debian BS_DISPLAY=:0 font_run devbox; assert_eq "$BS_CODE" 0
    assert_empty "$(bs_fetched)" 'downloaded on a server, without a desktop or in WSL'
    assert_no_file "$BS_HOME/$FONT_DIR_REL"
}

scenario_font_terminals() {
    new_bootstrap_sandbox
    local schema="org.gnome.Terminal.Legacy.Profile:/org/gnome/terminal/legacy/profiles:/:abc/"
    printf 'org.gnome.Terminal.ProfilesList default\t'"'"'abc'"'"'\n%s use-system-font\ttrue\n' "$schema" > "$BS_BIN/gsettings.txt"
    printf '#!/bin/sh\nexit 0\n' > "$BS_BIN/xfce4-terminal"; chmod +x "$BS_BIN/xfce4-terminal"
    font_run; assert_eq "$BS_CODE" 0 "font.sh failed: $BS_OUT"
    local g; g=$(bs_log gsettings.log)
    assert_line "$g" "gsettings set $schema font FiraCode Nerd Font 12"
    assert_line "$g" "gsettings set $schema use-system-font false"
    assert_line "$(bs_log xfconf.log)" 'xfconf-query -c xfce4-terminal -p /font-name -n -t string -s FiraCode Nerd Font 12'
    assert_no_file "$BS_HOME/.config/Code/User/settings.json" 'font.sh wrote VS Code settings (configs.sh does)'

    # Chosen by hand: GNOME on its own font, Xfce with a font set.
    new_bootstrap_sandbox
    printf 'org.gnome.Terminal.ProfilesList default\t'"'"'abc'"'"'\n%s use-system-font\tfalse\n' "$schema" > "$BS_BIN/gsettings.txt"
    printf '#!/bin/sh\nexit 0\n' > "$BS_BIN/xfce4-terminal"; chmod +x "$BS_BIN/xfce4-terminal"
    printf '/font-name\tMonospace 10\n' > "$BS_BIN/xfconf.txt"
    font_run; assert_eq "$BS_CODE" 0 "font.sh failed: $BS_OUT"
    assert_no_line "$(bs_log gsettings.log)" "gsettings set $schema use-system-font false"
    ! grep -q -- ' -s ' <<< "$(bs_log xfconf.log)" || fail 'xfconf font changed'
}

# --- the old theme script's leftovers (bootstrap/lib/theme-cleanup.sh) -------------
# theme_leftovers: a home where a theme was applied with --editors and never
# taken off, beside files of the owner's own that must stay.
theme_leftovers() {
    local c=$BS_HOME/.config
    mkdir -p "$c/nowhere/theme" "$c/btop/themes" "$c/carapace" "$c/k9s/skins" "$c/nvim/plugin"
    printf 'theme=nord\neditors=1\nbtop=color_theme = "Default"\ncarapace=created\n' > "$c/nowhere/theme/state"
    printf '# nowhere-theme: nord\nexport BAT_THEME=nord\n' > "$c/nowhere/theme.zsh"
    echo 'my own colors' > "$c/nowhere/theme.ps1"
    echo 'theme[main_bg]="#000000"' > "$c/btop/themes/nowhere.theme"
    echo 'mine' > "$c/btop/themes/mine.theme"
    printf 'color_theme = "nowhere"\nupdate_ms = 500\n' > "$c/btop/btop.conf"
    echo '{}' > "$c/carapace/styles.json"
    printf '# nowhere-theme: nord\nk9s:\n' > "$c/k9s/skins/nowhere.yaml"
    echo 'k9s:' > "$c/k9s/skins/mine.yaml"
    printf -- '-- nowhere-theme: nord\nvim.cmd.colorscheme("nord")\n' > "$c/nvim/plugin/nowhere-theme.lua"
    printf 'set nowrap\n# >>> nowhere theme >>>\nset titlecolor red\n# <<< nowhere theme <<<\n' > "$BS_HOME/.nanorc"
}
cleanup_run() { bs_run bootstrap/lib/theme-cleanup.sh; assert_eq "$BS_CODE" 0 "theme-cleanup.sh failed: $BS_OUT"; }

scenario_theme_cleanup() {
    new_bootstrap_sandbox; theme_leftovers; cleanup_run
    local c=$BS_HOME/.config
    assert_eq "$(cat "$c/btop/btop.conf")" "$(printf 'color_theme = "Default"\nupdate_ms = 500')"
    [ ! -e "$c/btop/themes/nowhere.theme" ] || fail 'btop theme left'
    assert_file "$c/btop/themes/mine.theme"
    [ ! -e "$c/carapace" ] || fail 'carapace styles left'
    [ ! -e "$c/k9s/skins/nowhere.yaml" ] || fail 'k9s skin left'
    assert_file "$c/k9s/skins/mine.yaml"
    [ ! -e "$c/nvim/plugin/nowhere-theme.lua" ] || fail 'nvim plugin file left'
    assert_eq "$(cat "$BS_HOME/.nanorc")" 'set nowrap'
    [ ! -e "$c/nowhere/theme" ] || fail 'theme directory left'
    [ ! -e "$c/nowhere/theme.zsh" ] || fail 'marked theme file left'
    assert_eq "$(cat "$c/nowhere/theme.ps1")" 'my own colors'
    assert_match "$BS_OUT" "removed the old theme's color_theme in $c/btop/btop.conf"
    assert_match "$BS_OUT" "removed the old theme's file \\($c/nowhere/theme.zsh\\)"
    assert_eq "$(grep -c '^==> removed' <<< "$BS_OUT")" 8 "one line per removal: $BS_OUT"
}

scenario_theme_cleanup_rerun() {
    new_bootstrap_sandbox; theme_leftovers; cleanup_run
    local before; before=$(cd "$BS_HOME" && find . -type f -exec sha256sum {} + | sort)
    cleanup_run
    assert_empty "$BS_OUT" 'a second run reported something'
    assert_eq "$(cd "$BS_HOME" && find . -type f -exec sha256sum {} + | sort)" "$before" 'files changed'
}
