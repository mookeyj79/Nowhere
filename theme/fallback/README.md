# Fallback templates

Nowhere's own colors for a tool, used when a theme has no port for it (and always for
Starship, PSReadLine, the zsh plugins and zsh's completion list). Every color is a placeholder for one of the
theme's terminal colors, never a hex value of its own, except Starship's segment text
(`.on` below, ADR 0006):

- `{{bg}}`, `{{fg}}`: the terminal background and foreground
- `{{c0}}` to `{{c15}}`: the sixteen slots, black, red, green, yellow, blue, magenta,
  cyan, white, then the bright ones

A suffix picks the form: none or `.hex` gives `#rrggbb`, `.rgb` gives `r,g,b`,
`.sgr` gives `r;g;b` (for `38;2;...` escapes) and `.nano` gives nano's `#rgb`.
`.on` gives text for that color as a fill: `#000000` or `#ffffff`, whichever has the
higher WCAG contrast with it.
`\e` in an `.env` or `.txt` value is the escape character.

`psreadline.txt` and `zsh-highlight.txt` color each token kind with the slot named in
`tests/syntax-colors.txt`, so both shells still match under a theme.

`server-motd.toml` is the `[colors]` table the login banner's hooks pass with `--colors`.
Its statuses keep their meaning, and its other parts follow the other fallbacks: lines
in bright black (btop's dividers, k9s's borders), labels in blue and values in the
foreground (k9s's keys and values), titles in the foreground.

| Key | Slot |
| --- | --- |
| `border` | bright black (`c8`) |
| `title`, `heading` | foreground |
| `label` | blue (`c4`) |
| `info` | foreground |
| `ok` | green (`c2`) |
| `warn` | yellow (`c3`) |
| `crit`, `unavailable` | red (`c1`) |
