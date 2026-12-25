#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034,SC2010
# Sandbox seams for the zsh harness (sourced by run.sh, never run directly).
#
#   session   run a real zsh against a throwaway HOME through a stub that sets
#             NOWHERE_ROLE and sources zsh/profile.zsh from this clone
#   setup     run setup/linux/setup.sh in a throwaway HOME and clone, with a
#             fake apt/dpkg/sudo/curl on PATH and a download mirror (no
#             network, no sudo, no real machine state touched)

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
# The install plan counts a desktop by default, so it doesn't hang on the host
# (VS Code is planned only with one); scenarios set NOWHERE_GUI=0 to test without.
export NOWHERE_GUI=${NOWHERE_GUI:-1}
# Likewise a GPU (nvtop is planned only with one); NOWHERE_GPU=0 tests without.
export NOWHERE_GPU=${NOWHERE_GPU:-1}
ZSH_BIN=$(command -v zsh || true)
# config/core-tools.txt as a space list: SESSION_TOOLS for "every core tool present"
CORE_TOOLS=$(grep -v '^#' "$REPO_ROOT/config/core-tools.txt" | tr '\n' ' ')
# Every pinned plugin as SESSION_PLUGINS stubs (name:file-the-profile-sources:VAR):
# with CORE_TOOLS, a complete core install (the parity list's "core" tools).
ALL_PLUGINS="zsh-autosuggestions:zsh-autosuggestions.zsh:C zsh-history-substring-search:zsh-history-substring-search.zsh:D zsh-syntax-highlighting:zsh-syntax-highlighting.zsh:B"
# Signing keys made for these tests (public halves only): vendor.asc and
# vendor-expired.asc are one key before and after its owner renewed it, and
# stranger.asc is another key altogether. Each .InRelease is signed by its key.
KEYS=$REPO_ROOT/tests/zsh/keys
VENDOR_FPR=703CB0C524DD1F0C6E0D8DBF4060A867984C2416
STRANGER_FPR=38B7B195E7B004E38F706EE274E79D3D0557DCB2
SANDBOXES=()

cleanup_sandboxes() {
    local d
    for d in "${SANDBOXES[@]}"; do rm -rf "$d"; done
    SANDBOXES=()
}

new_dir() {
    local d
    d=$(mktemp -d "${TMPDIR:-/tmp}/nowhere-zsh.XXXXXX")
    SANDBOXES+=("$d")
    echo "$d"
}

# mirror_signer <mirror> <url> <file>  what the mirror serves as the signing key at <url>
mirror_signer() { cp "$3" "$1/signer-$(printf %s "$2" | sha256sum | cut -d' ' -f1)"; }

# --- assertions (a failing one ends the scenario subshell) ---------------------
fail() { echo "    FAIL: $*" >&2; exit 1; }
assert_eq() { [ "$1" = "$2" ] || fail "${3:-values differ}: expected [$2], got [$1]"; }
# Assertions feed grep through a here-string, never a pipe: run.sh uses pipefail,
# and `printf | grep -q` makes printf die of SIGPIPE when grep exits at the first
# match, which failed a scenario at random (core-venv-activate).
assert_line() { grep -qxF -- "$2" <<< "$1" || fail "output lacks line [$2]; output was: $1"; }
assert_no_line() { ! grep -qxF -- "$2" <<< "$1" || fail "output unexpectedly has line [$2]"; }
assert_empty() { [ -z "$1" ] || fail "${2:-expected empty}: [$1]"; }
assert_file() { [ -e "$1" ] || fail "missing $1"; }
assert_no_file() { [ ! -e "$1" ] || fail "unexpected $1"; }
assert_match() { grep -qE -- "$2" <<< "$1" || fail "[$1] does not match /$2/"; }
assert_no_match() { ! grep -qE -- "$2" <<< "$1" || fail "${3:-[$1] unexpectedly matches /$2/}"; }
count_matching() { printf '%s\n' "$1" | grep -c -- "$2" || true; }

# Sourced first in every sandboxed zsh. compinit's compaudit security scan depends on
# the host's fpath ownership and shells out to getent/grep (absent from the shim PATH):
# on Ubuntu runners it flags group-writable dirs, then prompts and aborts. That is
# host state, not anything under test, so compinit runs with -u (use all dirs).
ZSH_SANDBOX_PRELUDE='compinit() { unfunction compinit; autoload -Uz compinit; compinit -u "$@" }'

