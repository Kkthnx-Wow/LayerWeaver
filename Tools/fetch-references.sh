#!/usr/bin/env bash
# LayerWeaver
# Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
#
# Clone optional local references into Reference/. These are not committed.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p Reference

clone_if_missing() {
    local url="$1" dest="$2"
    if [ -d "$dest/.git" ]; then
        echo "already present: $dest"
        git -C "$dest" submodule update --init --depth 1
        return
    fi
    git clone --depth 1 "$url" "$dest"
    git -C "$dest" submodule update --init --depth 1
}

clone_if_missing https://github.com/Ketho/vscode-wow-api.git Reference/vscode-wow-api

for arg in "$@"; do
    case "$arg" in
        --forever-ui)
            clone_if_missing https://github.com/Ketho/wow-ui-source-forever.git Reference/wow-ui-source-forever
            ;;
        --retail-ui)
            clone_if_missing https://github.com/Gethe/wow-ui-source.git Reference/wow-ui-source
            ;;
        *)
            echo "unknown option: $arg" >&2
            exit 2
            ;;
    esac
done

cat <<'EOF'
Reference clones are local only. For the client you are actually running, use
/console exportInterfaceFiles code and point WOW_UI_SOURCE at that export.
See Docs/REFERENCE.md.
EOF
