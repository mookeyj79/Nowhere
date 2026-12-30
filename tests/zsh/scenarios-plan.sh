#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034
# Scenarios for setup/linux/helpers/tool-list.sh (list: scenarios-plan.txt). The plan reads
# manifests and prints lines, so these run against fixture manifests: no
# sandbox, no fakes.

plan() { bash "$REPO_ROOT/setup/linux/helpers/tool-list.sh" "$@"; }

# A fixture tools.json covering every manifest shape the plan interprets.
plan_fixture() {
    local d; d=$(new_dir)
    cat > "$d/tools.json" << 'EOF'
{ "tools": [
    { "name": "aptcore", "layer": "core", "packages": { "apt": "apt-core", "winget": "W.Core" } },
    { "name": "aptdev",  "layer": "dev",  "packages": { "apt": "apt-dev" } },
    { "name": "uv",      "layer": "core", "installer": "astral", "packages": {} },
    { "name": "plain",   "layer": "core", "packages": {},
      "release": { "version": "1.2.3", "url": "https://x/plain-{version}-{arch}.tar.gz",
                   "sha256": { "x64": "aaa", "arm64": "bbb" } } },
    { "name": "fancy",   "layer": "dev",  "packages": {},
      "release": { "version": "4.5.6", "url": "https://x/fancy_{version}_{arch}.zip",
                   "arch": { "x64": "amd64", "arm64": "arm64" }, "archive": "zip",
                   "member": "fancy-{arch}/fancy", "versionArgs": "version --short",
                   "sha256": { "x64": "ccc" } } },
    { "name": "bare",    "layer": "dev",  "packages": {},
      "group": "infrastructure",
      "release": { "version": "7.8.9", "url": "https://x/bare-{version}.{arch}", "archive": "none",
                   "sha256": { "x64": "ddd" } } },
    { "name": "capped",  "layer": "core", "packages": {},
      "release": { "version": "0.1.0", "url": "https://x/capped-{arch}.tar.gz", "caps": "cap_net_raw+ep",
                   "sha256": { "x64": "eee" } } },
    { "name": "gputool", "layer": "core", "gpu": true, "packages": { "apt": "gpu-tool" } },
    { "name": "notuser", "layer": "core", "roles": ["devbox", "server"], "packages": { "apt": "not-user" } }
  ],
  "python": "3.12",
  "uvTools": [
    { "name": "bysource",  "source": "git+https://x/y@0123", "roles": ["server"] },
    { "name": "byversion", "version": "0.9.1", "roles": ["server", "devbox"] },
    { "name": "linuxonly", "version": "1.0", "roles": ["devbox"], "platforms": ["linux"] },
    { "name": "winonly",   "version": "2.0", "roles": ["devbox"], "platforms": ["windows"] },
    { "name": "infrauv",   "version": "3.0", "roles": ["devbox"], "group": "infrastructure" }
  ] }
EOF
    echo '{"plugins":[{"name":"p1","repo":"https://x/p1","sha":"abc123"}]}' > "$d/plugins.json"
    echo "$d"
}

