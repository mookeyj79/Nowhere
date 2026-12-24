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

They work on the one-line install too, after the role.

A DevBox is asked about the infrastructure tools once, and the answer is kept in the startup file. With nobody to ask, it's a no. A no leaves tools that are already installed in place.

| Variable | |
| --- | --- |
| `NOWHERE_DIR` | Where the one-line install puts Nowhere, instead of `~/.nowhere` |
| `NOWHERE_GUI` | `1` or `0`: this Linux machine has a desktop, or not. Export it in `local.zsh` so `update-system` agrees |
| `NOWHERE_GPU` | `1` or `0`: it has a graphics card, or not |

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
- **The vendor's own apt repository**, for gh, VS Code and PowerShell, and for kubectl and the Docker CLI with the infrastructure tools. Each is added as `/etc/apt/sources.list.d/nowhere-<tool>.sources`, with a signing key that must match a fingerprint in `tools.json`. `update-system` renews the keys.
- **The maker's release page**, for Starship, eza and others, into `~/.local/bin`. Each is one version, and its download must match a checksum in `tools.json`.
- **uv**, through its maker's installer, and through uv the default Python and the tools that come as Python packages.

**Windows:** winget, for every user of the machine, and uv as on Linux. Run setup from an elevated PowerShell, so the elevated `Update-System` can upgrade what it installs. When a machine-wide install isn't possible, the tool is installed for you alone, with a warning ([ADR 0017](adr/0017-winget-installs-machine-wide.md)).

## When something is already there

- **Your `~/.zshrc` or PowerShell profile** is backed up beside the new one, and uninstall puts it back.
- **The distro's own package** of a vendor tool (`kubernetes-client`, `docker.io`, `docker-cli`) stays, and setup says so. Remove it and run setup again to switch.
- **A vendor's repository you added yourself** is used as it is.
- **Your `init.lua`, `init.vim` or `.screenrc`** is left alone. Setup prints the line that would load Nowhere's settings.
- **Your locale** stays when it is a UTF-8 one. Otherwise it becomes `C.UTF-8`, which the prompt's icons need. The timezone is never touched.

## When something fails

Setup stops at a step that failed and names it. Fix the problem and run setup again: it carries on from what is there.

One failure doesn't stop it: a vendor's signing key that can't be downloaded, or that has another fingerprint. Only that tool is skipped, and setup gives the reason at the end. If the vendor has announced a new key, add its fingerprint to `tools.json` ([ADR 0026](adr/0026-signing-keys-are-pinned-by-fingerprint.md)).

Windows Server 2022 and older have no winget. Setup names the tools to install by hand and does the rest.

If a tool goes missing later, the shell still starts, and prints one line saying to run setup.

## Uninstall

```sh
bash ~/.nowhere/setup/linux/uninstall.sh
```

```powershell
pwsh -File ~/.nowhere/setup/windows/uninstall.ps1
```

It says what it will do and asks first. Your startup file, your settings and, on Linux, your login shell go back to how they were, and the apt repositories are removed. The programs stay, since you may use them by now: it says which they are.
