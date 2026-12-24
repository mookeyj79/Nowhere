#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034
# Scenarios for the default locale (list: scenarios-locale.txt).

# The packages are there already, so the step has only the locale to look at
locale_run() {
    printf '%s\n' jq curl ca-certificates unzip > "$BS_BIN/installed.txt"
    bs_run setup/linux/steps/01-basics.sh; assert_eq "$BS_CODE" 0 "basics failed: $BS_OUT"
}

scenario_locale_kept() {
    new_bootstrap_sandbox
    local lang
    for lang in C.UTF-8 en_GB.UTF-8 '"de_DE.UTF-8"' fr_FR.utf8; do
        printf 'LANG=%s\nLC_TIME=en_GB.UTF-8\n' "$lang" > "$BS_ETC/default/locale"
        locale_run
        assert_empty "$BS_OUT" "reported a change on $lang"
        assert_eq "$(cat "$BS_ETC/default/locale")" "LANG=$lang"$'\nLC_TIME=en_GB.UTF-8'
    done
}
scenario_locale_set() {
    new_bootstrap_sandbox
    printf 'LANG=en_US.ISO-8859-1\nLC_TIME=en_GB.UTF-8\n' > "$BS_ETC/default/locale"
    locale_run
    assert_eq "$(cat "$BS_ETC/default/locale")" $'LC_TIME=en_GB.UTF-8\nLANG=C.UTF-8'
    locale_run
    assert_empty "$BS_OUT" 'a second run reported something'
    rm -r "$BS_ETC/default"
    locale_run
    assert_eq "$(cat "$BS_ETC/default/locale")" LANG=C.UTF-8 'no file yet'
}
