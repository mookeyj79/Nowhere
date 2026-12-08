# Nowhere

A personal shell environment: one setup that feels the same on every machine I log into.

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

**Shared**:
Files that are not tied to any shell and serve both PowerShell and ZSH, such as the prompt config and the tool manifest.
_Avoid_: common, global

**Bootstrap**:
The re-runnable per-OS script that readies a fresh machine for its role.
_Avoid_: installer, setup script

**Manifest**:
A pinned list of what bootstrap installs: tools, PowerShell modules or ZSH plugins.
_Avoid_: lockfile, requirements

**Install plan**:
What the manifests ask for on one role, as a list of actions (an apt or winget package, the uv installer, a release binary, a uv tool, a plugin or module at its pin). Computed by `bootstrap/lib/plan.sh` or `Plan.ps1` from the files alone; it installs nothing.
_Avoid_: install list, resolved manifest

**Pins**:
Bringing a machine to every pin in its install plan and leaving what is already there alone (`bootstrap/lib/pins.sh`, `Sync-Pins.ps1`). Bootstrap runs it strictly (stop at the first failure); `update` runs it leniently (report, carry on).
_Avoid_: sync, reconcile step, upgrade

**Core tools**:
`shared/core-tools.txt`, the few core tools the profile leans on at startup (prompt, completions, `cd`, listing, git). Any one missing gives the single "run bootstrap" hint.
_Avoid_: required tools, hint list

**Local override**:
The per-machine file, kept outside the repo, holding values that differ on one machine, such as paths, a WSL distro or a token. Never committed; the repo ships only an `.example` of it.
_Avoid_: local config, env file

**Update module**:
One file in `~/.config/nowhere/update.d/` that keeps one of a machine's own tools current, which `update` runs after its own steps. It checks for a newer version itself and answers with its exit code. Nowhere ships none.
_Avoid_: update hook, plugin, extra

**Default colors**:
How Nowhere looks with no theme applied: every color is one of the terminal's sixteen, by name, so the shell follows whatever scheme the terminal has. What bootstrap gives and what the theme script returns to.
_Avoid_: no theme, stock colors, base theme

**Theme**:
A named color scheme in exactly one variant, such as `catppuccin-mocha`, `tokyo-night-storm` or `inglenook-night`, that the theme script can apply to the tools Nowhere installs. Light and dark versions are separate themes.
_Avoid_: flavour, colorscheme, variant

**Theme script**:
The per-OS script, separate from bootstrap, that applies a theme or returns to the default colors. Only the user runs it; bootstrap and `update` never do.
_Avoid_: theme installer, theme picker

**Port**:
A theme project's own files for one tool, such as Catppuccin's fzf colors, fetched by the theme script at a pinned commit when a theme is applied. Never kept in the repo.
_Avoid_: upstream theme, official theme

**Fallback**:
Nowhere's own template for one tool, filled from a theme's published palette, used when that theme has no port for the tool.
_Avoid_: generated theme, custom port

**Theme file**:
The optional per-machine file, kept outside the repo next to the local override, that sets the shell's colors for an applied theme. Sourced after every conf.d file, so its values win. Written by the theme script and removed when it returns to the default colors; bootstrap and `update` never create one.
_Avoid_: theme, color config

**Stub**:
The few-line file at a shell's own startup path (`$PROFILE`, `~/.zshrc`) that sources the profile from the repo clone.
_Avoid_: shim, wrapper

**conf.d**:
The numbered directory of small profile files (`core/conf.d`, `dev/conf.d`) that a shell's profile sources in one merged filename order. The same numbering on PowerShell and ZSH.
_Avoid_: profile.d, includes

**Parity list**:
`tests/parity.txt`, the single list of core command names and key behaviours (tool guards, role gating, `EDITOR` defaults, the local override, the theme file, missing-tool silence) that both the Pester and zsh suites read, so every role is checked against one definition of "feels the same".
_Avoid_: scenario copy, mirror tests

**Server MOTD**:
The `server-motd` login banner, installed by bootstrap and shown on Servers only. Nowhere's profile or the Linux `update-motd.d` hook is its single owner; its own `install-profile` and `uninstall-profile` are not used.
_Avoid_: banner script, motd profile

## Relationships

- A **role** is one of six; it decides which layers load (**core** always, **dev layer** on a DevBox only) and whether the **Server MOTD** shows.
- **Bootstrap** installs from a **manifest**, writes the **stub** and seeds the **local override**; the stub sets the role.
- The **install plan** is read from the **manifests** for a **role**; **pins** apply it, from bootstrap and from `update`.
- `update` runs the machine's **update modules** after the **pins**.
- The **parity list** is how the shells are proven to agree on **core**.
- The **theme script** applies one **theme** at a time by writing the **theme file** from each tool's **port**, or its **fallback** where there is no port; with none applied, a machine has the **default colors**.
