#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
work=$(mktemp -d "${TMPDIR:-/tmp}/utatane-host-tests.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
if [[ $# == 0 ]]; then
    # Offline checks for mise run check. No library or guest execution required.
    xcrun swiftc -typecheck -import-objc-header Sources/CPU.h Sources/*.swift
    xcrun swiftc Sources/PE.swift Sources/VirtualFiles.swift Tests/main.swift -o "$work/tests"
    "$work/tests"
else
    xcrun swiftc -D NATIVE -import-objc-header Sources/CPU.h Sources/[A-Z]*.swift Tests/main.swift "$2" "$3" -o "$work/tests"
    "$work/tests" "$1" "$work"
fi
