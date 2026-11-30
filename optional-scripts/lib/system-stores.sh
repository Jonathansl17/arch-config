# shellcheck shell=bash
# Relocate the pacman package cache and the docker data-root. The active path
# lives in config (pacman.conf CacheDir, daemon.json data-root), so relocation
# reads the configured path, moves its contents, and rewrites the config.
# Sourced, never executed.

# Keep a value set by the caller or by another lib (grub-config.sh declares
# PACMAN_CONF readonly); tests override both.
[[ -v PACMAN_CONF ]] || PACMAN_CONF=/etc/pacman.conf
[[ -v DOCKER_CONF ]] || DOCKER_CONF=/etc/docker/daemon.json
readonly PACMAN_LEGACY_CACHE=/var/cache/pacman/pkg
readonly DOCKER_LEGACY_ROOT=/var/lib/docker

# move_existing SRC DEST OWNER: move SRC's contents into DEST. A symlink at
# SRC is followed and removed. No-op when SRC is empty, missing, or DEST.
move_existing() {
    local src="${1%/}" dest="${2%/}" owner="$3" from="$1"
    [[ -z "$src" || "$src" == "$dest" ]] && return 0
    if [[ -L "$src" ]]; then
        from=$(readlink -f "$src" || true)
        rm -f "$src"
        [[ -n "$from" && -d "$from" && "$from" != "$dest" ]] || return 0
    elif [[ ! -d "$src" ]]; then
        return 0
    fi
    mkdir -p "$dest"
    echo "  [move]  $from → $dest"
    rsync -aHAX --info=progress2 "${from%/}/" "$dest/" || return 1
    rm -rf "$from"
    chown -R "$owner:$owner" "$dest"
}

# First active CacheDir in pacman.conf, without trailing slash. Empty if none.
current_pacman_cachedir() {
    grep -E '^[[:space:]]*CacheDir[[:space:]]*=' "$PACMAN_CONF" 2>/dev/null |
        head -1 | sed -E 's|^[[:space:]]*CacheDir[[:space:]]*=[[:space:]]*||; s|[[:space:]]*$||; s|/$||'
}

# set_pacman_cachedir DIR: make DIR the only active CacheDir. Idempotent.
set_pacman_cachedir() {
    local dir="$1"
    if [[ "$(current_pacman_cachedir)" == "${dir%/}" ]]; then
        echo "  [conf]  pacman CacheDir already $dir"
        return 0
    fi
    cp "$PACMAN_CONF" "$PACMAN_CONF.bak.$(date +%s)"
    sed -i -E '/^[[:space:]]*CacheDir[[:space:]]*=/d' "$PACMAN_CONF"
    sed -i -E "0,/^\[options\]/s##[options]\nCacheDir = ${dir%/}/#" "$PACMAN_CONF"
    echo "  [conf]  pacman CacheDir = $dir (backup at $PACMAN_CONF.bak.*)"
}

# grant_alpm_pacman_access DIR: pacman downloads as the alpm user, which needs
# to own DIR and traverse every parent.
grant_alpm_pacman_access() {
    local dir="$1" p
    if ! id alpm >/dev/null 2>&1; then
        echo "  [skip]  alpm user not present; nothing to grant"
        return 0
    fi
    if ! command -v setfacl >/dev/null 2>&1; then
        echo "  [warn]  setfacl missing (install 'acl'); pacman cannot download into $dir"
        return 0
    fi
    chown -R alpm:alpm "$dir"
    p=$(dirname "$dir")
    while [[ "$p" != "/" && -n "$p" ]]; do
        setfacl -m u:alpm:x "$p"
        p=$(dirname "$p")
    done
    echo "  [acl]   alpm owns $dir and can traverse its parents"
}

# data-root from daemon.json. Empty if unset.
current_docker_dataroot() {
    [[ -f "$DOCKER_CONF" ]] || return 0
    sed -nE 's|.*"data-root"[[:space:]]*:[[:space:]]*"([^"]+)".*|\1|p' "$DOCKER_CONF" | head -1
}

# set_docker_dataroot DIR: set data-root, keeping other daemon.json keys.
set_docker_dataroot() {
    local dir="$1"
    if [[ "$(current_docker_dataroot)" == "$dir" ]]; then
        echo "  [conf]  docker data-root already $dir"
        return 0
    fi
    mkdir -p "$(dirname "$DOCKER_CONF")"
    if [[ ! -f "$DOCKER_CONF" ]]; then
        printf '{\n  "data-root": "%s"\n}\n' "$dir" >"$DOCKER_CONF"
    else
        cp "$DOCKER_CONF" "$DOCKER_CONF.bak.$(date +%s)"
        python3 - "$DOCKER_CONF" "$dir" <<'PY' || return 1
import json, sys
path, root = sys.argv[1], sys.argv[2]
with open(path) as f:
    conf = json.load(f)
conf["data-root"] = root
with open(path, "w") as f:
    json.dump(conf, f, indent=2)
    f.write("\n")
PY
    fi
    echo "  [conf]  docker data-root = $dir"
}

# relocate_pacman_cache DEST LEGACY OWNER: gather the configured cache and the
# legacy /var path into DEST, then point pacman.conf at DEST.
relocate_pacman_cache() {
    local dest="$1" legacy="$2" owner="$3"
    move_existing "$(current_pacman_cachedir)" "$dest" "$owner" || return 1
    move_existing "$legacy" "$dest" "$owner" || return 1
    mkdir -p "$dest"
    set_pacman_cachedir "$dest"
}

# relocate_docker_root DEST LEGACY OWNER: same as above for docker.
relocate_docker_root() {
    local dest="$1" legacy="$2" owner="$3"
    move_existing "$(current_docker_dataroot)" "$dest" "$owner" || return 1
    move_existing "$legacy" "$dest" "$owner" || return 1
    mkdir -p "$dest"
    set_docker_dataroot "$dest"
}

# relocate_system_stores PACMAN_DEST DOCKER_DEST: move both stores, stopping
# docker while its data moves and restarting it if it was running.
relocate_system_stores() {
    local pacman_dest="$1" docker_dest="$2" was_running=0
    echo "[1] pacman cache → $pacman_dest"
    relocate_pacman_cache "$pacman_dest" "$PACMAN_LEGACY_CACHE" root || return 1
    grant_alpm_pacman_access "$pacman_dest"
    echo
    echo "[2] docker data-root → $docker_dest"
    if ! command -v docker >/dev/null 2>&1; then
        echo "  [skip]  docker not installed"
        return 0
    fi
    if systemctl is-active --quiet docker; then
        systemctl stop docker docker.socket || return 1
        was_running=1
    fi
    relocate_docker_root "$docker_dest" "$DOCKER_LEGACY_ROOT" root || return 1
    [[ $was_running -eq 1 ]] && systemctl start docker
    return 0
}
