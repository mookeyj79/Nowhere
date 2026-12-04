# uv provides the default Python

Every role gets Python from uv, at the minor version pinned as `python` in `shared/tools.json` (3.14). Bootstrap runs `uv python install <minor> --default`, which links `python`, `python3` and `python<minor>` into `~/.local/bin` (`python.exe` on Windows). Nothing is installed when `python3` there already reports that minor version. `update` (and `Update-System` on Windows) runs `uv python upgrade` after `uv self update`, to move to the newest patch.

`--default` is still a uv preview feature. Bootstrap opts into it by name (`--preview-features python-install-default`), so uv doesn't print a warning on every run. If uv changes the flag, the pin step fails loudly.

On Linux, `~/.local/bin` comes before `/usr/bin` on the user's PATH, so `python3` in a shell is uv's 3.14. The distro's own Python stays in place. System scripts call it by absolute path (`/usr/bin/python3`), and apt is unaffected.
