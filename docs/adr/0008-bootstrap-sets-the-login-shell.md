# Bootstrap sets the login shell

ADR 0004 put the switch to zsh in `install.sh` only, so that bootstrap's sandbox would never touch the account. On the first Linux Mint install, bootstrap was run from a clone, as the README's by-hand route says. Every tool and the stub went in, but the terminal kept opening bash, so none of it showed.

Bootstrap now makes zsh the login shell as its last step (`sudo chsh -s <zsh> <user>`), only when the shell isn't zsh already. `install.sh` no longer does it, since it runs bootstrap anyway. The sandbox puts fake `chsh` and `getent` first on PATH, so the tests still never touch the account. A terminal that is already open keeps its shell. On a desktop, the change shows after logging out and back in.