# --- zsh session sandbox --------------------------------------------------------
# session <role> [probe]  a real zsh, `zsh -f`, through a stub that sets the role
# (empty = unset) and sources the profile, then runs probe. PATH is the sandbox
# bin only: nothing from the host unless asked for.
# Inputs (globals, cleared by reset_session; a scenario runs in its own subshell,
# so they never leak into the next scenario):
#   SESSION_TOOLS    tool names to shim; unset = no tools at all
#   SESSION_SHIM     function writing each shim: <fn> <path> <tool> <sandbox>;
#                    default: a shim that echoes its name and arguments
#   SESSION_REAL     host binaries (mkdir, touch...) linked into the bin
#   SESSION_LOCAL    local override text; unset = no override file
#   SESSION_PLUGINS  stub plugins, name:relative/file:VAR (the file sets VAR=1)
#   SESSION_FZF_ZSH  what the fzf shim prints for --zsh
#   SESSION_REUSE    a sandbox from an earlier call to run in again (caches,
#                    existing shims kept as they are)
# Outputs: OUT (stdout), ERR (stderr), CODE, SESSION_SB (the sandbox used).
reset_session() { unset SESSION_LOCAL SESSION_TOOLS SESSION_SHIM SESSION_PLUGINS SESSION_FZF_ZSH SESSION_REAL SESSION_REUSE; }

session_echo_shim() { printf '#!/bin/sh\necho %s "$@"\n' "$2" > "$1"; }

session() {
    local role=$1 probe=${2:-:}
    local sb home bin
    sb=${SESSION_REUSE:-$(new_dir)}; home=$sb/home; bin=$sb/bin
    SESSION_SB=$sb
    mkdir -p "$home/.config/nowhere" "$bin" "$sb/xdg"
    if [ "${SESSION_LOCAL+set}" = set ]; then printf '%s\n' "$SESSION_LOCAL" > "$home/.config/nowhere/local.zsh"; fi
    local t
    for t in ${SESSION_TOOLS:-}; do
        [ -e "$bin/$t" ] && continue
        "${SESSION_SHIM:-session_echo_shim}" "$bin/$t" "$t" "$sb"
        chmod +x "$bin/$t"
    done
    if [ "${SESSION_FZF_ZSH+set}" = set ] && [ -x "$bin/fzf" ]; then
        printf '#!/bin/sh\n[ "$1" = --zsh ] && while IFS= read -r l; do printf "%%s\\n" "$l"; done < "%s/fzf-zsh.txt"\n' "$sb" > "$bin/fzf"
        printf '%s\n' "$SESSION_FZF_ZSH" > "$sb/fzf-zsh.txt"
    fi
    for t in ${SESSION_REAL:-}; do
        ln -sf "$(command -v "$t")" "$bin/$t"
    done
    if [ "${SESSION_PLUGINS+set}" = set ]; then
        local spec name file body
        for spec in $SESSION_PLUGINS; do   # name:relative/file:VAR (file sets VAR=1)
            name=${spec%%:*}; file=${spec#*:}; body=${file#*:}; file=${file%%:*}
            mkdir -p "$home/.local/share/nowhere/plugins/$name/$(dirname "$file")"
            printf '%s=1\nORDER="${ORDER}%s,"\n' "$body" "$name" > "$home/.local/share/nowhere/plugins/$name/$file"
        done
    fi
    {
        [ -n "$role" ] && echo "export NOWHERE_ROLE='$role'"
        echo "$ZSH_SANDBOX_PRELUDE"
        echo "source '$REPO_ROOT/zsh/profile.zsh'"
    } > "$home/stub.zsh"
    CODE=0
    OUT=$(env -i HOME="$home" PATH="$bin" XDG_CACHE_HOME="$sb/xdg" ORDER= \
        "$ZSH_BIN" -f -c "source '$home/stub.zsh'; $probe" 2> "$sb/err") || CODE=$?
    ERR=$(cat "$sb/err")
}

# --- setup sandbox ------------------------------------------------------------
# Sets BS_ROOT BS_BIN BS_CLONE BS_HOME and a ready fake environment.
new_setup_sandbox() {
    BS_ROOT=$(new_dir); BS_BIN=$BS_ROOT/fakebin; BS_CLONE=$BS_ROOT/clone; BS_HOME=$BS_ROOT/home
    mkdir -p "$BS_BIN" "$BS_HOME" "$BS_CLONE"
    BS_FAKE_SHAS=()

    # Fake apt-get / dpkg: installed.txt is the "installed packages" database.
    cat > "$BS_BIN/dpkg" << 'EOF'
#!/bin/sh
[ "$1" = "--print-architecture" ] && { echo amd64; exit 0; }
[ "$1" = "--compare-versions" ] && exec /usr/bin/dpkg "$@"
[ "$1" = "-s" ] && [ -f "$FAKE_BIN/installed.txt" ] && grep -qxF "$2" "$FAKE_BIN/installed.txt"
EOF
    cat > "$BS_BIN/apt-get" << 'EOF'
#!/bin/sh
echo "apt-get $*" >> "$FAKE_BIN/apt.log"
[ "$1" = "install" ] && for a in "$@"; do case "$a" in -*|install) ;;
    # a package file, <tool>-<version>.deb: debs.txt has the versions
    *.deb) f=${a##*/}; f=${f%.deb}; echo "${f%-*}" >> "$FAKE_BIN/installed.txt"; echo "${f%-*} ${f##*-}" >> "$FAKE_BIN/debs.txt" ;;
    *) echo "$a" >> "$FAKE_BIN/installed.txt" ;; esac; done
