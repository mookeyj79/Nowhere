#!/usr/bin/env bash
# =============================================================================
#  theme.sh  --  Nowhere's theme script for zsh (Linux). Counterpart of theme.ps1.
#
#  theme                     pick a theme: fzf with a preview of its colors, or a
#                            numbered menu when fzf is missing
#  theme <name>              apply a theme to the tools Nowhere installs
#  theme --list              list the themes, the applied one marked *
#  theme default             remove everything this script wrote
#    --editors / --no-editors  theme nvim and nano too, or stop; remembered
#    --force                   replace a theme file this script did not write,
#                              after backing it up (theme.zsh.bak)
#
#  Themes and their pinned sources: shared/themes.json. Each source is a
#  codeload tarball, checked against its sha256 in a temporary directory that
#  is always deleted. A tool takes the theme's own port, else Nowhere's
#  fallback (theme/fallback/) filled from the theme's terminal colors. The new
#  theme is built in a staging directory and swapped in only when every
#  download verified, so a failed or offline run changes nothing.
#
#  Writes ~/.config/nowhere/theme/ and the theme file ~/.config/nowhere/theme.zsh
#  (sourced by profile.zsh). git reads theme/gitconfig through the include in
#  shared/config/gitconfig. server-motd's login hooks pass theme/server-motd.toml
#  (a [colors] table) with --colors when it exists. Outside ~/.config/nowhere it touches only btop
#  (themes/nowhere.theme and the color_theme key of btop.conf), carapace
#  (styles.json, only while it has none of its own), k9s (skins/nowhere.yaml,
#  picked by K9S_SKIN, never config.yaml), and with
#  --editors nvim (plugin/nowhere-theme.lua) and nano (a marked block in
#  ~/.nanorc); 'default' undoes each. Bootstrap and update never run it.
#
#  Internal: --preview <name> draws fzf's preview pane; NOWHERE_THEME_PREVIEW_DIR
#  (set by the picker) keeps its downloads for the apply that follows.
#  Tests only: NOWHERE_THEME_MANIFEST and NOWHERE_THEME_BASE_URL point it at
#  fixture ports instead of shared/themes.json and codeload.github.com.
# =============================================================================
set -euo pipefail

self=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")
repo=$(cd "$(dirname "$self")/.." && pwd)
# shellcheck source=bootstrap/lib/fetch.sh
. "$repo/bootstrap/lib/fetch.sh"
fallback=$repo/theme/fallback
manifest=${NOWHERE_THEME_MANIFEST:-$repo/shared/themes.json}
base_url=${NOWHERE_THEME_BASE_URL:-https://codeload.github.com}
cfg=$HOME/.config/nowhere
theme_dir=$cfg/theme
theme_file=$cfg/theme.zsh
xdg=${XDG_CONFIG_HOME:-$HOME/.config}
marker='# nowhere-theme:'

die() { echo "theme: $*" >&2; exit 1; }
have() { command -v "$1" > /dev/null 2>&1; }
command -v jq > /dev/null || die "needs jq; run bootstrap"
[ -r "$manifest" ] || die "no theme manifest at $manifest"

tmp=$(mktemp -d)
src_root=$tmp/src
stage=""
trap 'rm -rf "$tmp"; [ -z "$stage" ] || rm -rf "$stage"' EXIT

# --- Manifest and state -----------------------------------------------------------
theme_names() { jq -r '.themes[].name' "$manifest"; }
theme_json() { jq -c --arg n "$1" '.themes[] | select(.name == $n)' "$manifest"; }
# The applied theme: the name in the theme file's marker, if this script wrote it.
current_theme() {
    local first=""
    [ -f "$theme_file" ] || return 0
    IFS= read -r first < "$theme_file" || true
    case "$first" in "$marker "*) echo "${first#"$marker "}" ;; esac
}
ours() { [ -f "$theme_file" ] && [ -n "$(current_theme)" ]; }
state_get() {
    [ -f "$theme_dir/state" ] || return 0
    sed -n "s/^$1=//p" "$theme_dir/state" | head -n 1
}

