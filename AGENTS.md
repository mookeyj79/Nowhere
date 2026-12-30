# AGENTS.md

## What belongs here

Nowhere is public, for strangers to install. It holds what they would expect from "a nice shell, the same everywhere": the shell, the prompt, aliases, command-line tools, and what those need to work. Anything that reflects the owner's location, taste, hardware or workflow goes in the owner's own setup repo instead, which is private: never name or link to it here. When in doubt, it goes there. GParted, DiskGenius, WizTree, HxD and VeraCrypt are the owner's exceptions, not a precedent. See `docs/adr/0027-personal-choices-stay-out.md`.

## Working here

The design is decided and built. Before changing a design decision, read why it was made in the closed wayfinder map (GitHub issue #1, its comments and linked tickets) and in `docs/adr/`. Record new decisions as ADRs in `docs/adr/`, not in the README. `README.md` is the front page for strangers: keep it short enough to read in two minutes, and put detail in `docs/` (setup, tools, commands, settings, servers, update-system, tests).

- Keep PowerShell and ZSH command names and behaviour identical; a change to a core command goes into `tests/parity.txt` too.
- Setup is a list of steps (`docs/adr/0029-setup-is-a-list-of-steps.md`): a new part of the install is a file in `setup/<system>/steps/` and a line in that system's `setup` script. A step never calls another step. A step both systems have gets the same name and number.
- Everything setup, uninstall and `update-system` print goes through `messages.sh` or `messages.ps1` in `setup/<system>/helpers/`, and follows `docs/adr/0032-output-is-short-and-logged.md`: one line per change, raw command output to the log, instructions in `docs/`.
- What gets installed is `tools.json`; `docs/tool-list.md` explains it. In a clone you commit from, turn on the gitleaks commit hook: `git config core.hooksPath .githooks`.
- On Windows, run the zsh tests through WSL: `wsl -d Debian --cd <clone as /mnt/<drive>/...> -- bash tests/zsh/run.sh [scenario-id ...]`, from PowerShell (Git Bash rewrites `/mnt/...` paths; there, prefix `MSYS_NO_PATHCONV=1`). Pester takes several minutes; run it last.
- Both test sandboxes fake `uv`, so `tests/uvtools-smoke.sh` is the only check of the real `uv tool list` output; run it after changing `uv_pinned` or its PowerShell twin.
- Run Python through `uv` (`uv run`, `uvx`, `uv add`); setup installs it on every role.

## Agent skills

- Issue tracker: GitHub Issues (mookeyj79/Nowhere) via `gh`. See `docs/agents/issue-tracker.md`.
- Triage labels: see `../docs/agents/triage-labels.md`.
- Domain docs: single-context, `GLOSSARY.md` and `docs/adr/` at the root. See `../docs/agents/domain.md`.
