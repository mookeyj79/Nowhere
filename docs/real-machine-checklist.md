# Real-machine checklist

The sandboxed suites (`tests/`) prove the files and the shared parity list. They cannot prove a real machine feels right. Run this once per role after setup, and again after large changes. Tick each box; note failures as issues.

## Every role (do these first)

- [ ] Install with the one-liner (`install.sh` or `install.ps1`, see the README) on one fresh machine per OS; elsewhere, clone the repo and run the role's setup (`setup.ps1` or `setup.sh`, `devbox`, `user` or `server`). It finishes without errors.
- [ ] Before that, `--preview` (`-Preview`) names the tools and files and changes nothing. Setup shows the same and asks; a no changes nothing.
- [ ] The markers are in the terminal's own colors, the password is asked once, and `install.log` has what apt or winget printed.
- [ ] Run setup a second time. Every step says `Already latest.` and nothing changes.
- [ ] Open a new shell. No errors, no warnings, at most the one "run setup" hint (and none if everything is installed).
- [ ] Prompt is the segmented Starship prompt, with icons rendering (font set in the terminal). Switching the terminal between a dark and a light color scheme recolors the prompt and the command line.
- [ ] `~/.config/nowhere/local.ps1` or `local.zsh` exists, owner-only, and was not overwritten by the second setup.
- [ ] Core commands exist: `reload`, `editp`, `aliases`, `update-system`, `goto`, `mkcd`, `gcl`, `workon`, `..` to `.....`. With eza: `ll`, `la`, `lt`. With git: `gst`, `gco`, `glog`.
- [ ] `echo $EDITOR` (`$env:EDITOR`) matches the role: `code --wait` on a DevBox (`nano` on a Linux DevBox without VS Code), `nano` on a User machine or a Server.
- [ ] Keybindings: Up/Down search history by prefix, Ctrl+R opens fzf history, Tab shows menu completion, autosuggestions appear in grey.
- [ ] `z <dir>` (zoxide) jumps after visiting a directory twice.
- [ ] `reload` re-sources the profile without errors.
- [ ] `uv --version` works.
- [ ] On Linux, setup left the timezone alone, and in a new login `locale` shows a UTF-8 `LANG` (the one from before, if it was).
- [ ] On a machine you can spare, `uninstall.sh` or `uninstall.ps1` puts the old startup file, settings and login shell back, and names what stays.
- [ ] A local override value takes effect (for example `NowhereEditor='vim'` then `reload`).

## Windows DevBox

- [ ] PowerShell 7 is the shell; `$PROFILE` sets `NOWHERE_ROLE = 'devbox'`.
- [ ] Pinned modules from `powershell/modules.json` are installed (`Get-Module -ListAvailable`).
- [ ] The one-line install asks about the infrastructure tools. A yes installs them; a no leaves them and `ansible-playbook` out, and `update-system` doesn't bring them back.
- [ ] DiskGenius, WizTree, HxD and VeraCrypt are installed.
- [ ] Dev layer: `topl` (with tofu), `kgp`, `dcup` exist only when their tools are installed.
- [ ] `ansible-playbook --version` runs inside the WSL distro named in the override (default `debian`); a Windows path argument is translated.
- [ ] `update-system` (as administrator) runs Windows Update, winget, Microsoft Store apps, `uv self update` plus pins (uv tools and modules), WSL and disk cleanup and reports each step.
- [ ] After `update-system -Store`, the Microsoft Store's Library shows no pending updates, including apps winget doesn't list (WhatsApp, To Do, Photos).
- [ ] `update-system -Winget` upgrades a per-user app (one installed with `winget install --scope user`) with one UAC prompt in all, and afterwards `winget upgrade` lists nothing but pinned apps. No `\Nowhere\WingetUserPass-*` task is left in Task Scheduler.
- [ ] No MOTD banner is shown.

## Windows User

