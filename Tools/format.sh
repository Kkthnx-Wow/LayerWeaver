#!/usr/bin/env bash
# LayerWeaver
# Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
#
# Format the Lua files named on the command line. Passing a directory would
# reformat every file in it; do that only as a deliberate, reviewed change.
set -euo pipefail
cd "$(dirname "$0")/.."

if [ "$#" -eq 0 ]; then
    echo "usage: Tools/format.sh <file.lua> [file.lua ...]" >&2
    exit 2
fi

stylua=""
if command -v stylua >/dev/null 2>&1; then
    stylua="stylua"
elif [ -x .tools/stylua/bin/stylua.exe ]; then
    stylua=".tools/stylua/bin/stylua.exe"
else
    echo "stylua is not installed; run Tools/setup-tools.sh" >&2
    exit 1
fi

exec "$stylua" "$@"