scenario_plan_layers() {
    local d out; d=$(plan_fixture)
    out=$(plan server --arch x64 --tools "$d/tools.json" --plugins "$d/plugins.json")
    assert_line "$out" "$(printf 'distro-package\tapt-core')"
    assert_no_line "$out" "$(printf 'distro-package\tapt-dev')"
    assert_line "$out" "$(printf 'installer\tuv\tastral')"
    assert_eq "$(count_matching "$out" '^download	fancy')" 0 'dev release on a server'
    out=$(plan devbox --arch x64 --tools "$d/tools.json" --plugins "$d/plugins.json")
    assert_line "$out" "$(printf 'distro-package\tapt-dev')"
    assert_eq "$(count_matching "$out" '^download	fancy')" 1 'dev release missing on a devbox'
    # roles narrows a tool to those roles
    assert_line "$out" "$(printf 'distro-package\tnot-user')"
    assert_line "$(plan server --arch x64 --tools "$d/tools.json" --plugins "$d/plugins.json")" "$(printf 'distro-package\tnot-user')"
    assert_no_line "$(plan user --arch x64 --tools "$d/tools.json" --plugins "$d/plugins.json")" "$(printf 'distro-package\tnot-user')"
}
scenario_plan_release() {
    local d out; d=$(plan_fixture)
    out=$(plan devbox --arch x64 --tools "$d/tools.json" --plugins "$d/plugins.json")
    # defaults: tar.gz, member = tool name, versionArgs = version; {arch} as given
    assert_line "$out" "$(printf 'download\tplain\t1.2.3\thttps://x/plain-1.2.3-x64.tar.gz\taaa\ttar.gz\tplain\tversion\t-')"
    # arch map, zip, templated member, versionArgs with a space
    assert_line "$out" "$(printf 'download\tfancy\t4.5.6\thttps://x/fancy_4.5.6_amd64.zip\tccc\tzip\tfancy-amd64/fancy\tversion --short\t-')"
    # a bare binary download: archive none
    assert_line "$out" "$(printf 'download\tbare\t7.8.9\thttps://x/bare-7.8.9.x64\tddd\tnone\tbare\tversion\t-')"
    # caps: the file capabilities setcap grants, as written
    assert_line "$out" "$(printf 'download\tcapped\t0.1.0\thttps://x/capped-x64.tar.gz\teee\ttar.gz\tcapped\tversion\tcap_net_raw+ep')"
    # an arch with no checksum, or an unknown arch, gives '-' for url and sha256
    out=$(plan devbox --arch arm64 --tools "$d/tools.json" --plugins "$d/plugins.json")
    assert_line "$out" "$(printf 'download\tfancy\t4.5.6\t-\t-\tzip\tfancy-arm64/fancy\tversion --short\t-')"
    out=$(plan devbox --arch - --tools "$d/tools.json" --plugins "$d/plugins.json")
    assert_line "$out" "$(printf 'download\tplain\t1.2.3\t-\t-\ttar.gz\tplain\tversion\t-')"
}
scenario_plan_uvtools() {
    local d out; d=$(plan_fixture)
    out=$(plan server --arch x64 --tools "$d/tools.json" --plugins "$d/plugins.json")
    assert_line "$out" "$(printf 'python-tool\tbysource\tbysource @ git+https://x/y@0123')"
    assert_line "$out" "$(printf 'python-tool\tbyversion\tbyversion==0.9.1')"
    out=$(plan devbox --arch x64 --tools "$d/tools.json" --plugins "$d/plugins.json")
    assert_no_line "$out" "$(printf 'python-tool\tbysource\tbysource @ git+https://x/y@0123')"
    assert_line "$out" "$(printf 'python-tool\tbyversion\tbyversion==0.9.1')"
    # 'platforms' limits a tool to Linux or Windows
    assert_line "$out" "$(printf 'python-tool\tlinuxonly\tlinuxonly==1.0')"
    assert_no_match "$out" 'winonly'
}
scenario_plan_plugins() {
    local d out; d=$(plan_fixture)
    out=$(plan server --arch x64 --tools "$d/tools.json" --plugins "$d/plugins.json")
    assert_line "$out" "$(printf 'zsh-plugin\tp1\thttps://x/p1\tabc123')"
}
scenario_plan_real_manifest() {
    # the shipped manifests plan cleanly on every role, and no field is empty
    local role out
    for role in devbox user server; do
        out=$(plan "$role") || fail "plan $role failed"
        [ -n "$out" ] || fail "empty plan for $role"
        assert_eq "$(count_matching "$out" "$(printf '\t\t')")" 0 "empty field in the $role plan"
    done
    assert_line "$(plan server)" "$(jq -r '.uvTools[] | select(.name == "server-motd") | "python-tool\t\(.name)\t\(.name) @ \(.source)"' "$REPO_ROOT/tools.json")"
}
scenario_plan_distro() {
    local d; d=$(new_dir)
    # distro_of <os-release lines>: the docker repository's URIs and suite the plan resolves
    distro_of() {
        printf '%b' "$1" > "$d/os-release"
        NOWHERE_OS_RELEASE=$d/os-release plan devbox | awk -F'\t' '$1 == "vendor-package" && $2 == "docker" { print $6, $7 }'
    }
    local u=https://download.docker.com/linux
    assert_eq "$(distro_of 'ID=debian\nVERSION_CODENAME=trixie\n')" "$u/debian trixie" 'Debian'
    assert_eq "$(distro_of 'ID=ubuntu\nID_LIKE=debian\nVERSION_CODENAME=noble\nUBUNTU_CODENAME=noble\n')" "$u/ubuntu noble" 'Ubuntu'
    assert_eq "$(distro_of 'ID=linuxmint\nID_LIKE="ubuntu debian"\nVERSION_CODENAME=wilma\nUBUNTU_CODENAME=noble\n')" "$u/ubuntu noble" 'Linux Mint'
    assert_eq "$(distro_of 'ID=linuxmint\nID_LIKE=debian\nVERSION_CODENAME=faye\nDEBIAN_CODENAME=bookworm\n')" "$u/debian bookworm" 'LMDE'
    assert_eq "$(distro_of 'ID=fedora\nVERSION_ID=41\n')" '- -' 'Fedora'
    # kubectl's repository is one flat suite, the same on every distro
    assert_line "$(NOWHERE_OS_RELEASE=$d/os-release plan devbox --distro ubuntu --codename noble)" \
        "$(printf 'vendor-package\tkubectl\tkubectl\thttps://pkgs.k8s.io/core:/stable:/v1.37/deb/Release.key\t%s\thttps://pkgs.k8s.io/core:/stable:/v1.37/deb/\t/\t-\tkubernetes-client\t-\t-' \
            "$(jq -r '.tools[] | select(.name == "kubectl") | .aptRepo.signer.fingerprints | join(",")' "$REPO_ROOT/tools.json")")"
}
scenario_plan_signer_release() {
    local keys=https://packages.microsoft.com/keys
    signer_of() { plan devbox --distro "$1" --codename "$2" --arch x64 | awk -F'\t' '$1 == "vendor-package" && $2 == "pwsh" { print $4, $5 }'; }
    assert_eq "$(signer_of ubuntu noble)" "$keys/microsoft.asc BC528686B50D79E339D3721CEB3E94ADBE1229CF" 'Ubuntu 24.04'
    assert_eq "$(signer_of ubuntu resolute)" "$keys/microsoft-2025.asc AA86F75E427A19DD33346403EE4D7792F748182B" 'Ubuntu 26.04'
    assert_eq "$(signer_of debian trixie)" "$keys/microsoft-2025.asc AA86F75E427A19DD33346403EE4D7792F748182B" 'Debian 13'
}
scenario_plan_noarch() {
    # pwsh: Microsoft's per-distro repository, but no Ubuntu package for arm64
    local ms=https://packages.microsoft.com/repos/microsoft
    pwsh_of() { plan devbox --distro "$1" --codename "$2" --arch "$3" | awk -F'\t' '$1 == "vendor-package" && $2 == "pwsh" { print $3, $6, $7 }'; }
    assert_eq "$(pwsh_of debian trixie x64)" "powershell $ms-debian-trixie-prod trixie"
    assert_eq "$(pwsh_of debian trixie arm64)" "powershell $ms-debian-trixie-prod trixie"
    assert_eq "$(pwsh_of ubuntu noble x64)" "powershell $ms-ubuntu-noble-prod noble"
    assert_empty "$(pwsh_of ubuntu noble arm64)" 'pwsh planned where Microsoft has no package'
    assert_empty "$(plan server --distro debian --codename trixie | awk -F'\t' '$2 == "pwsh"')" 'pwsh on a server'
}
scenario_plan_vendor_upgrades() {
    # git: the Git project's PPA on an Ubuntu 24.04 devbox, the distro's package anywhere else
    local role release
    assert_eq "$(plan devbox --distro ubuntu --codename noble | awk -F'\t' '$3 == "git" { print $1, $6, $7, $11 }')" \
        'vendor-package https://ppa.launchpadcontent.net/git-core/ppa/ubuntu noble yes'
    assert_no_line "$(plan devbox --distro ubuntu --codename noble)" $'distro-package\tgit'
    for role in user server; do
        assert_line "$(plan "$role" --distro ubuntu --codename noble)" $'distro-package\tgit'
        assert_no_match "$(plan "$role" --distro ubuntu --codename noble)" 'git-core'
    done
    for release in 'ubuntu resolute' 'debian trixie'; do
        assert_line "$(plan devbox --distro "${release% *}" --codename "${release#* }")" $'distro-package\tgit'
        assert_no_match "$(plan devbox --distro "${release% *}" --codename "${release#* }")" 'git-core'
    done
}
scenario_plan_python() {
    local d role; d=$(plan_fixture)
    for role in devbox user server; do
        assert_line "$(plan "$role" --tools "$d/tools.json" --plugins "$d/plugins.json")" "$(printf 'python\t3.12')"
    done
}

scenario_plan_gui() {
    assert_match "$(NOWHERE_GUI=1 plan devbox --distro debian --codename trixie)" $'^vendor-package\tcode\t'
    # code's own repository question is answered no: Nowhere has added the repository
    assert_eq "$(NOWHERE_GUI=1 plan devbox --distro debian --codename trixie | awk -F'\t' '$2 == "code" { print $10 }')" \
        'code code/add-microsoft-repo boolean false'
    assert_line "$(NOWHERE_GUI=1 plan devbox --distro debian --codename trixie)" $'distro-package\tgparted'
    local out; out=$(NOWHERE_GUI=0 plan devbox --distro debian --codename trixie)
    assert_no_line "$out" $'distro-package\tgparted'
    assert_line "$out" $'distro-package\ttree'
    # VeraCrypt with a desktop, on a release its maker packages; cryptsetup opens its drives anywhere
    assert_line "$out" $'distro-package\tcryptsetup'
    assert_no_match "$out" 'veracrypt'
    assert_match "$(NOWHERE_GUI=1 plan devbox --arch arm64 --distro ubuntu --codename noble)" \
        $'package-file\tveracrypt\tveracrypt\t[0-9.]+\thttps://.*-Ubuntu-24.04-arm64.deb\t[0-9a-f]{64}'
    assert_no_match "$(NOWHERE_GUI=1 plan devbox --distro debian --codename sid)" 'veracrypt'
    assert_no_match "$(NOWHERE_GUI=1 plan user --distro ubuntu --codename noble)" 'veracrypt'
    ! grep -q $'\tcode\t' <<< "$out" || fail "code planned without a desktop"
    assert_match "$out" $'^vendor-package\tgh\t'
}

# Detection itself (NOWHERE_GUI unset). env -u clears the WSL variables, as
# the suite also runs inside WSL; systemctl is not consulted once DISPLAY is set.
scenario_plan_gui_wsl() {
    local args=(devbox --distro debian --codename trixie)
    assert_match "$(env -u NOWHERE_GUI -u WSL_DISTRO_NAME -u WSL_INTEROP DISPLAY=:0 bash "$REPO_ROOT/setup/linux/helpers/tool-list.sh" "${args[@]}")" \
        $'^vendor-package\tcode\t' 'a graphical session did not count as a desktop'
    assert_no_match "$(env -u NOWHERE_GUI WSL_DISTRO_NAME=Debian DISPLAY=:0 WAYLAND_DISPLAY=wayland-0 bash "$REPO_ROOT/setup/linux/helpers/tool-list.sh" "${args[@]}")" \
        $'\tcode\t' 'code planned in WSL'
    assert_no_match "$(env -u NOWHERE_GUI -u WSL_DISTRO_NAME WSL_INTEROP=/run/WSL/1_interop DISPLAY=:0 bash "$REPO_ROOT/setup/linux/helpers/tool-list.sh" "${args[@]}")" \
        $'\tcode\t' 'code planned in WSL (WSL_INTEROP only)'
    assert_match "$(NOWHERE_GUI=1 WSL_DISTRO_NAME=Debian plan "${args[@]}")" $'^vendor-package\tcode\t' 'NOWHERE_GUI=1 did not win in WSL'
}

scenario_plan_gpu() {
    local d out; d=$(plan_fixture)
    assert_line "$(NOWHERE_GPU=1 plan server --tools "$d/tools.json" --plugins "$d/plugins.json")" "$(printf 'distro-package\tgpu-tool')"
    out=$(NOWHERE_GPU=0 plan server --tools "$d/tools.json" --plugins "$d/plugins.json")
    assert_no_line "$out" "$(printf 'distro-package\tgpu-tool')"
    assert_line "$out" "$(printf 'distro-package\tapt-core')"
    # the shipped manifest: nvtop is the GPU tool, on every role
    assert_line "$(NOWHERE_GPU=1 plan server)" "$(printf 'distro-package\tnvtop')"
    assert_no_match "$(NOWHERE_GPU=0 plan devbox)" $'\tnvtop$'
}
scenario_plan_infrastructure() {
    local d out answer; d=$(plan_fixture)
    # no answer (a devbox from before the question) and yes both plan the tools
    for answer in '' 1; do
        out=$(NOWHERE_INFRASTRUCTURE=$answer plan devbox --arch x64 --tools "$d/tools.json" --plugins "$d/plugins.json")
        assert_match "$out" $'^download\tbare\t'
        assert_line "$out" $'python-tool\tinfrauv\tinfrauv==3.0'
    done
    out=$(NOWHERE_INFRASTRUCTURE=0 plan devbox --arch x64 --tools "$d/tools.json" --plugins "$d/plugins.json")
    assert_no_match "$out" 'bare|infrauv'
    assert_match "$out" $'^download\tfancy\t' 'the other dev tools stay'
    # the shipped manifest
    out=$(NOWHERE_INFRASTRUCTURE=0 plan devbox --distro debian --codename trixie --arch x64)
    assert_no_match "$out" $'\t(kubectl|helm|k9s|docker|tofu|sops|age|age-keygen|ansible-core)\t'
    assert_match "$out" $'^vendor-package\tgh\t'
    assert_match "$out" $'^download\tgitleaks\t'
}
scenario_plan_modules() {
    # modules: only where pwsh is planned, filtered by role and platform
    local d; d=$(new_dir)
    cat > "$d/tools.json" << 'EOF'
{ "tools": [
    { "name": "pwsh", "layer": "dev", "packages": { "apt": "powershell" },
      "aptRepo": { "signer": { "url": "https://x/key", "fingerprints": ["FFF"] }, "uris": "https://x/{distro}", "suites": "{codename}",
                   "noArch": { "ubuntu": ["arm64"] } } }
  ] }
EOF
    cat > "$d/modules.json" << 'EOF'
{ "modules": [
    { "name": "Everywhere", "version": "1.0" },
    { "name": "DevOnly", "version": "2.0", "roles": ["devbox"] },
    { "name": "WinOnly", "version": "3.0", "platforms": ["windows"] },
    { "name": "LinuxOnly", "version": "4.0", "platforms": ["linux"] }
  ] }
EOF
    mods() { plan "$@" --tools "$d/tools.json" --plugins "$d/none.json" --modules "$d/modules.json" | awk -F'\t' '$1 == "powershell-module" { print $2 "=" $3 }' | paste -sd' '; }
    assert_eq "$(mods devbox --distro debian --codename trixie --arch x64)" 'Everywhere=1.0 DevOnly=2.0 LinuxOnly=4.0'
    assert_empty "$(mods devbox --distro ubuntu --codename noble --arch arm64)" 'modules planned without pwsh'
    assert_empty "$(mods server --distro debian --codename trixie --arch x64)" 'modules planned on a server, which has no pwsh'
}
