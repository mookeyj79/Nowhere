#!/usr/bin/env bash
# ask.sh: yes-or-no questions (sourced, never run). Asked on the terminal, not
# stdin, which is the script itself in the one-line install.

has_terminal() { { : < /dev/tty; } 2> /dev/null; }

# confirm <question>: true for a yes. Anything else is a no, and so is no terminal.
confirm() {
    local reply=""
    has_terminal || return 1
    printf '%s [y/N] ' "$1" > /dev/tty
    read -r reply < /dev/tty || true
    case "$reply" in [Yy]*) return 0 ;; *) return 1 ;; esac
}
