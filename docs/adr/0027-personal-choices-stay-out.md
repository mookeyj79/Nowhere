# Personal choices stay out of Nowhere

Supersedes [ADR 0024](0024-bootstrap-sets-timezone-and-locale.md). Amends [ADR 0011](0011-clone-at-dot-nowhere.md), [ADR 0012](0012-nowhere-configures-the-tools-it-installs.md) and [ADR 0019](0019-nowhere-does-no-theming.md).

Nowhere is meant for strangers to install, and nobody installs an environment they don't trust. Yet the owner's own choices kept landing in it: every machine was set to Central time, git was told to rebase, and VS Code got a Notepad++ keymap.

Nowhere holds what a stranger would expect from "a nice shell, the same everywhere": the shell, the prompt, aliases, command-line tools, and what those need to work. Anything that reflects its owner's location, taste, hardware or workflow stays out, and so does anything in doubt.

## What left

- **The timezone and language.** Nowhere only makes sure that some UTF-8 locale is the default, since the prompt's icons need one, and leaves any other alone.
- **Git's settings.** The aliases stay. The `[include]` older versions put in `~/.gitconfig` now names a file that is gone, which git ignores.
- **Five VS Code extensions** and two editor settings. The ones left are for the languages and tools Nowhere installs, and the font.
- **`goto pr`**, a bookmark for one person's folder.
- **gitleaks and the commit hook** on machines that never commit to Nowhere. gitleaks is a DevBox tool, and the hook is turned on by hand in a clone you commit from.
- **Repairs for machines set up by older versions:** the theme script's cleanup, and the move from `~/Nowhere` to `~/.nowhere`.

## Exceptions

GParted and DiskGenius are on a DevBox because the owner chose to have them there, though a disk editor isn't part of a shell and DiskGenius is proprietary. WizTree, also proprietary and free only for personal use, joined them later the same way, though gdu already shows what fills a drive. VeraCrypt followed, to open the owner's encrypted drives on any DevBox. HxD, a proprietary but free hex editor for Windows, came last: hexyl, which every machine has, only shows a file and can't edit it. They are not a precedent.

VeraCrypt has no apt repository, only a `.deb` for each distro release, so `tools.json` gained the `deb` source: pinned by version and checksum, as downloads are, but installed through apt, which brings its dependencies and menu entry. The AppImage would have fit the existing `release` source, but has neither. `cryptsetup`, which opens the same drives from the command line, goes on every Linux DevBox, since one without a desktop doesn't get VeraCrypt.
