# Real-machine checklist

The sandboxed suites (`tests/`) prove the files and the shared parity list. They cannot prove a real machine feels right. Run this once per role after bootstrapping, and again after large changes. Tick each box; note failures as issues.

## Every role (do these first)

- [ ] Install with the one-liner (`install.sh` or `install.ps1`, see the README) on one fresh machine per OS; elsewhere, clone the repo and run the role's bootstrap (`bootstrap.ps1` or `bootstrap.sh`, `devbox`, `user` or `server`). It finishes without errors.
- [ ] Run bootstrap a second time. It reports nothing to do and changes nothing.
- [ ] Open a new shell. No errors, no warnings, at most the one "run bootstrap" hint (and none if everything is installed).
- [ ] Prompt is the segmented Starship prompt, with icons rendering (font set in the terminal). Switching the terminal between a dark and a light color scheme recolors the prompt and the command line.
- [ ] `~/.config/nowhere/local.ps1` or `local.zsh` exists, owner-only, and was not overwritten by the second bootstrap.
- [ ] No `~/.config/nowhere/theme.ps1` or `theme.zsh` exists after bootstrap. Writing one that sets a single color (``Set-PSReadLineOption -Colors @{ Comment = "`e[33m" }``, or `ZSH_HIGHLIGHT_STYLES[comment]=fg=yellow`) and opening a new shell changes that color and nothing else; deleting it brings the old color back.
- [ ] `git config core.hooksPath` prints `.githooks`. Staging a fake secret and committing is blocked by gitleaks.
- [ ] Core commands exist: `reload`, `editp`, `aliases`, `update`, `theme`, `goto`, `mkcd`, `gcl`, `workon`, `..` to `.....`. With eza: `ll`, `la`, `lt`. With git: `gst`, `gco`, `glog`.
- [ ] `echo $EDITOR` (`$env:EDITOR`) matches the role: `code --wait` on a DevBox, `nano` on a User machine or a Server.
- [ ] Keybindings: Up/Down search history by prefix, Ctrl+R opens fzf history, Tab shows menu completion, autosuggestions appear in grey.
- [ ] `z <dir>` (zoxide) jumps after visiting a directory twice.
- [ ] `reload` re-sources the profile without errors.
- [ ] `uv --version` works.
- [ ] A local override value takes effect (for example `NowhereEditor='vim'` then `reload`).

## Theme script (every role)

- [ ] `theme` opens the fzf picker with color swatches in the preview; without fzf on PATH, a numbered menu.
- [ ] `theme`, then scroll quickly through the picker and pick `inglenook-night`: it applies (no "missing from their source").
- [ ] `theme catppuccin-mocha` then a new shell: the prompt, command line, `ll`, `bat`, `rg`, `less` (a man page), `hexyl` and `fzf` (Ctrl+T) all take the theme, as do `git diff`, `git log --oneline --decorate`, `gh repo view` (its README), tab completion's descriptions (carapace) and, on a devbox, `docker build` output; the last line of the output links the terminal port. Setting the terminal to the same theme makes the prompt's segments match it.
- [ ] fzf starts with the theme's options on this machine's fzf (Ubuntu 24.04 ships fzf 0.44 from apt, and Catppuccin's `selected-bg` and Tokyo Night's `:regular` may be newer than that: fzf refuses an option it does not know).
- [ ] btop shows the theme. On Windows, btop4win's `btop.conf` and `themes\nowhere.theme` are next to its binary (check where winget put it); `theme default` restores the old `color_theme`.
- [ ] `theme --editors tokyo-night`: nvim opens in Tokyo Night and nano's title and status bars change; `init.lua` and the rest of `.nanorc` are untouched. `theme --no-editors` undoes both.
- [ ] `theme inglenook-night` downloads Inglenook's tarball (large) and applies its ports; `theme nord` applies Nord with the fallback for most tools.
- [ ] Offline (network off), `theme nord` fails with "download failed ... nothing changed", and the shell looks the same after a new shell.
- [ ] `theme default` and a new shell: the default colors are back, and `~/.config/nowhere/theme` and the theme file are gone.

## Windows DevBox

