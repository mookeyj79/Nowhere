# Bootstrap sets the timezone and locale

Superseded by [ADR 0027](0027-personal-choices-stay-out.md): the timezone is left alone, and so is any UTF-8 locale.

A fresh Debian or Ubuntu image comes up on UTC with only the `C.UTF-8` locale, and a desktop install takes whatever was picked in its installer. Every Linux machine should instead be on English in UTF-8, with the clock in local time where a person sits at it and in UTC where logs from several servers are read side by side.

Bootstrap sets both on every Linux role, through `bootstrap/lib/locale.sh`:

- **Timezone:** `America/Chicago` on a DevBox or User machine, `Etc/UTC` on a Server. It links `/etc/localtime` to the zone and rewrites `/etc/timezone` where the distro keeps one, rather than calling `timedatectl`, so it works the same without systemd (containers, minimal images). In WSL it is left alone: WSL sets the distro's zone from Windows at every start, so a setting here would not last.
- **Locale:** `en_US.UTF-8` on every role. It is enabled in `/etc/locale.gen` and built with `locale-gen --keep-existing` (only what is missing) when `locale -a` lacks it, then set as `LANG` in `/etc/default/locale`. Any `LC_*` lines there are kept, so a regional format chosen in a desktop installer stays.

Bootstrap installs `tzdata` and `locales` with its other prerequisites. Each part checks first, so a re-run changes nothing. A re-run does put a zone changed by hand back, since bootstrap's zone is the role's. The zones are fixed per role, with no override, because every machine so far is in one of those two cases. `update` does not touch either setting. Windows is not changed: its timezone and language are set during Windows setup.
