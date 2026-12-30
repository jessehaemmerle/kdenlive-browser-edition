#!/usr/bin/env bash
# Prints the Ubuntu packages owning the shared libraries that the ELF files
# below the staging root $1 link against. Libraries that are part of the
# staging root itself are skipped; anything else without an owner is an error.
set -euo pipefail

root=${1:?usage: list-runtime-packages.sh <staging-root>}

# ldd meldet für alles, was kein Programm ist, einen Fehler; das ist hier egal.
libs=$({ find "$root" -type f -exec ldd {} + 2>/dev/null || true; } | awk '$2 == "=>" { print $3 }' | sort -u)

if grep -qx 'not' <<<"$libs"; then
    echo "error: unresolved libraries below $root:" >&2
    find "$root" -type f -exec sh -c 'ldd "$1" 2>/dev/null | grep -q "not found" && echo "  $1"' _ {} \; >&2
    exit 1
fi

for lib in $libs; do
    real=$(readlink -f "$lib")
    if owner=$(dpkg-query -S "$real" 2>/dev/null); then
        echo "${owner%%:*}"
    elif [[ -e "$root$real" || -e "$root$lib" ]]; then
        : # built by us, shipped with the staging root
    else
        echo "error: no package owns $lib" >&2
        exit 1
    fi
done | sort -u
