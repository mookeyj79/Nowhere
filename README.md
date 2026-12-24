# Nowhere

[Glossary](GLOSSARY.md) · [Design decisions](docs/adr/) · [Real-machine checklist](docs/real-machine-checklist.md) · [License](LICENSE)

[![CI](https://github.com/mookeyj79/Nowhere/actions/workflows/gitleaks.yml/badge.svg)](https://github.com/mookeyj79/Nowhere/actions/workflows/gitleaks.yml) [![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

My personal shell environment: one setup that feels the same on every machine I log into. PowerShell on Windows, ZSH on Linux.

- [What you get](#what-you-get)
- [Roles](#roles)
- [Setup](#setup)
- [Layout](#layout)
- [Tool settings](#tool-settings)
- [Stub and local override](#stub-and-local-override)
- [Colors](#colors)
- [Servers and the MOTD](#servers-and-the-motd)
- [`update-system`](#update-system)
- [Tests](#tests)
- [Committing](#committing)
- [License](#license)

## What you get

The same commands in both shells, on every role:

- **Prompt and tools:** a Starship prompt, zoxide, fzf, eza, bat, ripgrep, fd, less, hexyl, btop, nvim, nano, dos2unix, carapace completions, and syntax highlighting with autosuggestions.
- **Monitoring:** duf (disk space, in the terminal's colors) and gdu (disk usage), and on Linux s-tui (CPU clocks, temperatures, power and a stress test), bandwhich (bandwidth per process and connection, without sudo) and, on a machine with a GPU, nvtop (GPU load, memory and processes; NVIDIA, AMD and Intel).
- **Profile commands:** `reload`, `editp` (open the clone in `EDITOR`), `aliases [pattern]` and `update-system`.
- **Navigation:** `goto <bookmark>` (`goto` alone lists them; add your own in the local override), `mkcd <dir>`, and `..` up to `.....`.
- **Helpers:** `gcl` (git clone and cd), a curl-backed `wget` where the real one is missing, and git and eza aliases such as `gst`, `gco`, `glog`, `ll`, `la` and `lt`, each only when its tool is installed.
- **Python virtualenvs (uv-backed):** `mkvirtualenv`, `workon`, `lsvirtualenv`, `rmvirtualenv`, `cdvirtualenv`, `seedvenv`, `pipinstall` and `activate` for project-local `.venv` folders.
- **DevBox only:** gh, k9s (the Kubernetes TUI), sops and age, PowerShell 7 on Linux, plus kubectl, helm, docker compose and OpenTofu aliases (`kgp`, `dcup`, `topl`, ...), each guarded by its tool. Every DevBox gets prek (git hooks from `.pre-commit-config.yaml`, a pinned uv tool), and a Linux DevBox gets Ansible (`ansible-core`, also a pinned uv tool); PowerShell runs `ansible`, `ansible-playbook` and the other Ansible commands through WSL, so bootstrap the WSL distro as a Linux DevBox too.

## Roles

Six roles: DevBox, User and Server, each on Windows or Linux. A **core** layer is shared by all six; the **dev layer** is added only on a DevBox. Servers also get the `server-motd` login banner. A User machine is an everyday desktop or laptop that is not a DevBox: core only, no MOTD.

| Role | Shell | Layers | Bootstrap | `EDITOR` | Notes |
| --- | --- | --- | --- | --- | --- |
| Windows DevBox | PowerShell 7 | core + dev | `bootstrap/bootstrap.ps1 devbox` | `code --wait` | kubectl/helm/docker/tofu aliases, Ansible via WSL |
| Windows User | PowerShell 7 | core | `bootstrap/bootstrap.ps1 user` | `nano` | `update-system` = every step but WSL |
| Windows Server | PowerShell 7 | core | `bootstrap/bootstrap.ps1 server` | `nano` | `server-motd` at login, `update-system` = Windows Update, winget and pins |
| Linux DevBox | ZSH | core + dev | `bootstrap/bootstrap.sh devbox` | `code --wait`, or `nano` without VS Code | dev aliases, tools guarded by presence |
| Linux User | ZSH | core | `bootstrap/bootstrap.sh user` | `nano` | the same `update-system` as every Linux role |
| Linux Server | ZSH | core | `bootstrap/bootstrap.sh server` | `nano` | `server-motd` via the root `update-motd.d` hook |

The role is set by the stub (below). A missing or unknown role behaves as `server`. Linux support: Debian 13+, Ubuntu 24.04+ and Linux Mint 22+ (LMDE too).

## Tools it installs

Bootstrap installs these and `update-system` keeps them at their pins (`shared/tools.json`, `powershell/modules.json`, `shared/config/vscode-extensions.txt`). Every role gets the core tools; a DevBox adds the dev tools.

**Core (every role)**

| Tool | What it is | Windows | Linux |
| --- | --- | --- | --- |
| Starship | The prompt | ✓ | ✓ |
| zoxide | `z`, a `cd` that learns your folders | ✓ | ✓ |
| fzf | Fuzzy finder for history, files and folders | ✓ | ✓ |
| eza | `ls` with colors, icons and git status | ✓ | ✓ |
| bat | `cat` with syntax highlighting | ✓ | ✓ |
| carapace | Tab completions for hundreds of commands | ✓ | ✓ |
| uv | Python and Python tools; Python 3.14 is the default `python` | ✓ | ✓ |
| git | Version control | ✓ | ✓ |
| less | Pager | ✓ | ✓ |
| ripgrep | `rg`, fast text search | ✓ | ✓ |
| fd | Fast file search | ✓ | ✓ |
| nano | Text editor (`EDITOR` on User and Server) | ✓ | ✓ |
| Neovim | Text editor | ✓ | ✓ |
| hexyl | Hex viewer | ✓ | ✓ |
| btop | CPU, memory, disk, network and processes | ✓ | ✓ |
| duf | Free space on every drive | ✓ | ✓ |
| gdu | Disk usage browser | ✓ | ✓ |
| gitleaks | Blocks commits that contain secrets | ✓ | ✓ |
| dos2unix | Line ending converter | ✓ | ✓ |
| zsh | The shell |  | ✓ |
| screen | Terminal multiplexer |  | ✓ |
| s-tui | CPU clocks, temperatures, power and a stress test |  | ✓ |
| bandwhich | Bandwidth per process and connection |  | ✓ |
| nvtop | GPU load, memory and processes (only with a GPU) |  | ✓ |
| Python 3 with pip, setuptools and wheel | The distro's Python, for apt scripts and Ansible (DevBox and Server) |  | ✓ |
| FiraCode Nerd Font | The terminal and editor font (not on a server) | ✓ | ✓ |
| PSReadLine, PSFzf | PowerShell line editing and fzf keys | ✓ |  |
| PSWindowsUpdate | Windows Update from PowerShell | ✓ |  |
| server-motd | The login banner (Server only) | ✓ | ✓ |

**Dev (DevBox only)**

| Tool | What it is | Windows | Linux |
| --- | --- | --- | --- |
| VS Code | Editor (`EDITOR` on a DevBox), with the extensions below | ✓ | ✓ |
| gh | GitHub CLI | ✓ | ✓ |
| kubectl, Helm, k9s | Kubernetes CLI, package manager and TUI | ✓ | ✓ |
| Docker CLI | Containers | ✓ | ✓ |
| OpenTofu | Infrastructure as code | ✓ | ✓ |
| sops, age | Encrypted secrets files | ✓ | ✓ |
| prek | Git hooks from `.pre-commit-config.yaml` | ✓ | ✓ |
| ShellCheck | Shell script linter | ✓ | ✓ |
| Pester, PSScriptAnalyzer | PowerShell test runner and linter | ✓ | ✓ |
| bats | Shell test runner; Windows runs it through WSL |  | ✓ |
| PowerShell 7 | The Windows shell, on Linux too |  | ✓ |
| Ansible | `ansible-core`; Windows runs it through WSL |  | ✓ |
| Python headers | `python3-dev`, for building Python packages |  | ✓ |

VS Code extensions: Python, Ruff, PowerShell, ShellCheck, YAML, Even Better TOML, EditorConfig, OpenTofu, HCL, Ansible, Container Tools, Kubernetes, GitHub Pull Requests, Remote - SSH, Remote - WSL (Windows only), markdownlint, Code Spell Checker, Project Manager and Notepad++ keymap.

## Setup

On a fresh machine, one line installs git (and PowerShell 7 on Windows) with apt or winget, clones the repo to `~/.nowhere` (set `NOWHERE_DIR` to put it elsewhere, or re-run to fast-forward it; a clone at the old default, `~/Nowhere`, is moved there), and runs bootstrap for the role. On Linux, bootstrap also makes zsh the login shell (a terminal that is already open keeps its shell; on a desktop, log out and back in).

```sh
# Linux (Debian, Ubuntu, Linux Mint)
curl -fsSL https://raw.githubusercontent.com/mookeyj79/Nowhere/main/install.sh | bash -s -- devbox   # or: user, server
```

```powershell
# Windows (elevated Windows PowerShell 5.1 or PowerShell 7; needs winget)
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/mookeyj79/Nowhere/main/install.ps1))) devbox   # or: user, server
```

To do it by hand, clone the repo anywhere, or copy the folder over from another machine (bootstrap installs git itself), then run the bootstrap for the machine's role. It is idempotent: re-running changes nothing that is already done. On Windows, run it (or the one-liner) from an elevated PowerShell: winget then installs every tool machine-wide (`--scope machine`), where the elevated `update-system` can upgrade it. When a machine-wide install fails (the shell isn't elevated, or the package has only a per-user installer), it warns and installs that tool for the current user instead ([ADR 0017](docs/adr/0017-winget-installs-machine-wide.md)).

```powershell
# Windows (PowerShell 7, from the clone)
pwsh -File bootstrap/bootstrap.ps1 devbox     # or: user, server
```

```sh
# Linux (Debian, Ubuntu, Linux Mint, from the clone)
bash bootstrap/bootstrap.sh devbox            # or: user, server
```

Bootstrap installs tools from `shared/tools.json` (winget on Windows, apt plus checksum-pinned release binaries on Linux: starship, carapace, gitleaks, eza, hexyl and bandwhich, and on a devbox helm, k9s, tofu, sops and age (with age-keygen); core always, dev tools on a devbox). bandwhich gets the capabilities it needs to see traffic with `sudo setcap`, again whenever a new pin or `update-system` replaces the binary, so it runs without sudo. nvtop is installed only when the machine has an NVIDIA, AMD or Intel GPU. A Linux DevBox or Server also gets the distro's own Python packages (`python3`, `python3-pip`, `python3-setuptools`, `python3-wheel`, and on a DevBox `python3-dev`) for system scripts and Ansible; `python3` in your shell is still uv's. On a Linux DevBox, kubectl, docker, gh, PowerShell 7 (`pwsh`; Microsoft publishes none for Ubuntu on arm64, so it is skipped there) and (on a machine with a desktop) code come from their vendors' apt repositories (Kubernetes, Docker, GitHub, Microsoft), which bootstrap adds under `/etc/apt/sources.list.d/nowhere-<tool>.sources` with a signing key pinned by fingerprint, so `update-system` keeps them current, along with the repositories themselves: it fetches each vendor's current key, checks it, and replaces the old one. If the distro's own package of the tool is already installed (`kubernetes-client`, `docker.io`, `docker-cli`), bootstrap keeps it and says so; remove it and re-run bootstrap to switch. If you already added one of those repositories yourself, bootstrap uses yours. apt installs run without prompts: VS Code's question about adding Microsoft's repository is answered no, since bootstrap has already added it. On every Linux role it first sets the locale to `en_US.UTF-8` and the timezone to `America/Chicago` on a DevBox or User machine, or `Etc/UTC` on a Server. In WSL the timezone is left to Windows ([ADR 0024](docs/adr/0024-bootstrap-sets-timezone-and-locale.md)). It installs `uv` with Astral's official installer if absent, then uv's Python 3.14 as the default `python` and `python3` (`~/.local/bin`; `update-system` keeps it on the newest patch), installs pinned PowerShell modules (on Windows, and on a Linux DevBox through `pwsh`) and ZSH plugins, removes what the old theme script left (see [Colors](#colors)), writes the **stub** and the tool settings (see [Tool settings](#tool-settings)), seeds the **local override**, points `core.hooksPath` at `.githooks` (the gitleaks pre-commit hook; skipped in a copied folder, which has no `.git`), and on a server installs `server-motd`. The header of each bootstrap script lists its exact steps. Open a new shell afterwards.

To check the install, open a new shell: the Starship prompt appears and no hint to run bootstrap is printed.

Bootstrap stops at the first install that fails, with one exception: a vendor repository whose signing key can't be downloaded, or isn't one of the fingerprints pinned in `shared/tools.json`, skips that tool only. Bootstrap sets up everything else, then prints the reason and exits 1. If the vendor has announced a new key, add its fingerprint there and re-run ([ADR 0026](docs/adr/0026-signing-keys-are-pinned-by-fingerprint.md)). `update-system` reports each failure and carries on.

If a tool, module or plugin is missing, the profile starts silently and prints one hint to run bootstrap. On Linux, bootstrap installs every tool, so the hint clears once it has run.

Windows Server 2022 and older have no winget: bootstrap warns, skips only the core tool install, and carries on; install the listed tools by hand or use a Server 2025 image.

## Layout

| Path | Contents |
| --- | --- |
| `shared/` | Shell-neutral files: `config/` (settings for the tools Nowhere installs; see [Tool settings](#tool-settings)), `starship.toml` (the prompt, in the terminal's own colors), `tools.json` (tool manifest, `uvTools` pins), `core-tools.txt` (the tools whose absence gives the bootstrap hint), `server-motd/config.toml.example` |
| `powershell/` | `profile.ps1` entry point, `core/` and `dev/` each with `conf.d/` (numbered files, merged in one filename order), `core/bin/` (`Update-System.ps1`, on PATH), `core/lib/` (`UpdateSystem.ps1`, the testable part of `update-system`; `StoreUpdate.ps1`, the Store agent call, run in Windows PowerShell; `WingetUserPass.ps1`, the per-user winget pass, run as the signed-in user), `modules.json` (pinned modules), `powershell.config.json`, `local.ps1.example` |
| `zsh/` | The same shape: `profile.zsh`, `core/` and `dev/` with `conf.d/`, `core/bin/` (`update-system`), `plugins.json` (plugins pinned by SHA, no plugin manager), `local.zsh.example` |
| `install.sh`, `install.ps1` | The fresh-machine one-liners: git (and PowerShell 7) via apt or winget, the clone, then bootstrap |
| `bootstrap/` | `bootstrap.ps1` (Windows), `bootstrap.sh` (Linux), and `lib/` with each OS's install plan, pins, verified downloads, font, tool settings and the old theme script's cleanup |
| `tests/` | Sandboxed suites for both shells, the shared parity list and the shared syntax colors (see [Tests](#tests)) |
| `docs/` | Design decisions as ADRs (`adr/`), agent docs (`agents/`) and the [real-machine checklist](docs/real-machine-checklist.md) |
| `scripts/` | Wayfinder helpers for the issue map: `add-blocker.sh`, `frontier.sh`, `map-append.sh`, `resolve.sh`; and `check-signing-keys.sh`, which checks the vendors' live signing keys against their pins |
| `.githooks/`, `.github/` | gitleaks pre-commit hook; CI (gitleaks, shellcheck, Pester, zsh harness, uvTools smoke test) and the weekly signing key check |

conf.d numbering (same on both shells): `00` environment, `05` tool settings, `10` line editor, `20` completions, `30` aliases (one-liners only), `35` helpers (logic), `40` profile commands (`reload`, `editp`, `update-system`, `aliases`), `41` goto, `42` venv helpers, `50` init (zoxide, Starship), `60` MOTD (PowerShell server only), `90` syntax highlighting (ZSH). Dev layer files use the `01`, `31` and `36` slots, plus `43` (Ansible via WSL) on PowerShell.

## Tool settings

Nowhere's settings for the tools it installs live in `shared/config/`. Each tool reads them from the clone, so a pull changes them; your own settings in the tool's usual file still come after Nowhere's and win.

| Tool | Settings | How the tool finds them |
| --- | --- | --- |
| bat | `ansi` theme (the terminal's colors), line numbers, git changes, `.tofu` as Terraform | `BAT_CONFIG_PATH` |
| ripgrep | smart case, hidden files, never `.git/` | `RIPGREP_CONFIG_PATH` |
| less | smart-case search (`-i`); every file goes through bat for syntax colors | `LESS`, `LESSOPEN` |
| man | colored by bat (when `col` is installed) | `MANPAGER` |
| fzf | file and directory lists from fd (hidden files, no `.git`); a bat preview on Ctrl+t, an eza tree on Alt+c; the list reads top-down | `FZF_*` variables; PSFzf on PowerShell |
| git | `main`, rebase on pull, prune, `autoSetupRemote`, autostash, rerere, histogram diffs, `zdiff3` conflicts, newest branches first | an `[include]` at the top of `~/.gitconfig` |
| nano | line numbers, 4-space soft tabs, soft wrap, mouse, scroll bar, history and positions kept, the distro's syntax files | a `# >>> nowhere config >>>` block at the top of `~/.nanorc` |
| nvim | relative numbers, space leader, system clipboard, smart-case search, persistent undo, 4-space indents | `init.lua` (`%LOCALAPPDATA%\nvim` on Windows) runs `shared/config/nvim.lua` |
| screen (Linux) | like tmux: Ctrl+b prefix, a status bar, `\|`/`%` and `-`/`"` split and open a shell, `hjkl` and `o` move between panes, `x` closes one, `z` keeps only this one, `,` renames, `&` kills, `r` reloads | `~/.screenrc` sources `shared/config/screenrc` |
| btop | updates every 500 ms | `update_ms` in `btop.conf` |
| tofu (DevBox) | one shared provider cache | `TF_PLUGIN_CACHE_DIR` |
| VS Code (DevBox) | the extensions in `vscode-extensions.txt` (a second word limits one to `windows` or `linux`) and the settings in `vscode-settings.json`: FiraCode Nerd Font with ligatures in the editor and terminal, linked tag editing, bracket-pair guides | extensions installed when missing; each setting added only while `settings.json` lacks it, so a value you set stays |
| The terminal (DevBox and User, with a desktop) | FiraCode Nerd Font, installed for your user (pinned in `tools.json`) | set by bootstrap in Windows Terminal, GNOME Terminal and Xfce Terminal while they are on their default font (VS Code's come with its settings); a font you chose stays |

Bootstrap writes the include, the nano block, the stubs and btop's interval, and never replaces a file it did not write: if you already have an `init.lua`, `init.vim` or `.screenrc`, it prints the line to add instead. Re-run bootstrap after a change to `shared/config/nanorc`. Everything else is read live. VS Code is installed on a Linux DevBox only when the machine has a desktop. WSL counts as having none, as its desktop is the Windows host's; set `export NOWHERE_GUI=0` (or `1`) in `local.zsh` to decide for a machine, so `update-system` agrees with bootstrap.

Both shells also get: history with timestamps, `#` comments at the prompt, Home/End/Delete and Ctrl+arrow keys, Ctrl+x Ctrl+e to edit the line in `$EDITOR`, Esc Esc to put `sudo` in front of the line (or the last command), `extract <archive>`, `copypath [path]` and `copyfile <file>` (the clipboard, or OSC 52 over SSH), and the git aliases `gsw`, `gswc`, `grs`, `grst`, `gcp`, `grv`, `grbc`, `grba` and `glo`. zsh adds case-insensitive grouped completion, `AUTO_CD`, `cd -<Tab>` for recent directories, and the distro's command-not-found hook when it is installed.

## Stub and local override

- **Stub**: a few lines at `$PROFILE` (PowerShell) or `~/.zshrc` (ZSH) that set `NOWHERE_ROLE` (`devbox`, `user` or `server`) and source the profile from the clone. Bootstrap writes it and backs up a different existing one.
- **Local override**: `~/.config/nowhere/local.ps1` or `local.zsh`, outside the repo and never committed, sourced before any conf.d file. It holds machine-specific values: `NOWHERE_HOME`, the editor, `goto` bookmarks, the WSL distro, tokens. Every key is optional and read with a default. Bootstrap seeds it from `local.ps1.example` / `local.zsh.example` with owner-only permissions and never overwrites it.

## Colors

Every color Nowhere sets, in the Starship prompt, PSReadLine and zsh-syntax-highlighting, is one of the terminal's sixteen, by name, so the shell takes on whatever scheme the terminal has. Switch the terminal between a dark and a light scheme and the prompt and command line follow. Where both shells color the same kind of token they use the same color; `tests/syntax-colors.txt` records the mapping and both suites check it. (zsh-syntax-highlighting colors a variable only inside double quotes; PSReadLine colors every `$var`.) bat uses its `ansi` theme and duf runs as `duf --theme ansi` in both shells, so they draw in the terminal's colors too, as s-tui, bandwhich and nvtop always do; gdu keeps its own colors, set only in your own `~/.gdu.yaml`.

Nowhere does no theming ([ADR 0019](docs/adr/0019-nowhere-does-no-theming.md)). To give the terminal or a tool a color scheme, follow that theme's own install guide.

Nowhere used to ship a theme script (`theme <name>`). On a machine where it applied a theme, the next bootstrap or `update-system` removes what it wrote, and only that, naming each thing it removes: `~/.config/nowhere/theme/`, the theme file `~/.config/nowhere/theme.zsh` or `theme.ps1` when its first line is `# nowhere-theme: <name>`, `nowhere.theme` in btop's themes folder with `color_theme` in `btop.conf` put back as it was, the carapace `styles.json` and k9s `skins/nowhere.yaml` it created, nvim's `plugin/nowhere-theme.lua`, and the `# >>> nowhere theme >>>` block in `~/.nanorc`. The profile no longer loads a theme file; one you wrote yourself is left where it is.

Machines bootstrapped while Nowhere still shipped Catppuccin colors keep the old `catppuccin-zsh-syntax-highlighting` clone under `~/.local/share/nowhere/plugins`. Nothing loads it any more; delete it by hand if you like.

## Servers and the MOTD

Servers show `server-motd`, installed from a pinned commit of its repo with `uv tool install "server-motd @ git+https://github.com/mookeyj79/Server-MOTD@<commit>"`. The commit pin is in `shared/tools.json` under `uvTools`, and bootstrap and `update-system` both reinstall when the installed pin differs. Nowhere owns the login hook, so do not run `server-motd install-profile` or `uninstall-profile` on a Nowhere machine. The hook runs it with `config.toml` alone, so the banner is in the terminal's own colors unless that config sets a `[colors]` table. Where the banner runs:

- Windows Server: the PowerShell profile (`60-motd.ps1`) runs it on the `server` role, in interactive login sessions only: `ssh host cmd` (`pwsh -c`), Ansible (`-NonInteractive -EncodedCommand`), `-File` scripts and redirected output never get the banner in their output. Config at `%ProgramData%\server-motd\config.toml`.
- Linux Server: bootstrap writes `/etc/update-motd.d/50-server-motd`, which runs the binary by absolute path. Config at `/etc/server-motd/config.toml`. The ZSH profile never calls it. `server-motd` is installed system-wide with sudo (`UV_TOOL_DIR=/opt/nowhere/uv-tools`, binary in `/usr/local/bin`, both root-owned). If the binary is missing, the hook exits quietly and the login goes on.

Both configs are seeded from `shared/server-motd/config.toml.example`, mode owner-only, never overwritten. The seed is upstream's example config: the modules that work on every Server (IPs, uptime, CPU, memory, disks, logins, processes) are on, and `load` (Linux only), `updates` (Ubuntu only) and the service modules (Tautulli, qBittorrent, SABnzbd, rTorrent, Sonarr, Radarr, Lidarr) are there commented out. Uncomment what the Server runs, then check it with `server-motd --config <path> check --no-probe`. The keys are documented in Server-MOTD's [configuration reference](https://github.com/mookeyj79/Server-MOTD/blob/master/docs/configuration.md). On Windows, a per-user `%APPDATA%\server-motd\config.toml` takes precedence over the seeded one. DevBoxes and User machines never show the MOTD.

## `update-system`

The one maintenance command on every role: `Update-System` on Windows, `update-system` on Linux. On Windows it needs an elevated session, and runs Windows Update, winget, Microsoft Store apps, Tools (`uv self update`, then pins: uv tools and PowerShell modules), WSL, and disk cleanup. The Store step runs winget's `msstore` source, then the Store's own update agent for the apps winget can't match. A bare run includes it only when the Microsoft Store is installed. winget runs twice: machine-wide packages in the elevated session, then the per-user ones as the user signed in to the desktop, without admin rights, through a short-lived scheduled task, so apps installed for one user update too ([ADR 0023](docs/adr/0023-update-upgrades-winget-in-both-scopes.md)); with no one signed in (SSH) that pass is skipped. Switches (`-Windows`, `-Winget`, `-Store`, `-Tools`, `-WSL`, `-Modules`, `-DiskCleanup`) pick individual steps. On a User machine a bare `update-system` runs every step but WSL. On a server it runs Windows Update, Tools, Modules, and winget where it exists. The steps a bare run skips stay available as explicit switches. `Update-PSProfile` runs only the pins and needs no elevation. Disk cleanup runs Disk Cleanup's safe categories (never Downloads, the Recycle Bin or an old Windows install) and prunes uv's cache. On Linux `update-system` runs `zsh/core/bin/update-system`: apt (`upgrade --with-new-pkgs`, so a new kernel installs and nothing is removed), Flatpak (system and user) and Snap when installed, pins (release binaries, uv tools, ZSH plugins, and on a DevBox PowerShell modules), `uv self update`, update modules, then disk cleanup: `apt autoremove --purge` and `apt clean`, unused Flatpak runtimes, the disabled revisions snap keeps, and `uv cache prune`; logs, Downloads and the Trash are left alone. On both systems a step that fails is reported, the rest still run, and `update-system` exits non-zero. It is the only thing besides bootstrap that installs or upgrades, and it never moves anything past its pin.

**Update modules** keep current the tools a machine has that none of those reach, such as a vendor's install script or a `.deb` from a release page ([ADR 0016](docs/adr/0016-update-runs-update-modules.md)). Each is one file in `~/.config/nowhere/update.d/`: an executable on Linux, a `.ps1` on Windows. `update-system` runs them in name order and prints a line for each, named by the file (less `.sh` or `.ps1`): `[*] Updating Rust...done.` A module checks for a newer version itself and answers with its exit code: 0 updated (`done.`), 100 already the latest (`Already latest.`), 101 not installed (`Not installed.`), anything else failed, which prints its output and makes `update-system` exit non-zero. It runs as you, and on Linux calls `sudo` itself when it needs to. Nowhere ships no modules.

## Tests

- `tests/zsh/run.sh`: real `zsh` against a throwaway HOME with a fake apt. Pinned downloads come from a local mirror: `NOWHERE_DOWNLOAD_MIRROR=<dir>` makes every checksum-pinned download read `<dir>/<sha256>` instead of the network, still verified (both bootstraps, pins and the font). A signing key is `<dir>/signer-<sha256 of its URL>`, checked by fingerprint with real gpg; the test keys are in `tests/zsh/keys/`. A fake curl serves only the uv installer, which has no pin. Needs `zsh`, `jq` and `gpg`. Run `bash tests/zsh/run.sh [scenario-id ...]`.
- `tests/powershell/`: Pester 5.5+ against a real `pwsh` in a throwaway HOME. Run `Invoke-Pester tests/powershell` (slow, several minutes). Pester result files (`testResults.xml`) are git-ignored.
- `tests/scenarios.txt` (and `tests/zsh/scenarios-*.txt`) lists the scenario ids and their pwsh counterparts. Before running anything, the zsh harness checks that every line is a well-formed record, no id appears twice, and the index and the `scenario_*` functions match in both directions (`tests/zsh/index.sh`). `Parity.Tests.ps1` checks the same records and that every counterpart it names exists.
- `tests/parity.txt` is the one list **both** suites read (`Parity.Tests.ps1` and `scenarios-parity.sh`): core command names, tool guards, role gating, `EDITOR` defaults, the local override, and missing-tool silence must be identical in pwsh and zsh. Each row picks a role, the tools on PATH (or `core` for a complete install) and a local override, then checks a command, a variable or the hint count. Add a line there to extend the parity contract.
- `tests/syntax-colors.txt` is the other file both suites read: the color name of each token both shells color (command, string, comment, keyword, variable, error, ghost text), checked against PSReadLine (`Contract.Tests.ps1`) and `ZSH_HIGHLIGHT_STYLES` (`scenarios-line-editor.sh`).
- `tests/uvtools-smoke.sh`: installs every `uvTools` pin in the install plan with the real `uv` (network), runs its `--help`, validates the seeded `server-motd` config with that pin's `check --no-probe`, and checks that pins recognises it at its pin from the real `uv tool list` output (and does not mistake another pin for it). Needs `uv`, `jq` and `bash` (and `pwsh` on Windows). Run `sh tests/uvtools-smoke.sh`.
- CI (`.github/workflows/gitleaks.yml`) runs gitleaks, shellcheck, Pester on Windows, the zsh harness on Ubuntu, and the uvTools smoke test on both. `.github/workflows/signing-keys.yml` runs `scripts/check-signing-keys.sh` every Monday, and on pull requests that touch the pins: for each supported distro release, it fails when a vendor's live key is not pinned, can sign for no more than 30 days, or is not the key that signs the repository.

The sandboxes cannot show that a real machine feels right; use [`docs/real-machine-checklist.md`](docs/real-machine-checklist.md) after bootstrapping each role.

## Committing

This is a personal setup, shared for reference: fork it and adapt it rather than sending pull requests.

Bootstrap enables the secrets hook. On a clone you did not bootstrap, run `git config core.hooksPath .githooks`; it needs [gitleaks](https://github.com/gitleaks/gitleaks) installed.

## License

[MIT](LICENSE).
