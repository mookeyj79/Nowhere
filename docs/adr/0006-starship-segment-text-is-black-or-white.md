# Starship segment text is black or white, picked per segment

Superseded by [ADR 0019](0019-nowhere-does-no-theming.md): the theme script is gone. The default, `fg:black` in `shared/starship.toml`, stays.

Under a theme, the text on each colored Starship segment is pure black or pure white, whichever has the higher WCAG contrast with that segment's fill. This is the one exception to the fallback rule that every color is one of the theme's terminal colors (`theme/fallback/README.md`). Without a theme nothing changes: `shared/starship.toml` still uses `fg:black`, a terminal color name.

The theme's own background as the text (#50) reached 4.5 in 8 of the 11 themes. Catppuccin Latte and Tokyo Night Day have mid-tone fills, so no single text color clears 4.5 on all of them, not even pure black or white, and Nord's red stayed at 3.05. Picking per segment, the lowest segment in every theme is 4.85 (Tokyo Night Day's yellow). A readable prompt is worth one color the theme didn't publish, and black and white are neutral, so they don't change the theme's look the way a hand-picked tone would.

## Considered options

- **The theme's own `bg` or `fg`, per segment.** Keeps the rule, but reaches only about 3 in Latte and Tokyo Night Day, where the background is not far from white and the foreground not far from the fills.
- **One text color for every segment.** What #50 did. It can't reach 4.5 in Latte or Tokyo Night Day with any color.
- **A palette name per segment in `shared/starship.toml`.** Turned down: without a theme there is no palette, and the default colors must stay terminal color names.

## Consequences

- The theme script, both `theme.sh` and `theme.ps1`, rewrites each `fg:black` paired with `bg:<fill>` in its copy of `shared/starship.toml` to `fg:on_<fill>`. The fallback palette defines `on_<fill>` with the `.on` placeholder suffix (`{{c1.on}}`), which gives `#000000` or `#ffffff`.
- A new segment in `shared/starship.toml` gets per-segment text by writing `fg:black` next to its `bg:` in the same style. A new fill color also needs its `on_` line in `theme/fallback/starship.toml`; `tests/starship-contrast.sh` fails if it is missing.
- `tests/starship-contrast.sh` holds every theme to 4.5, with no per-theme floors.
- A machine picks the change up only when `theme <name>` runs again.