- [ ] PowerShell 7 is the shell; `$PROFILE` stub sets `NOWHERE_ROLE = 'devbox'`.
- [ ] Pinned modules from `powershell/modules.json` are installed (`Get-Module -ListAvailable`).
- [ ] Dev layer: `topl` (with tofu), `kgp`, `dcup` exist only when their tools are installed.
- [ ] `ansible-playbook --version` runs inside the WSL distro named in the override (default `debian`); a Windows path argument is translated.
- [ ] `update` (as administrator) runs Windows Update, winget, Microsoft Store apps, `uv self update` plus pins (uv tools and modules), WSL and disk cleanup and reports each step.
- [ ] After `update -Store`, the Microsoft Store's Library shows no pending updates, including apps winget doesn't list (WhatsApp, To Do, Photos).
- [ ] No MOTD banner is shown.

## Windows User

- [ ] `$PROFILE` stub sets `NOWHERE_ROLE = 'user'`; dev aliases (`topl`, `kgp`, `dcup`) and `ansible-playbook` are absent, even with their tools installed.
- [ ] No dev tools were installed (kubectl, helm, k9s, docker, tofu, sops, age, gh, VS Code) and no `server-motd` (`uv tool list`).
- [ ] `update` (as administrator) runs Windows Update, winget, Microsoft Store apps, `uv self update` plus pins, and disk cleanup, but not WSL; `update -WSL` is opt-in.
- [ ] No MOTD banner is shown.

## Windows Server

- [ ] `$PROFILE` stub sets `NOWHERE_ROLE = 'server'`; dev aliases (`topl`, `kgp`, `dcup`) are absent.
- [ ] On Server 2022 or older: bootstrap warned about winget, listed the tools to install by hand, and still finished uv, `server-motd`, stub and override.
- [ ] `server-motd` is on PATH at the pinned version (`uv tool list`). `%ProgramData%\server-motd\config.toml` exists, owner-only.
- [ ] The MOTD banner prints on login in an interactive session, and not in the output of a non-interactive SSH command (`ssh host Get-Date`).
- [ ] After `theme <name>`, a new login shows the banner in the theme's colors; after `theme default`, in `config.toml`'s colors again.
- [ ] Over SSH (OpenSSH with PowerShell as DefaultShell) the same banner and prompt appear.
- [ ] `update` runs Windows Update, winget (if present) and the pins (server-motd at its pin) only; `update -WSL` and `-DiskCleanup` are opt-in.
- [ ] `server-motd install-profile` was not run, and the profile contains exactly one MOTD hook (no double banner).

## Linux DevBox

- [ ] `~/.zshrc` stub sets `NOWHERE_ROLE=devbox`; `echo $SHELL` is zsh (run `chsh -s $(command -v zsh)` if not).
- [ ] ZSH plugins exist at the pinned SHAs under `~/.local/share/nowhere/plugins` (autosuggestions, substring search, syntax highlighting).
- [ ] Syntax highlighting uses the terminal's colors: commands blue, strings green, comments dim; typing an invalid command turns red.
- [ ] Dev layer aliases (`topl`, `kgp`, `dcup`) exist only with their tools; helm, k9s, tofu, sops, age and age-keygen came from the pinned releases (`~/.local/bin`); kubectl, docker, gh and code came from the vendor repositories (`apt policy kubectl docker-ce-cli gh code` shows pkgs.k8s.io, download.docker.com, cli.github.com and packages.microsoft.com).
- [ ] `bat`/`fd` work even though Debian names them `batcat`/`fdfind`.
- [ ] `update` runs apt, Flatpak and Snap (where installed), brings release binaries and plugins to their pins, runs `uv self update`, then cleans the disk (autoremove, apt cache, unused Flatpak runtimes, disabled snap revisions, uv cache); a failing step does not stop the others.
- [ ] No MOTD banner from Nowhere is shown.

## Linux User

- [ ] `~/.zshrc` stub sets `NOWHERE_ROLE=user`; `echo $SHELL` is zsh; dev aliases are absent.
- [ ] No dev tools were installed (no helm, k9s, tofu, sops or age in `~/.local/bin`) and no `server-motd`, `/etc/update-motd.d/50-server-motd` or `/etc/server-motd`.
- [ ] `update` runs apt, brings release binaries and plugins to their pins, and runs `uv self update`.
- [ ] No MOTD banner from Nowhere is shown.
- [ ] On Linux Mint 22 (Ubuntu 24.04 based): bootstrap devbox and `bash tests/zsh/run.sh` pass, and the docker repository is the ubuntu `noble` one.

