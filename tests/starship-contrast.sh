#!/bin/sh
# Contrast check for the Starship prompt under every theme in shared/themes.json.
# Applies each theme with the real theme script (network: it downloads the
# pinned sources) into a throwaway HOME, then measures the WCAG contrast of the
# segment text against its fill for every pair the written starship.toml uses
# (a bg:<fill> with fg:black or fg:on_<fill>), using the palette the theme wrote.
#
# The floor is 4.5 in every theme.
#
# Needs jq, curl and bash.
# Usage: sh tests/starship-contrast.sh
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

failed=0
for name in $(jq -r '.themes[].name' "$root/shared/themes.json"); do
    home=$tmp/$name
    mkdir -p "$home"
    HOME=$home XDG_CONFIG_HOME='' bash "$root/theme/theme.sh" "$name" > "$tmp/apply.log" 2>&1 ||
        { cat "$tmp/apply.log" >&2; echo "FAIL $name: theme script failed" >&2; failed=1; continue; }
    toml=$home/.config/nowhere/theme/starship.toml
    # Each text-on-fill pair as text:fill. The palette is the last table in the file.
    pairs=$(sed '/^\[palettes\.nowhere\]/,$d' "$toml" |
        grep -oE 'fg:(black|on_[a-z]+) bg:[a-z]+|bg:[a-z]+ fg:(black|on_[a-z]+)' |
        sed -E 's/fg:([a-z_]+) bg:([a-z]+)/\1:\2/; s/bg:([a-z]+) fg:([a-z_]+)/\2:\1/' | sort -u) || true
    [ -n "$pairs" ] || { echo "FAIL $name: no segment text found in $toml"; failed=1; continue; }
    if ! out=$(sed -n '/^\[palettes\.nowhere\]/,$p' "$toml" | awk -v pairs="$pairs" -v floor=4.5 '
        function ch(h, i) { return index("0123456789abcdef", substr(tolower(h), i, 1)) - 1 }
        function lin(h, i,   v) { v = (ch(h, i) * 16 + ch(h, i + 1)) / 255
            return v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ^ 2.4 }
        function lum(h) { return 0.2126 * lin(h, 2) + 0.7152 * lin(h, 4) + 0.0722 * lin(h, 6) }
        function cr(a, b,   x, y, t) { x = lum(a); y = lum(b); if (y > x) { t = x; x = y; y = t }
            return (x + 0.05) / (y + 0.05) }
        /^[a-z_]+ *= *\x27#[0-9a-fA-F]{6}\x27/ { split($0, kv, /[ =\x27]+/); pal[kv[1]] = kv[2] }
        END {
            n = split(pairs, p, "\n"); min = 99; bad = 0
            for (i = 1; i <= n; i++) {
                split(p[i], tf, ":")
                if (!(tf[1] in pal) || !(tf[2] in pal)) { printf "missing palette color for %s\n", p[i]; bad = 1; continue }
                c = cr(pal[tf[1]], pal[tf[2]]); line = line sprintf(" %s=%.2f", p[i], c)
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
