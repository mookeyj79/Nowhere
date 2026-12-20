#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034
# Scenarios for the timezone and locale (list: scenarios-locale.txt).

scenario_locale_timezone_roles() {
    local role zone
    for role in devbox:America/Chicago user:America/Chicago server:Etc/UTC; do
        zone=${role#*:}; role=${role%%:*}
        new_bootstrap_sandbox
        BS_ROLE=$role bs_run bootstrap/lib/locale.sh "$role"; assert_eq "$BS_CODE" 0 "$role failed: $BS_OUT"
        assert_eq "$(readlink "$BS_ETC/localtime")" "$BS_ZONEINFO/$zone" "$role /etc/localtime"
        assert_eq "$(cat "$BS_ETC/timezone")" "$zone" "$role /etc/timezone"
    done
}
scenario_locale_timezone_wsl() {
    new_bootstrap_sandbox
    BS_WSL=Debian BS_ROLE=devbox bs_run bootstrap/lib/locale.sh devbox; assert_eq "$BS_CODE" 0 "failed: $BS_OUT"
    assert_eq "$(readlink "$BS_ETC/localtime")" "$BS_ZONEINFO/Etc/UTC" 'WSL timezone changed'
    assert_eq "$(cat "$BS_ETC/timezone")" Etc/UTC 'WSL /etc/timezone changed'
    assert_line "$(cat "$BS_ETC/default/locale")" LANG=en_US.UTF-8
}
scenario_locale_generated() {
    new_bootstrap_sandbox
    echo LC_TIME=en_GB.UTF-8 >> "$BS_ETC/default/locale"
    run_bootstrap user; assert_eq "$BS_CODE" 0 "bootstrap failed: $BS_OUT"
    assert_line "$(bs_log apt.log)" "apt-get install -y tzdata"
    assert_line "$(bs_log apt.log)" "apt-get install -y locales"
    assert_line "$(cat "$BS_ETC/locale.gen")" 'en_US.UTF-8 UTF-8'
    assert_line "$(cat "$BS_ETC/locale.gen")" '# en_GB.UTF-8 UTF-8'
    assert_eq "$(bs_log locale-gen.log)" 'locale-gen --keep-existing'
    assert_eq "$(cat "$BS_ETC/default/locale")" $'LC_TIME=en_GB.UTF-8\nLANG=en_US.UTF-8' 'default locale'
    run_bootstrap user; assert_eq "$BS_CODE" 0 "second run failed: $BS_OUT"
    assert_eq "$(bs_log locale-gen.log | wc -l)" 1 'locale generated again'
}
scenario_locale_already_set() {
    new_bootstrap_sandbox
    ln -sfn "$BS_ZONEINFO/America/Chicago" "$BS_ETC/localtime"
    echo America/Chicago > "$BS_ETC/timezone"
    echo en_US.utf8 >> "$BS_BIN/locales.txt"
    echo 'LANG="en_US.UTF-8"' > "$BS_ETC/default/locale"
    local before; before=$(cd "$BS_ETC" && ls -l --time-style=+%s.%N localtime timezone locale.gen default/locale)
    BS_ROLE=user bs_run bootstrap/lib/locale.sh user; assert_eq "$BS_CODE" 0 "failed: $BS_OUT"
    assert_empty "$BS_OUT" 'reported a change'
    assert_empty "$(bs_log locale-gen.log)" 'locale-gen ran'
    assert_eq "$(cd "$BS_ETC" && ls -l --time-style=+%s.%N localtime timezone locale.gen default/locale)" "$before" 'files changed'
}
