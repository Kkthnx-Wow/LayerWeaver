#!/usr/bin/env bash
# LayerWeaver
# Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
#
# Install the local formatter used by Tools/format.sh. Luacheck and Lua 5.1
# are expected to be provided by the machine image.
set -euo pipefail
cd "$(dirname "$0")/.."

for tool in lua5.1 luac5.1 luacheck; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "missing required tool: $tool" >&2
        exit 1
    fi
done

if [ -x .tools/stylua/bin/stylua.exe ] || command -v stylua >/dev/null 2>&1; then
    echo "stylua already available"
else
    if ! command -v cargo >/dev/null 2>&1; then
        echo "cargo is required to install stylua locally" >&2
        exit 1
    fi
    cargo install stylua --version "${STYLUA_VERSION:-2.6.0}" --locked --root .tools/stylua
fi

cat <<'EOF'
Static tooling is ready:
  luacheck .
  Tools/check.sh
  Tools/format.sh <changed files>
  Tools/check.sh <changed files>

See Docs/TESTING.md for the individual test commands. If the local busted
wrapper is missing, run Tools/setup-busted.sh on Windows with the MSVC x64
workload; it installs LuaRocks and busted under the ignored .tools tree.
EOF