exit 0
EOF
    cat > "$BS_BIN/dpkg-query" << 'EOF'
#!/bin/sh
for a in "$@"; do package=$a; done
v=$(awk -v p="$package" '$1 == p { v = $2 } END { print v }' "$FAKE_BIN/debs.txt" 2> /dev/null)
[ -n "$v" ] && printf 'installed %s' "$v"
EOF
    printf '#!/bin/sh\n[ "$1" != -n ] || shift\nexec "$@"\n' > "$BS_BIN/sudo"
    # Fake debconf-set-selections: debconf.txt holds every preseeded answer.
    printf '#!/bin/sh\ncat >> "$FAKE_BIN/debconf.txt"\n' > "$BS_BIN/debconf-set-selections"
    chmod +x "$BS_BIN/debconf-set-selections"
    # Fake code: a host VS Code must never install extensions from a test.
    printf '#!/bin/sh\necho "code $*" >> "$FAKE_BIN/code.log"\n' > "$BS_BIN/code"
    # Fake gsettings and xfconf-query: a host desktop's terminal settings are
    # never touched. Each logs its calls; gsettings answers from gsettings.txt
    # (key<TAB>value), xfconf-query from xfconf.txt (property<TAB>value).
    cat > "$BS_BIN/gsettings" << 'SH'
#!/bin/sh
echo "gsettings $*" >> "$FAKE_BIN/gsettings.log"
case "$1" in
    get) v=$(awk -F'\t' -v k="$2 $3" '$1 == k { print $2; exit }' "$FAKE_BIN/gsettings.txt" 2> /dev/null)
         [ -n "$v" ] && echo "$v" ;;
    set) exit 0 ;;
    *) exit 1 ;;
esac
SH
    cat > "$BS_BIN/xfconf-query" << 'SH'
#!/bin/sh
echo "xfconf-query $*" >> "$FAKE_BIN/xfconf.log"
case " $* " in *" -s "*) exit 0 ;; esac
v=$(awk -F'\t' -v k="$4" '$1 == k { print $2; exit }' "$FAKE_BIN/xfconf.txt" 2> /dev/null)
[ -n "$v" ] && echo "$v"
SH
    chmod +x "$BS_BIN/code" "$BS_BIN/gsettings" "$BS_BIN/xfconf-query"
    # The machine's /etc under BS_ROOT, as on a fresh Ubuntu image: LANG=C.UTF-8.
    BS_ETC=$BS_ROOT/etc
    mkdir -p "$BS_ETC/default"
    echo LANG=C.UTF-8 > "$BS_ETC/default/locale"
    # Fake chsh/getent: the account's login shell lives in loginshell (bash to start).
    printf '#!/bin/sh\necho "chsh $*" >> "$FAKE_BIN/chsh.log"\necho "$2" > "$FAKE_BIN/loginshell"\n' > "$BS_BIN/chsh"
    printf '#!/bin/sh\necho "$2:x:1000:1000::/home/$2:$(cat "$FAKE_BIN/loginshell")"\n' > "$BS_BIN/getent"
    echo /bin/bash > "$BS_BIN/loginshell"
    chmod +x "$BS_BIN/chsh" "$BS_BIN/getent"
    # Fake setcap: caps.txt holds "<file> <caps> <mtime>" per grant, so a file
    # replaced since (a new mtime) has lost them, as on a real filesystem.
    # setcap.log has the grants only, not the -v checks.
    cat > "$BS_BIN/setcap" << 'EOF'
