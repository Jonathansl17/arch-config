# shellcheck shell=bash
# Point the sxhkd Print binding at the screenshots directory. Sourced, never
# executed.

# update_sxhkd_screenshots HOME DIR: rewrite d=<path> in the maim binding of
# the live and repo sxhkdrc, then reload sxhkd.
update_sxhkd_screenshots() {
    local home="$1" new_path="$2" f
    local files=(
        "$home/.config/sxhkd/sxhkdrc"
        "$home/arch-config/sxhkd/sxhkdrc"
    )
    for f in "${files[@]}"; do
        [[ -f "$f" ]] && grep -q 'maim -s' "$f" || continue
        sed -i -E "s|d=[^;]+;( *mkdir -p \"\\\$d\" && f=\"\\\$d/)|d=$new_path;\\1|" "$f"
        echo "  [sxhkd] updated $f → d=$new_path"
    done
    if pkill -USR1 sxhkd 2>/dev/null; then
        echo "  [sxhkd] reloaded"
    fi
    return 0
}
