#!/usr/bin/env bash
# Tests for lib/link-migrate.sh. Works in throwaway dirs under mktemp; never
# touches the real home. Run: bash optional-scripts/tests/link-migrate.test.sh

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../lib/link-migrate.sh
source "$SCRIPT_DIR/../lib/link-migrate.sh"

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

root=$(mktemp -d)

mkdir -p "$root/.gradle"
echo dep >"$root/.gradle/dep"
migrate_link "$root/.gradle" "$root/data/.gradle" "$ME" >/dev/null
expect "real dir becomes symlink" symlink "$(kind "$root/.gradle")"
expect "contents moved" dep "$(cat "$root/data/.gradle/dep")"

migrate_link "$root/.gradle" "$root/gradle" "$ME" >/dev/null
expect "symlink retargeted" "$root/gradle" "$(readlink "$root/.gradle")"
expect "contents follow retarget" dep "$(cat "$root/gradle/dep")"
expect "old target removed" none "$(kind "$root/data/.gradle")"

migrate_link "$root/.gradle" "$root/gradle" "$ME" >/dev/null
expect "re-run is a no-op" dep "$(cat "$root/gradle/dep")"

ln -s "$root/gone" "$root/.npm"
migrate_link "$root/.npm" "$root/npm" "$ME" >/dev/null
expect "dangling symlink fixed" dir "$(kind "$root/npm")"
expect "dangling symlink retargeted" "$root/npm" "$(readlink "$root/.npm")"

migrate_link "$root/.missing" "$root/missing" "$ME" >/dev/null
expect "missing source skipped" none "$(kind "$root/missing")"

rm -rf "$root"
[[ $failures -eq 0 ]] && echo "all passed" || { echo "$failures failed"; exit 1; }
