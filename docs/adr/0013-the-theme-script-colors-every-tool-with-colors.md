# The theme script colors every tool that has colors

Superseded by [ADR 0019](0019-nowhere-does-no-theming.md): the theme script is gone.

Extends [ADR 0005](0005-the-theme-script-applies-themes-on-request.md).

ADR 0005 limited the theme script to the shell, the prompt and the tools around them, and left git, gh and `LS_COLORS` out. A themed shell then printed git's diffs, gh's Markdown and Docker's build steps in the terminal's own colors, which only match when the terminal is set to the same theme. The script now colors every tool Nowhere installs that has colors to set, the same way as the rest: the theme's own port where it has one (Inglenook has all four), else Nowhere's fallback filled from the theme's terminal colors.

| Tool | How the theme reaches it |
| --- | --- |
| git | `theme/gitconfig` ([color] sections), read through an `[include]` at the end of `shared/config/gitconfig`. git skips an include whose file is missing, and the owner's own `[color]` settings further down `~/.gitconfig` still win. |
| gh | `GLAMOUR_STYLE`, a Markdown style for gh's pager |
| Docker | `BUILDKIT_COLORS`, the colors of `docker build`'s progress output |
| carapace | its `styles.json` (`~/.config/carapace` on Linux, `%APPDATA%\carapace` on Windows), written only while carapace has none of its own; `default` removes the one it wrote |
| k9s | `skins/nowhere.yaml` in k9s's config directory (`K9S_CONFIG_DIR`, else `$XDG_CONFIG_HOME/k9s`, else `~/.config/k9s` on Linux and `%LOCALAPPDATA%\k9s` on Windows), picked by `K9S_SKIN`; `default` removes it |
| zsh's completion list | `zstyle ':completion:*' list-colors`, always the fallback, colored by file kind as eza colors them |

carapace has no variable for its styles file, so it becomes the fourth file outside `~/.config/nowhere` the script writes, after `btop.conf`, `.nanorc` and nvim's plugin file. Unlike those three, a `styles.json` the owner wrote is never touched: the script says so and leaves carapace on it.

## k9s

k9s (a DevBox tool) reads a skin only from its own skins directory, by name, chosen by `k9s.ui.skin` in `config.yaml`, by a context's own config, or by the `K9S_SKIN` variable, which wins over both (k9s 0.50.8 and later). The script takes the variable route, as carapace's precedent asks: it writes its skin as `nowhere.yaml` beside the owner's skins and sets `K9S_SKIN=nowhere` in the theme file, so `config.yaml` and the context configs are never touched. Like `BAT_THEME` over bat's config, the theme wins over the owner's skin while it is applied; `default` gives it back. The skin's first line is the theme file's marker, so a `nowhere.yaml` the owner wrote is left alone by apply and by `default`. The theme's own k9s port is used where it has one (Inglenook, Catppuccin); the rest get Nowhere's fallback skin, filled from the terminal colors.

## Still out

- **`LS_COLORS`.** eza lays `LS_COLORS` over its own theme file, so setting it would override the eza colors of every theme that has an eza port. fd, the one other tool that reads it, keeps its built-in colors.
- **screen.** screen 4.9, the version Debian and Ubuntu ship, takes only the terminal's color names, which already follow the terminal (ADR 0012).
- **VS Code.** Its themes are extensions with a picker of their own, not a settings file.
- The terminal, as before.

## The picker

The picker's previews share one download directory, and fzf kills a preview as the selection moves. A source killed mid-unpack used to stay behind, half-written, and the next theme from the same source failed with "terminal colors ... are missing from their source". A source is now unpacked beside its final place and renamed in only when it is whole.
