# Ansible and PowerShell on a Linux DevBox

A DevBox is where the owner writes and runs Ansible, and the PowerShell profile already sends the Ansible commands to WSL, but nothing installed Ansible: the WSL distro had to be set up by hand. Bootstrap now installs `ansible-core` on a Linux DevBox, pinned by version in `tools.json` like the other uv tools, so `update` keeps it at the pin. A Windows DevBox gets it by bootstrapping its WSL distro as a Linux DevBox.

`ansible-core` rather than the `ansible` package: the full package bundles about a hundred collections at fixed versions, where a project should name the collections it needs (`ansible-galaxy collection install -r requirements.yml`). A uv tool keeps it out of every project's virtual environment, the same as `server-motd`.

Ansible's control node does not run on Windows, so a uv tool may carry `platforms`, and the Windows plan leaves out a tool whose list does not name `windows`. A tool without the field is on both, as before.

## PowerShell

A Linux DevBox also gets PowerShell 7 (`pwsh`), so the PowerShell half of Nowhere can be run and its Pester tests written there, and VS Code's PowerShell extension has a shell to use. It comes from Microsoft's apt repository for the distro and codename (`packages.microsoft.com/repos/microsoft-<distro>-<codename>-prod`), signed by the same pinned key as VS Code's, like the other vendor repositories (ADR 0007). Microsoft publishes no arm64 package for Ubuntu, so `aptRepo` may carry `noArch`, per distro family, and the plan leaves the tool out there instead of failing the bootstrap; Microsoft's tarball would be the route if that ever matters. On Windows bootstrap leaves PowerShell alone: bootstrap.ps1 runs inside it, and a winget upgrade of the running shell could break the run.
