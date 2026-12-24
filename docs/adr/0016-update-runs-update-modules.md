# `update` runs the machine's own update modules

`update` keeps current what Nowhere installs: apt and its vendor repositories, Flatpak, Snap and winget, and the pins. A machine also has tools its owner installed outside all of those: a vendor's install script, a `.deb` or tarball from a release page, a source build. Nothing updates them, and Nowhere can't know about them: they're not on every machine, so by the rule in the README they don't belong in Nowhere.

So `update` runs **update modules**: each one is a file in `~/.config/nowhere/update.d/` that keeps one tool current. Linux runs the executable files there; Windows runs the `.ps1` files, each in its own `pwsh`. Both run them in name order, after the uv step and before disk cleanup (Windows' step is `Modules`, in every role's bare run, and `-Modules` alone), and print one line per module:

```
[*] Updating Rust...done.
[*] Updating TorGuard...Already latest.
```

The name is the file name, less `.sh` or `.ps1`. The module does the work, the runner only reports it:

- **The module checks for a newer version itself** and downloads or installs only when there is one. Only it knows where the tool's version lives.
- **Its exit code is the answer**: 0 updated, 100 already the latest, 101 not installed, anything else failed. 100 and 101 are far from the small codes tools fail with, so a failing installer isn't mistaken for "nothing to do".
- **Its output is hidden** unless it fails. Then the end of it is printed under the module's line ([ADR 0032](0032-output-is-short-and-logged.md)), the other modules still run, and `update` exits non-zero, like any other failed step.

Modules run as the user who runs `update`. On Linux they get no stdin and call `sudo` themselves (apt's step has usually just cached the password); on Windows `Update-System` is already elevated. A file that isn't executable is skipped on Linux, so a module folder can keep a shared library beside its modules. This is unlike `update` itself, which the zsh function runs through `bash`, so the entry point works even in a clone that has lost its execute bits.

Nowhere ships no modules, and a machine without the folder runs `update` as before.

## Considered options

- **A separate `update-personal` command.** It works, but it's one more name to remember, and forgetting is the problem.
- **Pinning the tools in Nowhere.** Pins never move past their version, and these tools are meant to follow their latest release. Most aren't for every machine either.
- **One script for every tool.** The runner can't show a line per tool, and one tool's failure is harder to place.
