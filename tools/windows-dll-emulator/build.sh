#!/bin/bash
# No arguments: build and test for this Mac. --embed: assemble the app's helper.
set -euo pipefail
cd "$(dirname "$0")"
snapshot=../../packages/shiori/external/windows/Sources/WindowsContentSnapshot.swift
# The standalone source archive includes the shared reader beside the scripts.
if [[ -f WindowsContentSnapshot.swift ]]; then snapshot=WindowsContentSnapshot.swift; fi
contents=
if [[ ${1:-} == --embed ]]; then
    contents=$2
    shift 2
fi
if [[ $# == 0 ]]; then set -- "$(uname -m)"; fi
work=$(mktemp -d "${TMPDIR:-/tmp}/utatane-dll.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
version=2.1.4
digest=ea8863f095a0136388694e5a6063afd9bb7650e30243dd6251af59c5ce5601f4
# SHA-256 of the uncompressed source-only ustar, independent of gzip version.
bundled_digest=2685945ffda09d8645801f365cf29f2cf07d561167ddbb97fa6a076f83be77ca
source_dir="$work/unicorn-$version"
export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"
command -v cmake >/dev/null || { echo "CMake is required" >&2; exit 1; }
cache="${CACHE_ROOT:-$HOME/Library/Caches}/dev.utatane.windows-dll"
if [[ -n "${UNICORN_SOURCE_ARCHIVE:-}" ]]; then
    cp "$UNICORN_SOURCE_ARCHIVE" "$work/source.tgz"
elif [[ -f "$cache/$digest.tgz" ]]; then
    cp "$cache/$digest.tgz" "$work/source.tgz"
else
    curl -fsSL --retry 2 "https://codeload.github.com/unicorn-engine/unicorn/tar.gz/refs/tags/$version" -o "$work/source.tgz"
fi
if [[ $(shasum -a 256 "$work/source.tgz" | cut -d' ' -f1) == "$digest" ]]; then
    mkdir -p "$cache"
    if [[ ! -f "$cache/$digest.tgz" ]]; then
        cp "$work/source.tgz" "$cache/$digest.$$.tmp"
        mv "$cache/$digest.$$.tmp" "$cache/$digest.tgz"
    fi
    # Omit the upstream prebuilt Mach-O regression test, retaining x86_vex.c.
    /usr/bin/tar -b 1 --format ustar --exclude "unicorn-$version/tests/regress/x86_vex" \
        -cf "$work/source.tar" "@$work/source.tgz"
elif [[ -n "${UNICORN_SOURCE_ARCHIVE:-}" ]]; then
    # The copy shipped with the app is also an offline build input.
    gzip -dc "$work/source.tgz" > "$work/source.tar"
else
    echo "Unicorn source checksum mismatch" >&2
    exit 1
fi
(cd "$work" && printf '%s  source.tar\n' "$bundled_digest" | shasum -a 256 -c -)
tar -xf "$work/source.tar" -C "$work"
export MACOSX_DEPLOYMENT_TARGET=14.0
slices=()
for arch in "$@"; do
    case "$arch" in arm64|x86_64) ;; *) exit 65 ;; esac
    build="$work/build-$arch"
    # Unicorn also probes compiler macros outside CMake's architecture flags.
    printf '#!/bin/sh\nexec /usr/bin/clang -arch %s "$@"\n' "$arch" > "$work/cc-$arch"
    chmod +x "$work/cc-$arch"
    flags=
    if [[ $arch == x86_64 ]]; then flags=-DUSE_MAP_JIT; fi
    ARCHFLAGS="-arch $arch" cmake -S "$source_dir" -B "$build" -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_C_COMPILER="$work/cc-$arch" -DCMAKE_OSX_ARCHITECTURES="$arch" -DCMAKE_C_FLAGS="$flags" \
        -DUNICORN_ARCH=x86 -DUNICORN_BUILD_TESTS=OFF -DUNICORN_INSTALL=OFF \
        -DBUILD_SHARED_LIBS=OFF -DUNICORN_LEGACY_STATIC_ARCHIVE=ON
    cmake --build "$build" --parallel 6 --target unicorn_archive
    xcrun clang -arch "$arch" -Wall -Wextra -Wno-unused-parameter -O2 -I"$source_dir/include" -c Sources/CPU.c -o "$build/CPU.o"
    xcrun swiftc -target "$arch-apple-macos14.0" -O -import-objc-header Sources/CPU.h "$snapshot" Sources/*.swift "$build/CPU.o" \
        "$build/libunicorn.a" -o "$work/$arch"
    slices+=("$work/$arch")
done
host="$work/utatane-windows-dll-host"
xcrun lipo -create "${slices[@]}" -output "$host"
codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" --options runtime --identifier dev.utatane.windows-dll-host \
    --entitlements WindowsDLLHost.entitlements "$host"
if [[ -n "$contents" ]]; then
    destination="$contents/Helpers"
    resources="$contents/Resources/WindowsDLLHost"
    mkdir -p "$resources"
    # Ship the exact corresponding sources, build scripts and notices with every copy.
    cp "$source_dir"/{COPYING,COPYING.LGPL2,COPYING_GLIB,AUTHORS.TXT,CREDITS.TXT} "$resources/"
    cp README.md "$resources/"
    gzip -nc "$work/source.tar" > "$resources/unicorn-$version.tar.gz"
    COPYFILE_DISABLE=1 tar -czf "$resources/host.tar.gz" Sources Tests README.md build.sh test.sh WindowsDLLHost.entitlements -C ../.. LICENSE -C packages/shiori/external/windows/Sources WindowsContentSnapshot.swift
else
    destination=../../.generated-hosts
    ./test.sh "$host" "$build/CPU.o" "$build/libunicorn.a"
fi
mkdir -p "$destination"
install -m 755 "$host" "$destination/utatane-windows-dll-host"
echo "Built $(cd "$destination" && pwd)/utatane-windows-dll-host"
