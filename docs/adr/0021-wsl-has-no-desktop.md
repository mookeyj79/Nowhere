# WSL has no desktop, and the desktop choice can stick

A Linux machine gets the `"gui"` tools (VS Code) and the Nerd Font only when it has a desktop. The check was a graphical session (`DISPLAY` or `WAYLAND_DISPLAY`) or systemd booting to `graphical.target`, and `NOWHERE_GUI=1` or `0` decided instead. It was written twice, in `plan.sh` and `font.sh`.

That check got WSL wrong. WSLg sets `DISPLAY` and `WAYLAND_DISPLAY` in every WSL session on Windows 11, and a distro running systemd may boot to `graphical.target`. So a WSL DevBox got VS Code's apt package and the font, though its desktop is the Windows host's: VS Code runs there and reaches the distro through Remote - WSL, and the terminal's font is set in Windows Terminal.

## The check

One function, `nowhere_has_desktop` in `bootstrap/lib/desktop.sh`, answers for both the plan and the font, so they cannot disagree:

1. `NOWHERE_GUI=1` or `0` decides.
2. In WSL (`WSL_DISTRO_NAME` or `WSL_INTEROP` set, as WSL does in every session) there is no desktop.
3. Otherwise a graphical session or `graphical.target` is a desktop.

WSL is found by its variables, not by `/proc`, so the tests can fake it and the suite still runs inside WSL. `NOWHERE_GUI=1` still installs VS Code in WSL for anyone who wants a Linux build there.

## Making the choice stick

`update` builds the plan afresh each run, so an override given once to bootstrap was lost: a machine that boots to `graphical.target` but should stay headless, such as a small board with a desktop image that is too slow to use, had VS Code planned again on the next `update`. `NOWHERE_GUI` may now be exported in the local override (`local.zsh`). `update` runs from the shell, which has already sourced it, so it plans with the same answer, as it already does with `NOWHERE_ROLE` from the stub. Bootstrap's first run on a new machine still takes it on the command line.

A board on a minimal or server image boots to `multi-user.target` and needs neither: it has no desktop by the check itself.

## Terminal programs

A terminal (TUI) program needs no desktop, so it is not marked `"gui"`: it goes in the core or dev layer like any other tool and runs on every machine with that layer. Only programs that need a display are gated, and there is no "only without a desktop" flag.