## Linux Server

- [ ] `~/.zshrc` stub sets `NOWHERE_ROLE=server`; dev aliases are absent.
- [ ] `server-motd` is installed at the pinned version; `/etc/server-motd/config.toml` exists, mode 600.
- [ ] `/etc/update-motd.d/50-server-motd` exists, root-owned, mode 755, and runs the binary by absolute path. The binary is `/usr/local/bin/server-motd` and is root-owned (not under a user's home); the hook exits silently if it is removed.
- [ ] A fresh SSH login (PAM session) shows the MOTD exactly once. The ZSH profile prints no second banner.
- [ ] Non-interactive SSH commands (`ssh host true`) print nothing extra.
- [ ] After `theme <name>` as the bootstrapping user, a fresh login shows the banner in the theme's colors (statuses still green, yellow, red); after `theme default`, in `config.toml`'s colors again.
- [ ] Debian 13+, Ubuntu 24.04+ or Linux Mint 22+: the apt installs succeeded, and starship, carapace, gitleaks, eza, hexyl and bandwhich are in `~/.local/bin` from the pinned releases (`eza --version` 0.23.5, `hexyl --version` 0.17.0). A new shell prints no "run bootstrap" hint.
- [ ] `update` runs apt, the pins (release binaries, server-motd, plugins) and `uv self update`.

## Tool settings (every role, both shells)

- [ ] `less` on a source file shows syntax colors; on a binary file it shows the file as before. On Windows, check that the Windows `less` runs `LESSOPEN` at all.
- [ ] `man ls` is colored by bat (Linux, with `col` installed).
- [ ] Ctrl+t previews files with bat and Alt+c previews directories with eza, in zsh and in PowerShell (PSFzf); Ctrl+r searches history in both.
- [ ] `git config --get init.defaultBranch` is `main`, and a value you set lower in `~/.gitconfig` wins over Nowhere's.
- [ ] nano opens with line numbers and the scroll bar, and with no "Mistakes in .nanorc" line; with `theme <name> --editors` it also takes the theme's colors.
- [ ] nvim opens with relative numbers; space is the leader key; a yank flashes.
- [ ] Linux: `screen` shows the green status bar; Ctrl+b `|` and Ctrl+b `-` split and open a shell, Ctrl+b `h`/`j`/`k`/`l` move between panes.
- [ ] btop refreshes twice a second.
- [ ] `duf` and `gdu` run (Windows: from winget). Linux: `s-tui` shows CPU clocks and temperatures; `bandwhich` shows traffic per process without sudo (`getcap ~/.local/bin/bandwhich` lists its capabilities, and still does after `update`); `nvtop` is installed only on a machine with an NVIDIA, AMD or Intel GPU.
- [ ] Esc Esc puts `sudo` in front of the line (or the last command); Ctrl+x Ctrl+e opens the line in the editor.
- [ ] `copypath` puts the current directory on the clipboard, locally and over SSH.
- [ ] DevBox and User with a desktop: FiraCode Nerd Font is installed (Windows: Settings > Fonts; Linux: `fc-list | grep FiraCode`), and Windows Terminal, GNOME Terminal or Xfce Terminal and VS Code's editor and terminal use it after a restart (VS Code shows ligatures, such as `=>` drawn as one glyph), with the prompt's icons drawn. A terminal whose font you had set keeps it. Servers get no font.
- [ ] Linux DevBox without a desktop: VS Code is not installed. With one, it is, along with the extensions in `shared/config/vscode-extensions.txt` (WSL on Windows only) and the settings in `shared/config/vscode-settings.json`; renaming an HTML opening tag renames its closing tag.
- [ ] Any role: `dos2unix --version` runs. Any DevBox: `prek --version` shows the prek pin from `tools.json`.
- [ ] Linux DevBox (and the WSL distro of a Windows DevBox): `ansible --version` shows the ansible-core pin from `tools.json`, and `pwsh --version` prints PowerShell 7 (on x64, and arm64 Debian; Ubuntu arm64 has none).

## Cross-role feel check

Open one shell per role side by side and compare: prompt look, `ll` output, `gst`, `goto`, Tab completion behaviour, history search, `update` name, `EDITOR`. Anything that differs without a role reason is a parity bug: add it to `tests/parity.txt` if it is a command or env value.
