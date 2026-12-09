#!/usr/bin/env bash
# LayerWeaver
# Copyright (c) 2026 Josh 'Kkthnx' Russell. All rights reserved.
#
# Run the addon's real busted suite through the local install, or a system
# busted if no local install exists.
#
# --check-suite is used by the project checks and setup: it requires a real
# busted summary with at least one success, not just an exit code of zero.
#
# The local install's versions are pinned in Tools/busted-rocks.txt. The shared
# Tools/shared.sh checks them, so a drifted tree fails here too instead of
# staying green in Tools/check.sh. Set TOC to one of the clients declared by
# LayerWeaver.toc to run the suite against that client profile.
set -euo pipefail
cd "$(dirname "$0")/.."
. Tools/shared.sh

local_wrapper=".tools/lua/bin/busted.bat"

# --version is the install health check, so TOC does not apply to it. A TOC
# that is set at all must name a client, including an empty value.
if [ "${1:-}" != "--version" ] && [ "${TOC+set}" = "set" ]; then
    if ! supported="$(supported_tocs)"; then
        exit 1
    fi
    if [ -z "$supported" ]; then
        echo "cannot read the supported clients from LayerWeaver.toc" >&2
        exit 1
    fi
    if ! printf '%s\n' $supported | grep -qxF "$TOC"; then
        echo "unsupported TOC=$TOC; use one of: $supported" >&2
        exit 1
    fi
fi

check_pins_file

run_busted() {
    if [ -f "$local_wrapper" ]; then
        if ! check_installed_pins; then
            echo "run Tools/setup-busted.sh to rebuild the pinned install" >&2
            return 1
        fi
        # The pin carries the rock revision; busted --version prints the version.
        expected_version="$(pinned_version busted)"
        expected_version="${expected_version%-*}"
        root_win="$(cygpath -w "$PWD" 2>/dev/null || printf '%s' "$PWD")"
        root_posix="$(printf '%s' "$root_win" | tr '\\' '/')"
        installed="$(cmd //c ".tools\\lua\\bin\\busted.bat" --version 2>/dev/null | tr -d '\r' | tail -n 1 || true)"
        local_ok=0
        if grep -Fqi "$root_win\\.tools\\lua" "$local_wrapper"; then
            local_ok=1
        fi
        if grep -Fqi "$root_posix/.tools/lua" "$local_wrapper"; then
            local_ok=1
        fi
        if [ "$installed" != "$expected_version" ] || [ "$local_ok" -eq 0 ]; then
            echo "local busted is stale (found: ${installed:-no version}); run Tools/setup-busted.sh" >&2
            return 1
        fi
        cmd //c ".tools\\lua\\bin\\busted.bat" "$@"
    elif command -v busted >/dev/null 2>&1; then
        busted "$@"
    else
        echo "busted is not installed; run Tools/setup-busted.sh" >&2
        return 1
    fi
}

if [ "${1:-}" = "--check-suite" ]; then
    shift
    if ! output="$(run_busted "$@" 2>&1)"; then
        printf '%s\n' "$output"
        exit 1
    fi
    printf '%s\n' "$output"
    if ! printf '%s\n' "$output" | grep -Eq '^[1-9][0-9]* success(es)? / [0-9]+ failures?'; then
        echo "busted ran no tests; check .busted and Tests/spec" >&2
        exit 1
    fi
    exit 0
fi

run_busted "$@"
