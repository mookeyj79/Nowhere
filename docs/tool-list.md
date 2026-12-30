# The tool list

`tools.json` says what Nowhere installs. `zsh/plugins.json` and `powershell/modules.json` do the same for zsh plugins and PowerShell modules. Setup and `update-system` both read them, so changing a line here is how you add, drop or upgrade a tool.

To see what a machine gets, without installing anything:

```sh
bash setup/linux/helpers/tool-list.sh devbox     # or: user, server
```

```powershell
. ./setup/windows/helpers/tool-list.ps1; Get-NowhereToolList -Role devbox -RepoRoot . | Format-Table
```

## Which machines get a tool

| Key | Meaning |
| --- | --- |
| `layer` | `core`: every machine. `dev`: a DevBox only |
| `roles` | Only these roles, such as `["devbox", "server"]` |
| `group: "infrastructure"` | Only on a DevBox that said yes to the infrastructure tools |
| `gui: true` | On Linux, only with a desktop. WSL counts as having none. Set `NOWHERE_GUI=1` or `0` to decide yourself |
| `gpu: true` | Only with an NVIDIA, AMD or Intel graphics card. Set `NOWHERE_GPU=1` or `0` to decide yourself |
| `platforms` | `linux` or `windows`, for `uvTools` and modules |

## Where a tool comes from

| Key | Source |
| --- | --- |
| `packages.winget` | winget, on Windows |
| `packages.apt` | Your distro's apt package, on Linux |
| `packages.apt` with `aptRepo` | The vendor's own apt repository, on Linux |
| `release` | A file downloaded from the maker's release page, on Linux |
| `deb` | A package file downloaded from the maker's release page, on Linux, installed through apt |
| `installer: "astral"` | uv's own installer |

A tool with no key for a system isn't installed there.

### `release`: a downloaded tool

Used when no distro packages the tool, or only an old version.

| Key | Meaning |
| --- | --- |
| `version` | The one version to install |
| `url` | Where it is. `{version}` and `{arch}` are filled in |
| `sha256` | The checksum the download must have, for `x64` and `arm64`. From the maker's checksums file, or worked out from the download when there is none (bandwhich, age) |
| `arch` | What the maker calls `x64` and `arm64`, when it uses other names |
| `archive` | `tar.gz` (the default), `zip`, or `none` for a plain program |
| `member` | Where the program is inside the archive. The default is the tool's name |
| `versionArgs` | What to pass so it prints its version. The default is `version` |
| `caps` | Rights the program needs to run without sudo, granted with `setcap`. bandwhich needs them to see network traffic |

### `deb`: a downloaded package file

Used when the maker has no apt repository, only a `.deb` for each distro release (VeraCrypt).

| Key | Meaning |
| --- | --- |
| `version` | The version to install. `update-system` upgrades an older one; a newer one stays |
| `package` | The package's name in apt |
| `url` | Where it is. `{version}`, `{release}` and `{arch}` are filled in |
| `arch` | What the maker calls `x64` and `arm64`, when it uses other names |
| `releases` | For each distro release, by codename: the `name` the maker gives it, and the `sha256` for `x64` and `arm64`. On a release or chip that isn't here, the tool is left out |

### `aptRepo`: a vendor's apt repository

| Key | Meaning |
| --- | --- |
| `signer` | The `url` of the vendor's signing key, and the `fingerprints` it may have. A key with any other fingerprint is refused ([ADR 0026](adr/0026-signing-keys-are-pinned-by-fingerprint.md)). `releases` names another key for one distro release |
| `uris`, `suites`, `components` | The repository, as apt writes it. `{distro}`, `{codename}` and `{version}` are filled in |
| `version` | Fills in `{version}` |
| `noArch` | Chips the vendor has no package for, by distro. The tool is left out there |
| `replaces` | The distro's own packages of the tool. If you have one, it stays and the vendor's isn't installed |
| `upgrades` | The vendor's package takes over from the distro's, which is too old, on these `roles` and distro `codenames` only. Anywhere else the tool is the distro's package (git, [ADR 0033](adr/0033-git-from-its-own-ppa-on-ubuntu-24-04.md)) |
| `debconf` | Answers to questions the package would ask while installing |

## The rest of the file

- **`font`**: the font with the prompt's icons: its version, download, checksum, which `files` of it to install, and the `size` for terminals that need one.
- **`python`**: the Python version uv installs as the default `python` and `python3`.
- **`uvTools`**: tools that come as Python packages, at a `version`, or at one commit of a git `source`.

`skipPublisherCheck` in `modules.json` lets a module replace one that Windows ships with another publisher's signature (Pester).

## Adding a tool

1. Add its line to `tools.json`. On Linux, prefer the distro's package, then the vendor's repository, then a download (`release`, or `deb` when there is only a package file).
2. If the shell should notice when it's missing, add its name to `config/core-tools.txt`.
3. Run the tests (`bash tests/zsh/run.sh`): they check that every version and checksum is there.
