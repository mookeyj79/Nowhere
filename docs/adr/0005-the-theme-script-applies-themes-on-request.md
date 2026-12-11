# The theme script applies themes on request

Superseded by [ADR 0019](0019-nowhere-does-no-theming.md): the theme script is gone.

Supersedes [ADR 0002](0002-nowhere-does-not-apply-themes.md).

Nowhere now ships a theme script, `theme/theme.ps1` and `theme/theme.sh`, separate from bootstrap. Bootstrap still gives the default colors (every color one of the terminal's sixteen, by name), and bootstrap, `update` and the Ansible role still never run the script, ask about a theme or take a theme flag. The user runs `theme` for an fzf picker, `theme <name>` to apply a theme, `theme --list`, or `theme default` to go back. It applies a theme only to the tools Nowhere installs: Starship, PSReadLine, the zsh plugins, fzf, bat, eza, less, ripgrep, hexyl and btop, and nvim and nano only with `--editors`. It never touches the terminal, so the script ends with a link to the theme's own terminal port.

ADR 0002 kept Nowhere out of theming so each theme's repo could do it. In practice that left one hand install per tool per theme, and only Inglenook wrote them. One script that knows Nowhere's tools does it once for every theme and can undo it, so it was worth giving up the rule. Support for several themes (Inglenook, Catppuccin, Nord, Tokyo Night) is the point: a script for Inglenook alone would not have earned the change.

## Considered options

- **Ports committed into Nowhere.** Turned down: the repo would carry and refresh other projects' files. Ports are fetched instead, as tarballs pinned by commit SHA and sha256 in `shared/themes.json`, into a temporary directory that is always deleted.
- **Only Nowhere's own templates filled from each palette.** Turned down as the main route because a theme's own port is what its users expect. Templates remain the fallback where a theme has no port for a tool.
- **A tool's bundled copy of a theme** (bat, btop, Starship presets). Never used: what it looks like depends on the installed version, and Starship's presets replace the prompt layout.

## Consequences

- Colors come from the theme's port for a tool, else Nowhere's fallback for that tool, which is written against the sixteen terminal slots plus background and foreground and filled from the theme's published terminal colors. PSReadLine and the zsh plugins always use the fallback, so both shells keep coloring each token kind the same (`tests/syntax-colors.txt`).
- A theme changes Starship's colors only, through a palette added to a copy of `shared/starship.toml`; the prompt keeps its layout.
- An applied theme lives in `~/.config/nowhere/theme/` and the theme file, built in a staging directory and swapped in only when every download verified, so a failed or offline run changes nothing. Switching removes the previous theme's files; `default` removes all of them.
- The script prefers environment variables set from the theme file. It edits another tool's file in only three places, each undone by `default`: the `color_theme` key in `btop.conf` (old value restored), a marked block in `.nanorc`, and its own file in nvim's `plugin/`. The editor opt-in is remembered until `--no-editors` or `default`.
- A theme file the script did not write is never replaced without `--force`, which backs it up first.
- An `update` that bumps a pin changes nothing until the user runs `theme <name>` again.
- On Linux, hexyl and eza move to pinned release binaries, because the apt versions cannot be themed (hexyl 0.8, eza 0.18 on Ubuntu 24.04). fzf stays on apt and is themed through `FZF_DEFAULT_OPTS`.
- `LS_COLORS` and the terminal stay out of scope. (git, gh, Docker, carapace and zsh's completion list were added by [ADR 0013](0013-the-theme-script-colors-every-tool-with-colors.md).)
- Starship always takes the fallback palette, even where a theme has a Starship port: the prompt names the terminal's slots (`blue`, `cyan`), and a port's palette names its own colors, so using it would mean mapping one to the other by hand.
- nano's colors go straight into the marked block in `.nanorc` rather than through an `include`: nano reads interface colors only from a nanorc, and an included file may hold only syntax definitions.
