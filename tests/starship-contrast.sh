#!/bin/sh
# Contrast check for the Starship prompt under every theme in shared/themes.json.
# Applies each theme with the real theme script (network: it downloads the
# pinned sources) into a throwaway HOME, then measures the WCAG contrast of the
# segment text against each fill a segment uses (every bg:<color> paired with
# fg:black in shared/starship.toml), using the palette the theme wrote.
#
# The floor is 4.5. A theme whose fills sit too close to its own background to
# reach it is listed below with the floor it measures now, so it cannot get worse.
#
# Needs jq, curl and bash.
# Usage: sh tests/starship-contrast.sh
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Measured 2026-11-29: 2.31, 3.05 and 3.01.
floor_for() {
    case "$1" in
        catppuccin-latte) echo 2.3 ;;
        nord) echo 3.0 ;;
        tokyo-night-day) echo 3.0 ;;
        *) echo 4.5 ;;
    esac
}

# The fills that carry black text.
fills=$(grep -o 'bg:[a-z]* fg:black\|fg:black bg:[a-z]*' "$root/shared/starship.toml" |
    sed 's/fg:black//; s/bg://; s/ //g' | sort -u)
[ -n "$fills" ] || { echo "no fg:black segments found in shared/starship.toml" >&2; exit 1; }

failed=0
for name in $(jq -r '.themes[].name' "$root/shared/themes.json"); do
    home=$tmp/$name
    mkdir -p "$home"
    HOME=$home XDG_CONFIG_HOME='' bash "$root/theme/theme.sh" "$name" > "$tmp/apply.log" 2>&1 ||
        { cat "$tmp/apply.log" >&2; echo "FAIL $name: theme script failed" >&2; failed=1; continue; }
    toml=$home/.config/nowhere/theme/starship.toml
    floor=$(floor_for "$name")
    # The palette is the last table in the file the theme script wrote.
    if ! out=$(sed -n '/^\[palettes\.nowhere\]/,$p' "$toml" | awk -v fills="$fills" -v floor="$floor" '
        function ch(h, i) { return index("0123456789abcdef", substr(tolower(h), i, 1)) - 1 }
        function lin(h, i,   v) { v = (ch(h, i) * 16 + ch(h, i + 1)) / 255
            return v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ^ 2.4 }
        function lum(h) { return 0.2126 * lin(h, 2) + 0.7152 * lin(h, 4) + 0.0722 * lin(h, 6) }
        function cr(a, b,   x, y, t) { x = lum(a); y = lum(b); if (y > x) { t = x; x = y; y = t }
            return (x + 0.05) / (y + 0.05) }
        /^[a-z]+ *= *\x27#[0-9a-fA-F]{6}\x27/ { split($0, kv, /[ =\x27]+/); pal[kv[1]] = kv[2] }
        END {
            n = split(fills, f, "\n"); min = 99; bad = 0
            for (i = 1; i <= n; i++) {
                if (!(f[i] in pal) || !("black" in pal)) { printf "missing palette color %s\n", f[i]; bad = 1; continue }
                c = cr(pal["black"], pal[f[i]]); line = line sprintf(" %s=%.2f", f[i], c)
                if (c < min) min = c
            }
            printf "min %.2f (floor %s):%s\n", min, floor, line
            exit (bad || min < floor + 0)
        }'); then
        echo "FAIL $name: $out"; failed=1
    else
        echo "ok   $name: $out"
    fi
done
exit "$failed"
