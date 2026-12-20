# `update` upgrades winget packages in both scopes

ADR 0017 made bootstrap install machine-wide so the elevated `update` could upgrade its tools. That never covered the rest of a machine's winget packages: apps installed by hand get winget's default scope, often per-user, and so do the tools bootstrap falls back to installing for the current user. An elevated winget skips those, installs a second copy, or meets an installer that refuses to run as administrator (`0x8A150056`). When elevation goes through a separate admin account, as on a family computer, the elevated session doesn't see the signed-in user's per-user apps at all.

So the Winget step runs two passes, from the one elevated `update`:

1. **Machine pass**, elevated, as before: `winget upgrade --scope machine`, package by package.
2. **User pass**, unelevated, as the user signed in to the desktop of the session `update` runs in (the owner of that session's `explorer.exe`): the pins, then `winget upgrade --scope user`, package by package. Their own pins, because winget keeps the pin list per user.

An elevated process can't drop its own rights, so the user pass runs as a one-off scheduled task with an interactive, limited-rights principal for that user. It starts at once in their logon session, needs no password and shows no second UAC prompt. The pass and its log live in a folder under `%ProgramData%\Nowhere` that the user may write to; `update` prints the log as it grows, in the machine pass's `[*] App` / `[!] Error` format, then deletes the task and the folder. Either pass failing fails the step.

With no one signed in to the session's desktop (an SSH session, a server nobody is logged on to) the user pass is skipped with a note, not failed.

Bootstrap still installs machine-wide (ADR 0017): it is no longer needed for `update` to reach a tool, but a machine-wide tool works for every account on the machine.

## Considered options

- **Make `update` unelevated and elevate only the steps that need it**, with `Start-Process -Verb RunAs` or Windows 11's `sudo`. The elevated half would run in a second window, or need `sudo`'s inline mode, which servers and older Windows builds lack.
- **`runas /trustlevel:0x20000`** to drop rights. It doesn't reliably give a limited token on Windows 11, and it runs as the elevated account, not the signed-in user.
- **Reinstall per-user apps machine-wide.** Some packages have no machine installer, and every app installed by hand afterwards would bring the problem back.
