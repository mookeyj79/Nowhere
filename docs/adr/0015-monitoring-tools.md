# Bootstrap installs the monitoring tools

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

None of them is themed either. s-tui, bandwhich and nvtop draw only in the terminal's sixteen colors, so they already follow the terminal. duf and gdu are added to ADR 0013's "Still out":

- **duf** has fixed dark and light palettes and an `ansi` one, chosen only by a `--theme` flag. There is no file or variable to give it a theme's colors.
- **gdu** reads its colors from the `style` section of `~/.gdu.yaml`, a file the owner may already have, and has no variable to point it at another. Theming it would mean a new fallback and one more file outside `~/.config/nowhere` that the script edits in place, which is more than its header, footer and row colors are worth for now.
