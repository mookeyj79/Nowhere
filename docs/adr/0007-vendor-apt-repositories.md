# Dev tools the distro does not package come from their vendors' apt repositories

Bootstrap on Linux Mint 22 failed at `kubernetes-client`: that package, like `docker-cli`, exists only in Debian. Ubuntu 24.04, and Mint with it, ships neither, and `code` is in no distro at all. Debian's own `gh`, `kubernetes-client` and `docker-cli` also trail upstream by a long way.

The supported Linux distros are Debian 13+, Ubuntu 24.04+ and Linux Mint 22+ (LMDE included). For kubectl, docker (`docker-ce-cli`), gh and code, bootstrap now adds the vendor's apt repository on every one of them (pkgs.k8s.io, download.docker.com, cli.github.com, packages.microsoft.com) and installs the package from it. This is the `aptRepo` block in `shared/tools.json`:

- The signing key is sha256-pinned in the manifest, the way release binaries are, and goes in `/etc/apt/keyrings/nowhere-<tool>.{asc,gpg}`. A key that does not match stops bootstrap before apt sees it. When a vendor rotates its key, bootstrap fails until the pin is updated. (Superseded by [ADR 0026](0026-signing-keys-are-pinned-by-fingerprint.md): keys are pinned by fingerprint, and a mismatch skips one tool.)
- The source is a deb822 file, `/etc/apt/sources.list.d/nowhere-<tool>.sources`, with `Signed-By` set to that key alone.
- Vendors publish per distro family, not per derivative. The plan reads `/etc/os-release`: `UBUNTU_CODENAME` means ubuntu (Ubuntu and Mint), and otherwise a Debian-family ID means debian with `DEBIAN_CODENAME` or `VERSION_CODENAME` (Debian and LMDE). On any other distro, bootstrap stops at the first repository tool.
- kubectl's repository is per Kubernetes minor release (`version` in the block, currently 1.37). Moving to a new minor means changing the pin.
- If a distro package of the same tool is installed (`kubernetes-client`, `docker-cli`, `docker.io`), bootstrap keeps it and does not add the repository. It never removes anything: removing `docker-cli` would also take `docker.io`, which is the engine.
- If another sources file already lists the repository's URI, the owner's setup is kept. apt refuses two entries for one URI with different keys.

Tools installed from pinned release binaries (starship, carapace, gitleaks, eza, hexyl, helm, terraform, tofu) stay that way. They already install the same pinned version on every supported distro, and a vendor repository would trade that pin for "whatever is latest". The core apt tools stay on the distro's packages, since every supported distro ships them.
