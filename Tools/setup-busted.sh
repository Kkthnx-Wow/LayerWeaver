#!/usr/bin/env bash
# LayerWeaver
# Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
#
# Install real busted for this addon in .tools/lua.
#
# This is the Windows/MSVC path used on this machine: the system Lua 5.1 has
# no headers, so the script builds a small local Lua development prefix and
# lets LuaRocks compile luasystem/lua-term/luafilesystem with the Visual Studio
# toolchain. It downloads Lua 5.1.5 and LuaRocks into the ignored .tools/
# directory. For a normal Unix Lua installation, use `luarocks install busted`
# instead.
#
# The toolchain is pinned in Tools/busted-rocks.txt. A rebuild installs
# exactly those versions, and an existing tree is reused only when its
# installed versions still match.
set -euo pipefail
cd "$(dirname "$0")/.."

if [ ! -f Tools/busted.sh ]; then
    echo "missing Tools/busted.sh; restore it before running setup" >&2
    exit 1
fi

if [ ! -f Tools/shared.sh ]; then
    echo "missing Tools/shared.sh; restore the shared pin checks" >&2
    exit 1
fi

# Pin parsing and verification live in one place shared with the launcher.
. Tools/shared.sh

check_pins_file

if [ -f .tools/lua/bin/busted.bat ]; then
    # The launcher checks every pinned version and names any mismatch.
    if Tools/busted.sh --version >/dev/null; then
        echo "busted is already installed: .tools/lua/bin/busted.bat"
        # Setup checks the install on the default client, not a caller's TOC.
        if ! (unset TOC; Tools/busted.sh --check-suite Tests/spec); then
            echo "busted is installed, but the suite failed" >&2
            exit 1
        fi
        exit 0
    fi
    echo "removing stale local busted"
fi

# A partial tree with no usable wrapper is not worth keeping.
if [ -d .tools/lua ]; then
    rm -rf .tools/lua
fi

for tool in lua5.1 curl tar unzip sha256sum cygpath; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "missing required tool: $tool" >&2
        exit 1
    fi
done

lua_bin="$(dirname "$(command -v lua5.1)")"
lua_dll="$lua_bin/lua51.dll"
if [ ! -f "$lua_dll" ]; then
    echo "expected $lua_dll; this setup script needs the Windows Lua 5.1 DLL" >&2
    exit 1
fi

vswhere="/c/Program Files (x86)/Microsoft Visual Studio/Installer/vswhere.exe"
vsroot=""
if [ -x "$vswhere" ]; then
    vsroot="$("$vswhere" -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2>/dev/null | tr -d '\r' || true)"
    vsroot="$(cygpath -u "$vsroot" 2>/dev/null || true)"
fi
if [ -z "$vsroot" ] || [ ! -f "$vsroot/VC/Auxiliary/Build/vcvars64.bat" ]; then
    vsroot="/c/Program Files/Microsoft Visual Studio/2022/Community"
fi
vcvars="$vsroot/VC/Auxiliary/Build/vcvars64.bat"
if [ ! -f "$vcvars" ]; then
    echo "Visual Studio C++ build tools not found; install the MSVC x64 workload" >&2
    exit 1
fi

root_win="$(cygpath -w "$PWD")"
lua_dll_win="$(cygpath -w "$lua_dll")"
lua_prefix_win="$(cygpath -w "$PWD/.tools/lua51")"
lua_tree_win="$(cygpath -w "$PWD/.tools/lua")"
vcvars_win="$(cygpath -w "$vcvars")"

mkdir -p .tools

if [ ! -f .tools/lua-5.1.5/src/lua.h ]; then
    curl -fL --retry 2 -o .tools/lua-5.1.5.tar.gz https://www.lua.org/ftp/lua-5.1.5.tar.gz
    printf '%s  %s\n' "2640fc56a795f29d28ef15e13c34a47e223960b0240e8cb0a82d9b0738695333" \
        ".tools/lua-5.1.5.tar.gz" | sha256sum -c -
    tar -xzf .tools/lua-5.1.5.tar.gz -C .tools
