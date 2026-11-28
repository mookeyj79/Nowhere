# Nowhere

[![CI](https://github.com/mookeyj79/Nowhere/actions/workflows/gitleaks.yml/badge.svg)](https://github.com/mookeyj79/Nowhere/actions/workflows/gitleaks.yml) [![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

My personal shell environment: one setup that feels the same on every machine I log into. PowerShell on Windows, ZSH on Linux. Terms are defined in [`GLOSSARY.md`](GLOSSARY.md); the design history and decisions live in the wayfinder map, [issue #1](https://github.com/mookeyj79/Nowhere/issues/1).

- [What you get](#what-you-get)
- [Roles](#roles)
- [Setup](#setup)
- [Layout](#layout)
- [Stub and local override](#stub-and-local-override)
- [Colors and the theme file](#colors-and-the-theme-file)
- [Servers and the MOTD](#servers-and-the-motd)
- [`update`](#update)
- [Tests](#tests)
- [Committing](#committing)
- [License](#license)

## What you get

The same commands in both shells, on every role:

- **Prompt and tools:** a Starship prompt, zoxide, fzf, eza, bat, ripgrep, fd, carapace completions, and syntax highlighting with autosuggestions.
- **Profile commands:** `reload`, `editp` (open the clone in `EDITOR`), `aliases [pattern]` and `update`.
- **Navigation:** `goto <bookmark>` (`goto` alone lists them; add your own in the local override), `mkcd <dir>`, and `..` up to `.....`.
- **Helpers:** `gcl` (git clone and cd), a curl-backed `wget` where the real one is missing, and git and eza aliases such as `gst`, `gco`, `glog`, `ll`, `la` and `lt`, each only when its tool is installed.
- **Python virtualenvs (uv-backed):** `mkvirtualenv`, `workon`, `lsvirtualenv`, `rmvirtualenv`, `cdvirtualenv`, `seedvenv`, `pipinstall` and `activate` for project-local `.venv` folders.
- **DevBox only:** kubectl, helm, docker compose and terraform/tofu aliases (`kgp`, `dcup`, `tfp`, `topl`, ...), each guarded by its tool. PowerShell also runs `ansible`, `ansible-playbook` and the other Ansible commands through WSL.

## Roles

Six roles: DevBox, User and Server, each on Windows or Linux. A **core** layer is shared by all six; the **dev layer** is added only on a DevBox. Servers also get the `server-motd` login banner. A User machine is an everyday desktop or laptop that is not a DevBox: core only, no MOTD.

| Role | Shell | Layers | Bootstrap | `EDITOR` | Notes |
| --- | --- | --- | --- | --- | --- |
| Windows DevBox | PowerShell 7 | core + dev | `bootstrap/bootstrap.ps1 devbox` | `code --wait` | kubectl/helm/docker/terraform/tofu aliases, Ansible via WSL |
| Windows User | PowerShell 7 | core | `bootstrap/bootstrap.ps1 user` | `nano` | `update` = every step but WSL |
| Windows Server | PowerShell 7 | core | `bootstrap/bootstrap.ps1 server` | `nano` | `server-motd` at login, `update` = Windows Update, winget and pins |
| Linux DevBox | ZSH | core + dev | `bootstrap/bootstrap.sh devbox` | `code --wait` | dev aliases, tools guarded by presence |
| Linux User | ZSH | core | `bootstrap/bootstrap.sh user` | `nano` | the same `update` as every Linux role |
| Linux Server | ZSH | core | `bootstrap/bootstrap.sh server` | `nano` | `server-motd` via the root `update-motd.d` hook |

The role is set by the stub (below). A missing or unknown role behaves as `server`. Linux support: Debian 13+ and Ubuntu 24.04+.

## Setup

On a fresh machine, one line installs git (and PowerShell 7 on Windows) with apt or winget, clones the repo to `~/Nowhere` (set `NOWHERE_DIR` to put it elsewhere, or re-run to fast-forward it), and runs bootstrap for the role. On Linux it also makes zsh the login shell.

```sh
# Linux (Debian/Ubuntu)
curl -fsSL https://raw.githubusercontent.com/mookeyj79/Nowhere/main/install.sh | bash -s -- devbox   # or: user, server
```

```powershell
# Windows (Windows PowerShell 5.1 or PowerShell 7; needs winget)
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/mookeyj79/Nowhere/main/install.ps1))) devbox   # or: user, server
```

To do it by hand, clone the repo anywhere, then run the bootstrap for the machine's role. It is idempotent: re-running changes nothing that is already done.

```powershell
# Windows (PowerShell 7, from the clone)
pwsh -File bootstrap/bootstrap.ps1 devbox     # or: user, server
```

```sh
# Linux (Debian/Ubuntu, from the clone)
bash bootstrap/bootstrap.sh devbox            # or: user, server
```

Bootstrap installs tools from `shared/tools.json` (winget on Windows, apt plus checksum-pinned release binaries on Linux: starship, carapace and gitleaks, and on a devbox helm, terraform and tofu; core always, dev tools on a devbox). It installs `uv` with Astral's official installer if absent, installs pinned PowerShell modules or ZSH plugins, writes the **stub**, seeds the **local override**, points `core.hooksPath` at `.githooks` (the gitleaks pre-commit hook), and on a server installs `server-motd`. The header of each bootstrap script lists its exact steps. Open a new shell afterwards.

Bootstrap stops at the first install that fails; `update` reports each failure and carries on.

If a tool, module or plugin is missing, the profile starts silently and prints one hint to run bootstrap.

`code` (VS Code) has no headless Linux install route, so on a Linux DevBox it is **devbox-manual**: install it by hand. The dev layer skips it when absent, and the `EDITOR` default of `code --wait` only makes sense once it is there. Every core tool has a route, so the "run bootstrap" hint clears after bootstrap.

Windows Server 2022 and older have no winget: bootstrap warns, skips only the core tool install, and carries on; install the listed tools by hand or use a Server 2025 image.

## Layout

| Path | Contents |
| --- | --- |
| `shared/` | Shell-neutral files: `starship.toml` (the prompt, in the terminal's own colors), `tools.json` (tool manifest, `uvTools` pins), `core-tools.txt` (the tools whose absence gives the bootstrap hint), `server-motd/config.toml.example` |
| `powershell/` | `profile.ps1` entry point, `core/` and `dev/` each with `conf.d/` (numbered files, merged in one filename order), `core/bin/` (`Update-System.ps1`, on PATH), `core/lib/` (`UpdateSystem.ps1`, the testable part of `update`; `StoreUpdate.ps1`, the Store agent call, run in Windows PowerShell), `modules.json` (pinned modules), `powershell.config.json`, `local.ps1.example` |
| `zsh/` | The same shape: `profile.zsh`, `core/` and `dev/` with `conf.d/`, `core/bin/` (`update`), `plugins.json` (plugins pinned by SHA, no plugin manager), `local.zsh.example` |
| `install.sh`, `install.ps1` | The fresh-machine one-liners: git (and PowerShell 7) via apt or winget, the clone, then bootstrap |
| `bootstrap/` | `bootstrap.ps1` (Windows), `bootstrap.sh` (Linux), and `lib/` with the install plan and pins for each OS |
| `tests/` | Sandboxed suites for both shells, the shared parity list and the shared syntax colors (see Tests) |
| `docs/` | Design decisions as ADRs (`adr/`), agent docs (`agents/`) and the [real-machine checklist](docs/real-machine-checklist.md) |
| `scripts/` | Wayfinder helpers for the issue map: `add-blocker.sh`, `frontier.sh`, `map-append.sh`, `resolve.sh` |
| `.githooks/`, `.github/` | gitleaks pre-commit hook; CI (gitleaks, shellcheck, Pester, zsh harness) |

conf.d numbering (same on both shells): `00` environment, `10` line editor, `20` completions, `30` aliases (one-liners only), `35` helpers (logic), `40` profile commands (`reload`, `editp`, `update`, `aliases`), `41` goto, `42` venv helpers, `50` init (zoxide, Starship), `60` MOTD (PowerShell server only), `90` syntax highlighting (ZSH). Dev layer files use the `01`, `31` and `36` slots, plus `43` (Ansible via WSL) on PowerShell.

## Stub and local override

- **Stub**: a few lines at `$PROFILE` (PowerShell) or `~/.zshrc` (ZSH) that set `NOWHERE_ROLE` (`devbox`, `user` or `server`) and source the profile from the clone. Bootstrap writes it and backs up a different existing one.
- **Local override**: `~/.config/nowhere/local.ps1` or `local.zsh`, outside the repo and never committed, sourced before any conf.d file. It holds machine-specific values: `NOWHERE_HOME`, the editor, `goto` bookmarks, the WSL distro, tokens. Every key is optional and read with a default. Bootstrap seeds it from `local.ps1.example` / `local.zsh.example` with owner-only permissions and never overwrites it.

## Colors and the theme file

Nowhere names no theme and holds no color values. Every color it sets, in the Starship prompt, PSReadLine and zsh-syntax-highlighting, is one of the terminal's sixteen, by name, so the shell takes on whatever theme the terminal has: switch the terminal between a dark and a light scheme and the prompt and command line follow. Where both shells color the same kind of token they use the same color; `tests/syntax-colors.txt` records the mapping and both suites check it. (zsh-syntax-highlighting colors a variable only inside double quotes; PSReadLine colors every `$var`.)

A theme can refine this through one optional file, `~/.config/nowhere/theme.ps1` or `theme.zsh`. It lives next to the local override, outside the repo, and is sourced after the last conf.d file, so anything it sets wins: PSReadLine colors (`Set-PSReadLineOption -Colors`), `ZSH_HIGHLIGHT_STYLES` and `ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE`, tool variables such as `FZF_DEFAULT_OPTS` or `BAT_THEME`, or `STARSHIP_CONFIG` for a different prompt config. A missing file is silent. Nowhere ships no theme file, and bootstrap and `update` never create or change one; theme files come from the theme's own repo.

Machines bootstrapped while Nowhere still shipped Catppuccin colors keep the old `catppuccin-zsh-syntax-highlighting` clone under `~/.local/share/nowhere/plugins`. Nothing loads it any more; delete it by hand if you like.

## Servers and the MOTD

Servers show `server-motd`, installed from a pinned commit of its repo with `uv tool install "server-motd @ git+https://github.com/mookeyj79/Server-MOTD@<commit>"`. The commit pin is in `shared/tools.json` under `uvTools`, and bootstrap and `update` both reinstall when the installed pin differs. Nowhere owns the login hook, so do not run `server-motd install-profile` or `uninstall-profile` on a Nowhere machine. Where the banner runs:

- Windows Server: the PowerShell profile (`60-motd.ps1`) runs it on the `server` role, in interactive login sessions only: `ssh host cmd` (`pwsh -c`), Ansible (`-NonInteractive -EncodedCommand`), `-File` scripts and redirected output never get the banner in their output. Config at `%ProgramData%\server-motd\config.toml`.
- Linux Server: bootstrap writes `/etc/update-motd.d/50-server-motd`, which runs the binary by absolute path. Config at `/etc/server-motd/config.toml`. The ZSH profile never calls it. `server-motd` is installed system-wide with sudo (`UV_TOOL_DIR=/opt/nowhere/uv-tools`, binary in `/usr/local/bin`, both root-owned). If the binary is missing, the hook exits quietly and the login goes on.

Both configs are seeded from `shared/server-motd/config.toml.example`, mode owner-only, never overwritten. The seed is upstream's example config: the modules that work on every Server (IPs, uptime, CPU, memory, disks, logins, processes) are on, and `load` (Linux only), `updates` (Ubuntu only) and the service modules (Tautulli, qBittorrent, SABnzbd, rTorrent, Sonarr, Radarr, Lidarr) are there commented out. Uncomment what the Server runs, then check it with `server-motd --config <path> check --no-probe`. The keys are documented in Server-MOTD's [configuration reference](https://github.com/mookeyj79/Server-MOTD/blob/main/docs/configuration.md). On Windows, a per-user `%APPDATA%\server-motd\config.toml` takes precedence over the seeded one. DevBoxes and User machines never show the MOTD.

## `update`

The one maintenance name on every role. On Windows it runs `Update-System`, which needs an elevated session: Windows Update, winget, Microsoft Store apps, Tools (`uv self update`, then pins: uv tools and PowerShell modules), WSL, and disk cleanup. The Store step runs winget's `msstore` source, then the Store's own update agent for the apps winget can't match. A bare run includes it only when the Microsoft Store is installed. Switches (`-Windows`, `-Winget`, `-Store`, `-Tools`, `-WSL`, `-DiskCleanup`) pick individual steps. On a User machine a bare `update` runs every step but WSL. On a server it runs Windows Update, Tools, and winget where it exists. The steps a bare run skips stay available as explicit switches. `Update-PSProfile` runs only the pins and needs no elevation. On Linux it runs `zsh/core/bin/update`: apt, then pins (release binaries, uv tools, ZSH plugins), then `uv self update`. It is the only thing besides bootstrap that installs or upgrades, and it never moves anything past its pin.

## Tests

- `tests/zsh/run.sh`: real `zsh` against a throwaway HOME with a fake apt/curl. Needs `zsh` and `jq`. Run `bash tests/zsh/run.sh [scenario-id ...]`.
- `tests/powershell/`: Pester 5.5+ against a real `pwsh` in a throwaway HOME. Run `Invoke-Pester tests/powershell` (slow, several minutes). Pester result files (`testResults.xml`) are git-ignored.
- `tests/scenarios.txt` (and `tests/zsh/scenarios-*.txt`) lists the scenario ids and their pwsh counterparts. Before running anything, the zsh harness checks that every line is a well-formed record, no id appears twice, and the index and the `scenario_*` functions match in both directions (`tests/zsh/index.sh`). `Parity.Tests.ps1` checks the same records and that every counterpart it names exists.
- `tests/parity.txt` is the one list **both** suites read (`Parity.Tests.ps1` and `scenarios-parity.sh`): core command names, tool guards, role gating, `EDITOR` defaults, the local override, the theme file, and missing-tool silence must be identical in pwsh and zsh. Each row picks a role, the tools on PATH (or `core` for a complete install) and a local override (or theme file), then checks a command, a variable or the hint count. Add a line there to extend the parity contract.
- `tests/syntax-colors.txt` is the other file both suites read: the color name of each token both shells color (command, string, comment, keyword, variable, error, ghost text), checked against PSReadLine (`Contract.Tests.ps1`) and `ZSH_HIGHLIGHT_STYLES` (`scenarios-line-editor.sh`).
- `tests/uvtools-smoke.sh`: installs every `uvTools` pin in the install plan with the real `uv` (network), runs its `--help`, validates the seeded `server-motd` config with that pin's `check --no-probe`, and checks that pins recognises it at its pin from the real `uv tool list` output (and does not mistake another pin for it). Both sandboxes fake `uv`, so this is the only check of that listing format. Needs `uv`, `jq` and `bash` (and `pwsh` on Windows). Run `sh tests/uvtools-smoke.sh`.
- CI (`.github/workflows/gitleaks.yml`) runs gitleaks, shellcheck, Pester on Windows, the zsh harness on Ubuntu, and the uvTools smoke test on both.

The sandboxes cannot show that a real machine feels right; use [`docs/real-machine-checklist.md`](docs/real-machine-checklist.md) after bootstrapping each role.

## Committing

This is a personal setup, shared for reference: fork it and adapt it rather than sending pull requests.

Bootstrap enables the secrets hook. On a clone you did not bootstrap, run `git config core.hooksPath .githooks`; it needs [gitleaks](https://github.com/gitleaks/gitleaks) installed.

## License

[MIT](LICENSE).
