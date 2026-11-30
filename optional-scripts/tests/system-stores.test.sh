#!/usr/bin/env bash
# Tests for lib/system-stores.sh. Works on throwaway configs and dirs under
# mktemp; never touches /etc or /var. Run:
#   bash optional-scripts/tests/system-stores.test.sh

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root=$(mktemp -d)
export PACMAN_CONF="$root/pacman.conf" DOCKER_CONF="$root/docker/daemon.json"
# shellcheck source=../lib/system-stores.sh
source "$SCRIPT_DIR/../lib/system-stores.sh"

ME="$(id -un)"
failures=0

expect() {
    local name="$1" want="$2" got="$3"
    if [[ "$got" == "$want" ]]; then
        echo "ok   $name"
    else
        echo "FAIL $name: want '$want', got '$got'"
        failures=$((failures + 1))
    fi
}

kind() { [[ -L "$1" ]] && echo symlink || { [[ -d "$1" ]] && echo dir || echo none; }; }

printf '[options]\n#CacheDir = /var/cache/pacman/pkg/\nCacheDir = %s/\n' "$root/home/pacman-pkg" >"$PACMAN_CONF"
mkdir -p "$root/docker"
printf '{\n  "data-root": "%s",\n  "log-driver": "json-file"\n}\n' "$root/home/docker" >"$DOCKER_CONF"
mkdir -p "$root/home/pacman-pkg" "$root/home/docker/image"
echo pkg >"$root/home/pacman-pkg/a.pkg.tar.zst"
echo layer >"$root/home/docker/image/layer"

# Regression: after migrate-to-home, the legacy /var path is absent and only
# config knows where the store lives. Relocation must follow config and move
# the data, not create an empty store and leave config pointing at the old one.
relocate_pacman_cache "$root/data/pacman-pkg" "$root/var/pkg" "$ME" >/dev/null
expect "pacman config follows data" "$root/data/pacman-pkg" "$(current_pacman_cachedir)"
expect "pacman packages moved" pkg "$(cat "$root/data/pacman-pkg/a.pkg.tar.zst")"
expect "old pacman cache removed" none "$(kind "$root/home/pacman-pkg")"
expect "commented CacheDir untouched" 1 "$(grep -c '^#CacheDir' "$PACMAN_CONF")"

relocate_docker_root "$root/data/docker" "$root/var/docker" "$ME" >/dev/null
expect "docker config follows data" "$root/data/docker" "$(current_docker_dataroot)"
expect "docker layers moved" layer "$(cat "$root/data/docker/image/layer")"
expect "other daemon.json keys kept" json-file "$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["log-driver"])' "$DOCKER_CONF")"

# Symlinked legacy path from migrate-to-mnt-data: going back home pulls the
# data from its target and drops the symlink.
mkdir -p "$root/var"
ln -s "$root/data/docker" "$root/var/docker"
relocate_docker_root "$root/home/docker" "$root/var/docker" "$ME" >/dev/null
expect "docker back home" layer "$(cat "$root/home/docker/image/layer")"
expect "legacy symlink dropped" none "$(kind "$root/var/docker")"
expect "offloaded docker removed" none "$(kind "$root/data/docker")"

relocate_pacman_cache "$root/data/pacman-pkg" "$root/var/pkg" "$ME" >/dev/null
expect "re-run keeps single CacheDir" 1 "$(grep -c '^CacheDir' "$PACMAN_CONF")"
expect "re-run keeps packages" pkg "$(cat "$root/data/pacman-pkg/a.pkg.tar.zst")"

# Regression: migrate-to-mnt-data.sh sources grub-config.sh first, which
# declares PACMAN_CONF readonly; loading this lib after it must not fail.
expect "loads after grub-config.sh" ok "$(env -u PACMAN_CONF -u DOCKER_CONF bash -c '
    set -euo pipefail
    source "$1/../lib/grub-config.sh"
    source "$1/../lib/system-stores.sh"
    echo ok' _ "$SCRIPT_DIR" 2>&1)"

rm -rf "$root"
[[ $failures -eq 0 ]] && echo "all passed" || { echo "$failures failed"; exit 1; }