fi

mkdir -p .tools/lua51/bin .tools/lua51/include/lua/5.1 .tools/lua51/lib
cp .tools/lua-5.1.5/src/lua.h .tools/lua-5.1.5/src/luaconf.h \
    .tools/lua-5.1.5/src/lualib.h .tools/lua-5.1.5/src/lauxlib.h \
    .tools/lua51/include/lua/5.1/
cp "$lua_bin/lua5.1.exe" .tools/lua51/bin/
cp "$lua_dll" .tools/lua51/bin/
cp "$lua_dll" .tools/lua51/lib/lua5.1.dll

cat > .tools/build-lua-import-lib.cmd <<EOF
@echo off
setlocal
set MSYSTEM=
call "$vcvars_win"
cd /d "$root_win\\.tools"
dumpbin /nologo /exports "$lua_dll_win" > lua51_exports.txt
powershell -NoProfile -Command "\$names = Select-String -Path lua51_exports.txt -Pattern '^\\s+\\d+\\s+[0-9A-Fa-f]+\\s+[0-9A-Fa-f]+\\s+(\\w+)\$' | ForEach-Object { \$_.Matches[0].Groups[1].Value }; Set-Content -Path lua51.def -Value (@('EXPORTS') + \$names)"
lib /nologo /def:lua51.def /machine:x64 /out:lua51.lib
EOF
cmd //c ".tools\\build-lua-import-lib.cmd"
cp .tools/lua51.lib .tools/lua51/lib/lua51.lib
cp .tools/lua51.lib .tools/lua51/lib/lua5.1.lib

if [ ! -x .tools/luarocks/luarocks.exe ]; then
    curl -fL --retry 2 -o .tools/luarocks.zip \
        https://luarocks.github.io/luarocks/releases/luarocks-3.11.1-windows-64.zip
    printf '%s  %s\n' "c71dba3d03e12305e9ccd022c621c8869aba3d124d9249e214aed5c16f3682a3" \
        ".tools/luarocks.zip" | sha256sum -c -
    unzip -q -o .tools/luarocks.zip -d .tools
    mv .tools/luarocks-3.11.1-windows-64 .tools/luarocks
fi

luarocks_win="$(cygpath -w "$PWD/.tools/luarocks/luarocks.exe")"

# One install per pinned rock, in the list's order: every transitive
# dependency is already present at its pinned version when busted is reached.
{
    echo "@echo off"
    echo "setlocal"
    echo "set MSYSTEM="
    echo "call \"$vcvars_win\""
    echo "cd /d \"$root_win\""
    while IFS= read -r line; do
        read -r rock version <<< "$line"
        echo "\"$luarocks_win\" --lua-version=5.1 --lua-dir=\"$lua_prefix_win\" --tree=\"$lua_tree_win\" install $rock $version || exit /b 1"
    done <<< "$(read_pins)"
} > .tools/install-busted.cmd
cmd //c ".tools\\install-busted.cmd"

if [ ! -f .tools/lua/bin/busted.bat ]; then
    echo "busted did not install a wrapper at .tools/lua/bin/busted.bat" >&2
    exit 1
fi

check_installed_pins

if ! Tools/busted.sh --version >/dev/null 2>&1; then
    echo "busted health check failed; run Tools/busted.sh --version" >&2
    exit 1
fi

# This check is about the install, so a caller's TOC does not apply here.
if ! (unset TOC; Tools/busted.sh --check-suite Tests/spec); then
    echo "busted installed, but the suite failed" >&2
    exit 1
fi

rm -f .tools/build-lua-import-lib.cmd .tools/install-busted.cmd \
    .tools/lua51_exports.txt .tools/lua51.def .tools/lua51.lib .tools/lua51.exp
echo "busted is installed: .tools/lua/bin/busted.bat"
