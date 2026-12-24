# `update-system` updates Nowhere first, and nothing else does

`update-system` brought every tool to the version in the clone's `tools.json`, but never updated the clone. A machine where only `update-system` was run kept its old Nowhere, and with it the old versions.

It now fast-forwards the clone to its remote's default branch, starts again once on the new version, and does the rest with that. On Windows a bare `Update-System` and `-Tools` do it, since those use the versions Nowhere names; the other switches and `Update-PSProfile` don't.

- **Only when asked.** Nowhere is the login shell, on servers reached over SSH too, so a bad version must not arrive by opening a terminal. Agent-Sandbox updates itself daily: it has to keep up with other programs, and a bad version breaks one command.
- **It follows the default branch, not releases.** A ruleset on `main` requires a pull request with green CI, so what lands there has passed the tests.
- **The owner's work is never touched.** With local changes or commits, on another branch or commit, or outside a git clone, it says so and carries on. That isn't a failure. A fetch that fails is: the rest still runs, and the exit status is 1.
- **It never runs setup.** Setup shows what it will do and asks first ([ADR 0030](0030-setup-shows-and-asks-first.md)). When its scripts, its settings or the list of tools changed, `update-system` prints the setup command at the end.
- **No off switch.** Checking out a commit holds a clone in place.

## Considered options

- **A daily update at shell startup.** Besides the risk above, it would leave the shell newer than its tools until `update-system` runs.
- **A daily check that only prints a hint.** It can be added if machines do go stale.
- **Tagged releases.** Merging would no longer ship to every machine, but each version would need a release. Worth it once Nowhere has more users.
