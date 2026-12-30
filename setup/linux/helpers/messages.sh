#!/usr/bin/env bash
# =============================================================================
#  messages.sh: everything Nowhere's scripts print, and their log (sourced,
#  never run). messages.ps1 is its twin.
#
#    say <text>      [*] green    progress and results
#    warn <text>     [!] yellow   worth knowing; nothing you asked for failed
#    error <text>    [X] red      something failed
#    ask <text>      [?] magenta  waiting for you; no newline, on the terminal
#    debug <text>    [D] cyan     to the log; on screen too with NOWHERE_DEBUG=1
#
#    run <text> <command>...
#      One line for one command: "[*] <text>...done." Its output goes to the log
#      only. When it fails the line is "[X] <text>...failed (exit N).", with the
#      last lines of its output and the log's path below. Returns its status.
#
#    run_module <text> <module>
#      run for an update module, whose exit codes 100 (already the latest) and 101
#      (not installed) are answers, not failures.
#
#    run_optional <text> <command>...
#      run for a command whose failure doesn't fail the script: a [!], not an [X].
#
#    log_open <name>   Start this run's part of ~/.local/state/nowhere/<name>.log
#                      and export NOWHERE_LOG, which the steps then share. At 5 MB
#                      the log becomes <name>.log.1; .1 to .5 are kept.
#
#    log_show          The last line of every run: where its log is.
#
#  Only the marker has a color, one of the terminal's own sixteen. Without a
#  terminal, or with NO_COLOR set, there is none. A log that can't be written
#  never stops anything.
# =============================================================================

NOWHERE_LOG_MAX=${NOWHERE_LOG_MAX:-5242880}

# Asked once, here: inside $(...) stdout is never a terminal
_COLOR_1="" _COLOR_2="" _COLOR_TTY=1
[ ! -t 1 ] || _COLOR_1=1
[ ! -t 2 ] || _COLOR_2=1
[ -z "${NO_COLOR:-}" ] || _COLOR_1="" _COLOR_2="" _COLOR_TTY=""

# _marker <1, 2 or TTY> <color number> <sign>
_marker() {
    local color=_COLOR_$1
    if [ -n "${!color}" ]; then printf '\033[%sm[%s]\033[0m' "$2" "$3"; else printf '[%s]' "$3"; fi
}
_log() { [ -z "${NOWHERE_LOG:-}" ] || printf '%s\n' "$*" 2> /dev/null >> "$NOWHERE_LOG" || true; }
# NOWHERE_SAID is a file that exists once anything was said: run_step reads it
_said() { [ -z "${NOWHERE_SAID:-}" ] || : 2> /dev/null > "$NOWHERE_SAID" || true; }

say() { _said; _log "[*] $*"; printf '%s %s\n' "$(_marker 1 32 '*')" "$*"; }
warn() { _said; _log "[!] $*"; printf '%s %s\n' "$(_marker 2 33 '!')" "$*" >&2; }
error() { _said; _log "[X] $*"; printf '%s %s\n' "$(_marker 2 31 X)" "$*" >&2; }
debug() {
    _log "[D] $*"
    [ "${NOWHERE_DEBUG:-}" != 1 ] || printf '%s %s\n' "$(_marker 2 36 D)" "$*" >&2
}
# The question is logged, the answer never is.
ask() {
    _log "[?] $*"
    { printf '%s %s ' "$(_marker TTY 35 '?')" "$*" > /dev/tty; } 2> /dev/null || true
}

