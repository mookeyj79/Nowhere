# `update-system` is the only name for the updater

The updater answered to two names on each shell: `update-system` (`Update-System` in PowerShell) and a shorter `update`. The short one is gone from both. `update` says nothing about what it updates, and any project could claim it; `update-system` is Nowhere's command and says what it does. zsh's script is `core/bin/update-system`, to match. PowerShell ignores case, so `update-system` typed on either shell runs it.

ADRs before this one say `update` for the same command.

## Considered Options

- **Keep `update` as an alias.** Less to type, but then two names have to be documented, tested and kept free on every machine.
- **Print a hint from `update` for a while.** Nowhere has one user, and "command not found" is hint enough.
