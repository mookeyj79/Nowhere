# Commands

The same names work in ZSH and PowerShell. A command for a tool exists only when that tool is installed. Type `aliases` to list what a machine has.

## Every machine

| Command | Does |
| --- | --- |
| `update-system` | Updates everything ([details](update-system.md)) |
| `reload` | Loads your shell settings again |
| `editp` | Opens Nowhere's folder in your editor |
| `aliases [pattern]` | Lists the aliases |
| `goto [name]` | Jumps to a bookmarked folder; alone, lists the bookmarks. [Add your own](settings.md#goto-bookmarks) |
| `z <part of a name>` | Jumps to a folder you've been to |
| `mkcd <dir>` | Makes a folder and goes into it |
| `..` to `.....` | Goes up one to four folders |
| `ll`, `la`, `lt` | Lists files: long, with hidden ones, as a tree |
| `extract <archive>` | Unpacks any common archive |
| `copypath [path]`, `copyfile <file>` | Puts a path, or a file's contents, on the clipboard, over SSH too |
| `gcl <url>` | Clones a git repo and goes into it |
| `wget <url>` | Downloads a file, also where the real wget is missing |

**Git:** `gst` status, `gd` diff, `ga` add, `gc` commit, `gp` push, `gl` pull, `gco` checkout, `gsw` switch, `glog` history as a graph, and more. The full list is in [`30-aliases.zsh`](../zsh/core/conf.d/30-aliases.zsh).

**Python environments, through uv:** `mkvirtualenv`, `workon`, `lsvirtualenv`, `rmvirtualenv`, `cdvirtualenv`, `seedvenv`, `pipinstall`, and `activate` for a project's own `.venv`.

**Keys:** Up and Down search your history for what you've typed. Ctrl+R searches all of it, Ctrl+T finds files, and Alt+C finds folders. Esc Esc puts `sudo` in front of the line. In ZSH, aliases work right after `sudo` too (`sudo bat`, `sudo ll`), but not after an option (`sudo -u name bat`). Ctrl+X Ctrl+E opens the line in your editor.

## DevBox, with the infrastructure tools

`k` and `kgp`, `kgs`, `kl`... for kubectl, `kns` to switch namespace, `dc`, `dcup`, `dcdn`... for Docker Compose, `toi`, `topl`, `toa` for OpenTofu. On Windows, `ansible` and its commands run through WSL, so set that WSL distro up as a Linux DevBox too.
