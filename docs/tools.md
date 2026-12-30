# What Nowhere installs

Setup installs these, and `update-system` keeps them current. A tool that Nowhere names a version of stays at that version. [`tools.json`](../tools.json) is the list itself; [its guide](tool-list.md) explains the keys. Every role gets the core tools; a DevBox adds the dev tools, and the infrastructure tools if you say yes to them.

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
| git | Version control (on an Ubuntu 24.04 or Mint 22 DevBox, the Git project's newest) | ✓ | ✓ |
| less | Pager | ✓ | ✓ |
| ripgrep | `rg`, fast text search | ✓ | ✓ |
| fd | Fast file search | ✓ | ✓ |
| nano | Text editor (`EDITOR` on User and Server) | ✓ | ✓ |
| Neovim | Text editor | ✓ | ✓ |
| hexyl | Hex viewer | ✓ | ✓ |
| btop | CPU, memory, disk, network and processes | ✓ | ✓ |
| duf | Free space on every drive | ✓ | ✓ |
| gdu | Disk usage browser | ✓ | ✓ |
| dos2unix | Line ending converter | ✓ | ✓ |
| zsh | The shell |  | ✓ |
| zsh-autosuggestions, zsh-history-substring-search, zsh-syntax-highlighting | Suggestions as you type, history search with the arrow keys, and colored commands |  | ✓ |
| PowerShell 7 | The shell (on Linux, see Dev) | ✓ |  |
| screen, tmux | Terminal multiplexers, set up with the same keys |  | ✓ |
| s-tui | CPU clocks, temperatures, power and a stress test |  | ✓ |
| bandwhich | Bandwidth per process and connection |  | ✓ |
| nvtop | GPU load, memory and processes (only with a GPU) |  | ✓ |
| Python 3 with pip, setuptools and wheel | The distro's Python, for apt scripts and Ansible (DevBox and Server) |  | ✓ |
| curl, jq, unzip, CA certificates | What setup itself needs |  | ✓ |
| FiraCode Nerd Font | The terminal and editor font (not on a server) | ✓ | ✓ |
| PSReadLine, PSFzf | PowerShell line editing and fzf keys | ✓ |  |
| PSWindowsUpdate | Windows Update from PowerShell | ✓ |  |
| server-motd | The login banner (Server only) | ✓ | ✓ |

**Dev (DevBox only)**

| Tool | What it is | Windows | Linux |
| --- | --- | --- | --- |
| VS Code | Editor (`EDITOR` on a DevBox), with the extensions below (on Linux, only with a desktop) | ✓ | ✓ |
| gh | GitHub CLI | ✓ | ✓ |
| gitleaks | Blocks commits that contain secrets | ✓ | ✓ |
| GParted | Disk partition editor (only with a desktop) |  | ✓ |
| DiskGenius | Disk partition editor (proprietary, with a free edition) | ✓ |  |
| WizTree | Shows what fills a drive, as a list and a map (proprietary; free for personal use only) | ✓ |  |
| HxD | Hex editor for files, disks and memory (proprietary, free) | ✓ |  |
| VeraCrypt | Opens and makes encrypted drives and files (on Linux, only with a desktop) | ✓ | ✓ |
| cryptsetup | Opens encrypted drives, VeraCrypt's too, from the command line ([how](#open-a-veracrypt-drive)) |  | ✓ |
| tree | Prints a folder and what's in it as a tree |  | ✓ |
| prek | Git hooks from `.pre-commit-config.yaml` | ✓ | ✓ |
| ShellCheck | Shell script linter | ✓ | ✓ |
| Pester, PSScriptAnalyzer | PowerShell test runner and linter | ✓ | ✓ |
| bats | Shell test runner; Windows runs it through WSL |  | ✓ |
| PowerShell 7 | The Windows shell, on Linux too |  | ✓ |
| Python headers | `python3-dev`, for building Python packages |  | ✓ |

**Infrastructure (a DevBox that said yes)**

Setup asks once and keeps the answer in the startup file. To change it, run setup again with `--infrastructure` or `--no-infrastructure` (`-Infrastructure` or `-NoInfrastructure` on Windows); a no leaves tools that are already installed in place. A DevBox set up before the question existed counts as yes.

| Tool | What it is | Windows | Linux |
| --- | --- | --- | --- |
| kubectl, Helm, k9s | Kubernetes CLI, package manager and TUI | ✓ | ✓ |
| Docker CLI | Containers | ✓ | ✓ |
| OpenTofu | Infrastructure as code | ✓ | ✓ |
| sops, age (with age-keygen) | Encrypted secrets files | ✓ | ✓ |
| Ansible | `ansible-core`; Windows runs it through WSL |  | ✓ |

VS Code extensions: Python, Ruff, PowerShell, ShellCheck, YAML, Even Better TOML, EditorConfig, Remote - SSH and Remote - WSL (Windows only). With the infrastructure tools: OpenTofu, HCL, Ansible, Container Tools and Kubernetes.

## Open a VeraCrypt drive

**With VeraCrypt** (Windows, or Linux with a desktop): open the app, pick a slot, choose **Select Device** or **Select File**, then **Mount**.

**With cryptsetup** (a Linux DevBox without a desktop). Find the drive with `lsblk`; here it is `/dev/sdb1`:

```sh
sudo cryptsetup open --type tcrypt --veracrypt /dev/sdb1 vault    # asks for the password
sudo mkdir -p /mnt/vault
sudo mount /dev/mapper/vault /mnt/vault
```

When you are done:

```sh
sudo umount /mnt/vault
sudo cryptsetup close vault
```

A file container works the same way: give its path instead of `/dev/sdb1`. Add `--veracrypt-query-pim` if you set a PIM, `--key-file <file>` for a keyfile, and `--tcrypt-hidden` for a hidden volume. In WSL, Windows has to hand the drive over first (`wsl --mount`, or usbipd for a USB stick), so opening it in VeraCrypt on Windows is easier.