# --- Downloads ----------------------------------------------------------------------
# fetch <source id>: the source's tarball, checked and unpacked; prints its directory.
fetch() {
    local id=$1 src repo commit want err out part
    out=$src_root/$id
    if [ -d "$out" ]; then echo "$out"; return; fi
    src=$(jq -c --arg i "$id" '.sources[$i] // empty' "$manifest")
    [ -n "$src" ] || die "the manifest has no source $id"
    repo=$(jq -r .repo <<< "$src"); commit=$(jq -r .commit <<< "$src"); want=$(jq -r .sha256 <<< "$src")
    # Unpacked aside and renamed into place whole: fzf kills a preview when the
    # selection moves, and a half-unpacked source must never look downloaded.
    mkdir -p "$tmp/dl" "$src_root"
    part=$(mktemp -d "$src_root/.part.XXXXXX")
    err=$(nowhere_fetch_verified "$base_url/$repo/tar.gz/$commit" "$want" "$tmp/dl/$id.tar.gz" 2>&1) ||
        { rm -rf "$part"; die "$err; nothing changed"; }
    tar -xzf "$tmp/dl/$id.tar.gz" -C "$part" --strip-components=1 || { rm -rf "$part"; die "cannot unpack $repo; nothing changed"; }
    # Another preview may have put it in place first: then its copy stays.
    mv -T "$part" "$out" 2> /dev/null || rm -rf "$part"
    echo "$out"
}
# port_file <theme json> <tool>: the path of the theme's port for a tool, or nothing.
port_file() {
    local spec dir path
    spec=$(jq -c --arg t "$2" '.ports[$t] // empty' <<< "$1")
    [ -n "$spec" ] || return 0
    path=$(jq -r .path <<< "$spec")
    case "/$path/" in */../*) die "port path leaves its source: $path" ;; esac
    dir=$(fetch "$(jq -r .source <<< "$spec")")
    [ -e "$dir/$path" ] || die "port $path is missing from its source; nothing changed"
    echo "$dir/$path"
}

# --- Terminal colors ----------------------------------------------------------------
# load_colors <theme json>: BG, FG and C[0..15] as #rrggbb, from the theme's terminal port.
BG=""; FG=""; C=()
load_colors() {
    local t=$1 file format vals v i
    file=$(fetch "$(jq -r .terminal.source <<< "$t")")/$(jq -r .terminal.path <<< "$t")
    format=$(jq -r .terminal.format <<< "$t")
    [ -f "$file" ] || die "terminal colors $(jq -r .terminal.path <<< "$t") are missing from their source"
    case "$format" in
        windows-terminal)
            vals=$(grep -v '^[[:space:]]*#' "$file" | jq -r '(if .schemes then .schemes[0] else . end) |
                [.background, .foreground, .black, .red, .green, .yellow, .blue, .purple, .cyan, .white,
                 .brightBlack, .brightRed, .brightGreen, .brightYellow, .brightBlue, .brightPurple,
                 .brightCyan, .brightWhite] | .[] // ""') || die "cannot read terminal colors"
            ;;
        mintty)
            vals=""
            for v in BackgroundColour ForegroundColour Black Red Green Yellow Blue Magenta Cyan White \
                     BoldBlack BoldRed BoldGreen BoldYellow BoldBlue BoldMagenta BoldCyan BoldWhite; do
                i=$(tr -d '\r' < "$file" | sed -n "s/^$v=\([0-9]*\),\([0-9]*\),\([0-9]*\)\$/\1 \2 \3/p" | head -n 1)
                # shellcheck disable=SC2086  # three numbers
                if [ -n "$i" ]; then vals+=$(printf '#%02x%02x%02x' $i)$'\n'; else vals+=$'\n'; fi
            done
            ;;
        *) die "unknown terminal color format $format" ;;
    esac
    mapfile -t C <<< "$vals"
    [ "${#C[@]}" -ge 18 ] || die "incomplete terminal colors"
    for i in "${!C[@]}"; do
        [ "$i" -lt 18 ] || break
        C[i]=$(tr 'A-F' 'a-f' <<< "${C[i]}")
        [[ ${C[i]} =~ ^#[0-9a-f]{6}$ ]] || die "terminal colors: not a #rrggbb color: [${C[i]}]"
    done
    BG=${C[0]}; FG=${C[1]}; C=("${C[@]:2:16}")
}
# The background's lightness picks nvim's 'background'.
is_dark() {
    local r=$((16#${BG:1:2})) g=$((16#${BG:3:2})) b=$((16#${BG:5:2}))
    [ $((r * 299 + g * 587 + b * 114)) -lt 128000 ]
}

# fill <template>: the template with {{bg}}, {{fg}}, {{cN}} (and .hex .rgb .sgr .nano .on) filled.
fill() {
    local text m key form hex val r g b
    text=$(cat "$1"; echo x); text=${text%x}
    while [[ $text =~ \{\{(bg|fg|c[0-9]+)(\.(hex|rgb|sgr|nano|on))?\}\} ]]; do
        m=${BASH_REMATCH[0]}; key=${BASH_REMATCH[1]}; form=${BASH_REMATCH[3]:-hex}
        case "$key" in bg) hex=$BG ;; fg) hex=$FG ;; *) hex=${C[${key#c}]:-} ;; esac
        [ -n "$hex" ] || die "template $1: no color for $m"
        r=$((16#${hex:1:2})); g=$((16#${hex:3:2})); b=$((16#${hex:5:2}))
        case "$form" in
            hex) val=$hex ;;
            rgb) val="$r,$g,$b" ;;
            sgr) val="$r;$g;$b" ;;
            nano) val=$(printf '#%x%x%x' $(((r + 8) / 17)) $(((g + 8) / 17)) $(((b + 8) / 17))) ;;
            # black or white, whichever has the higher WCAG contrast with the color
            on) val=$(awk -v r="$r" -v g="$g" -v b="$b" '
                function lin(v) { v /= 255; return v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ^ 2.4 }
                BEGIN { l = 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
                    print ((l + 0.05) / 0.05 >= 1.05 / (l + 0.05)) ? "#000000" : "#ffffff" }') ;;
        esac
        text=${text//"$m"/$val}
    done
    printf '%s' "$text"
}

# --- Theme file lines ---------------------------------------------------------------
# A value goes in single quotes. quote_esc (template values only, never a path)
# puts one holding the two characters \e in $'...', so \e is the escape character.
quote() {
    case "$1" in *"'"*) die "a value holds a quote: $1" ;; esac
    printf "'%s'" "$1"
}
quote_esc() {
    case "$1" in *'\e'*) quote "$1" > /dev/null; printf "\$'%s'" "$1" ;; *) quote "$1" ;; esac
}
env_line() { printf 'export %s=%s\n' "$1" "$(quote "$2")"; }
# env_file <file>: an export line per NAME=value line of a filled template.
env_file() {
    local key val
    while IFS='=' read -r key val; do [ -z "$key" ] || printf 'export %s=%s\n' "$key" "$(quote_esc "$val")"; done < "$1"
}

# --- Tools ------------------------------------------------------------------------------
# One unit per tool. TOOLS is their order: the theme is built, placed and undone
# in it, and the ported and fallback lists name them in it. A tool <t> has these
# functions (a dash in its name becomes _):
#   tool_<t>_port      stage from the theme's port $f, validating it, or die.
#                      A tool without one always takes the fallback.
#   tool_<t>_fallback  stage Nowhere's template (theme/fallback/), filled.
#   tool_<t>_stage     optional: staging common to both, after either.
#   tool_<t>_place     optional: after the swap, what goes outside ~/.config/nowhere.
#   tool_<t>_undo      optional: take that away again ('theme default').
# They see the locals of stage_tool or place_tools: t (the theme's JSON), name,
# editors, dir (the staging directory) and tf (dir/theme.zsh, the theme file).
# A tool in EDITOR_TOOLS is staged and placed only with --editors, undone without.
TOOLS=(starship fzf bat eza ripgrep less hexyl git gh docker carapace k9s server-motd
       zsh-syntax-highlighting zsh-autosuggestions zsh-completion-list btop nvim nano)
EDITOR_TOOLS=(nvim nano)

# Starship: a palette added to a copy of shared/starship.toml; the layout stays.
# Segment text (fg:black on bg:<fill>) becomes fg:on_<fill>, black or white per fill.
tool_starship_fallback() {
    { echo "palette = 'nowhere'"
      sed -E 's/fg:black bg:([a-z]+)/fg:on_\1 bg:\1/g; s/bg:([a-z]+) fg:black/bg:\1 fg:on_\1/g' "$repo/shared/starship.toml"
      fill "$fallback/starship.toml"; } > "$dir/starship.toml"
}
tool_starship_stage() { env_line STARSHIP_CONFIG "$theme_dir/starship.toml" >> "$tf"; }

# fzf: the --color options of the port's shell file.
tool_fzf_port() {
    local opts
    opts=$(grep -oE -- "--color=[^[:space:]\"'\\\\]+" "$f" | tr '\n' ' ') || true
    opts=${opts% }
    [ -n "$opts" ] || die "the fzf port has no --color options"
    env_line FZF_DEFAULT_OPTS "$opts" >> "$tf"
}
tool_fzf_fallback() {
    local opts
    opts=$(fill "$fallback/fzf.txt" | tr -d '\n')
    env_line FZF_DEFAULT_OPTS "$opts" >> "$tf"
}

# bat: a .tmTheme named after the theme, in a cache of its own.
tool_bat_port() { mkdir -p "$dir/bat/themes"; cp "$f" "$dir/bat/themes/$name.tmTheme"; }
tool_bat_fallback() { mkdir -p "$dir/bat/themes"; fill "$fallback/bat.tmTheme" > "$dir/bat/themes/$name.tmTheme"; }
tool_bat_stage() {
    local batbin=""
    if have bat; then batbin=bat; elif have batcat; then batbin=batcat; fi
    [ -n "$batbin" ] || return 0
    if "$batbin" cache --build --source "$dir/bat" --target "$dir/bat/cache" > /dev/null 2>&1; then
        env_line BAT_THEME "$name" >> "$tf"
        env_line BAT_CACHE_PATH "$theme_dir/bat/cache" >> "$tf"
    else
        echo "theme: bat could not build its theme cache, so bat keeps its own colors"
    fi
}

# eza: theme.yml in a config directory of its own.
tool_eza_port() { mkdir -p "$dir/eza"; cp "$f" "$dir/eza/theme.yml"; }
tool_eza_fallback() { mkdir -p "$dir/eza"; fill "$fallback/eza.yml" > "$dir/eza/theme.yml"; }
tool_eza_stage() { env_line EZA_CONFIG_DIR "$theme_dir/eza" >> "$tf"; }

# ripgrep: the --colors lines of the port's ripgreprc.
tool_ripgrep_port() {
    tr -d '\r' < "$f" | grep -E '^--colors=' > "$dir/ripgreprc" || die "the ripgrep port has no --colors lines"
}
tool_ripgrep_fallback() { fill "$fallback/ripgreprc" > "$dir/ripgreprc"; }
# ripgrep reads one config file, so the theme's repeats Nowhere's settings first.
tool_ripgrep_stage() {
    { cat "$repo/shared/config/ripgreprc"; cat "$dir/ripgreprc"; } > "$dir/ripgreprc.base" && mv "$dir/ripgreprc.base" "$dir/ripgreprc"
    env_line RIPGREP_CONFIG_PATH "$theme_dir/ripgreprc" >> "$tf"
}

# less: the port's --use-color options added to LESS, else LESS_TERMCAP_*.
tool_less_port() {
    local opts
    opts=$(grep -oE -- "--use-color( -D[^[:space:]'\"]+)*" "$f" | head -n 1) || true
    [ -n "$opts" ] || die "the less port has no --use-color options"
    # shellcheck disable=SC2016  # $LESS is expanded by zsh, when the theme file is sourced
    printf 'export LESS="${LESS:+$LESS }"%s\n' "$(quote "$opts")" >> "$tf"
}
tool_less_fallback() { fill "$fallback/less.env" > "$tmp/less.env"; env_file "$tmp/less.env" >> "$tf"; }

# hexyl: the port's export HEXYL_COLOR_* lines, and nothing else from it.
tool_hexyl_port() {
    tr -d '\r' < "$f" | sed -n "s/^export \(HEXYL_COLOR_[A-Z_]*\)='\(#[0-9a-fA-F]\{6\}\)'\$/\1=\2/p" > "$tmp/hexyl.env"
    [ -s "$tmp/hexyl.env" ] || die "the hexyl port has no HEXYL_COLOR_ lines"
}
tool_hexyl_fallback() { fill "$fallback/hexyl.env" > "$tmp/hexyl.env"; }
tool_hexyl_stage() { env_file "$tmp/hexyl.env" >> "$tf"; }

# git: [color] sections in theme/gitconfig, read through the [include] in
# shared/config/gitconfig, so the owner's own [color] settings still win.
tool_git_port() {
    tr -d '\r' < "$f" > "$dir/gitconfig"
    grep -q '^\[color' "$dir/gitconfig" || die "the git port has no [color] sections"
}
tool_git_fallback() { fill "$fallback/gitconfig" > "$dir/gitconfig"; }

# gh: the Markdown style of gh's pager, through GLAMOUR_STYLE.
tool_gh_port() {
    jq -e 'type == "object"' "$f" > /dev/null 2>&1 || die "the gh port is not a JSON style"
    cp "$f" "$dir/gh-markdown.json"
}
tool_gh_fallback() { fill "$fallback/gh-markdown.json" > "$dir/gh-markdown.json"; }
tool_gh_stage() { env_line GLAMOUR_STYLE "$theme_dir/gh-markdown.json" >> "$tf"; }

# Docker: BuildKit's progress colors, the port's BUILDKIT_COLORS line.
tool_docker_port() {
    local val
    val=$(tr -d '\r' < "$f" | sed -n "s/^export BUILDKIT_COLORS='\([^']*\)'\$/\1/p" | head -n 1)
    [ -n "$val" ] || die "the docker port has no BUILDKIT_COLORS line"
    env_line BUILDKIT_COLORS "$val" >> "$tf"
}
tool_docker_fallback() { fill "$fallback/docker.env" > "$tmp/docker.env"; env_file "$tmp/docker.env" >> "$tf"; }

# carapace: styles.json in its config directory, only while carapace has none
# of its own; the state remembers that the script created it.
carapace_file=$xdg/carapace/styles.json
tool_carapace_port() {
    jq -e 'type == "object"' "$f" > /dev/null 2>&1 || die "the carapace port is not a JSON style file"
    cp "$f" "$dir/carapace.json"
}
tool_carapace_fallback() { fill "$fallback/carapace.json" > "$dir/carapace.json"; }
tool_carapace_place() {
    have carapace || return 0
    if [ -f "$carapace_file" ] && [ "$(state_get carapace)" != created ]; then
        echo "theme: left $carapace_file alone: the theme script did not write it"
        return 0
    fi
    mkdir -p "$(dirname "$carapace_file")"
    cp "$theme_dir/carapace.json" "$carapace_file"
    grep -q '^carapace=' "$theme_dir/state" || echo "carapace=created" >> "$theme_dir/state"
}
tool_carapace_undo() {
    [ "$(state_get carapace)" = created ] || return 0
    rm -f "$carapace_file"
    rmdir "$(dirname "$carapace_file")" 2> /dev/null || true
}

# k9s: a skin, skins/nowhere.yaml in its config directory, picked by K9S_SKIN
# (never config.yaml) and marked on its first line. One the script did not
# write is left alone.
k9s_skin=${K9S_CONFIG_DIR:-$xdg/k9s}/skins/nowhere.yaml
tool_k9s_port() {
    tr -d '\r' < "$f" > "$dir/k9s.yaml"
    grep -q '^k9s:' "$dir/k9s.yaml" || die "the k9s port is not a k9s skin"
}
tool_k9s_fallback() { fill "$fallback/k9s.yaml" > "$dir/k9s.yaml"; }
tool_k9s_stage() { env_line K9S_SKIN nowhere >> "$tf"; }
k9s_ours() {
    local first=""
    [ -f "$k9s_skin" ] || return 1
    IFS= read -r first < "$k9s_skin" || true
    case "$first" in "$marker "*) return 0 ;; *) return 1 ;; esac
}
tool_k9s_place() {
    have k9s || return 0
    if [ -f "$k9s_skin" ] && ! k9s_ours; then
        echo "theme: left $k9s_skin alone: the theme script did not write it"
        return 0
    fi
    mkdir -p "$(dirname "$k9s_skin")"
    { echo "$marker $name"; cat "$theme_dir/k9s.yaml"; } > "$k9s_skin"
}
tool_k9s_undo() {
    k9s_ours || return 0
    rm -f "$k9s_skin"
    rmdir "$(dirname "$k9s_skin")" "$(dirname "$(dirname "$k9s_skin")")" 2> /dev/null || true
}

# server-motd: a [colors] table in theme/server-motd.toml, which the login
# hooks pass with --colors. Written on every role; config.toml is never touched.
tool_server_motd_port() {
    tr -d '\r' < "$f" > "$dir/server-motd.toml"
    grep -q '^\[colors\][[:space:]]*$' "$dir/server-motd.toml" || die "the server-motd port has no [colors] table"
}
tool_server_motd_fallback() { fill "$fallback/server-motd.toml" > "$dir/server-motd.toml"; }

# zsh-syntax-highlighting and zsh-autosuggestions: always the fallback, one template.
tool_zsh_syntax_highlighting_fallback() {
    local key val
    fill "$fallback/zsh-highlight.txt" > "$tmp/zsh-highlight.txt"
    while IFS='=' read -r key val; do
        case "$key" in "" | ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE) continue ;; esac
        printf 'ZSH_HIGHLIGHT_STYLES[%s]=%s\n' "$key" "$(quote "$val")" >> "$tf"
    done < "$tmp/zsh-highlight.txt"
}
tool_zsh_autosuggestions_fallback() {
    local key val
    fill "$fallback/zsh-highlight.txt" > "$tmp/zsh-highlight.txt"
    while IFS='=' read -r key val; do
        [ "$key" = ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE ] || continue
        printf 'typeset -g ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE=%s\n' "$(quote "$val")" >> "$tf"
    done < "$tmp/zsh-highlight.txt"
}

# zsh's completion list: file kinds, as eza colors them. Not LS_COLORS, which
# eza would lay over the theme's own eza colors.
tool_zsh_completion_list_fallback() {
    local val
    printf "zstyle ':completion:*' list-colors" >> "$tf"
    while IFS= read -r val; do [ -z "$val" ] || printf ' %s' "$(quote "$val")" >> "$tf"; done < <(fill "$fallback/zsh-list-colors.txt")
    echo >> "$tf"
}

# btop: its theme as themes/nowhere.theme and color_theme in btop.conf. The
# first time, the old line (or that there was none, or no file) goes in the state.
btop_dir=$xdg/btop
tool_btop_port() { cp "$f" "$dir/btop.theme"; }
tool_btop_fallback() { fill "$fallback/btop.theme" > "$dir/btop.theme"; }
tool_btop_place() {
    have btop || return 0
    local conf=$btop_dir/btop.conf
    mkdir -p "$btop_dir/themes"
    cp "$theme_dir/btop.theme" "$btop_dir/themes/nowhere.theme"
    if ! grep -q '^btop=' "$theme_dir/state"; then
        if [ ! -f "$conf" ]; then echo "btop=created" >> "$theme_dir/state"
        elif grep -q '^color_theme[[:space:]]*=' "$conf"; then
            echo "btop=$(grep -m 1 '^color_theme[[:space:]]*=' "$conf")" >> "$theme_dir/state"
        else echo "btop=none" >> "$theme_dir/state"; fi
    fi
    if [ -f "$conf" ] && grep -q '^color_theme[[:space:]]*=' "$conf"; then
        sed -i 's/^color_theme[[:space:]]*=.*/color_theme = "nowhere"/' "$conf"
    else
        echo 'color_theme = "nowhere"' >> "$conf"
    fi
}
tool_btop_undo() {
    local was conf=$btop_dir/btop.conf
    was=$(state_get btop)
    rm -f "$btop_dir/themes/nowhere.theme"
    rmdir "$btop_dir/themes" 2> /dev/null || true
    if [ -z "$was" ] || [ ! -f "$conf" ]; then return 0; fi
    case "$was" in
        created) rm -f "$conf" ;;
        none) sed -i '/^color_theme = "nowhere"$/d' "$conf" ;;
        *) awk -v line="$was" '/^color_theme[[:space:]]*=/ { print line; next } { print }' "$conf" > "$conf.nowhere" &&
               cat "$conf.nowhere" > "$conf" && rm -f "$conf.nowhere" ;;
    esac
}