- [ ] `$PROFILE` sets `NOWHERE_ROLE = 'user'`; dev aliases (`topl`, `kgp`, `dcup`) and `ansible-playbook` are absent, even with their tools installed.
- [ ] No dev tools were installed (kubectl, helm, k9s, docker, tofu, sops, age, gh, VS Code) and no `server-motd` (`uv tool list`).
- [ ] `update-system` (as administrator) runs Windows Update, winget, Microsoft Store apps, `uv self update` plus pins, and disk cleanup, but not WSL; `update-system -WSL` is opt-in.
- [ ] Signed in as a standard user, `update-system` elevated with the admin account's password still upgrades that user's per-user apps, not the admin's.
- [ ] No MOTD banner is shown.

## Windows Server

- [ ] `$PROFILE` sets `NOWHERE_ROLE = 'server'`; dev aliases (`topl`, `kgp`, `dcup`) are absent.
- [ ] On Server 2022 or older: setup warned about winget, listed the tools it could not install, and still finished uv, `server-motd`, startup file and local override.
- [ ] `server-motd` is on PATH at the pinned version (`uv tool list`). `%ProgramData%\server-motd\config.toml` exists, owner-only.
- [ ] The MOTD banner prints on login in an interactive session, and not in the output of a non-interactive SSH command (`ssh host Get-Date`).
- [ ] Over SSH (OpenSSH with PowerShell as DefaultShell) the same banner and prompt appear.
- [ ] `update-system` runs Windows Update, winget (if present), uv, the pins (server-motd at its pin) and your update modules only; `update-system -WSL` and `-DiskCleanup` are opt-in.
- [ ] Over SSH, `update-system -Winget` says it is skipping per-user apps and does not fail.
- [ ] `server-motd install-profile` was not run, and the profile contains exactly one MOTD hook (no double banner).

## Linux DevBox

- [ ] `~/.zshrc` sets `NOWHERE_ROLE=devbox`; `echo $SHELL` is zsh (run `chsh -s $(command -v zsh)` if not).
- [ ] ZSH plugins exist at the pinned SHAs under `~/.local/share/nowhere/plugins` (autosuggestions, substring search, syntax highlighting).
- [ ] Syntax highlighting uses the terminal's colors: commands blue, strings green, comments dim; typing an invalid command turns red.
- [ ] The one-line install (`curl ... | bash`) asks about the infrastructure tools and takes the answer. After a no, `update-system` doesn't add them.
- [ ] With a desktop, GParted and VeraCrypt are installed, and VeraCrypt opens a drive. Without one, `cryptsetup` opens it (docs/tools.md).
- [ ] Dev layer aliases (`topl`, `kgp`, `dcup`) exist only with their tools; gitleaks, helm, k9s, tofu, sops, age and age-keygen came from the pinned releases (`~/.local/bin`); kubectl, docker, gh and code came from the vendor repositories (`apt policy kubectl docker-ce-cli gh code` shows pkgs.k8s.io, download.docker.com, cli.github.com and packages.microsoft.com).
- [ ] `bat`/`fd` work even though Debian names them `batcat`/`fdfind`.
- [ ] `update-system` runs apt, Flatpak and Snap (where installed), brings release binaries and plugins to their pins, runs `uv self update`, then cleans the disk (autoremove, apt cache, unused Flatpak runtimes, disabled snap revisions, uv cache); a failing step does not stop the others.
- [ ] No MOTD banner from Nowhere is shown.

## Linux User

- [ ] `~/.zshrc` sets `NOWHERE_ROLE=user`; `echo $SHELL` is zsh; dev aliases are absent.
- [ ] No dev tools were installed (no helm, k9s, tofu, sops or age in `~/.local/bin`) and no `server-motd`, `/etc/update-motd.d/50-server-motd` or `/etc/server-motd`.
- [ ] `update-system` runs apt, brings release binaries and plugins to their pins, and runs `uv self update`.
- [ ] No MOTD banner from Nowhere is shown.
- [ ] On Linux Mint 22 (Ubuntu 24.04 based): setup devbox and `bash tests/zsh/run.sh` pass, and the docker repository is the ubuntu `noble` one.

## Linux Server

