#!/usr/bin/env bash
# Migrate caches and heavy data to /mnt/data.
# If /mnt/data is not set up, offers to wipe a spare disk (naming any Windows,
# macOS or Linux found on it) after the user types DESTROY. Never touches the
# disk holding /, /home or /boot, and stops cleanly when no spare disk exists.
# Idempotent. Safe to re-run, and safe after migrate-to-home.sh.
#
# Strategy:
#   - pacman cache, docker data-root → /mnt/data/system/* by rewriting
#     pacman.conf CacheDir and daemon.json data-root (lib/system-stores.sh)
#   - Whole ~/.cache → /mnt/data/user/cache (catches ALL XDG-cache apps)
#   - Heavy dev tool stores (lib/offload-dirs.sh) behind symlinks
#   - ~/screenshots and ~/.m2 stay REAL dirs in $HOME (lib/keep-in-home.sh)
#
# Run with all desktop apps closed (browsers, IDEs) to avoid open-file races.

set -euo pipefail

DATA="/mnt/data"

if [[ $EUID -ne 0 ]]; then
  echo "Run as root: sudo $0"
  exit 1
fi

# Resolve the invoking (non-root) user. SUDO_USER is the canonical source when
# launched via sudo; fall back to logname for sudo -i / su - cases. Refuse to
# run if we still end up with root, since we'd chown user files to root:root.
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
# shellcheck source=lib/disk-detect.sh
source "$SCRIPT_DIR/lib/disk-detect.sh"
# shellcheck source=lib/grub-config.sh
source "$SCRIPT_DIR/lib/grub-config.sh"
# shellcheck source=lib/windows-leftovers.sh
source "$SCRIPT_DIR/lib/windows-leftovers.sh"
# shellcheck source=lib/disk-format.sh
source "$SCRIPT_DIR/lib/disk-format.sh"
# shellcheck source=lib/data-disk-setup.sh
source "$SCRIPT_DIR/lib/data-disk-setup.sh"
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

ensure_data_disk || exit 1

cat <<'WARN'
=== WARNING ===
Close browsers, IDEs (VSCode/IntelliJ), and any heavy app before continuing.
This script moves ~/.cache and dev tool dirs to /mnt/data.
Open file handles can cause inconsistencies.

WARN
read -rp "Type 'GO' to continue: " confirm
[[ "$confirm" == "GO" ]] || { echo "Aborted."; exit 1; }

echo
echo "=== System ==="
relocate_system_stores "$DATA/system/pacman-pkg" "$DATA/system/docker"

echo
echo "=== User: whole ~/.cache ==="
echo "[3] $USER_HOME/.cache (catches ALL XDG-cache apps)"
migrate_link "$USER_HOME/.cache" "$DATA/user/cache" "$USER_NAME"

echo
echo "=== User: dev tool stores ==="
for d in "${OFFLOAD_USER_DIRS[@]}"; do
  migrate_link "$USER_HOME/$d" "$DATA/user/home-dirs/$d" "$USER_NAME"
done

echo
echo "=== User: dirs kept as REAL dirs in \$HOME (never offloaded) ==="
for d in "${KEEP_IN_HOME_DIRS[@]}"; do
  keep_real_dir "$USER_HOME/$d" "$USER_NAME"
done
update_sxhkd_screenshots "$USER_HOME" "$USER_HOME/screenshots"

echo
echo "=== User: heavy ~/.local/share entries ==="
for d in "${OFFLOAD_SHARE_DIRS[@]}"; do
  migrate_link "$USER_HOME/.local/share/$d" "$DATA/user/share/$d" "$USER_NAME"
done

echo
echo "=== Done ==="
df -hT / "$USER_HOME" "$DATA"
echo
echo "System stores:"
echo "  pacman CacheDir : $(current_pacman_cachedir)"
echo "  docker data-root: $(current_docker_dataroot)"
echo
echo "Active symlinks:"
{
  find "$USER_HOME" -maxdepth 1 -type l 2>/dev/null
  find "$USER_HOME/.local/share" -maxdepth 1 -type l 2>/dev/null
} | sort -u

cat <<EOF

Future caches/data automatically land on $DATA via symlinks and config.
For NEW tools: most respect XDG_CACHE_HOME (~/.cache, now linked) so they
inherit the redirect. If a tool uses its own dir under ~/, add it to
lib/offload-dirs.sh and re-run this script.

Undo everything: sudo ./migrate-to-home.sh

EOF
