# Nowhere configures the tools it installs

Amended by [ADR 0027](0027-personal-choices-stay-out.md): Nowhere no longer sets git's settings, and VS Code gets only the font and the extensions for Nowhere's own tools.

Amended by [ADR 0019](0019-nowhere-does-no-theming.md): there is no theme script or theme any more, so the lines below about a theme winning over these settings no longer apply. The rest stands.

Amended: tmux is no longer turned down. It is installed beside screen on every Linux machine, and `config/tmux.conf` gives it the same keys, because the owner uses both. `~/.tmux.conf` is a stub like `~/.screenrc`.

Until now Nowhere installed its tools and set up only the shell, the prompt and their environment. Every tool ran on its upstream defaults unless its owner configured it by hand on each machine. Nowhere now ships settings for the tools it installs, in `shared/config/`, and points each tool at them in the least intrusive way that tool allows:

1. **A variable the profile sets** (`conf.d/05-tools`), naming a file in the clone: `BAT_CONFIG_PATH`, `RIPGREP_CONFIG_PATH`, the fzf variables, `LESS`, `LESSOPEN` and `MANPAGER`. A pull changes these at the next shell, and nothing outside the clone is written.
2. **A line in the tool's own file that reads the clone**, written once by bootstrap: an `[include]` at the top of `~/.gitconfig`, and stubs for nvim (`init.lua`) and screen (`~/.screenrc`). Anything below that line is the owner's and wins.
3. **A marked block in the tool's own file**, rewritten by bootstrap, only where the tool can read its settings from nowhere else: nano reads options only from the nanorc itself, never from an included file. The block is separate from the theme script's.
4. **One key**: btop's `update_ms`, set to 500 only when `btop.conf` is missing or still has btop's default.

Bootstrap never replaces a file it did not write. Unlike the `.zshrc` stub, which the profile cannot work without, an existing `init.lua`, `init.vim` or `.screenrc` is left alone, and bootstrap prints the one line to add to it. A re-run that has nothing to change prints nothing.

Default colors still come from the terminal's sixteen: bat's config picks its `ansi` theme, and the screen status bar uses the terminal's color names. A theme still wins: `BAT_THEME` overrides the config file, and the theme's `ripgreprc` repeats `shared/config/ripgreprc` before its colors, since ripgrep reads only one config file.

## The font and the terminal

The prompt, eza and the theme picker draw Nerd Font glyphs, so bootstrap installs FiraCode Nerd Font, pinned by release and sha256 in `tools.json`, for the current user on a DevBox or User machine with a desktop. A server gets none: the font that counts is the one on the machine you connect from. Bootstrap then sets it as the font of the terminals it can change, while they are still on their default font: Windows Terminal (`profiles.defaults.font.face`), GNOME Terminal (the default profile, while it uses the system font), Ptyxis and Velocitty (while they use the system font), Xfce Terminal (while no font is set), and VS Code's editor and integrated terminal through its settings (below). A font chosen by hand stays. Windows Terminal's settings are backed up before the rewrite, which drops their comments.

This reaches into the terminal, which ADR 0005 keeps the theme script out of. That rule is about colors and still holds: bootstrap sets only the font, never a color scheme.

## Considered options

- **Oh My Zsh.** Turned down again, as in the ZSH architecture decision (issue #8): its aliases' flags differ from the PowerShell set, and it brings a framework where Nowhere pins three plugins. The parts worth having are built in, on both shells where the shell allows: history timestamps, comments at the prompt, `AUTO_CD` and the directory stack, case-insensitive completion with groups, Home/End/Delete and Ctrl+arrow keys, Ctrl+x Ctrl+e to edit the line, Esc Esc for sudo, `extract`, `copypath`, `copyfile`, colored man pages through bat, the command-not-found hook where the distro ships it, and more git aliases (`gsw`, `gswc`, `grs`, `grst`, `gcp`, `grv`, `grbc`, `grba`, `glo`). `gm` is left out: in PowerShell it is `Get-Member`.
- **Copying config files into place** (`~/.config/bat/config` and the rest). Turned down: a copy drifts from the clone, and overwriting it would take the owner's edits with it.
- **Helix.** Not installed: nvim is already installed and themed, and one modal editor is enough.
- **tmux** (since added, see the top). screen was asked for, made to feel like tmux: Ctrl+b prefix, a status bar, `|` and `-` splits that open a shell, `hjkl` between panes. Debian and Ubuntu ship screen 4.9, so there is no truecolor.

## Consequences

- PowerShell gains PSFzf (pinned in `modules.json`) so Ctrl+r, Ctrl+t and Alt+c work as zsh's fzf bindings do.
- VS Code is planned on Linux only when the machine has a desktop (`"gui": true` in `tools.json`, checked through a graphical session or `graphical.target`). A DevBox installs the extensions in `shared/config/vscode-extensions.txt` that are missing and never removes one; a second word on a line (`windows`, `linux`) limits it to one platform, as for the WSL extension. It also adds each setting in `shared/config/vscode-settings.json` that `settings.json` does not have (the font with ligatures, linked tag editing, bracket-pair guides), never changing a value already there; a settings file with comments is left alone, with the keys to add. The list leaves out extensions VS Code now covers itself (tag closing and renaming, case changes, color swatches, relative paths), ones another extension already covers (Flake8 by Ruff; Pylance, the debugger and environments by Python; Vault by Ansible; Remote Explorer by Remote - SSH), and any AI agent: the owner picks their own.
- The Starship prompt shows segments only for tools Nowhere installs (Python and uv, kubectl, helm, docker, OpenTofu), plus git state, container, jobs and the last exit code. OpenTofu uses Starship's `terraform` module without `$version`, which would run a `terraform` binary that isn't there.
- `shared/config/` is the one place to change a tool's defaults. A change there needs a bootstrap re-run only for nano and btop; every other tool picks it up from the clone.
