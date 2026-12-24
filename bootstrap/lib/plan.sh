#!/usr/bin/env bash
# =============================================================================
#  plan.sh <devbox|user|server> [--arch x64|arm64|-] [--distro debian|ubuntu|-]
#          [--codename NAME] [--tools FILE] [--plugins FILE] [--modules FILE]
#
#  The Linux install plan: what shared/tools.json, zsh/plugins.json and
#  powershell/modules.json ask for
#  on this role, one action per line, tab-separated. Reads files only and
#  installs nothing. bootstrap.sh, pins.sh, the uvTools smoke test and the zsh
#  harness fakes read this instead of interpreting the manifests themselves.
#
#    apt       <package>
#    aptrepo   <tool> <package> <key-url> <key-fingerprints> <uris> <suites> <components> <replaces> <debconf>
#    installer <tool> <installer>                 (uv: astral)
#    release   <tool> <version> <url> <sha256> <archive> <member> <versionArgs> <caps>
#    python    <minor version>                    (uv's default python, every role)
#    uvtool    <tool> <spec>                      (name==version or name @ source)
#    plugin    <name> <repo> <sha>
#    module    <name> <version>                  (PowerShell module, through pwsh)
#
#  Release fields are resolved for --arch (default: this machine). An arch the
#  manifest has no binary or checksum for gives '-' for url and sha256; caps
#  (file capabilities for setcap, bandwhich's) is '-' when there are none. No
#  field is ever empty, so a tab IFS reads every line field for field.
#
#  A tool with "roles" is planned only for those roles (the distro's python3
#  packages: devbox and server). A tool with "gui": true (VS Code) is left out unless the machine has a
#  desktop (desktop.sh; WSL has none; NOWHERE_GUI=1 or 0 overrides the check). A tool with "gpu": true
#  (nvtop) is left out unless the machine has an NVIDIA, AMD or Intel GPU
#  (NOWHERE_GPU=1 or 0 overrides the check).
#
#  A tool in the "infrastructure" group (kubectl, tofu, Ansible...) is left out
#  when NOWHERE_INFRASTRUCTURE is 0. The startup file bootstrap writes sets it;
#  unset counts as yes, so a DevBox from before the question keeps its tools.
#
#  aptrepo fields are resolved for --distro and --codename (default: read from
#  /etc/os-release, or NOWHERE_OS_RELEASE): Ubuntu and Mint publish as ubuntu
#  and UBUNTU_CODENAME, Debian and LMDE as debian and DEBIAN_CODENAME or
#  VERSION_CODENAME. The key is the one the signer has for that codename
#  (its "releases"), else the signer's own. An unknown distro gives '-' for key-url and uris.
#  key-fingerprints, components and replaces (comma-separated) and debconf (selections joined
#  by ';') are '-' when there are none.
#
#  Modules are planned only where pwsh is (a Linux DevBox, not Ubuntu arm64),
#  filtered by "roles" (default every role) and "platforms" (default both).
# =============================================================================
set -euo pipefail

usage() { echo "usage: plan.sh <devbox|user|server> [--arch x64|arm64|-] [--distro debian|ubuntu|-] [--codename NAME] [--tools FILE] [--plugins FILE] [--modules FILE]" >&2; exit 2; }
[ $# -ge 1 ] || usage
ROLE=$1; shift
case "$ROLE" in devbox | user | server) ;; *) usage ;; esac

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
TOOLS=$REPO_ROOT/shared/tools.json
PLUGINS=$REPO_ROOT/zsh/plugins.json
MODULES=$REPO_ROOT/powershell/modules.json
case "$(uname -m)" in
    x86_64 | amd64) ARCH=x64 ;;
    aarch64 | arm64) ARCH=arm64 ;;
    *) ARCH=- ;;
esac
# The distro family and release the vendors' apt repositories publish for.
DISTRO=- CODENAME=-
OS_RELEASE=${NOWHERE_OS_RELEASE:-/etc/os-release}
if [ -r "$OS_RELEASE" ]; then
    # shellcheck disable=SC1090  # a key=value file, read in a subshell
    read -r DISTRO CODENAME < <(
        . "$OS_RELEASE"
        if [ -n "${UBUNTU_CODENAME:-}" ]; then
            echo "ubuntu $UBUNTU_CODENAME"
        elif [ "${ID:-}" = debian ] || [[ " ${ID_LIKE:-} " == *" debian "* ]]; then
            echo "debian ${DEBIAN_CODENAME:-${VERSION_CODENAME:--}}"
        else
            echo "- -"
        fi)
