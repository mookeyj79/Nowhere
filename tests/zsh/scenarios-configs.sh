#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034
# Scenarios for setup/linux/steps/10-tool-settings.sh (list: scenarios-configs.txt). Runs the
# script in the setup sandbox with shims for nvim, screen, tmux, btop and code.

# cfg_sandbox: a setup sandbox with the tool shims on PATH. code logs its
# calls to code.log and lists ms-python.python as installed.
cfg_sandbox() {
    new_setup_sandbox
    local t
    for t in nvim screen tmux btop; do printf '#!/bin/sh\nexit 0\n' > "$BS_BIN/$t"; chmod +x "$BS_BIN/$t"; done
    cat > "$BS_BIN/code" << 'SH'
#!/bin/sh
echo "code $*" >> "$FAKE_BIN/code.log"
[ "$1" = --list-extensions ] && echo ms-python.python
exit 0
SH
    chmod +x "$BS_BIN/code"
}
# cfg_run [role]: the tool settings step, and on a devbox the VS Code one
cfg_run() {
    local BS_ROLE=${1:-server} settings
    bs_run setup/linux/steps/10-tool-settings.sh; assert_eq "$BS_CODE" 0 "tool-settings failed: $BS_OUT"
    [ "$BS_ROLE" = devbox ] || return 0
    settings=$BS_OUT
    bs_run setup/linux/steps/11-vscode.sh; assert_eq "$BS_CODE" 0 "vscode failed: $BS_OUT"
    BS_OUT=$settings$BS_OUT
}

scenario_cfg_write() {
    cfg_sandbox; cfg_run
    local cfg=$BS_CLONE/config
    assert_no_file "$BS_HOME/.gitconfig"
    local nano; nano=$(cat "$BS_HOME/.nanorc")
    assert_eq "$(head -n 1 <<< "$nano")" '# >>> nowhere config >>>'
    assert_line "$nano" 'set linenumbers'
    assert_eq "$(tail -n 1 <<< "$nano")" '# <<< nowhere config <<<'
    assert_line "$(cat "$BS_HOME/.config/nvim/init.lua")" "dofile('$cfg/nvim.lua')"
    assert_line "$(cat "$BS_HOME/.screenrc")" "source \"$cfg/screenrc\""
    assert_line "$(cat "$BS_HOME/.tmux.conf")" "source-file \"$cfg/tmux.conf\""
    assert_eq "$(cat "$BS_HOME/.config/btop/btop.conf")" 'update_ms = 500'
}

scenario_cfg_keep() {
    cfg_sandbox
    printf 'set nowrap\n# >>> mine >>>\nset titlecolor red\n# <<< mine <<<\n' > "$BS_HOME/.nanorc"
    mkdir -p "$BS_HOME/.config/nvim" "$BS_HOME/.config/btop"
    echo 'vim.o.number = false' > "$BS_HOME/.config/nvim/init.lua"
    echo 'my screen' > "$BS_HOME/.screenrc"
    mkdir -p "$BS_HOME/.config/tmux"; echo 'my tmux' > "$BS_HOME/.config/tmux/tmux.conf"
    printf 'color_theme = "x"\nupdate_ms = 1000\n' > "$BS_HOME/.config/btop/btop.conf"
    cfg_run
    local nano; nano=$(cat "$BS_HOME/.nanorc")
    assert_line "$nano" 'set linenumbers'
    assert_eq "$(sed -n '/<<< nowhere config <<</,$p' "$BS_HOME/.nanorc" | tail -n +2)" \
        "$(printf 'set nowrap\n# >>> mine >>>\nset titlecolor red\n# <<< mine <<<')"
    assert_eq "$(cat "$BS_HOME/.config/nvim/init.lua")" 'vim.o.number = false'
    assert_match "$BS_OUT" 'init.lua is yours, so it was left alone'
    assert_eq "$(cat "$BS_HOME/.screenrc")" 'my screen'
    assert_eq "$(cat "$BS_HOME/.config/tmux/tmux.conf")" 'my tmux'
    assert_no_file "$BS_HOME/.tmux.conf" 'a file that hides the one in ~/.config/tmux'
    assert_line "$(cat "$BS_HOME/.config/btop/btop.conf")" 'update_ms = 1000'
    printf 'update_ms = 2000\n' > "$BS_HOME/.config/btop/btop.conf"
    cfg_run
    assert_eq "$(cat "$BS_HOME/.config/btop/btop.conf")" 'update_ms = 500'
}