- [ ] `~/.zshrc` sets `NOWHERE_ROLE=server`; dev aliases are absent.
- [ ] `server-motd` is installed at the pinned version; `/etc/server-motd/config.toml` exists, mode 600.
- [ ] `/etc/update-motd.d/50-server-motd` exists, root-owned, mode 755, and runs the binary by absolute path. The binary is `/usr/local/bin/server-motd` and is root-owned (not under a user's home); the hook exits silently if it is removed.
- [ ] A fresh SSH login (PAM session) shows the MOTD exactly once. The ZSH profile prints no second banner.
- [ ] Non-interactive SSH commands (`ssh host true`) print nothing extra.
- [ ] Debian 13+, Ubuntu 24.04+ or Linux Mint 22+: the apt installs succeeded, and starship, carapace, eza, hexyl and bandwhich are in `~/.local/bin` from the pinned releases (`eza --version` 0.23.5, `hexyl --version` 0.17.0). A new shell prints no "run setup" hint.
- [ ] `update-system` runs apt, the pins (release binaries, server-motd, plugins) and `uv self update`.

## Tool settings (every role, both shells)

- [ ] `less` on a source file shows syntax colors; on a binary file it shows the file as before. On Windows, check that the Windows `less` runs `LESSOPEN` at all.
- [ ] `man ls` is colored by bat (Linux, with `col` installed).
- [ ] Ctrl+t previews files with bat and Alt+c previews directories with eza, in zsh and in PowerShell (PSFzf); Ctrl+r searches history in both.
- [ ] nano opens with line numbers and the scroll bar, and with no "Mistakes in .nanorc" line.
- [ ] nvim opens with relative numbers; space is the leader key; a yank flashes.
- [ ] Linux: `screen` shows the green status bar; Ctrl+b `|` and Ctrl+b `-` split and open a shell, Ctrl+b `h`/`j`/`k`/`l` move between panes. The same keys work in `tmux`.
- [ ] btop refreshes twice a second.
- [ ] `duf` and `gdu` run (Windows: from winget). Linux: `s-tui` shows CPU clocks and temperatures; `bandwhich` shows traffic per process without sudo (`getcap ~/.local/bin/bandwhich` lists its capabilities, and still does after `update-system`); `nvtop` is installed only on a machine with an NVIDIA, AMD or Intel GPU.
- [ ] Esc Esc puts `sudo` in front of the line (or the last command); Ctrl+x Ctrl+e opens the line in the editor.
- [ ] `copypath` puts the current directory on the clipboard, locally and over SSH.
- [ ] DevBox and User with a desktop: FiraCode Nerd Font is installed (Windows: Settings > Fonts; Linux: `fc-list | grep FiraCode`), and Windows Terminal, GNOME Terminal, Ptyxis, Velocitty or Xfce Terminal and VS Code's editor and terminal use it after a restart (VS Code shows ligatures, such as `=>` drawn as one glyph), with the prompt's icons drawn. A terminal whose font you had set keeps it. Servers get no font.
- [ ] Linux DevBox without a desktop: VS Code is not installed. With one, it is, along with the extensions in `config/vscode-extensions.txt` (WSL on Windows only) and the settings in `config/vscode-settings.json`.
- [ ] Any role: `dos2unix --version` runs. Any DevBox: `prek --version` shows the prek pin from `tools.json`, `shellcheck --version` runs, and `Get-Module -ListAvailable Pester, PSScriptAnalyzer` in `pwsh` shows the pins from `modules.json`. Linux DevBox: `bats --version` runs.
- [ ] Linux DevBox (and the WSL distro of a Windows DevBox): `ansible --version` shows the ansible-core pin from `tools.json`, and `pwsh --version` prints PowerShell 7 (on x64, and arm64 Debian; Ubuntu arm64 has none).

## Cross-role feel check

Open one shell per role side by side and compare: prompt look, `ll` output, `gst`, `goto`, Tab completion behaviour, history search, `update-system` name, `EDITOR`. Anything that differs without a role reason is a parity bug: add it to `tests/parity.txt` if it is a command or env value.
