# update-system

The one command that keeps a machine current, Nowhere included: `update-system` on Linux, `Update-System` on Windows (PowerShell ignores case, so either works there). A part that fails is reported and the rest still run; the exit status then says so. Nothing else but setup installs or upgrades anything, and tools that Nowhere names a version of never go past it.

It prints one line for each part, as [setup does](setup.md#what-it-prints). What each command printed is in `update.log`, beside setup's log; `--debug` (`-Debug`) shows it on screen too.

## Nowhere itself

First it updates Nowhere's own clone to the latest version, then does the rest with that ([ADR 0031](adr/0031-update-system-updates-nowhere-first.md)). It never happens on its own, only when you run `update-system`. At the end it says to run `reload`, and when setup has something new for this machine, it prints the command to get it. It doesn't run setup for you.

- **Your own changes are safe.** A clone with local changes or commits is left alone, and you're told there is a newer version. To get it, run `git pull` in the clone.
- **To stay on one version,** check out a commit or a branch of your own in the clone.
- **If GitHub can't be reached,** the rest still runs on the version you have, and the exit status says something failed.

A machine set up before `update-system` could do this needs `git pull` in the clone once.

## Linux

After Nowhere itself, in this order:

1. **System packages**, with apt. First the vendor repositories setup added get their current signing keys. A new kernel or library is installed, but no package is removed here.
2. **Flatpak apps and snaps**, if you have them.
3. **Nowhere's own tools**: downloads, Python tools, zsh plugins, and on a DevBox PowerShell modules. One that is missing is put back.
4. **uv**, and the newest patch of its Python.
5. **Your update modules** (below).
6. **Disk cleanup:** packages nothing needs any more, and what apt, Flatpak, snap and uv keep of old versions. Logs, Downloads and the Trash are left alone.

## Windows

Run it from an elevated PowerShell. Nowhere itself comes first in a bare run and with `-Tools`; the other switches leave it alone. Then in this order, each with a switch that runs it alone:

| Part | Switch | Runs by itself on |
| --- | --- | --- |
| Windows Update, drivers included | `-Windows` | Every machine |
| winget: apps for the whole machine, then your own | `-Winget` | Every machine with winget |
| Microsoft Store apps | `-Store` | Every machine with the Store |
| uv, its Python, Python tools and PowerShell modules | `-Tools` | Every machine |
| WSL, and the packages in it | `-WSL` | A DevBox |
| Your update modules (below) | `-Modules` | Every machine |
| Disk cleanup, and uv's cache | `-DiskCleanup` | A DevBox or User machine |

- **Your own apps** are updated as the user signed in to the desktop, without admin rights, through a short-lived scheduled task ([ADR 0023](adr/0023-update-upgrades-winget-in-both-scopes.md)). With nobody signed in, as over SSH, that part is skipped.
- **Disk cleanup** never touches Downloads, the Recycle Bin or an old Windows install.
- **`Update-PSProfile`** updates only the Python tools and PowerShell modules, and needs no admin rights.

## Update modules

An update module keeps one of your own tools current, one that nothing above reaches, such as a vendor's install script or a `.deb` from a release page ([ADR 0016](adr/0016-update-runs-update-modules.md)). Each is one file in `~/.config/nowhere/update.d/`: an executable on Linux, a `.ps1` on Windows. `update-system` runs them in name order and prints a line for each, named by the file (less `.sh` or `.ps1`): `[*] Updating Rust...done.` A module checks for a newer version itself and answers with its exit code: 0 updated (`done.`), 100 already the latest (`Already latest.`), 101 not installed (`Not installed.`), anything else failed, which shows the end of its output and makes `update-system` exit non-zero. All of its output is in `update.log`. It runs as you, and on Linux calls `sudo` itself when it needs to. Nowhere ships none.
