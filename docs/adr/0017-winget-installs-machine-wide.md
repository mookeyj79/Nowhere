# winget installs machine-wide

`update` on Windows runs elevated, and an elevated winget can't upgrade a package that was installed for one user: it either skips it or installs a second copy. Bootstrap and the one-line install used winget's default scope, so on most machines the tools they installed were per-user and never moved on `update`.

So bootstrap and `install.ps1` install with `--scope machine`. That needs an elevated PowerShell for most packages. When the machine-wide install fails, because the shell isn't elevated or the package ships only a per-user installer, they warn and install for the current user instead, so a fresh machine still gets every tool. Run bootstrap from an elevated PowerShell to get them all machine-wide.

## Considered options

- **Require an elevated bootstrap.** Every tool would be machine-wide, but a non-admin run would install nothing, and the tests run bootstrap unelevated.
- **Keep the default scope and upgrade per user.** `update` would need an unelevated second pass for winget, while Windows Update and the Store step need elevation. ADR 0023 later added that pass, for the per-user packages bootstrap doesn't install.
