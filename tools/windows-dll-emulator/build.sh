#!/bin/bash
# No arguments: build and test for this Mac. --embed: assemble the app's helper.
set -euo pipefail
cd "$(dirname "$0")"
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
(cd "$work" && printf '%s  source.tgz\n' "$digest" | shasum -a 256 -c -)
mkdir -p "$cache"
if [[ ! -f "$cache/$digest.tgz" ]]; then
    cp "$work/source.tgz" "$cache/$digest.$$.tmp"
    mv "$cache/$digest.$$.tmp" "$cache/$digest.tgz"
fi
tar -xzf "$work/source.tgz" -C "$work"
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
    xcrun swiftc -target "$arch-apple-macos14.0" -O -import-objc-header Sources/CPU.h Sources/*.swift "$build/CPU.o" \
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
    cp "$work/source.tgz" "$resources/unicorn-$version.tar.gz"
    COPYFILE_DISABLE=1 tar -czf "$resources/host.tar.gz" Sources Tests README.md build.sh test.sh WindowsDLLHost.entitlements -C ../.. LICENSE
else
    destination=../../.generated-hosts
    ./test.sh "$host" "$build/CPU.o" "$build/libunicorn.a"
fi
mkdir -p "$destination"
install -m 755 "$host" "$destination/utatane-windows-dll-host"
echo "Built $(cd "$destination" && pwd)/utatane-windows-dll-host"
