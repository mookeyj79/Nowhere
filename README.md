# Nowhere

**One shell that feels the same on every machine: ZSH on Linux, PowerShell on Windows.**

[Commands](docs/commands.md) · [What it installs](docs/tools.md) · [Settings](docs/settings.md) · [Setup in detail](docs/setup.md) · [License](LICENSE)

[![CI](https://github.com/mookeyj79/Nowhere/actions/workflows/gitleaks.yml/badge.svg)](https://github.com/mookeyj79/Nowhere/actions/workflows/gitleaks.yml) [![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

Nowhere sets up a fast prompt, better versions of everyday tools, and one set of commands that you type the same way everywhere. It shows you everything it will change before it changes anything, and it can put your old shell back.

It runs on Debian 13+, Ubuntu 24.04+, Linux Mint 22+, Windows 10 and 11, and Windows Server.

## See what it would do

This shows every tool it would install and every file it would change, then stops. It downloads Nowhere to `~/.nowhere`, and installs git and jq (PowerShell 7 and git on Windows) if you don't have them.

```sh
# Linux
curl -fsSL https://raw.githubusercontent.com/mookeyj79/Nowhere/main/install.sh | bash -s -- user --preview
```

```powershell
# Windows, from an elevated PowerShell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/mookeyj79/Nowhere/main/install.ps1))) user -Preview
```

## Install it

Run the same line without the preview option. It shows the same list, and asks before it goes ahead. Then open a new terminal.

Pick the word that fits the machine:

| | For | Adds |
| --- | --- | --- |
| `user` | An everyday computer | The shell, the prompt and the command-line tools |
| `devbox` | A computer you develop on | VS Code, GitHub's CLI, linters and more. It asks whether you also want the infrastructure tools: Kubernetes, Docker, OpenTofu and Ansible |
| `server` | A server | A login banner with the machine's state |

## What you get

- **A prompt** that shows the folder, git state and how the last command went, in your terminal's own colors.
- **Better everyday tools:** `eza` for `ls`, `bat` for `cat`, `ripgrep` and `fd` to search, `fzf` to find anything, `zoxide` to jump between folders, `btop` to watch the machine.
- **The same commands everywhere:** `ll`, `gst`, `mkcd`, `extract`, `goto` and [many more](docs/commands.md).
- **One command to update everything:** [`update-system`](docs/update-system.md) covers the system, your apps, these tools and Nowhere itself.
- **Suggestions, syntax colors and tab completion** as you type.

## What it changes

- **Your startup file** (`~/.zshrc` or your PowerShell profile) is replaced by a few lines that load Nowhere. Yours is kept beside it.
- **Your login shell** becomes zsh, on Linux.
- **nano, nvim, screen, tmux, btop and VS Code** get a few settings. A setting or file of your own always wins.
- **Programs** are installed with apt or winget, or downloaded and checked against a checksum. uv, which manages Python, comes through its maker's own installer. [Where each one comes from](docs/setup.md#where-tools-come-from).

Your own settings go in `~/.config/nowhere/local.zsh` or `local.ps1`, which Nowhere never changes. [Everything you can set](docs/settings.md).

## Take it off again

```sh
bash ~/.nowhere/setup/linux/uninstall.sh                # Linux
```

```powershell
pwsh -File ~/.nowhere/setup/windows/uninstall.ps1       # Windows
```

This puts your old startup file, settings and login shell back. The programs stay, and it says which they are.

## Read the code

The whole install is a list you can read in a minute: [`setup/linux/setup.sh`](setup/linux/setup.sh) or [`setup/windows/setup.ps1`](setup/windows/setup.ps1). Each line is one file.

| Path | |
| --- | --- |
| `setup/` | The install, for each system: `steps/` in order, and the `helpers/` they share |
| `tools.json` | What gets installed: [how to read or change it](docs/tool-list.md) |
| `config/` | The settings for each tool |
| `zsh/`, `powershell/` | What your shell loads |
| `update/` | `update-system` |
| `tests/` | [Tests](docs/tests.md) that run setup and both shells in a sandbox |

Want it different? Fork it, change `tools.json` and `config/`, and set `NOWHERE_REPO` to your fork's address when you run the install line. Before you commit, turn on the check that keeps secrets out: `git config core.hooksPath .githooks` (it needs [gitleaks](https://github.com/gitleaks/gitleaks)).

## License

[MIT](LICENSE)
