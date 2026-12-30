# Setup in detail

[The README](../README.md) has the one-line install. This page is the rest: what each part does, and what happens when something is already there or goes wrong.

Setup is a list of steps, one file each, in [`setup/linux/setup.sh`](../setup/linux/setup.sh) and [`setup/windows/setup.ps1`](../setup/windows/setup.ps1). It can be run again any time: what is already right is left alone.

## Options

| Linux | Windows | |
| --- | --- | --- |
| `--preview` | `-Preview` | Show what it would do, and stop |
| `--yes` | `-Yes` | Go ahead without asking. Needed where there is nobody to ask |
| `--infrastructure` | `-Infrastructure` | DevBox: add the infrastructure tools |
| `--no-infrastructure` | `-NoInfrastructure` | DevBox: leave them out |
| `--debug` | `-Debug` | Also show what each command prints |

They work on the one-line install too, after the role.

A DevBox is asked about the infrastructure tools once, and the answer is kept in the startup file. With nobody to ask, it's a no. A no leaves tools that are already installed in place.

| Variable | |
| --- | --- |
| `NOWHERE_DIR` | Where the one-line install puts Nowhere, instead of `~/.nowhere` |
| `NOWHERE_GUI` | `1` or `0`: this Linux machine has a desktop, or not. Export it in `local.zsh` so `update-system` agrees |
| `NOWHERE_GPU` | `1` or `0`: it has a graphics card, or not |

## What it prints

One line for each thing it installs or changes, and one for a step with nothing to do. `[*]` is progress, `[!]` is worth knowing, `[X]` failed, `[?]` waits for you, and `[D]` is detail that only `--debug` shows. The colors are your terminal's own; set `NO_COLOR` to turn them off.

The last line of a run says where its log is. What each command printed is in there, and only you can read it: `~/.local/state/nowhere/install.log` on Linux, `%LOCALAPPDATA%\nowhere\install.log` on Windows. Each run adds to it. At 5 MB it becomes `install.log.1`, and the last five are kept. Your answers are never logged.

On Linux setup asks for your `sudo` password once, after you say yes, and keeps `sudo` active until it ends. The one-line install asks sooner when it has to install git or jq first.

## From a clone

Clone the repo anywhere, or copy the folder from another machine, then:

```sh
bash setup/linux/setup.sh devbox              # or: user, server
```

```powershell
pwsh -File setup/windows/setup.ps1 devbox     # or: user, server
```

## Where tools come from

**Linux**

- **Your distro's apt packages**, for most tools. On a DevBox or Server that includes Python's own packages (`python3`, `pip`, `setuptools`, `wheel`, and `python3-dev` on a DevBox), for system scripts and Ansible. `python3` in your shell is still uv's.
- **The vendor's own apt repository**, for gh, VS Code and PowerShell, and for kubectl and the Docker CLI with the infrastructure tools. On an Ubuntu 24.04 or Linux Mint 22 DevBox git too, since the distro's is too old for gh. Each is added as `/etc/apt/sources.list.d/nowhere-<tool>.sources`, with a signing key that must match a fingerprint in `tools.json`. `update-system` renews the keys.
- **The maker's release page**, for Starship, eza and others, into `~/.local/bin`. Each is one version, and its download must match a checksum in `tools.json`. VeraCrypt comes from there too, as a package file that apt installs.
- **uv**, through its maker's installer, and through uv the default Python and the tools that come as Python packages.

**Windows:** winget, for every user of the machine, and uv as on Linux. Run setup from an elevated PowerShell, so the elevated `Update-System` can upgrade what it installs. When a machine-wide install isn't possible, the tool is installed for you alone, with a warning.

## When something is already there

- **Your `~/.zshrc` or PowerShell profile** is backed up beside the new one, and uninstall puts it back.
- **The distro's own package** of a vendor tool (`kubernetes-client`, `docker.io`, `docker-cli`) stays, and setup says so. To switch to the vendor's, remove it and run setup again.
- **A vendor's repository you added yourself** is used as it is.
- **Your `init.lua`, `init.vim`, `.screenrc` or `tmux.conf`** is left alone, and setup says so. [Settings](settings.md#a-file-of-your-own) has the line that loads Nowhere's.
- **Your locale** stays when it is a UTF-8 one. Otherwise it becomes `C.UTF-8`, which the prompt's icons need. The timezone is never touched.

## When something fails

Setup stops at a step that failed and names it. The end of the failed command's output is on screen, and all of it is in the log. Fix the problem and run setup again: it carries on from what is there.

A VS Code extension that can't be installed, or a login shell that can't be changed, is only a warning.

One more failure doesn't stop it: a vendor's signing key that can't be downloaded, or that has another fingerprint. Only that tool is skipped, and setup gives the reason at the end. If the vendor has announced a new key, add its fingerprint to `tools.json`.

Windows Server 2022 and older have no winget. The one-line install needs PowerShell 7 and git there already, so install those two by hand first. Setup names the tools it could not install and does the rest. Install App Installer (or run `Repair-WinGetPackageManager`) and run setup again, or install the tools by hand.

If a tool goes missing later, the shell still starts, and prints one line saying to run setup.

## Uninstall

```sh
bash ~/.nowhere/setup/linux/uninstall.sh
```

```powershell
pwsh -File ~/.nowhere/setup/windows/uninstall.ps1
```

It says what it will do and asks first. `--yes` and `--debug` (`-Yes` and `-Debug`) work here too. Your startup file, your settings and, on Linux, your login shell go back to how they were, and the apt repositories are removed. The programs stay, since you may use them by now: it says which they are.
