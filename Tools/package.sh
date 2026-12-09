#!/usr/bin/env bash
# LayerWeaver
# Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
#
# Build the release zip dist/LayerWeaver-<version>.zip. The version comes from
# the TOC, and CHANGELOG.md must have a "## <version>" heading for it, so the
# two cannot drift. Only the files players need are packed, from an allowlist,
# under a LayerWeaver/ root folder. Tools/check.sh runs first and must pass.
#
#   Tools/package.sh          build, refusing to replace an existing zip
#   Tools/package.sh --force  build and replace an existing zip
set -euo pipefail
cd "$(dirname "$0")/.."

force=0
for arg in "$@"; do
    case "$arg" in
        --force) force=1 ;;
        *)
            echo "usage: Tools/package.sh [--force]" >&2
            exit 2
            ;;
    esac
done

# What a player installs. Everything else (tests, tools, docs, references and
# editor or agent config) stays out of the zip.
files=(LayerWeaver.toc LayerWeaver.lua Bindings.xml LICENSE.txt README.md CHANGELOG.md)
dirs=(Core UI Locales Libs Media)

version="$(sed -n 's/^## *Version:[[:space:]]*//p' LayerWeaver.toc | tr -d '\r' | head -n 1)"
if ! printf '%s' "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then
    echo "LayerWeaver.toc has no X.Y.Z ## Version line (found '$version')" >&2
    exit 1
fi

if ! grep -Eq "^## ${version//./\\.}( |$)" CHANGELOG.md; then
    echo "CHANGELOG.md has no '## $version' heading; name the release there first" >&2
    exit 1
fi

for f in "${files[@]}"; do
    if [ ! -f "$f" ]; then
        echo "missing $f" >&2
        exit 1
    fi
done

# Every file the TOC loads must exist, and every Lua file in a packed folder
# must be loaded, or the zip ships dead code or a load error.
fail=0
toc_list="$(sed -e 's/\r$//' -e '/^[[:space:]]*#/d' -e '/^[[:space:]]*$/d' LayerWeaver.toc | tr '\\' '/')"
while IFS= read -r path; do
    if [ ! -f "$path" ]; then
        echo "LayerWeaver.toc loads $path, which does not exist" >&2
        fail=1
    fi
done <<<"$toc_list"
while IFS= read -r path; do
    if ! grep -Fxq "$path" <<<"$toc_list"; then
        echo "$path is not loaded by LayerWeaver.toc" >&2
        fail=1
    fi
done < <(find Core UI Locales Libs -name '*.lua' | sort)
if [ "$fail" -ne 0 ]; then exit 1; fi

out="dist/LayerWeaver-$version.zip"
if [ -e "$out" ] && [ "$force" -ne 1 ]; then
    echo "$out already exists; pass --force to replace it" >&2
    exit 1
fi

echo "== checks =="
Tools/check.sh

python=""
for p in python python3 py; do
    if command -v "$p" >/dev/null 2>&1; then
        python="$p"
        break
    fi
done
if [ -z "$python" ]; then
    echo "Python 3 is needed to write the zip" >&2
    exit 1
fi

mkdir -p dist
list="$(mktemp)"
trap 'rm -f "$list"' EXIT
{
    printf '%s\n' "${files[@]}"
    find "${dirs[@]}" -type f | sort
} >"$list"

# Written to a temporary name first, so a failed build never leaves a partial
# zip under the release name.
"$python" -I - "$out" "$list" <<'PY'
import os
import sys
import zipfile

out, listing = sys.argv[1], sys.argv[2]
with open(listing, encoding="utf-8") as fh:
    paths = [line.strip() for line in fh if line.strip()]
tmp = out + ".part"
with zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED) as zf:
    for path in paths:
        zf.write(path, "LayerWeaver/" + path.replace(os.sep, "/"))
os.replace(tmp, out)
print("wrote %s (%d files)" % (out, len(paths)))
PY
