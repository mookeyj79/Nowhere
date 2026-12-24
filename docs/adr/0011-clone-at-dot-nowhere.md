# The clone lives at ~/.nowhere

Amended by [ADR 0027](0027-personal-choices-stay-out.md): the install scripts no longer move a clone from `~/Nowhere`.

The one-line installs cloned to `~/Nowhere`, a visible folder in the home directory that only bootstrap and `update` ever use. The default is now `~/.nowhere` (`~\.nowhere` on Windows). `NOWHERE_DIR` still overrides it.

When `NOWHERE_DIR` is unset, `~/.nowhere` doesn't exist and `~/Nowhere` is a git clone, `install.sh` and `install.ps1` move that clone to the new place before updating it. Bootstrap then rewrites the stub to point there. A clone anywhere else is left alone. To move one, move the folder and re-run bootstrap from it.
