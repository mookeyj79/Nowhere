# A DevBox gets the tools its repos' checks run

A DevBox had prek, so a repo's `.pre-commit-config.yaml` hooks could start, and gitleaks for Nowhere's own hook, but not the linters and test runners those hooks and test suites call. On a fresh DevBox a hook that runs ShellCheck failed, or was skipped, and a repo's bats or Pester tests could not run at all: CI was the first place they ran. Bootstrap now installs four more on a DevBox:

| Tool | Linux | Windows |
| --- | --- | --- |
| ShellCheck (shell linter) | apt | winget `koalaman.shellcheck` |
| bats (shell test runner) | apt | none: a Windows DevBox runs it in its WSL distro, bootstrapped as a Linux DevBox (ADR 0014) |
| Pester (PowerShell test runner) | module, through pwsh | module |
| PSScriptAnalyzer (PowerShell linter) | module, through pwsh | module |

ShellCheck and bats follow the distro's packages, like the other apt tools: Debian 13 and Ubuntu 24.04 package both, and CI runners lint with the distro's ShellCheck too.

## Modules on Linux

`powershell/modules.json` was read only by `bootstrap.ps1`, so a Linux DevBox had `pwsh` (ADR 0014) and no modules. A module may now carry `roles` and `platforms`, as a uv tool does: no `roles` is every role, no `platforms` is both. PSReadLine, PSWindowsUpdate and PSFzf are the Windows profile's, so they say `"platforms": ["windows"]`; Pester and PSScriptAnalyzer say `"roles": ["devbox"]`.

The Linux plan (`plan.sh`) has a `module` line for each module, only where `pwsh` itself is planned: a DevBox, and not Ubuntu on arm64, where Microsoft publishes no package. `pins.sh` hands each one to `pwsh` (`bootstrap/lib/module-pin.ps1`), so bootstrap and `update` keep them at their pins on Linux too. That script uses `Install-PSResource` with an exact version range (`[x.y.z]`): pwsh 7.4+ ships it with PSGallery registered, where `Install-Module` finds no repository on a fresh Linux pwsh.

## Pester on Windows

Windows ships Pester 3.4.0 signed by another publisher, and `Install-Module` refuses to install over it without `-SkipPublisherCheck`, the flag Pester's own install guide gives. A module may carry `"skipPublisherCheck": true`; only Pester does.
