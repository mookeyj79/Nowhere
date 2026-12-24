#!/usr/bin/env bash
# =============================================================================
#  desktop.sh: does this Linux machine have a desktop? (sourced, never run)
#
#  nowhere_has_desktop
#    Returns 0 when the machine has a desktop, 1 when it has none. The
#    install plan (plan.sh: "gui" tools such as VS Code) and the font
#    (font.sh) both ask it, so they always agree. Windows always has a
#    desktop and has no twin of this file.
#
#    NOWHERE_GUI=1 or 0   decides, before anything is detected. Export it in
#                         the local override (local.zsh) to make the choice
#                         stick: update-system runs from the shell, so it inherits it.
#    WSL                  no desktop. WSLg sets DISPLAY and WAYLAND_DISPLAY
#                         and systemd may boot to graphical.target, but the
#                         desktop is the Windows host's: VS Code and the font
#                         belong there. WSL sets WSL_DISTRO_NAME (and on WSL 2
#                         WSL_INTEROP) in every session.
#    otherwise            a desktop when a graphical session is running now
#                         (DISPLAY or WAYLAND_DISPLAY) or systemd boots to
#                         graphical.target. A board on a minimal or server
#                         image boots to multi-user.target: no desktop.
# =============================================================================

nowhere_has_desktop() {
    case "${NOWHERE_GUI:-}" in
        1) return 0 ;;
        0) return 1 ;;
    esac
    [ -z "${WSL_DISTRO_NAME:-}${WSL_INTEROP:-}" ] || return 1
    [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] && return 0
    [ "$(systemctl get-default 2> /dev/null || true)" = graphical.target ]
}
