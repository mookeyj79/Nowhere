# Setup is a list of steps, in plain words

Nobody installs an environment they can't read. Bootstrap was hard to read: a long script with some steps inline and others in `lib/`, scripts that called each other in a circle, `update-system` reaching from the zsh profile back into bootstrap, and names such as "pins", "plan" and "signer" that meant nothing until you had read the code.

- **`setup/<system>/setup` shows the whole install** as a list, in order. Each line is one file in `steps/`, named for what it does to the machine.
- **A step never calls another step.** Steps share only the small files in `helpers/`.
- **`update-system` runs the same steps** for the tools setup downloads, so there is one way to install each tool. A step leaves alone what is already right, and reports a failure without stopping the rest of its list. Setup stops at a step that failed; `update-system` carries on.
- **Both systems use the same names and order**, so reading one teaches you the other. A step only one system needs is marked in the list.
- **Plain words:** setup, not bootstrap; tool list, not manifest or install plan; startup file, not stub.
- **`zsh/` and `powershell/` hold only what a shell loads**, and stay where they were: the startup file on every machine names them.

`shared/` is gone. The settings are in `config/`, and the tool list is `tools.json`, with its keys explained in `docs/tool-list.md`. nvim and screen on existing machines name `shared/config/`, so setup updates that path in their files.

ADRs before this one use the old words and paths.
