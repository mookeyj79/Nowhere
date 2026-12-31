# Settings

What Nowhere sets, where, and how to change it.

## Your own settings

- **Startup file**: a few lines at `$PROFILE` (PowerShell) or `~/.zshrc` (ZSH) that set `NOWHERE_ROLE` (`devbox`, `user` or `server`), on a DevBox `NOWHERE_INFRASTRUCTURE` (`1` or `0`), and source the profile from the clone. Setup writes it and backs up a different existing one.
- **Local override**: `~/.config/nowhere/local.ps1` or `local.zsh`, outside the repo and never committed, sourced before any conf.d file. It holds machine-specific values: `NOWHERE_HOME`, the editor, `goto` bookmarks, the WSL distro, tokens. Every key is optional and read with a default. Setup seeds it from `local.ps1.example` / `local.zsh.example` with owner-only permissions and never overwrites it.

### Goto bookmarks

`goto` starts with a few bookmarks; type it alone to see them. To add your own, open your local override and add a line per folder. A bookmark with the same name as one of Nowhere's replaces it.

ZSH, in `~/.config/nowhere/local.zsh`:

```zsh
typeset -A NowhereGotoBookmarks=(
    src   "$HOME/src"
    notes "$HOME/Documents/Notes"
)
```

PowerShell, in `~/.config/nowhere/local.ps1`:

```powershell
$NowhereGotoBookmarks = @{
    src   = "$HOME\src"
    notes = "$HOME\Documents\Notes"
}
```

Run `reload`, then `goto notes`. Use `$HOME`, not `~`: inside quotes, `~` isn't expanded.

## Roles

Six roles: DevBox, User and Server, each on Windows or Linux. A **core** layer is shared by all six; the **dev layer** is added only on a DevBox. Servers also get the `server-motd` login banner. A User machine is an everyday desktop or laptop that is not a DevBox: core only, no MOTD.

| Role | Shell | Layers | Setup | `EDITOR` | Notes |
| --- | --- | --- | --- | --- | --- |
| Windows DevBox | PowerShell 7 | core + dev | `setup/windows/setup.ps1 devbox` | `code --wait` | kubectl/helm/docker/tofu aliases, Ansible via WSL |
| Windows User | PowerShell 7 | core | `setup/windows/setup.ps1 user` | `nano` | `update-system` = every step but WSL |
| Windows Server | PowerShell 7 | core | `setup/windows/setup.ps1 server` | `nano` | `server-motd` at login, `update-system` = Windows Update, winget, the pinned tools and your update modules |
| Linux DevBox | ZSH | core + dev | `setup/linux/setup.sh devbox` | `code --wait`, or `nano` without VS Code | dev aliases, tools guarded by presence |
| Linux User | ZSH | core | `setup/linux/setup.sh user` | `nano` | the same `update-system` as every Linux role |
| Linux Server | ZSH | core | `setup/linux/setup.sh server` | `nano` | `server-motd` via the root `update-motd.d` hook |

The role is set by the startup file (above). A missing or unknown role behaves as `server`. Linux support: Debian 13+, Ubuntu 24.04+ and Linux Mint 22+ (LMDE too).

## The tools

Nowhere's settings for the tools it installs live in `config/`. Each tool reads them from the clone, so a pull changes them; your own settings in the tool's usual file still come after Nowhere's and win.

