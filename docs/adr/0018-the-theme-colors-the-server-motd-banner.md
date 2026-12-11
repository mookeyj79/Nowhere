# The theme colors the server-motd banner

Superseded by [ADR 0019](0019-nowhere-does-no-theming.md): the theme script is gone.

Extends [ADR 0013](0013-the-theme-script-colors-every-tool-with-colors.md); qualifies [ADR 0001](0001-linux-server-motd-root-owned.md).

server-motd gained a `[colors]` table and a `--colors FILE` option that lays another file's `[colors]` over the config's, key by key (Server-MOTD#53). The banner is one more tool with colors, so the theme script colors it the way ADR 0013 colors the rest: the theme's own `server-motd` port in `shared/themes.json` where it has one (a TOML file with a `[colors]` table), else Nowhere's fallback, `theme/fallback/server-motd.toml`, filled from the terminal colors. Statuses keep their meaning: `ok` is the green slot, `warn` yellow, `crit` and `unavailable` red.

## The theme writes its own file

The script writes `server-motd.toml` into its own theme directory (`~/.config/nowhere/theme/`) and never edits `config.toml`. That file is the owner's, seeded once by bootstrap and often managed by Ansible after that: a theme block in it would fight both, and on Linux it is root's, mode 600, which a user-run script must not write. `--colors` exists so a theme needs no write to the config at all. `theme default` removes the file with the rest of the theme directory, and the banner goes back to whatever `config.toml` says.

The file is written on every role, as every other theme file is, and used only where the MOTD runs. A machine switched to the server role needs no re-theme.

## The hooks pass it only when it exists

- **Windows** (`powershell/core/conf.d/60-motd.ps1`): the profile runs as the logged-in user, so the hook passes that user's `~/.config/nowhere/theme/server-motd.toml` with `--colors` when the file exists.
- **Linux** (`/etc/update-motd.d/50-server-motd`): the hook runs as root at login with a bare environment and no user to ask. Bootstrap writes the bootstrapping user's file path into it, and the hook passes `--colors <path>` only when that file exists. With no file the hook runs server-motd exactly as before.

## Root reads a user's file (against ADR 0001)

ADR 0001 keeps the binary root-owned because root must never run a file a user can rewrite. The Linux hook now has root open a file in a user's home, which that user can rewrite. That is allowed here because root reads it as data, never as code: server-motd parses it as TOML, takes only the `[colors]` table, and accepts only `#rrggbb` values for its nine known keys; anything else is skipped with a warning, and a missing or unparsable file is a warning while the banner still prints. Nothing in the file is executed, sourced, expanded or passed to a shell, and the path itself is fixed in the root-owned hook, not read from the user. The worst a hostile file can do is give the banner odd colors or a warning line.

The user whose path is in the hook is the one who bootstrapped the Server, who already has sudo, so the file gives them nothing they lacked. The rule in ADR 0001 stands for anything root runs.

## The banner follows that user's theme

On Linux every login, whoever it is, sees the bootstrapping user's colors, because the hook has one path. A Server has one admin, so that is the theme that matters; per-user colors would need the hook to work out who is logging in, which update-motd.d does not tell it. On Windows each user sees their own, since the hook runs in their profile.

## Considered options

- **A block in `config.toml`.** Turned down: it is the owner's and Ansible's file, root-owned on Linux, and the script never edits another tool's settings where a file of its own will do (ADR 0005).
- **A copy of the colors in `/etc/server-motd/`, written by the theme script with sudo.** Turned down: the theme script never needs root, and bootstrap and `update` never run it, so a sudo step there would be the only one.
- **No colors on Linux.** Turned down: the issue is that the banner, alone among the tools, ignored the theme.