# settings used to be in shared/config/: a file that points there follows the move
scenario_cfg_old_path() {
    cfg_sandbox
    mkdir -p "$BS_HOME/.config/nvim"
    printf -- "-- mine\ndofile('%s/shared/config/nvim.lua')\nvim.o.number = false\n" "$BS_CLONE" > "$BS_HOME/.config/nvim/init.lua"
    printf 'source "%s/shared/config/screenrc"\n' "$BS_CLONE" > "$BS_HOME/.screenrc"
    cfg_run
    assert_eq "$(cat "$BS_HOME/.config/nvim/init.lua")" "$(printf -- "-- mine\ndofile('%s/config/nvim.lua')\nvim.o.number = false" "$BS_CLONE")"
    assert_eq "$(cat "$BS_HOME/.screenrc")" "source \"$BS_CLONE/config/screenrc\""
    assert_no_match "$BS_OUT" 'left alone'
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
    assert_line "$log" 'code --install-extension redhat.ansible'
    assert_line "$log" 'code --install-extension ms-vscode-remote.remote-ssh'
    assert_no_line "$log" 'code --install-extension ms-vscode-remote.remote-wsl' 'a Windows-only extension on Linux'
    assert_no_match "$log" 'install-extension (windows|linux|infrastructure)'
    # without the infrastructure tools, not their extensions either
    rm "$BS_BIN/code.log"
    BS_INFRA=0 cfg_run devbox
    log=$(bs_log code.log)
    assert_line "$log" 'code --install-extension charliermarsh.ruff'
    assert_no_match "$log" 'ansible|opentofu|kubernetes|containers|hashicorp'
}

scenario_cfg_code_settings() {
    cfg_sandbox; cfg_run server
    local vs=$BS_HOME/.config/Code/User/settings.json
    assert_no_file "$vs" 'VS Code settings on a server'
    # none yet: all of Nowhere's, and nothing that is not a setting
    cfg_run devbox
    assert_eq "$(jq -r '."editor.fontFamily"' "$vs")" "'FiraCode Nerd Font', monospace"
    assert_eq "$(jq -r '."terminal.integrated.fontFamily"' "$vs")" "'FiraCode Nerd Font'"
    assert_eq "$(jq -r '."editor.fontLigatures"' "$vs")" true
    assert_eq "$(jq -r 'has("$comment")' "$vs")" false
    # a value set by hand stays; a missing key is added
    printf '{"editor.fontSize": 14, "terminal.integrated.fontFamily": "Hack"}\n' > "$vs"
    cfg_run devbox
    assert_eq "$(jq -r '."terminal.integrated.fontFamily"' "$vs")" Hack
    assert_eq "$(jq -r '."editor.fontSize"' "$vs")" 14
    assert_eq "$(jq -r '."editor.fontLigatures"' "$vs")" true
    assert_match "$BS_OUT" "Added editor.fontFamily, .* to VS Code's settings"
    assert_no_match "$BS_OUT" 'terminal.integrated.fontFamily'
    # a settings file with comments is left alone, with the keys to add
    printf '{\n  // mine\n  "editor.fontLigatures": false\n}\n' > "$vs"
    cfg_run devbox
    assert_match "$BS_OUT" 'has comments or is not plain JSON.*Missing: editor.fontFamily'
    assert_no_match "$BS_OUT" 'Missing: .*fontLigatures'
    assert_eq "$(cat "$vs")" "$(printf '{\n  // mine\n  "editor.fontLigatures": false\n}')"
}

# --- the profile's tool settings (zsh/core/conf.d/05-tools.zsh) ----------------------
TOOLS_PROBE='for v in BAT_CONFIG_PATH RIPGREP_CONFIG_PATH LESSOPEN MANPAGER FZF_DEFAULT_COMMAND FZF_CTRL_T_COMMAND FZF_ALT_C_COMMAND FZF_CTRL_T_OPTS FZF_ALT_C_OPTS FZF_CTRL_R_OPTS; do print -r -- "$v=${(P)v}"; done'

