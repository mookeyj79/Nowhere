# =============================================================================
#  35-helpers.zsh
#  Functions with logic (anything that is not a one-liner alias). Mirrors
#  powershell/core/conf.d/35-helpers.ps1.
# =============================================================================

# --- git clone then cd into the clone -------------------------------------------
gcl() {
    git clone "$@" || return
    cd -- "${${@[-1]:t}%.git}"
}

# --- Files ------------------------------------------------------------------------
mkcd() { mkdir -p -- "$1" && cd -- "$1" }

#  Linux ships touch and wget; these only stand in when the real ones are missing.
if ! nowhere_tool touch; then
    touch() { local f; for f in "$@"; do [[ -e $f ]] || : > "$f"; done }
fi

# --- wget (curl fallback) -----------------------------------------------------------
#  wget <url>          download to the current dir, filename derived from the URL
#  wget <url> -O file  download to a specific filename
#  wget <url> -P dir   download into a specific directory
if ! nowhere_tool wget; then
    wget() {
        local url out dir
        while (( $# )); do
            case $1 in
                -O) out=$2; shift 2 ;;
                -P) dir=$2; shift 2 ;;
                *) url=$1; shift ;;
            esac
        done
        [[ -n $url ]] || { print -u2 'Usage: wget <url> [-O file] [-P dir]'; return 1 }
        [[ -n $out ]] || out=${${url%%[?#]*}:t}
        [[ -n $out && $out != *:* ]] || out=index.html
        if [[ -n $dir ]]; then mkdir -p -- "$dir"; out=$dir/$out; fi
        print -P "%F{cyan}-> $out%f"
        curl -fL -o "$out" "$url"
    }
fi

# --- extract: unpack any common archive into the current directory -------------
extract() {
    (( $# )) || { print -u2 'Usage: extract <archive>...'; return 1 }
    local f rc=0
    for f in "$@"; do
        if [[ ! -f $f ]]; then print -u2 "extract: $f: no such file"; rc=1; continue; fi
        case ${f:l} in
            *.tar | *.tar.gz | *.tgz | *.tar.bz2 | *.tbz | *.tbz2 | *.tar.xz | *.txz | *.tar.zst | *.tzst)
                tar -xf "$f" ;;
            *.zip | *.jar | *.whl) unzip -q "$f" ;;
            *.gz) gunzip -k "$f" ;;
            *.bz2) bunzip2 -k "$f" ;;
            *.xz) unxz -k "$f" ;;
            *.zst) unzstd -q "$f" ;;
            *.7z) 7z x "$f" ;;
            *.rar) unrar x "$f" ;;
            *) print -u2 "extract: $f: unknown archive type"; false ;;
        esac || rc=1
    done
    return rc
}

# --- Clipboard: copypath, copyfile -------------------------------------------------
#  On a desktop, wl-copy, xclip or xsel when installed; otherwise the terminal's
#  own clipboard through OSC 52, which also works over SSH (through screen and
#  tmux too) in terminals that support it.
nowhere_clip() {
    if [[ -n $WAYLAND_DISPLAY ]] && nowhere_tool wl-copy; then print -rn -- "$1" | wl-copy
    elif [[ -n $DISPLAY ]] && nowhere_tool xclip; then print -rn -- "$1" | xclip -selection clipboard
    elif [[ -n $DISPLAY ]] && nowhere_tool xsel; then print -rn -- "$1" | xsel --clipboard --input
    else
        local b64
        b64=$(print -rn -- "$1" | base64 | tr -d '\n')
        if [[ -n $STY ]]; then printf '\eP\e]52;c;%s\a\e\\' "$b64"
        elif [[ -n $TMUX ]]; then printf '\ePtmux;\e\e]52;c;%s\a\e\\' "$b64"
        else printf '\e]52;c;%s\a' "$b64"
        fi > /dev/tty
    fi
}
# copypath [path]  the absolute path of a file or directory (default: here)
copypath() {
    local p=${1:-.}
    [[ -e $p ]] || { print -u2 "copypath: $p: no such file or directory"; return 1 }
    p=${p:A}
    nowhere_clip "$p" && print -r -- "copied $p"
}
# copyfile <file>  a file's contents
copyfile() {
    [[ -f $1 ]] || { print -u2 'Usage: copyfile <file>'; return 1 }
    nowhere_clip "$(<$1)" && print -r -- "copied the contents of $1"
}

# --- command-not-found: suggests the package (Ubuntu ships it; on Debian
#     apt install command-not-found) -------------------------------------------
[[ -r /etc/zsh_command_not_found ]] && source /etc/zsh_command_not_found
true
