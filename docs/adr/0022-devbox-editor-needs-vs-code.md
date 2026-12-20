# A DevBox's editor is VS Code only when VS Code is there

The dev layer set `EDITOR` and `VISUAL` to `code --wait` on every DevBox. Since ADR 0021 a Linux DevBox without a desktop gets no VS Code, so on a headless board `git commit` and every other program that opens `$EDITOR` failed.

The dev layer now sets `code --wait` only when `code` is on PATH, in both shells, and otherwise leaves the core default, `nano`, as on a User machine or a Server (ADR 0003). The local override's `NowhereEditor` still wins over both.

In WSL, `code` is the Windows host's VS Code, reached through WSL's interop and opening the file through Remote - WSL, so a WSL DevBox keeps `code --wait`. A Windows DevBox always has VS Code from winget.

The check is a tool check at shell startup, like the dev aliases, so a DevBox that later gains or loses VS Code follows in its next shell.