#!/bin/sh
if [ "$1" = -v ]; then
    grep -qxF "$3 $2 $(stat -c %y "$3" 2> /dev/null)" "$FAKE_BIN/caps.txt" 2> /dev/null; exit
fi
echo "setcap $*" >> "$FAKE_BIN/setcap.log"
echo "$2 $1 $(stat -c %y "$2")" >> "$FAKE_BIN/caps.txt"
EOF
    chmod +x "$BS_BIN/setcap"
    # Fake pwsh: pwsh.log has each call (install-module.ps1 <name> <version>), so a
    # test never installs a module from the gallery.
    printf '#!/bin/sh\necho "pwsh $*" >> "$FAKE_BIN/pwsh.log"\n' > "$BS_BIN/pwsh"
    chmod +x "$BS_BIN/pwsh"
    # Fake curl: only the uv installer is downloaded without a pin (a tiny
    # script); every pinned download comes from the mirror (BS_MIRROR) instead.
    cat > "$BS_BIN/curl" << 'EOF'
#!/bin/sh
out=""; prev=""; url=""
for a in "$@"; do
    [ "$prev" = "-o" ] && out=$a
    prev=$a; url=$a
done
echo "$url" >> "$FAKE_BIN/curl.log"
case "$url" in
    *astral.sh*) printf 'cp "%s/uv.fake" "%s/uv"\n' "$FAKE_BIN" "$FAKE_BIN" > "$out" ;;
    *) exit 22 ;;
esac
EOF
    # Fake uv (what the "installer" drops): logs calls and keeps a tool list and bin dir
    # under UV_TOOL_DIR / UV_TOOL_BIN_DIR, like the real uv (setup sets both).
    cat > "$BS_BIN/uv.fake" << 'EOF'
#!/bin/sh
echo "uv $*" >> "$FAKE_BIN/uv.log"
[ -z "$UV_TOOL_DIR" ] || echo "uv $* [dir=$UV_TOOL_DIR bin=$UV_TOOL_BIN_DIR]" >> "$FAKE_BIN/uv.env.log"
case "$1 $2" in
    "tool list") cat "$UV_TOOL_DIR/uvtools.txt" 2> /dev/null ;;
    "tool install")
        # like `uv tool list --show-version-specifiers`: "name vX [required: <pin>]"
        mkdir -p "$UV_TOOL_DIR" "$UV_TOOL_BIN_DIR"
        case "$3" in
            *" @ "*) n=${3%% @ *}; line="$n v0.1.0 [required:  ${3#* @ }]" ;;
            *) n=${3%%==*}; v=${3#*==}; line="$n v$v [required: ==$v]" ;;
        esac
        grep -v "^$n v" "$UV_TOOL_DIR/uvtools.txt" > "$UV_TOOL_DIR/uvtools.new" 2> /dev/null
        { cat "$UV_TOOL_DIR/uvtools.new"; echo "$line"; } > "$UV_TOOL_DIR/uvtools.txt"
        printf '#!/bin/sh\necho %s motd "$@"\n' "$n" > "$UV_TOOL_BIN_DIR/$n"; chmod +x "$UV_TOOL_BIN_DIR/$n" ;;
    "python install")
        # like `uv python install X --default`: python, python3 links in ~/.local/bin
        mkdir -p "$HOME/.local/bin"
        printf '#!/bin/sh\necho Python %s.1\n' "$3" > "$HOME/.local/bin/python3"; chmod +x "$HOME/.local/bin/python3"
        ln -sf python3 "$HOME/.local/bin/python" ;;
