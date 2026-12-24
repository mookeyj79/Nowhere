# Nowhere

One shell that feels the same on every machine: ZSH on Linux, PowerShell on Windows.

## Language

**Role**:
What a machine is for: DevBox, User or Server, on Windows or Linux. Six roles in all.
_Avoid_: machine type, profile type

**Core**:
The layer of tools, aliases and keybindings shared by every role.
_Avoid_: base, common

**Dev layer**:
What a DevBox adds on top of the core; User machines and Servers do not load it.
_Avoid_: extras, dev tools

**Infrastructure tools**:
The part of the dev tools for Kubernetes, containers, OpenTofu, secrets files and Ansible, which a DevBox has only if its owner said yes.
_Avoid_: homelab tools, ops layer

**Setup**:
The script that readies a machine for its role, and can be run again any time. Its list of steps is the whole install.
_Avoid_: bootstrap, installer (that's the one-line download that runs it)

**Step**:
One part of setup, in one file, named for what it does to the machine.
_Avoid_: phase, stage, module

**Tool list**:
What Nowhere installs, where each tool comes from and which version. A machine gets the part that fits its role.
_Avoid_: manifest, install plan, lockfile

**Pinned tool**:
A tool the tool list names one exact version of. Setup and `update-system` bring it to that version, never past it.
_Avoid_: pins, locked tool

**Core tools**:
The few tools the shell leans on at startup (prompt, completions, `cd`, listing, git). Any one missing gives the single "run setup" hint.
_Avoid_: required tools, hint list

**Local override**:
The per-machine file, kept outside the repo, holding values that differ on one machine, such as paths, a WSL distro or a token. Never committed; the repo ships only an `.example` of it.
_Avoid_: local config, env file

**Self-update**:
Bringing Nowhere's own clone to the latest version, which `update-system` does first, and only when it is run. A clone with its owner's own work, or on another branch or commit, is left alone.
_Avoid_: auto-update, upgrade

**Update module**:
One file in `~/.config/nowhere/update.d/` that keeps one of a machine's own tools current, which `update-system` runs after its own steps. It checks for a newer version itself and answers with its exit code. Nowhere ships none.
_Avoid_: update hook, plugin, extra

**Default colors**:
Nowhere's only colors: every color it sets is one of the terminal's sixteen, by name, so the shell follows whatever scheme the terminal has. Nowhere applies no theme (ADR 0019).
_Avoid_: stock colors, base theme

**Startup file**:
The few-line file your shell reads first (`$PROFILE`, `~/.zshrc`). It sets the role and loads Nowhere from the clone.
_Avoid_: stub, shim, wrapper

**conf.d**:
The numbered directory of small profile files (`core/conf.d`, `dev/conf.d`) that a shell's profile sources in one merged filename order. The same numbering on PowerShell and ZSH.
_Avoid_: profile.d, includes

**Parity list**:
`tests/parity.txt`, the single list of core command names and key behaviours (tool guards, role gating, `EDITOR` defaults, the local override, missing-tool silence) that both the Pester and zsh suites read, so every role is checked against one definition of "feels the same".
_Avoid_: scenario copy, mirror tests

**Server MOTD**:
The `server-motd` login banner, installed by setup and shown on Servers only. Nowhere's profile or the Linux `update-motd.d` hook is its single owner; its own `install-profile` and `uninstall-profile` are not used.
_Avoid_: banner script, motd profile

## Relationships

- A **role** is one of six; it decides which layers load (**core** always, **dev layer** on a DevBox only) and whether the **Server MOTD** shows.
- **Setup** runs its **steps** in order: they install from the **tool list**, then write the **startup file** and the **local override**. The startup file sets the role.
- `update-system` starts with the **self-update**, runs the **steps** that install **pinned tools** again, then the machine's **update modules**.
- The **parity list** is how the shells are proven to agree on **core**.