log_open() {
    local dir=${XDG_STATE_HOME:-$HOME/.local/state}/nowhere log size n
    [ -z "${NOWHERE_LOG:-}" ] || return 0        # a script that another one runs
    log=$dir/$1.log
    if ! { mkdir -p "$dir" && chmod 700 "$dir" && (umask 077 && : >> "$log"); } 2> /dev/null; then
        warn "Can't write $log, so this run has no log"
        return 0
    fi
    size=$(wc -c < "$log")
    if [ "$size" -ge "$NOWHERE_LOG_MAX" ]; then
        for n in 4 3 2 1; do
            [ ! -e "$log.$n" ] || mv -f "$log.$n" "$log.$((n + 1))"
        done
        mv -f "$log" "$log.1"
        (umask 077 && : > "$log")
    fi
    export NOWHERE_LOG=$log
    _log ""
    _log "=== $(date '+%Y-%m-%d %H:%M:%S') ${2:-$1} ==="
}

log_show() { [ -z "${NOWHERE_LOG:-}" ] || say "Log: $NOWHERE_LOG"; }

run() {
    local text=$1 out rc=0 live="" result="done." sign=X color=31
    shift
    _said
    _log "[*] $text..."
    out=$(mktemp) || return 1
    if [ "${NOWHERE_DEBUG:-}" = 1 ]; then
        debug "$*"
        "$@" < /dev/null 2>&1 | tee "$out" >&2
        rc=${PIPESTATUS[0]}
    else
        _log "[D] $*"
        [ ! -t 1 ] || { live=1; printf '%s %s...' "$(_marker 1 32 '*')" "$text"; }
        "$@" < /dev/null > "$out" 2>&1 || rc=$?
    fi
    [ -z "${NOWHERE_LOG:-}" ] || sed 's/^/    /' "$out" 2> /dev/null >> "$NOWHERE_LOG" || true
    case ${RUN_MODULE:-}$rc in
        module100) result="Already latest." rc=0 ;;
        module101) result="Not installed." rc=0 ;;
    esac
    if [ "$rc" -eq 0 ]; then
        _log "    $result"
        if [ -n "$live" ]; then echo "$result"; else printf '%s %s...%s\n' "$(_marker 1 32 '*')" "$text" "$result"; fi
    else
        [ -z "${RUN_OPTIONAL:-}" ] || sign="!" color=33
        _log "[$sign] $text...failed (exit $rc)."
        [ -z "$live" ] || printf '\r\033[K'
        {
            printf '%s %s...failed (exit %s).\n' "$(_marker 2 "$color" "$sign")" "$text" "$rc"
            tail -n 10 "$out" | sed 's/^/    /'
            [ -z "${NOWHERE_LOG:-}" ] || echo "    Log: $NOWHERE_LOG"
        } >&2
    fi
    rm -f "$out"
    return "$rc"
}

run_optional() { local RUN_OPTIONAL=1; run "$@"; }
run_module() { local RUN_MODULE=module; run "$@"; }

# run_step <title> <script>: run one step in its own bash. A step that had nothing
# to do says nothing itself, so its one line comes from here.
run_step() {
    local rc=0
    NOWHERE_SAID=$(mktemp -u)
    export NOWHERE_SAID
    debug "step $2"
    bash "$2" || rc=$?
    if [ "$rc" -eq 0 ] && [ ! -e "$NOWHERE_SAID" ]; then say "$1...Already latest."; fi
    rm -f "$NOWHERE_SAID"
    unset NOWHERE_SAID
    return "$rc"
}

# sudo_open: ask for the password once, and keep sudo active until this script
# ends. Nothing to do for root, or where sudo needs no password.
SUDO_OPEN=""
sudo_open() {
    [ -z "$SUDO_OPEN" ] || return 0
    [ "$(id -u)" -ne 0 ] && command -v sudo > /dev/null 2>&1 || return 0
    if ! sudo -n true 2> /dev/null; then
        # Our own question and an empty one from sudo: sudo-rs puts any -p text inside its own
        ask "Password for sudo:"
        sudo -v -p '' || { error "sudo is needed to go on"; return 1; }
    fi
    SUDO_OPEN=1
    # Ends by itself when this script does
    ( while sleep 60; do kill -0 "$$" 2> /dev/null && sudo -n true 2> /dev/null || exit 0; done ) > /dev/null 2>&1 &
}
