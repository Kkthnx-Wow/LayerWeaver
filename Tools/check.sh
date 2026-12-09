#!/usr/bin/env bash
# LayerWeaver
# Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
#
# Run static checks, pure Lua tests, busted for every TOC profile, and optional
# formatting checks on the Lua files passed as arguments. With no arguments or
# no Lua files, formatting is not checked; luacheck, busted and the fallback
# suites still run. Busted is required.
set -euo pipefail
cd "$(dirname "$0")/.."
. Tools/shared.sh

fail=0

for f in LayerWeaver.lua Locales/*.lua Core/*.lua UI/*.lua; do
    if ! luac5.1 -p "$f"; then
        fail=1
    fi
done

if ! luacheck .; then
    fail=1
fi

# The supported clients come from the TOC, which is the load-order source.
if ! tocs="$(supported_tocs)"; then
    exit 1
fi
if [ -z "$tocs" ]; then
    echo "cannot read the supported clients from LayerWeaver.toc" >&2
    exit 1
fi

for toc in $tocs; do
    echo "== busted (TOC $toc) =="
    if ! TOC="$toc" Tools/busted.sh --check-suite Tests/spec; then
        fail=1
    fi
done

for toc in $tocs; do
    echo "== Lua 5.1 tests (TOC $toc) =="
    if ! TOC="$toc" lua5.1 Tests/run.lua Tests/spec/*_spec.lua; then
        fail=1
    fi
done

# The interop harness covers the Classic-family clients only.
for toc in $tocs; do
    case "$toc" in
        11509 | 16001) ;;
        *) continue ;;
    esac
    if ! TOC="$toc" lua5.1 Tests/anarchy_harness.lua; then
        fail=1
    fi
done

stylua=""
if command -v stylua >/dev/null 2>&1; then
    stylua="stylua"
elif [ -x .tools/stylua/bin/stylua.exe ]; then
    stylua=".tools/stylua/bin/stylua.exe"
fi

lua_files=()
for f in "$@"; do
    case "$f" in
        *.lua) lua_files+=("$f") ;;
    esac
done

if [ "$#" -eq 0 ]; then
    echo "stylua: formatting not checked; pass changed files as arguments" >&2
elif [ "${#lua_files[@]}" -eq 0 ]; then
    echo "stylua: formatting not checked; the changed files are not Lua" >&2
elif [ -z "$stylua" ]; then
    echo "stylua is not installed; formatting was not checked" >&2
    fail=1
elif ! "$stylua" --check "${lua_files[@]}"; then
    fail=1
fi

exit "$fail"