fi
while [ $# -gt 0 ]; do
    case "$1" in
        --arch) ARCH=${2:?}; shift 2 ;;
        --distro) DISTRO=${2:?}; shift 2 ;;
        --codename) CODENAME=${2:?}; shift 2 ;;
        --tools) TOOLS=${2:?}; shift 2 ;;
        --plugins) PLUGINS=${2:?}; shift 2 ;;
        --modules) MODULES=${2:?}; shift 2 ;;
        *) usage ;;
    esac
done

DEV=false
[ "$ROLE" = devbox ] && DEV=true

# A tool marked "gui" (VS Code) is planned only on a machine with a desktop
# (desktop.sh: NOWHERE_GUI decides, WSL has none, else a graphical session or
# graphical.target).
# shellcheck source=bootstrap/lib/desktop.sh
. "$REPO_ROOT/bootstrap/lib/desktop.sh"
GUI=false
if nowhere_has_desktop; then GUI=true; fi

# A tool marked "gpu" (nvtop) is planned only on a machine with a GPU it can
# read: a DRM card whose PCI vendor is NVIDIA, AMD or Intel (a VM's virtual
# display adapter is none of these). NOWHERE_GPU=1 or 0 decides instead.
GPU=false
case "${NOWHERE_GPU:-}" in
    1) GPU=true ;;
    0) ;;
    *) for v in /sys/class/drm/card*/device/vendor; do
           [ -r "$v" ] || continue
           case "$(cat "$v")" in 0x10de | 0x1002 | 0x8086) GPU=true; break ;; esac
       done ;;
esac

INFRA=true
[ "${NOWHERE_INFRASTRUCTURE:-}" != 0 ] || INFRA=false

# shellcheck disable=SC2016  # $dev, $gui, $gpu, $infra, $arch, $role, $distro, $codename are jq variables
TOOL_PLAN=$(jq -r --argjson dev "$DEV" --argjson gui "$GUI" --argjson gpu "$GPU" --argjson infra "$INFRA" --arg arch "$ARCH" --arg role "$ROLE" --arg distro "$DISTRO" --arg codename "$CODENAME" '
    def fill($v; $a): gsub("\\{version\\}"; $v) | gsub("\\{arch\\}"; $a);
    def repofill($v): gsub("\\{version\\}"; $v) | gsub("\\{distro\\}"; $distro) | gsub("\\{codename\\}"; $codename);
    def wanted: $infra or .group != "infrastructure";
    def known: $distro != "-" and $codename != "-";
    (.tools[] | select(.layer == "core" or ($dev and .layer == "dev")) | select((.roles // [$role]) | index($role)) | select($gui or (.gui | not)) | select($gpu or (.gpu | not)) | select(wanted) |
        (select(.aptRepo | not) | .packages.apt // empty | ["apt", .]),
        (select(.aptRepo and .packages.apt) | select((.aptRepo.noArch[$distro] // []) | index($arch) | not) |
            .aptRepo as $r | ($r.version // "-") as $v | ($r.signer.releases[$codename]? // $r.signer) as $s |
            ["aptrepo", .name, .packages.apt,
             (if known then ($s.url | repofill($v)) else "-" end),
             ($s.fingerprints | join(",")),
             (if known then ($r.uris | repofill($v)) else "-" end),
             ($r.suites | repofill($v)),
             ($r.components // "-"),
             (($r.replaces // []) | if length == 0 then "-" else join(",") end),
             (($r.debconf // []) | if length == 0 then "-" else join(";") end)]),
        (select(.installer) | ["installer", .name, .installer]),
        (select(.release) | .name as $n | .release as $r | ($r.arch[$arch] // $arch) as $a |
            ($r.sha256[$arch] // "-") as $sum |
            ["release", $n, $r.version,
             (if $sum == "-" then "-" else ($r.url | fill($r.version; $a)) end),
             $sum,
             ($r.archive // "tar.gz"),
             (($r.member // $n) | fill($r.version; $a)),
             ($r.versionArgs // "version"),
             ($r.caps // "-")])),
    (.python // empty | ["python", .]),
    (.uvTools[]? | select(.roles | index($role)) | select(wanted) | select((.platforms // ["linux"]) | index("linux")) |
        ["uvtool", .name, (if .source then "\(.name) @ \(.source)" else "\(.name)==\(.version)" end)])
    | @tsv' "$TOOLS")
[ -z "$TOOL_PLAN" ] || printf '%s\n' "$TOOL_PLAN"

if [ -f "$PLUGINS" ]; then
    jq -r '.plugins[] | ["plugin", .name, .repo, .sha] | @tsv' "$PLUGINS"
fi

if [ -f "$MODULES" ] && grep -q $'^aptrepo\tpwsh\t' <<< "$TOOL_PLAN"; then
    jq -r --arg role "$ROLE" '.modules[] | select((.roles // [$role]) | index($role)) |
        select((.platforms // ["linux"]) | index("linux")) | ["module", .name, .version] | @tsv' "$MODULES"
fi