# nvim (--editors): the port's colors/, lua/ and autoload/ (or the fallback's
# colors/nowhere.lua) on the runtimepath through plugin/nowhere-theme.lua.
nvim_file=$xdg/nvim/plugin/nowhere-theme.lua
tool_nvim_port() {
    local sub
    mkdir -p "$dir/nvim"
    for sub in colors lua autoload; do if [ -d "$f/$sub" ]; then cp -r "$f/$sub" "$dir/nvim/"; fi; done
    jq -r '.ports.nvim.colorscheme' <<< "$t" > "$dir/nvim/colorscheme"
}
tool_nvim_fallback() {
    mkdir -p "$dir/nvim/colors"
    fill "$fallback/nvim.lua" > "$dir/nvim/colors/nowhere.lua"
    echo nowhere > "$dir/nvim/colorscheme"
}
tool_nvim_place() {
    have nvim || return 0
    mkdir -p "$(dirname "$nvim_file")"
    cat > "$nvim_file" << EOF
-- nowhere-theme: $name
-- Written by Nowhere's theme script; 'theme --no-editors' or 'theme default' removes it.
vim.opt.runtimepath:prepend([[$theme_dir/nvim]])
vim.o.background = '$(cat "$theme_dir/background")'
pcall(vim.cmd.colorscheme, '$(cat "$theme_dir/nvim/colorscheme")')
EOF
}
tool_nvim_undo() {
    if [ -f "$nvim_file" ] && grep -qF -- "-- nowhere-theme:" "$nvim_file"; then rm -f "$nvim_file"; fi
}