scenario_tools_env() {
    reset_session; SESSION_TOOLS="bat fd eza col"
    session server "$TOOLS_PROBE"
    assert_empty "$ERR"
    local cfg=$REPO_ROOT/config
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
    assert_line "$OUT" "BAT_CONFIG_PATH=$REPO_ROOT/config/bat.conf"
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

# --- the Nerd Font (setup/linux/steps/12-font.sh) ------------------------------------------------
FONT_DIR_REL=.local/share/fonts/nowhere-FiraCode-Nerd-Font
font_run() { local BS_ROLE=${1:-devbox}; bs_run setup/linux/steps/12-font.sh; }

scenario_font_install() {
    new_setup_sandbox; font_run
    assert_eq "$BS_CODE" 0 "font.sh failed: $BS_OUT"
    local d=$BS_HOME/$FONT_DIR_REL
    assert_eq "$(cat "$d/FiraCodeNerdFont-Regular.ttf")" regular
    assert_no_file "$d/FiraCodeNerdFontMono-Regular.ttf"
    assert_eq "$(cat "$d/.version")" "$(jq -r .font.version "$BS_CLONE/tools.json")"
    assert_eq "$(count_matching "$(bs_fetched)" FiraCode.zip)" 1
    font_run
    assert_eq "$(count_matching "$(bs_fetched)" FiraCode.zip)" 1 'downloaded again'
    assert_empty "$BS_OUT" 'a second run reported something'
}

scenario_font_badsum() {
    new_setup_sandbox
    bs_tamper rel/FiraCode.zip
    font_run
    [ "$BS_CODE" -ne 0 ] || fail 'a mismatched font was accepted'
    assert_match "$BS_OUT" 'sha256 mismatch'
    assert_no_file "$BS_HOME/$FONT_DIR_REL"
}

scenario_font_skip() {
    new_setup_sandbox
    font_run server; assert_eq "$BS_CODE" 0
    NOWHERE_GUI=0 font_run devbox; assert_eq "$BS_CODE" 0
    NOWHERE_GUI='' BS_WSL=Debian BS_DISPLAY=:0 font_run devbox; assert_eq "$BS_CODE" 0
    assert_empty "$(bs_fetched)" 'downloaded on a server, without a desktop or in WSL'
    assert_no_file "$BS_HOME/$FONT_DIR_REL"
}

scenario_font_terminals() {
    new_setup_sandbox
    local schema="org.gnome.Terminal.Legacy.Profile:/org/gnome/terminal/legacy/profiles:/:abc/"
    printf 'org.gnome.Terminal.ProfilesList default\t'"'"'abc'"'"'\n%s use-system-font\ttrue\n' "$schema" > "$BS_BIN/gsettings.txt"
    printf '#!/bin/sh\nexit 0\n' > "$BS_BIN/xfce4-terminal"; chmod +x "$BS_BIN/xfce4-terminal"
    printf 'org.gnome.Ptyxis use-system-font\ttrue\norg.x.velocitty use-system-font\ttrue\n' >> "$BS_BIN/gsettings.txt"
    cp "$BS_BIN/xfce4-terminal" "$BS_BIN/ptyxis"; cp "$BS_BIN/xfce4-terminal" "$BS_BIN/velocitty"
    font_run; assert_eq "$BS_CODE" 0 "font.sh failed: $BS_OUT"
    local g; g=$(bs_log gsettings.log)
    assert_line "$g" "gsettings set $schema font FiraCode Nerd Font 12"
    assert_line "$g" "gsettings set $schema use-system-font false"
    assert_line "$g" 'gsettings set org.gnome.Ptyxis font-name FiraCode Nerd Font 12'
    assert_line "$g" 'gsettings set org.gnome.Ptyxis use-system-font false'
    assert_line "$g" 'gsettings set org.x.velocitty font FiraCode Nerd Font 12'
    assert_line "$g" 'gsettings set org.x.velocitty use-system-font false'
    assert_line "$(bs_log xfconf.log)" 'xfconf-query -c xfce4-terminal -p /font-name -n -t string -s FiraCode Nerd Font 12'
    assert_no_file "$BS_HOME/.config/Code/User/settings.json" 'font.sh wrote VS Code settings (configs.sh does)'

    # Chosen by hand: GNOME and Velocitty on their own font, Xfce with a font set.
    new_setup_sandbox
    printf 'org.gnome.Terminal.ProfilesList default\t'"'"'abc'"'"'\n%s use-system-font\tfalse\n' "$schema" > "$BS_BIN/gsettings.txt"
    printf '#!/bin/sh\nexit 0\n' > "$BS_BIN/xfce4-terminal"; chmod +x "$BS_BIN/xfce4-terminal"
    printf 'org.x.velocitty use-system-font\tfalse\n' >> "$BS_BIN/gsettings.txt"
    cp "$BS_BIN/xfce4-terminal" "$BS_BIN/velocitty"
    printf '/font-name\tMonospace 10\n' > "$BS_BIN/xfconf.txt"
    font_run; assert_eq "$BS_CODE" 0 "font.sh failed: $BS_OUT"
    assert_no_line "$(bs_log gsettings.log)" "gsettings set $schema use-system-font false"
    assert_no_line "$(bs_log gsettings.log)" 'gsettings set org.x.velocitty use-system-font false'
    ! grep -q -- ' -s ' <<< "$(bs_log xfconf.log)" || fail 'xfconf font changed'
}
