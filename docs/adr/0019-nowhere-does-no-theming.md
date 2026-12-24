# Nowhere does no theming

Amended by [ADR 0027](0027-personal-choices-stay-out.md): the cleanup described below is gone, as every machine has run it.

Supersedes [ADR 0005](0005-the-theme-script-applies-themes-on-request.md), [ADR 0006](0006-starship-segment-text-is-black-or-white.md), [ADR 0013](0013-the-theme-script-colors-every-tool-with-colors.md), [ADR 0018](0018-the-theme-colors-the-server-motd-banner.md), and the theme-file part of [ADR 0002](0002-nowhere-does-not-apply-themes.md).

Nowhere uses only the terminal's own sixteen colors, by name: the Starship prompt, PSReadLine and zsh-syntax-highlighting (the same slot for each token in both shells, `tests/syntax-colors.txt`), bat's `ansi` theme and `duf --theme ansi`. It ships no theme script, theme manifest or fallback templates, and the profiles load no theme file. Giving the terminal or a tool a color scheme is left to the user and to each theme project's own install guide.

The owner decided that theme projects and Nowhere are separate projects. A theme project such as Inglenook ports its colors to the tools Nowhere installs, and its users install those ports the way its README says, on any machine, with or without Nowhere. Nowhere carried a second route to the same result: a manifest of other projects' pinned tarballs, a fallback template per tool, a script per shell that edited other tools' files, and the tests for all of it. That was most of the repo's moving parts for something another project already does.

ADR 0002 went further than Nowhere's own colors: it kept an optional theme file that the profile loaded last, so a theme's repo could drop one in. That hook goes too. Nothing outside Nowhere writes one, and a file that silently overrides the profile's settings is one more thing to explain.

## What is removed

- `theme/` (`theme.sh`, `theme.ps1`, `fallback/`), `shared/themes.json`, the `theme` command in both shells (`Set-NowhereTheme` in PowerShell), and the tests that existed only for them: `tests/powershell/Theme.Tests.ps1`, `tests/zsh/scenarios-theme.*`, `tests/fixtures/themes/`, `tests/starship-contrast.sh` and its CI job, and the theme-file rows of `tests/parity.txt` and `tests/scenarios.txt`. The parity list now checks that `theme` is absent in both shells.
- The theme file: the profiles no longer source `~/.config/nowhere/theme.ps1` or `theme.zsh`. One the owner wrote by hand stays where it is, unloaded.
- The `[include]` of `~/.config/nowhere/theme/gitconfig` in `shared/config/gitconfig`.
- `--colors` for server-motd: the Linux `update-motd.d` hook that bootstrap writes and the Windows hook (`60-motd.ps1`) run server-motd with `config.toml` alone. ADR 0001's rule holds again without ADR 0018's exception: root reads no file from a user's home.

ADR 0006's default, `fg:black` on every colored Starship segment, stays as it was; only the theme's per-segment black or white went with the script.

## Cleaning up after the script

The script edited other tools' files, and only `theme default` undid that. A machine where a theme was applied and never taken off would keep a btop theme, a nano block and an nvim plugin that nothing manages any more. So `bootstrap/lib/theme-cleanup.sh` and `ThemeCleanup.ps1` remove what the script wrote, and only that, found by the markers the script used:

- btop: `themes/nowhere.theme`, and in `btop.conf` the line `color_theme = "nowhere"` put back to the line the script recorded in `theme/state` (removed, if there was none). A `color_theme` the owner has changed since is left alone.
- carapace: `styles.json`, when `theme/state` says the script created it.
- k9s: `skins/nowhere.yaml`, when its first line is `# nowhere-theme: <name>`.
- nvim: `plugin/nowhere-theme.lua`, when it holds `-- nowhere-theme:`.
- nano: the `# >>> nowhere theme >>>` block in `~/.nanorc`.
- `~/.config/nowhere/theme/`, and `theme.zsh` or `theme.ps1` when its first line is `# nowhere-theme: <name>`.

Paths are the ones the script used on each OS (btop4win's folder next to its binary, `%APPDATA%\carapace`, `%LOCALAPPDATA%\nvim` and `k9s` on Windows). Each removal prints one line; a machine with nothing left prints nothing, so a re-run is silent.

It runs from bootstrap (before the tool settings) and from `update` (after the pins, in the Tools step on Windows). `update` takes part because it is already how a machine that is never re-bootstrapped picks up the clone's state: it runs the same pins module as bootstrap (ADR 0015). That matters most on a Linux Server: its old `update-motd.d` hook, written by an earlier bootstrap, still passes `--colors` when `theme/server-motd.toml` exists, and removing that file is what turns the banner back to `config.toml`'s colors without a re-bootstrap. This is not an update module (ADR 0016): modules are the machine's own tools, and Nowhere ships none. Nor does it install anything, so ADR 0004's rule that bootstrap alone installs the manifests is untouched.

## Consequences

- Bootstrap, `update` and the Ansible role still offer no theme flag, prompt or picker, as before.
- eza and hexyl stay on pinned release binaries on Linux. ADR 0005 moved them there so they could be themed; they stay because the apt versions lag far behind, and moving them back would be a change of its own.
- The cleanup can be deleted once no machine has the old files; until then it costs a few file checks per run.
