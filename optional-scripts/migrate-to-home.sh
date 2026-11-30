#!/usr/bin/env bash
# Flatten caches/heavy data into $HOME with NO nesting.
# Targets (all directly under $HOME):
#   - System stores: ~/pacman-pkg, ~/docker (lib/system-stores.sh)
#   - User cache:    ~/cache       (symlinked from ~/.cache)
#   - Dev tool dirs: ~/<name>      (symlinked from ~/.<name>, dot stripped)
#   - Share entries: ~/share-<name> (symlinked from ~/.local/share/<name>)
#   - Kept real:     ~/screenshots, ~/.m2 (lib/keep-in-home.sh)
#
# Idempotent. Safe to re-run. Pulls everything back from /mnt/data (undoes
# migrate-to-mnt-data.sh), from legacy nests (~/storage, ~/system) and from
# /var-based defaults.
#
# Run with all desktop apps closed (browsers, IDEs) to avoid open-file races.

set -euo pipefail

DATA="/mnt/data"

if [[ $EUID -ne 0 ]]; then
  echo "Run as root: sudo $0"
  exit 1
fi

USER_NAME="${SUDO_USER:-$(logname 2>/dev/null || true)}"
if [[ -z "$USER_NAME" || "$USER_NAME" == "root" ]]; then
  echo "ERROR: cannot determine the invoking user. Run via 'sudo $0', not as root directly."
  exit 1
fi
USER_HOME=$(getent passwd "$USER_NAME" | cut -d: -f6)
if [[ -z "$USER_HOME" || ! -d "$USER_HOME" ]]; then
  echo "ERROR: home directory for $USER_NAME not found."
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/ide-safety.sh
source "$SCRIPT_DIR/lib/ide-safety.sh"
# shellcheck source=lib/keep-in-home.sh
source "$SCRIPT_DIR/lib/keep-in-home.sh"
# shellcheck source=lib/system-stores.sh
source "$SCRIPT_DIR/lib/system-stores.sh"
# shellcheck source=lib/link-migrate.sh
source "$SCRIPT_DIR/lib/link-migrate.sh"
# shellcheck source=lib/offload-dirs.sh
source "$SCRIPT_DIR/lib/offload-dirs.sh"
# shellcheck source=lib/sxhkd-screenshots.sh
source "$SCRIPT_DIR/lib/sxhkd-screenshots.sh"
ensure_ides_closed "$USER_NAME" || exit 1

# Detect dead /mnt/data: entry in fstab but device not mountable.
clean_dead_mnt_data() {
  local mp="$DATA"
  grep -qE "^[^#].*[[:space:]]${mp}[[:space:]]" /etc/fstab || return 0
  if mountpoint -q "$mp"; then
    echo "[preflight] $mp mounted, leaving fstab alone."
    return 0
  fi
  if mount "$mp" 2>/dev/null && mountpoint -q "$mp"; then
    echo "[preflight] $mp mounted on demand, leaving fstab alone."
    return 0
  fi
  echo "[preflight] $mp in fstab but device unavailable. Commenting out entry."
  cp /etc/fstab "/etc/fstab.bak.$(date +%s)"
  sed -i -E "s|^([^#].*[[:space:]]${mp}[[:space:]].*)|# DEAD-DEVICE \1|" /etc/fstab
  systemctl daemon-reload
  rmdir "$mp" 2>/dev/null || true
  echo "[preflight] fstab backup at /etc/fstab.bak.*"
}

# Remove empty dirs depth-first under ROOT; report what still holds files.
cleanup_empty_tree() {
  local root="$1"
  [[ -d "$root" ]] || return 0
  find "$root" -depth -type d -empty -delete
  if [[ -d "$root" ]]; then
    echo "  [keep]  $root still has files, not removing"
    ls -la "$root" | head -20
  else
    echo "  [gone]  $root removed"
  fi
}

clean_dead_mnt_data

cat <<WARN
=== WARNING ===
Close browsers, IDEs (VSCode/IntelliJ), and any heavy app before continuing.
This script flattens caches/dev stores directly under $USER_HOME.
Open file handles can cause inconsistencies.

WARN
read -rp "Type 'GO' to continue: " confirm
[[ "$confirm" == "GO" ]] || { echo "Aborted."; exit 1; }

echo
echo "=== System (flat in \$HOME, /var stays clean) ==="
relocate_system_stores "$USER_HOME/pacman-pkg" "$USER_HOME/docker"

echo
echo "=== User: whole ~/.cache ==="
echo "[3] $USER_HOME/.cache → $USER_HOME/cache"
migrate_link "$USER_HOME/.cache" "$USER_HOME/cache" "$USER_NAME"

echo
echo "=== User: dev tool stores (~/.<name> → ~/<name>) ==="
for d in "${OFFLOAD_USER_DIRS[@]}"; do
  migrate_link "$USER_HOME/$d" "$USER_HOME/${d#.}" "$USER_NAME"
done

echo
echo "=== User: dirs kept as REAL dirs in \$HOME (never offloaded) ==="
for d in "${KEEP_IN_HOME_DIRS[@]}"; do
  keep_real_dir "$USER_HOME/$d" "$USER_NAME"
done
update_sxhkd_screenshots "$USER_HOME" "$USER_HOME/screenshots"

echo
echo "=== User: heavy ~/.local/share entries (→ ~/share-<name>) ==="
for d in "${OFFLOAD_SHARE_DIRS[@]}"; do
  migrate_link "$USER_HOME/.local/share/$d" "$USER_HOME/share-$d" "$USER_NAME"
done

echo
echo "=== Cleanup empty leftovers (~/storage, ~/system, $DATA) ==="
cleanup_empty_tree "$USER_HOME/storage"
cleanup_empty_tree "$USER_HOME/system"
cleanup_empty_tree "$DATA/system"
cleanup_empty_tree "$DATA/user"

echo
echo "=== Done ==="
df -hT / "$USER_HOME"
echo
echo "System stores (flat in \$HOME):"
echo "  pacman CacheDir : $(current_pacman_cachedir)"
echo "  docker data-root: $(current_docker_dataroot)"
echo
echo "Active symlinks (user dotdirs → flat \$HOME targets):"
{
  find "$USER_HOME" -maxdepth 1 -type l 2>/dev/null
  find "$USER_HOME/.local/share" -maxdepth 1 -type l 2>/dev/null
} | sort -u

cat <<EOF

Everything now lives directly under $USER_HOME. No /var symlinks, no nested
~/storage or ~/system, nothing left on $DATA. User dotdirs (~/.cache,
~/.gradle, ...) are symlinks to flat targets (~/cache, ~/gradle, ...).
EOF
