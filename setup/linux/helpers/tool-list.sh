#!/usr/bin/env bash
# =============================================================================
#  tool-list.sh <devbox|user|server> [--arch x64|arm64|-] [--distro debian|ubuntu|-]
#               [--codename NAME] [--tools FILE] [--plugins FILE] [--modules FILE]
#
#  What this machine gets, one line per tool, from tools.json, zsh/plugins.json
#  and powershell/modules.json. It only prints: the steps do the installing.
#
#  Fields are separated by tabs. The first says where the tool comes from:
#
#    distro-package     <package>
#    vendor-package     <tool> <package> <key url> <key fingerprints> <repository url>
#                       <suites> <components> <distro packages it replaces> <debconf answers>
#                       <upgrades: yes when it takes over from the distro's package>
#    installer          <tool> <installer>
#    download           <tool> <version> <url> <sha256> <archive type> <path in the archive>
#                       <arguments that print its version> <capabilities>
#    package-file       <tool> <package> <version> <url> <sha256>
#    python             <version>
#    python-tool        <tool> <name==version, or name @ source>
#    zsh-plugin         <name> <repository> <commit>
#    powershell-module  <name> <version>
#
#  A field with no value is '-', never empty. docs/tool-list.md explains every
#  key of tools.json, and what decides whether a machine gets a tool:
#    NOWHERE_GUI=1|0             has a desktop, or not (default: detected)
#    NOWHERE_GPU=1|0             has a GPU, or not (default: detected)
#    NOWHERE_INFRASTRUCTURE=0    no infrastructure tools (default: they are listed)
#    NOWHERE_OS_RELEASE=FILE     read instead of /etc/os-release (the tests)
# =============================================================================
set -euo pipefail

usage() { sed -n '3,4s/^#  //p' "${BASH_SOURCE[0]}" >&2; exit 2; }
ROLE=${1:-}
case "$ROLE" in devbox | user | server) shift ;; *) usage ;; esac

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
TOOLS=$REPO_ROOT/tools.json
PLUGINS=$REPO_ROOT/zsh/plugins.json
MODULES=$REPO_ROOT/powershell/modules.json

# --- This machine ---------------------------------------------------------------
case "$(uname -m)" in
    x86_64 | amd64) ARCH=x64 ;;
    aarch64 | arm64) ARCH=arm64 ;;
    *) ARCH=- ;;
esac

# The distro and release that vendors publish for: Mint counts as its Ubuntu
# release, LMDE as its Debian one.
distro_and_codename() (
    # shellcheck disable=SC1090  # a key=value file, read in a subshell
    . "${NOWHERE_OS_RELEASE:-/etc/os-release}" 2> /dev/null || true
    if [ -n "${UBUNTU_CODENAME:-}" ]; then
        echo "ubuntu $UBUNTU_CODENAME"
    elif [ "${ID:-}" = debian ] || [[ " ${ID_LIKE:-} " == *" debian "* ]]; then
        echo "debian ${DEBIAN_CODENAME:-${VERSION_CODENAME:--}}"
    else
        echo "- -"
    fi
)
read -r DISTRO CODENAME < <(distro_and_codename)

while [ $# -gt 0 ]; do
    case "$1" in
        --arch) ARCH=${2:?} ;;
        --distro) DISTRO=${2:?} ;;
        --codename) CODENAME=${2:?} ;;
        --tools) TOOLS=${2:?} ;;
        --plugins) PLUGINS=${2:?} ;;
        --modules) MODULES=${2:?} ;;
        *) usage ;;
    esac
    shift 2
done

# shellcheck source=setup/linux/helpers/desktop.sh
. "$REPO_ROOT/setup/linux/helpers/desktop.sh"
DESKTOP=false
if nowhere_has_desktop; then DESKTOP=true; fi

# A graphics card from NVIDIA, AMD or Intel; a virtual machine's display is none
has_gpu() {
    local vendor
    case "${NOWHERE_GPU:-}" in 1) return 0 ;; 0) return 1 ;; esac
    for vendor in /sys/class/drm/card*/device/vendor; do
        [ -r "$vendor" ] || continue
        case "$(cat "$vendor")" in 0x10de | 0x1002 | 0x8086) return 0 ;; esac
    done
    return 1
}
GPU=false
if has_gpu; then GPU=true; fi

INFRASTRUCTURE=true
[ "${NOWHERE_INFRASTRUCTURE:-}" != 0 ] || INFRASTRUCTURE=false

