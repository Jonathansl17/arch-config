# shellcheck shell=bash
# Move a directory behind a symlink, following earlier migrations. Sourced,
# never executed.

# migrate_link SRC DEST OWNER: leave SRC as a symlink to DEST owned by OWNER.
# States of SRC:
#   missing             → skip
#   symlink → DEST      → done
#   symlink → dangling  → recreate empty DEST
#   symlink → elsewhere → move contents to DEST, retarget symlink
#   real dir            → move contents to DEST, replace with symlink
migrate_link() {
    local src="$1" dest="$2" owner="$3" from="$1" cur
    if [[ ! -e "$src" && ! -L "$src" ]]; then
        echo "  [skip]  $src missing"
        return 0
    fi
    if [[ -L "$src" ]]; then
        cur=$(readlink -f "$src" || true)
        if [[ "$cur" == "$dest" ]]; then
            echo "  [done]  $src → $dest"
            return 0
        fi
        from="$cur"
    fi
    mkdir -p "$dest"
    if [[ -n "$from" && -d "$from" ]]; then
        echo "  [move]  $from → $dest"
        rsync -aHAX --info=progress2 "$from/" "$dest/" || return 1
        rm -rf "$from"
    else
        echo "  [fix]   $src dangling, recreating empty at $dest"
    fi
    rm -rf "$src"
    ln -s "$dest" "$src"
    chown -h "$owner:$owner" "$src"
    chown -R "$owner:$owner" "$dest"
}
