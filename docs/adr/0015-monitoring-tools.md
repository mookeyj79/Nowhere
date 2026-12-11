# Bootstrap installs the monitoring tools

Amended by [ADR 0019](0019-nowhere-does-no-theming.md): there is no theme script any more, so "Settings and colors" below only records why duf runs as `duf --theme ansi`, which stays.

btop was the only monitoring tool Nowhere installed. The rest (disk space, disk usage, CPU clocks and temperatures, bandwidth per process, GPU load) came from a private setup script on one Linux Mint machine, so a server or a fresh DevBox had none of them. Bootstrap now installs five more, all in the core layer, since a server needs them as much as a DevBox does:

| Tool | Linux | Windows |
| --- | --- | --- |
| duf (disk space) | apt | winget `muesli.duf` |
| gdu (disk usage) | apt | winget `dundee.gdu` |
| s-tui (CPU clocks, temperatures, power, stress test) | apt | none |
| bandwhich (bandwidth per process and connection) | pinned release | none |
| nvtop (GPU load, memory, processes) | apt, only with a GPU | none |

Debian 13, Ubuntu 24.04 and Mint 22 package duf, gdu, s-tui and nvtop. nvtop is in Debian's main but Ubuntu's multiverse, which Ubuntu and Mint enable by default. s-tui reads temperatures through psutil from `/sys/class/hwmon`, so lm-sensors is not installed with it.

## bandwhich

Ubuntu 24.04 does not package bandwhich, so it comes from its musl release on every distro, pinned by version and sha256 like the other release binaries. It publishes no checksums file, so the sha256 values are hashes of the release archives, as for age.

bandwhich needs capabilities to read the network and the processes behind it. `sudo bandwhich` will not do: sudo's `secure_path` does not include `~/.local/bin`. So a release block may carry `caps`, and pins (`pins.sh`, run by bootstrap and by `update`) grants them with `sudo setcap` whenever `setcap -v` says the binary lacks them. Replacing a file drops its capabilities, so checking on every run covers a new pin, a binary `update` put back and a re-run of bootstrap alike, and a binary that already has them is left alone. Bootstrap installs `libcap2-bin` for `setcap` when the plan has a release with `caps`.

## nvtop and the GPU

nvtop 3 reads NVIDIA, AMD and Intel GPUs, so one tool covers every vendor, but it is no use on a machine without one. A tool may carry `"gpu": true`, which works like `"gui": true`: the plan leaves it out unless a `/sys/class/drm/card*/device/vendor` is NVIDIA (`0x10de`), AMD (`0x1002`) or Intel (`0x8086`). A VM's virtual display adapter is none of these. `NOWHERE_GPU=1` or `0` decides instead, as `NOWHERE_GUI` does.

## Settings and colors

None of the five gets settings (ADR 0012): their defaults are right.

None of them is themed by the theme script. s-tui, bandwhich and nvtop draw only in the terminal's sixteen colors, so they already follow the terminal.

**duf** picks between fixed dark and light truecolor palettes by the background, and has an `ansi` palette of the terminal's sixteen. Only the `--theme` flag chooses it: there is no file or variable. Both shells therefore wrap `duf` to run `duf --theme ansi` (an alias in zsh; a function calling the application in PowerShell), so it follows the terminal like the rest. Debian's duf 0.8.1 already has the `ansi` palette. A `--theme` given on the command line comes later and wins.

**gdu** stays out, added to ADR 0013's "Still out". Its table colors are tview's built-in truecolor (a blue title, a gray selection), overridden only by the `style` section of a config file. Every way in is someone else's file:

- `~/.config/gdu/gdu.yaml` or `~/.gdu.yaml` are the owner's. A Nowhere block in them can't sit beside an owner's own `style:` (YAML refuses a repeated key), and `gdu --write-config` rewrites the file, dropping any marker.
- `--config-file` points gdu at another file, but only one: a wrapper using it would hide the owner's own gdu settings.

A theme would only change its header, footer and selected row, which is not worth either cost.