# nano (--editors): the port's set ...color lines, in a marked block of ~/.nanorc.
nanorc=$HOME/.nanorc
nano_begin='# >>> nowhere theme >>>'
nano_end='# <<< nowhere theme <<<'
tool_nano_port() {
    tr -d '\r' < "$f" | grep -E '^set [a-z]+color ' > "$dir/nanorc" || die "the nano port has no set ...color lines"
}
tool_nano_fallback() { fill "$fallback/nanorc" > "$dir/nanorc"; }
tool_nano_place() {
    have nano || return 0
    tool_nano_undo
    { echo "$nano_begin"; cat "$theme_dir/nanorc"; echo "$nano_end"; } >> "$nanorc"
}
tool_nano_undo() {
    [ -f "$nanorc" ] || return 0
    awk -v b="$nano_begin" -v e="$nano_end" '$0 == b { skip = 1; next } $0 == e { skip = 0; next } !skip' "$nanorc" > "$nanorc.nowhere"
    cat "$nanorc.nowhere" > "$nanorc"; rm -f "$nanorc.nowhere"
    [ -s "$nanorc" ] || rm -f "$nanorc"
}

# --- Building a theme -------------------------------------------------------------------
PORTED=(); FALLBACK=()
defined() { declare -F "$1" > /dev/null; }
editor_tool() { [[ " ${EDITOR_TOOLS[*]} " == *" $1 "* ]]; }
# stage_tool <tool> <theme json> <dir> <editors 0|1>: the tool's files in dir and
# its lines in dir/theme.zsh, from the theme's port or else the fallback.
stage_tool() {
    local tool=$1 t=$2 dir=$3 editors=$4 fn=tool_${1//-/_} f="" name tf=$3/theme.zsh
    if editor_tool "$tool" && [ "$editors" != 1 ]; then return 0; fi
    name=$(jq -r .name <<< "$t")
    if defined "${fn}_port"; then f=$(port_file "$t" "$tool"); fi
    if [ -n "$f" ]; then "${fn}_port"; PORTED+=("$tool")
    else "${fn}_fallback"; FALLBACK+=("$tool"); fi
    if defined "${fn}_stage"; then "${fn}_stage"; fi
}
# place_tools <name> <editors 0|1>: after the swap, each tool's place step (an
# editor tool's undo step without --editors).
place_tools() {
    local name=$1 editors=$2 tool fn
    for tool in "${TOOLS[@]}"; do
        fn=tool_${tool//-/_}
        if editor_tool "$tool" && [ "$editors" != 1 ]; then
            if defined "${fn}_undo"; then "${fn}_undo"; fi
        elif defined "${fn}_place"; then "${fn}_place"; fi
    done
}
undo_tools() {
    local tool fn
    for tool in "${TOOLS[@]}"; do
        fn=tool_${tool//-/_}
        if defined "${fn}_undo"; then "${fn}_undo"; fi
    done
}

# build <name> <editors 0|1> <dir>: every file of the theme in dir, plus dir/theme.zsh.
build() {
    local name=$1 editors=$2 dir=$3 t tool
    t=$(theme_json "$name")
    load_colors "$t"
    mkdir -p "$dir"
    {
        echo "$marker $name"
        echo "# Written by Nowhere's theme script (theme/theme.sh); 'theme default' removes it."
    } > "$dir/theme.zsh"
    for tool in "${TOOLS[@]}"; do stage_tool "$tool" "$t" "$dir" "$editors"; done
    { echo "theme=$name"; echo "editors=$editors"; } > "$dir/state"
    if is_dark; then echo dark > "$dir/background"; else echo light > "$dir/background"; fi
}

# --- Commands -------------------------------------------------------------------------------
foreign() { [ -f "$theme_file" ] && ! ours; }
refuse_foreign() { # <force 0|1>
    if foreign && [ "$1" != 1 ]; then
        die "$theme_file was not written by the theme script; run with --force to back it up as theme.zsh.bak and replace it"
    fi
}

apply() { # <name> <editors 0|1> <force 0|1>
    local name=$1 editors=$2 force=$3 t kept=""
    t=$(theme_json "$name")
    [ -n "$t" ] || die "no theme named $name; see theme --list"
    refuse_foreign "$force"
    # What place steps recorded the first time (btop's old line, carapace's
    # created) carries over to the new state.
    if [ -f "$theme_dir/state" ]; then kept=$(grep -v -e '^theme=' -e '^editors=' "$theme_dir/state" || true); fi
    mkdir -p "$cfg"
    stage=$(mktemp -d "$cfg/.theme-staging.XXXXXX")
    build "$name" "$editors" "$stage"
    [ -z "$kept" ] || echo "$kept" >> "$stage/state"

    # Swap: every download verified, so from here the new theme replaces the old.
    if foreign; then
        cp "$theme_file" "$theme_file.bak"
        echo "theme: backed up $theme_file as theme.zsh.bak"
    fi
    mv "$stage/theme.zsh" "$tmp/theme.zsh"
    rm -rf "$theme_dir.old"
    if [ -e "$theme_dir" ]; then mv "$theme_dir" "$theme_dir.old"; fi
    mv "$stage" "$theme_dir"; stage=""
    rm -rf "$theme_dir.old"
    cat "$tmp/theme.zsh" > "$theme_file.new" && mv "$theme_file.new" "$theme_file"

    place_tools "$name" "$editors"

    echo "theme: applied $name."
    echo "  from its ports: ${PORTED[*]:-none}"
    echo "  from Nowhere's fallback: ${FALLBACK[*]}"
    echo "Open a new shell, or run reload, to see it."
    echo "Terminal colors are not changed: match the terminal with $name's terminal port, $(jq -r .link <<< "$t")"
}

to_default() {
    undo_tools
    rm -rf "$theme_dir"
    if ours; then rm -f "$theme_file"
    elif [ -f "$theme_file" ]; then echo "theme: left $theme_file alone: the theme script did not write it"; fi
    echo "theme: back to the default colors. Open a new shell, or run reload, to see them."
}

list() {
    local cur n
    cur=$(current_theme)
    while IFS= read -r n; do
        if [ "$n" = "$cur" ]; then echo "* $n"; else echo "  $n"; fi
    done < <(theme_names)
}

swatch() {
    printf '\e[48;2;%d;%d;%dm    \e[0m' $((16#${1:1:2})) $((16#${1:3:2})) $((16#${1:5:2}))
}
# --preview <name>: the theme's sixteen colors and background as swatches (fzf's preview pane).
preview() {
    local name=$1 t i row
    if [ "$name" = default ]; then echo "default: the terminal's own sixteen colors"; return; fi
    t=$(theme_json "$name"); [ -n "$t" ] || return 0
    [ -z "${NOWHERE_THEME_PREVIEW_DIR:-}" ] || src_root=$NOWHERE_THEME_PREVIEW_DIR
    load_colors "$t"
    echo "$name"; echo
    printf '%s %s  background\n' "$(swatch "$BG")" "$BG"
    printf '%s %s  foreground\n\n' "$(swatch "$FG")" "$FG"
    for row in 0 8; do
        for i in $(seq "$row" $((row + 7))); do printf '%s ' "$(swatch "${C[i]}")"; done; echo
    done
}

pick() { # <editors> <force>
    local cur names choice n i=0
    cur=$(current_theme)
    names=$(theme_names; echo default)
    if have fzf && [ -t 0 ] && [ -t 1 ]; then
        # the preview's downloads are kept for the apply
        export NOWHERE_THEME_PREVIEW_DIR=$tmp/preview
        src_root=$NOWHERE_THEME_PREVIEW_DIR
        choice=$(while IFS= read -r n; do if [ "$n" = "$cur" ]; then echo "$n *"; else echo "$n"; fi; done <<< "$names" |
            fzf --prompt='theme> ' --header='* applied' --preview="bash '$self' --preview {1}" --preview-window=right,50%) || exit 0
        choice=${choice%% *}
    else
        while IFS= read -r n; do
            i=$((i + 1))
            if [ "$n" = "$cur" ]; then printf '%3d) %s *\n' "$i" "$n"; else printf '%3d) %s\n' "$i" "$n"; fi
        done <<< "$names"
        printf 'Theme number: '
        n=""; IFS= read -r n || true
        if ! [[ $n =~ ^[0-9]+$ ]] || [ "$n" -lt 1 ] || [ "$n" -gt "$i" ]; then echo; die "no theme chosen"; fi
        echo
        choice=$(sed -n "${n}p" <<< "$names")
    fi
    if [ "$choice" = default ]; then to_default; else apply "$choice" "$1" "$2"; fi
}

usage() { sed -n '4,12s/^#  \{0,1\}//p' "$self"; }

main() {
    local name="" editors="" force=0 a
    while [ $# -gt 0 ]; do
        a=$1; shift
        case "$a" in
            --list) list; return ;;
            --preview) preview "${1:-}"; return ;;
            --editors) editors=1 ;;
            --no-editors) editors=0 ;;
            --force) force=1 ;;
            -h | --help) usage; return ;;
            -*) die "unknown option $a; see theme --help" ;;
            *) [ -z "$name" ] || die "one theme at a time"; name=$a ;;
        esac
    done
    if [ "$name" = default ]; then to_default; return; fi
    [ -n "$editors" ] || editors=$(state_get editors)
    editors=${editors:-0}
    # A flag alone re-applies the applied theme with it.
    if [ -z "$name" ] && [ "$force$editors" != "0$(state_get editors)" ]; then name=$(current_theme); fi
    if [ -z "$name" ]; then pick "$editors" "$force"; else apply "$name" "$editors" "$force"; fi
}

# Sourced (by the tests), it only defines; run, it runs.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then main "$@"; fi
