# Setup shows what it will do, and asks first

Setup used to start installing with sudo as soon as it was run. Someone trying Nowhere for the first time had to read the scripts, or trust them.

Setup now prints a summary before it changes anything: every tool that is missing and where it comes from, every file it changes, and how to undo it. Then it asks. `--preview` stops after the summary, and `--yes` skips the question (`-Preview` and `-Yes` on Windows). `uninstall.sh` and `uninstall.ps1` put your own startup file, settings and login shell back.

- **With nobody to ask and no `--yes`, setup stops.** Scripts that run it unattended must add `--yes`.
- **The summary comes from the tool list**, the same one the steps install from, so it can't promise something else.
- **The one-line install puts git and jq on the machine before it asks.** git downloads Nowhere, and jq reads the tool list.
- **Uninstall leaves the programs.** You may use them by now, and setup can't tell which ones you'd have installed anyway. It lists them.
- **Uninstall renames the local override** to `local.zsh.old` or `local.ps1.old`. It holds your own settings and tokens, but other tools take the file as the sign that Nowhere is here.
