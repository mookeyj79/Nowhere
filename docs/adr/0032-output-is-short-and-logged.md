# Output is short, and the rest goes to a log

Setup and `update-system` let apt, winget, git and uv print straight to the terminal. What Nowhere itself had to say was lost in it, in four different styles, mixed with instructions you couldn't act on yet.

Now every line starts with a marker, and there is one line for each thing that changes:

| Marker | Color | Meaning |
| --- | --- | --- |
| `[*]` | Green | Progress and results |
| `[!]` | Yellow | Worth knowing; nothing you asked for failed |
| `[X]` | Red | Something failed, even when the run carries on. The exit status is then not 0 |
| `[?]` | Magenta | Waiting for you |
| `[D]` | Cyan | Detail: always in the log, on screen only with `--debug` |

- **Only the marker is colored,** in one of the terminal's own sixteen colors, by name, so your color scheme applies. The text keeps the terminal's default color. Without a terminal, or with `NO_COLOR`, the markers stay and the color goes.
- **What a command prints goes to a log.** When it fails, the last 10 lines are shown too, with the log's path. This replaces the rule in [ADR 0016](0016-update-runs-update-modules.md) that a failed update module's whole output is shown.
- **The last line of a run is `[*] Log: <path>`,** whether it worked or not. A step can succeed and still leave something wrong, and the path used to be shown only after a failure.
- **Logs are outside the clone,** in `~/.local/state/nowhere` or `%LOCALAPPDATA%\nowhere`. A file in the clone could look like a change of yours and stop the self-update. `install.log` and `update.log` are apart, so routine updates don't bury a failed install. At 5 MB a log becomes `.1`, and five are kept. Only you can read them, and answers and passwords are never in them.
- **Instructions are in `docs/`.** A failure may name one short fix, and what is left for you to do comes at the end.
- **`sudo` asks once, at the start,** since a password prompt from a hidden command would land in the middle of a line. `sudo` then stays active until the script ends.
- **The summary before "Go ahead?" stays on screen** ([ADR 0030](0030-setup-shows-and-asks-first.md)): it's what you agree to.

`install.sh` and `install.ps1` hold a short copy of the helpers, because they run before Nowhere is downloaded.