esac
EOF
    BS_MOTD_DIR=$BS_ROOT/update-motd.d; BS_MOTD_CONF=$BS_ROOT/etc-server-motd
    BS_UVTOOL_DIR=$BS_ROOT/opt-uv-tools; BS_UVTOOL_BIN=$BS_ROOT/usr-local-bin
    chmod +x "$BS_BIN/dpkg" "$BS_BIN/dpkg-query" "$BS_BIN/apt-get" "$BS_BIN/sudo" "$BS_BIN/curl" "$BS_BIN/uv.fake"

    # The download mirror (NOWHERE_DOWNLOAD_MIRROR): every pinned download as a
    # file named by its sha256, which the clone's manifest pins below. The
    # sources stay in rel/ under BS_ROOT; bs_tamper spoils a mirror
    # copy to test a mismatch.
    BS_MIRROR=$BS_ROOT/mirror
    mkdir -p "$BS_MIRROR"
    bs_mirror() { local s; s=$(sha256sum "$1" | cut -d' ' -f1); cp "$1" "$BS_MIRROR/$s"; echo "$s"; }

    # A fake release archive per planned release download, in its planned
    # archive format, holding the member path the plan resolves for each arch,
    # which prints "<name> <pinned version>" for any arguments. Tools that share
    # a download URL (age and age-keygen) share one archive, named for the first.
    local kind rname rver rurl rsum rfmt m rarch rgroup
    local -A rgroup_of_url=() rgroup_of=() rsha=()
    mkdir -p "$BS_ROOT/rel" "$BS_ROOT/arsrc"
    for rarch in x64 arm64; do
        while IFS=$'\t' read -r kind rname rver rurl rsum rfmt m _; do
            [ "$kind" = download ] || continue
            rgroup=${rgroup_of_url[$rurl]:-$rname}
            rgroup_of_url[$rurl]=$rgroup; rgroup_of[$rname]=$rgroup
            mkdir -p "$BS_ROOT/arsrc/$rgroup/$(dirname "$m")"
            printf '#!/bin/sh\necho %s %s\n' "$rname" "$rver" > "$BS_ROOT/arsrc/$rgroup/$m"
            chmod +x "$BS_ROOT/arsrc/$rgroup/$m"
            echo "$rfmt" > "$BS_ROOT/arsrc/$rgroup.format"
            echo "$m" >> "$BS_ROOT/arsrc/$rgroup.members"
        done < <(bash "$REPO_ROOT/setup/linux/helpers/tool-list.sh" devbox --arch "$rarch")
    done
    for m in "$BS_ROOT"/arsrc/*.format; do
        rname=$(basename "$m" .format); rfmt=$(cat "$m")
        if [ "$rfmt" = none ]; then
            # a bare binary download: the one member is the file itself
            cp "$BS_ROOT/arsrc/$rname/$(head -n1 "$BS_ROOT/arsrc/$rname.members")" "$BS_ROOT/rel/$rname"
        elif [ "$rfmt" = zip ]; then
            (cd "$BS_ROOT/arsrc/$rname" && python3 -c 'import sys, zipfile, os
z = zipfile.ZipFile(sys.argv[1], "w")
for d, _, fs in os.walk("."):
    for f in fs:
        z.write(os.path.join(d, f), os.path.relpath(os.path.join(d, f), "."))' "$BS_ROOT/rel/$rname")
        else
            # members named exactly as the plan names them, like the real archives
            # (most have no leading ./; eza's does, and tar matches names as written)
            (cd "$BS_ROOT/arsrc/$rname" && sort -u "../$rname.members" | tar -czf "$BS_ROOT/rel/$rname" -T -)
        fi
        rsha[$rname]=$(bs_mirror "$BS_ROOT/rel/$rname")
    done
    for rname in "${!rgroup_of[@]}"; do
        BS_FAKE_SHAS+=("$rname=${rsha[${rgroup_of[$rname]}]}")
    done

    # The machine is Ubuntu 24.04 (the os-release a test may rewrite), with an
    # empty /etc/apt under BS_ROOT. Every vendor repository serves the test
    # vendor's key (tests/zsh/keys), pinned in the clone's manifest below.
    BS_OS_RELEASE=$BS_ROOT/os-release; BS_APT_DIR=$BS_ROOT/etc-apt
    printf 'ID=ubuntu\nID_LIKE=debian\nVERSION_CODENAME=noble\nUBUNTU_CODENAME=noble\n' > "$BS_OS_RELEASE"
    mkdir -p "$BS_APT_DIR/sources.list.d"
    local kurl fam
    for fam in "ubuntu noble" "debian trixie"; do
        while IFS=$'\t' read -r kind _ _ kurl _; do
            [ "$kind" != vendor-package ] || mirror_signer "$BS_MIRROR" "$kurl" "$KEYS/vendor.asc"
        done < <(bash "$REPO_ROOT/setup/linux/helpers/tool-list.sh" devbox --distro "${fam% *}" --codename "${fam#* }")
    done

    # A minimal clone: the real setup, manifests and example, in a fresh git repo.
    local p
    for p in setup/linux update tools.json config zsh/plugins.json zsh/local.zsh.example powershell/modules.json; do
        mkdir -p "$BS_CLONE/$(dirname "$p")"
        cp -r "$REPO_ROOT/$p" "$BS_CLONE/$p"
    done
    # Pin each fake archive's checksum for every arch, so any host passes.
    local kv
    for kv in "${BS_FAKE_SHAS[@]}"; do
        jq --arg n "${kv%%=*}" --arg s "${kv#*=}" '(.tools[] | select(.name == $n) | .release.sha256[]) |= $s' \
            "$BS_CLONE/tools.json" > "$BS_ROOT/t.json" && mv "$BS_ROOT/t.json" "$BS_CLONE/tools.json"
    done
    jq --arg f "$VENDOR_FPR" '(.tools[] | select(.aptRepo) | .aptRepo.signer | ., .releases[]? | .fingerprints) = [$f]' \
        "$BS_CLONE/tools.json" > "$BS_ROOT/t.json" && mv "$BS_ROOT/t.json" "$BS_CLONE/tools.json"
    # The Nerd Font: a fake release zip (a font and a Mono variant that must not be
    # installed), in the mirror and pinned in the clone's manifest.
    mkdir -p "$BS_ROOT/fontsrc"
    echo regular > "$BS_ROOT/fontsrc/FiraCodeNerdFont-Regular.ttf"
    echo mono > "$BS_ROOT/fontsrc/FiraCodeNerdFontMono-Regular.ttf"
    python3 -I -c 'import sys, zipfile, pathlib
z = zipfile.ZipFile(sys.argv[1], "w")
for f in sorted(pathlib.Path(sys.argv[2]).iterdir()): z.write(f, f.name)
z.close()' "$BS_ROOT/rel/FiraCode.zip" "$BS_ROOT/fontsrc"
    jq --arg s "$(bs_mirror "$BS_ROOT/rel/FiraCode.zip")" '.font.sha256 = $s' \
        "$BS_CLONE/tools.json" > "$BS_ROOT/t.json" && mv "$BS_ROOT/t.json" "$BS_CLONE/tools.json"
    # Package files: one fake for all, pinned for every distro release and chip
    echo 'a package' > "$BS_ROOT/rel/package.deb"
    jq --arg s "$(bs_mirror "$BS_ROOT/rel/package.deb")" '(.tools[] | select(.deb) | .deb.releases[].sha256[]) |= $s' \
        "$BS_CLONE/tools.json" > "$BS_ROOT/t.json" && mv "$BS_ROOT/t.json" "$BS_CLONE/tools.json"
    # Plugins: local one-commit repos instead of GitHub, same names, pinned by real SHA.
    local names n repo sha
    names=$(jq -r '.plugins[].name' "$REPO_ROOT/zsh/plugins.json")
    echo '{"plugins":[]}' > "$BS_CLONE/zsh/plugins.json"
    for n in $names; do
        repo=$BS_ROOT/plugsrc/$n
        mkdir -p "$repo"
        git -C "$repo" init -q
        echo "# $n" > "$repo/$n.plugin.zsh"
        git -C "$repo" add -A
        git -C "$repo" -c user.name=t -c user.email=t@t commit -q -m init
        sha=$(git -C "$repo" rev-parse HEAD)
        jq --arg n "$n" --arg r "$repo" --arg s "$sha" '.plugins += [{name: $n, repo: $r, sha: $s}]' \
            "$BS_CLONE/zsh/plugins.json" > "$BS_ROOT/p.json" && mv "$BS_ROOT/p.json" "$BS_CLONE/zsh/plugins.json"
    done
    git -C "$BS_CLONE" init -q
}

# host_bin  a directory of links to everything in /usr/bin and /bin except uv,
# uvx, pwsh, flatpak and snap, made once per run. The setup sandbox uses it for host tools
# (git, jq, coreutils, the shells) instead of listing /usr/bin, which can hold a
# distro uv: setup would find that uv before the fake one is installed,
# skip the installer and run real `uv tool install`s against the network. A
# host flatpak or snap (GitHub's Ubuntu runners have snap) would make update
# run the real `snap refresh`. A host pwsh would install real modules.
host_bin() {
    local hb=${TMPDIR:-/tmp}/nowhere-hostbin d
    if [ ! -d "$hb" ]; then
        mkdir -p "$hb.part"
        for d in /usr/bin /bin; do
            # merged /usr makes /bin a duplicate; ln keeps the first link and goes on
            [ -d "$d" ] && ln -s "$d"/* "$hb.part/" 2> /dev/null
        done
        rm -f "$hb.part/uv" "$hb.part/uvx" "$hb.part/pwsh" "$hb.part/flatpak" "$hb.part/snap"
        mv "$hb.part" "$hb"
    fi
    echo "$hb"
}

# bs_run <script in the clone> [args...]  run a clone script in the sandbox with
# the fakes first on PATH, then host_bin and the root-owned paths moved under BS_ROOT. The
# script sees NOWHERE_ROLE=$BS_ROLE (default server), as the stub would set it.
# Sets BS_OUT (stdout and stderr together) and BS_CODE. BS_WSL and BS_DISPLAY
# fake WSL_DISTRO_NAME and DISPLAY; the host's never reach the script. BS_INFRA is
# NOWHERE_INFRASTRUCTURE, as the stub would export it.
bs_run() {
    local script=$1; shift
    BS_CODE=0
    BS_OUT=$(env -i HOME="$BS_HOME" PATH="$BS_BIN:$(host_bin)" FAKE_BIN="$BS_BIN" GIT_CONFIG_NOSYSTEM=1 \
        NOWHERE_ROLE="${BS_ROLE:-server}" NOWHERE_GUI="$NOWHERE_GUI" NOWHERE_GPU="$NOWHERE_GPU" \
        WSL_DISTRO_NAME="${BS_WSL:-}" DISPLAY="${BS_DISPLAY:-}" \
        NOWHERE_MOTD_DIR="$BS_MOTD_DIR" NOWHERE_MOTD_CONFIG_DIR="$BS_MOTD_CONF" \
        NOWHERE_UVTOOL_DIR="$BS_UVTOOL_DIR" NOWHERE_UVTOOL_BIN_DIR="$BS_UVTOOL_BIN" \
        NOWHERE_ETC_DIR="$BS_ETC" NOWHERE_INFRASTRUCTURE="${BS_INFRA:-}" \
        NOWHERE_APT_DIR="$BS_APT_DIR" NOWHERE_OS_RELEASE="$BS_OS_RELEASE" NOWHERE_DOWNLOAD_MIRROR="$BS_MIRROR" \
        bash "$BS_CLONE/$script" "$@" 2>&1) || BS_CODE=$?
}
# run_setup <role> [option]  goes ahead without asking (--yes), and a devbox takes
# the infrastructure tools unless an option is given: no test waits for an answer
# on your terminal.
run_setup() {
    [ "$*" != devbox ] || set -- devbox --infrastructure
    bs_run setup/linux/setup.sh "$@" --yes
}

bs_log() { cat "$BS_BIN/$1" 2> /dev/null || true; }
# bs_fetched  the URL of every pinned download so far (the mirror's log)
bs_fetched() { cat "$BS_MIRROR/fetched.log" 2> /dev/null || true; }
# bs_tamper <file under BS_ROOT>  spoil the mirror's copy of a fixture, so its
# download no longer matches its pin
bs_tamper() { echo tampered >> "$BS_MIRROR/$(sha256sum "$BS_ROOT/$1" | cut -d' ' -f1)"; }
# bs_signer <tool> <key file>  serve <key file> as the tool's signing key
bs_signer() {
    local url
    url=$(bash "$BS_CLONE/setup/linux/helpers/tool-list.sh" devbox --distro ubuntu --codename noble | awk -F'\t' -v t="$1" '$1 == "vendor-package" && $2 == t { print $4 }')
    mirror_signer "$BS_MIRROR" "$url" "$2"
}
