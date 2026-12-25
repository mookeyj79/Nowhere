#!/usr/bin/env bash
# shellcheck disable=SC2153  # BS_* and MS_* are set by their own sandboxes
# What the scripts print and log (setup/linux/helpers/messages.sh), sourced by run.sh.

# messages <commands>  run them with the helper loaded and a throwaway HOME
messages() {
    MS_HOME=${MS_HOME:-$(new_dir)} MS_LOG=$MS_HOME/.local/state/nowhere/install.log MS_CODE=0
    MS_OUT=$(env -i HOME="$MS_HOME" PATH="$PATH" NO_COLOR="${MS_NO_COLOR:-}" NOWHERE_LOG_MAX="${MS_MAX:-5242880}" \
        ${MS_TTY:+python3 -I -c 'import os, pty, sys; sys.exit(os.waitstatus_to_exitcode(pty.spawn(sys.argv[1:], lambda fd: os.read(fd, 4096))))'} \
        bash -c ". '$REPO_ROOT/setup/linux/helpers/messages.sh'; $1" < /dev/null 2>&1) || MS_CODE=$?
}
scenario_output_markers() {
    local MS_TTY="" MS_NO_COLOR=""
    messages 'say a; warn b; error c; debug d'
    assert_eq "$MS_OUT" $'[*] a\n[!] b\n[X] c' 'no terminal, no color'
    MS_TTY=1; messages 'say a; warn b; error c; NOWHERE_DEBUG=1 debug d'
    assert_eq "${MS_OUT//$'\r'/}" $'\e[32m[*]\e[0m a\n\e[33m[!]\e[0m b\n\e[31m[X]\e[0m c\n\e[36m[D]\e[0m d'
    MS_NO_COLOR=1; messages 'say a; error c'
    assert_eq "${MS_OUT//$'\r'/}" $'[*] a\n[X] c' 'NO_COLOR'
}
scenario_output_run() {
    messages 'log_open install; run Good sh -c "echo noise"; run Bad sh -c "seq 1 15; exit 7"'
    assert_eq "$MS_CODE" 7 'run lost the exit code'
    assert_eq "$MS_OUT" "[*] Good...done.
[X] Bad...failed (exit 7).
$(seq 6 15 | sed 's/^/    /')
    Log: $MS_LOG"
    assert_line "$(cat "$MS_LOG")" '    noise'; assert_line "$(cat "$MS_LOG")" '    1'
    assert_eq "$(stat -c %a "$MS_LOG")" 600 'the log is not private'
}
scenario_output_log_rotates() {
    local MS_MAX=1 i
    for i in 1 2 3 4 5 6 7 8; do messages "log_open install; say run$i"; done
    assert_eq "$(cd "${MS_LOG%/*}" && echo *)" 'install.log install.log.1 install.log.2 install.log.3 install.log.4 install.log.5'
    assert_match "$(cat "$MS_LOG")" run8; assert_match "$(cat "$MS_LOG.1")" run7; assert_match "$(cat "$MS_LOG.5")" run3
    # below the size, a run adds to the log
    MS_MAX=5242880; messages 'log_open install; say run9'
    assert_match "$(cat "$MS_LOG")" run8; assert_match "$(cat "$MS_LOG")" run9
    # a log that can't be written stops nothing
    MS_HOME=$(new_dir); echo > "$MS_HOME/.local"
    messages 'log_open install; run Good true'
    assert_eq "$MS_CODE" 0; assert_line "$MS_OUT" '[*] Good...done.'
}
scenario_output_setup() {
    new_setup_sandbox
    sed -i '2i echo "apt noise"' "$BS_BIN/apt-get"
    run_setup server; assert_eq "$BS_CODE" 0 "$BS_OUT"
    assert_no_match "$BS_OUT" 'apt noise|==>'
    assert_line "$(cat "$BS_HOME/.local/state/nowhere/install.log")" '    apt noise'
    # a second run: one line a step, and nothing else after the summary
    run_setup server; assert_eq "$BS_CODE" 0 "$BS_OUT"
    assert_eq "$(grep -c 'Already latest\.$' <<< "$BS_OUT")" 11 "$BS_OUT"
    assert_empty "$(grep '^\[' <<< "$BS_OUT" | grep -vE 'Already latest|Welcome|Open a new|Log: ')" 'a second run reported something'
}
