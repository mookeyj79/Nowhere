# Vendor signing keys are pinned by fingerprint, and a bad key skips one tool

ADR 0007 pinned each vendor's apt signing key by the sha256 of its key file, and stopped bootstrap on a mismatch. In December 2026 Kubernetes extended the expiry of its key. The key was the same but the file was not, so bootstrap failed on every new Linux DevBox, before the pinned tools and the shell profile were set up.

- **Pins are fingerprints.** `signer.fingerprints` in `shared/tools.json` lists the primary keys a vendor's file may hold. Every key in the file must be listed, but not every listed key must be in the file. Renewals and dropped old keys pass; a new or extra key does not. `bootstrap/lib/signer.sh` does the check with gpg, which bootstrap installs when it is missing.
- **Only checked keys reach apt.** The keyring is exported by gpg from the keys it checked, not copied from the download, because gpg and apt can read an odd file differently.
- **A bad key skips one tool.** A key that does not match, or cannot be downloaded, leaves that tool and its repository out (and PowerShell's modules with it). Bootstrap sets up the rest, then exits 1 with both fingerprints. Every other failure still stops it.
- **Installed repositories are refreshed.** `update-system` and bootstrap bring every vendor repository Nowhere added up to date before they use apt (`bootstrap/lib/apt-repo.sh`): the vendor's current key, once it passes the check, and the address the manifest gives now. Without this a machine would keep the key it was set up with until it expired. A key that does not pass is reported and the old one kept. Repositories the owner added are never touched. The keys are downloaded on every run, since that is the only way to see a renewal.
- **One release may have its own key.** Microsoft signs its Debian 13 and Ubuntu 26.04 repositories with a key it introduced in 2025, but Ubuntu 24.04's and VS Code's with the older one. `signer.releases` gives a distro codename its own key, so each repository trusts only the key that signs it.
- **A weekly check looks first.** `scripts/check-signing-keys.sh`, run by CI, resolves every vendor repository for Debian 13, Ubuntu 24.04 and Ubuntu 26.04. It fails when a live key is not pinned, when none can sign for another 30 days, or when the repository is signed by some other key. It never changes a pin: a script cannot tell a vendor's new key from an attacker's, so a person checks the new fingerprint against what the vendor published.

Release binaries keep their sha256 pins, since a published release file should never change.

## Considered

- **Fetching the expected hash from the vendor.** It would come from the same server as the key, so whoever could replace one could replace both.
- **Keeping the file hash and updating it at each renewal.** Every renewal would break bootstrap until someone did.
- **Trusting whatever HTTPS serves.** That is what most vendors' instructions do. A swapped key would be accepted without a word.
