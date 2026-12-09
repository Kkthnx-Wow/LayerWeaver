# LayerWeaver
# Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.

# Shared helpers for the Tools scripts: the pinned rock versions and the
# clients declared by LayerWeaver.toc.
#
# Sourced, not executed: it only defines functions. The pinned versions live in
# Tools/busted-rocks.txt, and the install tree is .tools/lua.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    echo "source Tools/shared.sh from Tools/setup-busted.sh, Tools/busted.sh or Tools/check.sh" >&2
    exit 1
fi

pins_file="Tools/busted-rocks.txt"
rocks_root=".tools/lua/lib/luarocks/rocks-5.1"

# Print the clients declared by the TOC, e.g. "11509 16001 20506".
supported_tocs() {
    if [ ! -f LayerWeaver.toc ]; then
        echo "missing LayerWeaver.toc; restore it before running the check" >&2
        return 1
    fi
    sed -n 's/^## *Interface:[[:space:]]*//p' LayerWeaver.toc | tr ',' ' ' | tr -s ' '
}

# Print the pin list without comments or blank lines, dependencies first.
read_pins() {
    sed -e 's/#.*//' -e 's/[[:space:]]*$//' -e '/^[[:space:]]*$/d' "$pins_file"
}

# Print the pinned version of one rock, or nothing when it is not pinned.
pinned_version() {
    awk -v rock="$1" '$1 == rock { print $2; exit }' "$pins_file" 2>/dev/null || true
}

# Reject a missing, empty, malformed or duplicate pin list before touching
# the toolchain. busted itself must be pinned, since the launcher needs it.
check_pins_file() {
    local line rock version extra seen
    if [ ! -f "$pins_file" ]; then
        echo "missing $pins_file; restore the pinned rock versions" >&2
        return 1
    fi
    if [ -z "$(read_pins)" ]; then
        echo "$pins_file is empty; restore the pinned rock versions" >&2
        return 1
    fi
    seen=""
    while IFS= read -r line; do
        read -r rock version extra <<< "$line"
        if [ -z "$version" ] || [ -n "$extra" ]; then
            echo "malformed pin in $pins_file: $line" >&2
            return 1
        fi
        case " $seen " in
            *" $rock "*)
                echo "duplicate pin in $pins_file: $rock" >&2
                return 1
                ;;
        esac
        seen="$seen $rock"
    done <<< "$(read_pins)"
    if [ -z "$(pinned_version busted)" ]; then
        echo "$pins_file does not pin busted" >&2
        return 1
    fi
}

# Succeed only when every pinned rock is installed at exactly its pinned
# version. A missing rock, a newer version or a leftover older version means
# the tree no longer matches the pins and has to be rebuilt.
check_installed_pins() {
    local line rock version found
    while IFS= read -r line; do
        read -r rock version <<< "$line"
        found="$(ls -d "$rocks_root/$rock"/*/ 2>/dev/null || true)"
        if [ "$found" != "$rocks_root/$rock/$version/" ]; then
            echo "installed rocks do not match $pins_file: expected $rock $version" >&2
            return 1
        fi
    done <<< "$(read_pins)"
}