| Tool | Settings | How the tool finds them |
| --- | --- | --- |
| bat | `ansi` theme (the terminal's colors), line numbers, git changes, `.tofu` as Terraform | `BAT_CONFIG_PATH` |
| ripgrep | smart case, hidden files, never `.git/` | `RIPGREP_CONFIG_PATH` |
| less | smart-case search (`-i`); every file goes through bat for syntax colors | `LESS`, `LESSOPEN` |
| man | colored by bat (when `col` is installed) | `MANPAGER` |
| fzf | file and directory lists from fd (hidden files, no `.git`); a bat preview on Ctrl+t, an eza tree on Alt+c; the list reads top-down | `FZF_*` variables; PSFzf on PowerShell |
| nano | line numbers, 4-space soft tabs, soft wrap, scroll bar, history and positions kept, the distro's syntax files; the mouse is left to the terminal, so selecting and right-click work as usual | a `# >>> nowhere config >>>` block at the top of `~/.nanorc` |
| nvim | relative numbers, space leader, system clipboard, smart-case search, persistent undo, 4-space indents | `init.lua` (`%LOCALAPPDATA%\nvim` on Windows) runs `config/nvim.lua` |
| screen (Linux) | like tmux: Ctrl+b prefix, a status bar, `\|`/`%` and `-`/`"` split and open a shell, `hjkl` and `o` move between panes, `x` closes one, `z` keeps only this one, `,` renames, `&` kills, `r` reloads | `~/.screenrc` sources `config/screenrc` |
| tmux (Linux) | the same keys as screen: `\|`/`%` and `-`/`"` split and open a shell in the same folder, `hjkl` move between panes, `r` reloads; mouse on, 10,000 lines of scrollback, host and time in the status bar | `~/.tmux.conf` loads `config/tmux.conf` |
| btop | updates every 500 ms | `update_ms` in `btop.conf` |
| tofu (DevBox) | one shared provider cache | `TF_PLUGIN_CACHE_DIR` |
| VS Code (DevBox) | the extensions in `vscode-extensions.txt` (a second word limits one to `windows`, `linux` or a DevBox with the `infrastructure` tools) and the settings in `vscode-settings.json`: FiraCode Nerd Font with ligatures in the editor and terminal | extensions installed when missing; each setting added only while `settings.json` lacks it, so a value you set stays |
| The terminal (DevBox and User, with a desktop) | FiraCode Nerd Font, installed for your user (pinned in `tools.json`) | set by setup in Windows Terminal, GNOME Terminal, Ptyxis, Velocitty and Xfce Terminal while they are on their default font (VS Code's come with its settings); a font you chose stays |

Setup writes the nano block, the nvim, screen and tmux files and btop's interval, and never replaces a file it did not write: if you already have an `init.lua`, `init.vim`, `.screenrc` or `tmux.conf`, it says so and leaves it ([the line to add](#a-file-of-your-own)). Re-run setup after a change to `config/nanorc`. Everything else is read live. VS Code, GParted and VeraCrypt are installed on a Linux DevBox only when the machine has a desktop. WSL counts as having none, as its desktop is the Windows host's; set `export NOWHERE_GUI=0` (or `1`) in `local.zsh` to decide for a machine, so `update-system` agrees with setup.

### A file of your own

Setup never changes these when they are yours. To use Nowhere's settings too, add the line, with the folder Nowhere is in:

| File | Line |
| --- | --- |
| `init.lua` | `dofile('/home/you/.nowhere/config/nvim.lua')` |
| `init.vim` | `lua dofile('/home/you/.nowhere/config/nvim.lua')` |
| `~/.screenrc` | `source "/home/you/.nowhere/config/screenrc"` |
| `~/.tmux.conf` or `~/.config/tmux/tmux.conf` | `source-file "/home/you/.nowhere/config/tmux.conf"` |
| VS Code's `settings.json`, when it has comments | the settings setup named, from `config/vscode-settings.json` |
| Windows Terminal's `settings.json`, when `profiles` is a list | none: pick FiraCode Nerd Font under Settings > Defaults > Appearance |

### In the shell

Both shells also get: `#` comments at the prompt, Home/End/Delete and Ctrl+arrow keys, Ctrl+x Ctrl+e to edit the line in `$EDITOR`, Esc Esc to put `sudo` in front of the line (or the last command), `extract <archive>`, `copypath [path]` and `copyfile <file>` (the clipboard, or OSC 52 over SSH), and the git aliases `gsw`, `gswc`, `grs`, `grst`, `gcp`, `grv`, `grbc`, `grba` and `glo`. zsh adds history with timestamps, case-insensitive grouped completion, `AUTO_CD`, `cd -<Tab>` for recent directories, and the distro's command-not-found hook when it is installed.

## Colors

Every color Nowhere sets, in the Starship prompt, PSReadLine and zsh-syntax-highlighting, is one of the terminal's sixteen, by name, so the shell takes on whatever scheme the terminal has. Switch the terminal between a dark and a light scheme and the prompt and command line follow. Where both shells color the same kind of token they use the same color. (zsh-syntax-highlighting colors a variable only inside double quotes; PSReadLine colors every `$var`.) bat uses its `ansi` theme and duf runs as `duf --theme ansi` in both shells, so they draw in the terminal's colors too, as s-tui, bandwhich and nvtop always do; gdu keeps its own colors, set only in your own `~/.gdu.yaml`.

Nowhere does no theming. To give the terminal or a tool a color scheme, follow that theme's own install guide.

## conf.d

conf.d numbering (same on both shells): `00` environment, `05` tool settings, `10` line editor, `20` completions, `30` aliases (one-liners only), `35` helpers (logic), `40` profile commands (`reload`, `editp`, `update-system`, `aliases`), `41` goto, `42` venv helpers, `50` init (zoxide, Starship), `60` MOTD (PowerShell server only), `90` syntax highlighting (ZSH). Dev layer files use the `01`, `31` and `36` slots, plus `43` (Ansible via WSL) on PowerShell.
