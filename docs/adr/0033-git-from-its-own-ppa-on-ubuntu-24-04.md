# git comes from its own PPA on an Ubuntu 24.04 DevBox

gh 2.108 logs in with tokens that expire, and tells git not to cache them. That needs git 2.46. Ubuntu 24.04, and Linux Mint 22 with it, stays on git 2.43, so every pull and push over HTTPS prints a warning, and a credential cache can hand git a stale token. ADR 0007 keeps the core apt tools on the distro's packages; this is the exception.

- **Only where it's needed.** The Git project's PPA (`ppa:git-core/ppa`) is added on a DevBox, the only role with gh, and on Ubuntu 24.04's release. Debian 13 and Ubuntu 26.04 have a new enough git. A Server keeps the distro's.
- **It upgrades what is there.** Every other vendor package is left alone once the tool is installed, but git always is: Nowhere is cloned with it. `upgrades` in `aptRepo` says where the vendor's package takes over. Once the repository is there, `update-system` upgrades git with everything else.
- **A bad key leaves the distro's git.** Setup reports it, as for any vendor (ADR 0026), but git is never left out.
- **Launchpad's key comes from Ubuntu's keyserver**, pinned by the fingerprint Launchpad gives for the PPA.

The cost is that git moves to each new version there, instead of getting only security fixes.

## Considered

- **The PPA on every Ubuntu machine.** Servers would trust one more repository for nothing.
- **`gh auth login --no-expiring`.** It stops the warning by going back to a token that stays valid until someone revokes it.
- **Leaving the warning.** It comes with every pull and push, and `update-system` can't make it go away.
