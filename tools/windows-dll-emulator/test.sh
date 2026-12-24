#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
snapshot=../../packages/shiori/external/windows/Sources/WindowsContentSnapshot.swift
# The standalone source archive includes the shared reader beside the scripts.
if [[ -f WindowsContentSnapshot.swift ]]; then snapshot=WindowsContentSnapshot.swift; fi
work=$(mktemp -d "${TMPDIR:-/tmp}/utatane-host-tests.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
if [[ $# == 0 ]]; then
    # Offline checks for mise run check. No library or guest execution required.
    xcrun swiftc -typecheck -import-objc-header Sources/CPU.h "$snapshot" Sources/*.swift
    xcrun swiftc "$snapshot" Sources/PE.swift Sources/VirtualFiles.swift Tests/main.swift -o "$work/tests"
    "$work/tests"
else
    sources=("$snapshot")
    for source in Sources/*.swift; do
        if [[ "$source" != Sources/main.swift ]]; then sources+=("$source"); fi
    done
    xcrun swiftc -D NATIVE -import-objc-header Sources/CPU.h "${sources[@]}" Tests/main.swift "$2" "$3" -o "$work/tests"
    "$work/tests" "$1" "$work"
fi