# --- The tools --------------------------------------------------------------------
# shellcheck disable=SC2016  # the $names in here are jq's
TOOL_LIST=$(jq -r \
    --arg role "$ROLE" --arg arch "$ARCH" --arg distro "$DISTRO" --arg codename "$CODENAME" \
    --argjson desktop "$DESKTOP" --argjson gpu "$GPU" --argjson infrastructure "$INFRASTRUCTURE" '

    # Does this machine get the tool?
    def wanted:
        (.layer != "dev" or $role == "devbox")
        and ((.roles // [$role]) | index($role) != null)
        and ((.platforms // ["linux"]) | index("linux") != null)
        and ($desktop or (.gui | not))
        and ($gpu or (.gpu | not))
        and ($infrastructure or .group != "infrastructure");

    def fill($name; $value): gsub("\\{\($name)\\}"; $value);
    def or_dash($separator): (. // []) | if length == 0 then "-" else join($separator) end;

    # A vendor repository that only upgrades an old distro package (git) is used
    # where it says; anywhere else the tool is the distro package.
    def from_vendor:
        .aptRepo and (.aptRepo.upgrades | . == null or ((.roles | index($role)) and (.codenames | index($codename))));

    def distro_package: ["distro-package", .packages.apt];

    def vendor_package:
        .aptRepo as $repo
        | ($repo.version // "-") as $version
        | ($repo.signer.releases[$codename]? // $repo.signer) as $signer
        | ($distro != "-" and $codename != "-") as $known
        | def here: fill("version"; $version) | fill("distro"; $distro) | fill("codename"; $codename);
          select(($repo.noArch[$distro] // []) | index($arch) | not)
        | ["vendor-package", .name, .packages.apt,
           (if $known then $signer.url | here else "-" end),
           ($signer.fingerprints | join(",")),
           (if $known then $repo.uris | here else "-" end),
           ($repo.suites | here),
           ($repo.components // "-"),
           ($repo.replaces | or_dash(",")),
           ($repo.debconf | or_dash(";")),
           (if $repo.upgrades then "yes" else "-" end)];

    def download:
        .name as $name
        | .release as $release
        | ($release.arch[$arch] // $arch) as $vendor_arch
        | ($release.sha256[$arch] // "-") as $sha256
        | def here: fill("version"; $release.version) | fill("arch"; $vendor_arch);
          ["download", $name, $release.version,
           (if $sha256 == "-" then "-" else $release.url | here end),
           $sha256,
           ($release.archive // "tar.gz"),
           ($release.member // $name | here),
           ($release.versionArgs // "version"),
           ($release.caps // "-")];

    # Only on a distro release and chip the maker has a package for
    def package_file:
        .name as $name
        | .deb as $deb
        | $deb.releases[$codename] as $release
        | select($release.sha256[$arch])
        | ["package-file", $name, $deb.package, $deb.version,
           ($deb.url | fill("version"; $deb.version) | fill("release"; $release.name) | fill("arch"; $deb.arch[$arch] // $arch)),
           $release.sha256[$arch]];

    def python_tool:
        ["python-tool", .name, (if .source then "\(.name) @ \(.source)" else "\(.name)==\(.version)" end)];

    (.tools[] | select(wanted)
        | (select(.packages.apt and (from_vendor | not)) | distro_package),
          (select(.packages.apt and from_vendor) | vendor_package),
          (select(.installer) | ["installer", .name, .installer]),
          (select(.release) | download),
          (select(.deb) | package_file)),
    (.python // empty | ["python", .]),
    (.uvTools[]? | select(wanted) | python_tool)
    | @tsv' "$TOOLS")
[ -z "$TOOL_LIST" ] || printf '%s\n' "$TOOL_LIST"

[ ! -f "$PLUGINS" ] || jq -r '.plugins[] | ["zsh-plugin", .name, .repo, .sha] | @tsv' "$PLUGINS"

# Modules only where PowerShell itself is on the list
if [ -f "$MODULES" ] && grep -q $'^vendor-package\tpwsh\t' <<< "$TOOL_LIST"; then
    jq -r --arg role "$ROLE" '.modules[]
        | select((.roles // [$role]) | index($role))
        | select((.platforms // ["linux"]) | index("linux"))
        | ["powershell-module", .name, .version] | @tsv' "$MODULES"
fi
