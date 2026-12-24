# The infrastructure tools are a choice

A DevBox came with kubectl, Helm, k9s, the Docker CLI, OpenTofu, sops, age and Ansible. That is one owner's stack, and most developers don't want all of it ([ADR 0027](0027-personal-choices-stay-out.md)). It can't leave Nowhere either: DevBoxes without a desktop need it, and nothing else sets those up.

So these tools are a group of their own (`"group": "infrastructure"` in `shared/tools.json`), and bootstrap asks a DevBox whether to add them. `--infrastructure` and `--no-infrastructure` answer ahead.

- **The answer is saved in the stub**, as `NOWHERE_INFRASTRUCTURE`, next to the role. `update-system` reads it there, or it would put the tools back.
- **No saved answer on a DevBox counts as yes**, so a machine from before the question keeps its tools.
- **With no terminal to ask on, a new DevBox gets a no.** Adding tools later is easier than removing them.
- **A no removes nothing.** Tools already installed stay, and `update-system` keeps their apt repositories' keys current.
- **It asks on the terminal, not stdin:** in the one-line install, stdin is the script itself.

## Considered options

- **A fourth role.** It would double the DevBox's rules for one list of tools.
- **Asking about each tool.** Eight questions in place of one, for tools that are mostly used together.
