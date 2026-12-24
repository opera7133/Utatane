"""Check the release app before packaging and after Developer ID signing."""

import gzip
import hashlib
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import tarfile

ROOT = Path(__file__).resolve().parents[1]
HOST = ROOT / "tools/windows-dll-emulator"
UNICORN = "unicorn-2.1.4"
ARCHES = ("arm64", "x86_64")


def check_sources(resources):
    archive = resources / f"{UNICORN}.tar.gz"
    with tarfile.open(archive) as source:
        regression = f"{UNICORN}/tests/regress/x86_vex"
        if regression in source.getnames() or not source.getmember(f"{regression}.c").isfile():
            raise ValueError("Expected the x86_vex source without its prebuilt Mach-O executable")
        for name in ("COPYING", "COPYING.LGPL2", "COPYING_GLIB", "AUTHORS.TXT", "CREDITS.TXT"):
            if (resources / name).read_bytes() != source.extractfile(f"{UNICORN}/{name}").read():
                raise ValueError(f"Unicorn notice mismatch: {name}")
    with gzip.open(archive) as stream:
        digest = hashlib.sha256(stream.read()).hexdigest()
    if f"bundled_digest={digest}" not in (HOST / "build.sh").read_text().splitlines():
        raise ValueError("Bundled Unicorn source differs from the pinned build input")
    if (resources / "README.md").read_bytes() != (HOST / "README.md").read_bytes():
        raise ValueError("Missing or outdated host licensing and build instructions")
    inputs = [HOST / name for name in ("README.md", "build.sh", "test.sh", "WindowsDLLHost.entitlements")]
    for directory in ("Sources", "Tests"):
        inputs.extend(path for path in (HOST / directory).rglob("*") if path.suffix in {".swift", ".c", ".h"})
    expected = {path.relative_to(HOST).as_posix(): path for path in inputs}
    expected["WindowsContentSnapshot.swift"] = ROOT / "packages/shiori/external/windows/Sources/WindowsContentSnapshot.swift"
    expected["LICENSE"] = ROOT / "LICENSE"
    with tarfile.open(resources / "host.tar.gz") as source:
        for name, path in expected.items():
            if source.extractfile(name).read() != path.read_bytes():
                raise ValueError(f"Host source mismatch: {name}")


def verify(app):
    contents = app / "Contents"
    host = contents / "Helpers/utatane-windows-dll-host"
    if not host.is_file() or not os.access(host, os.X_OK):
        raise ValueError("Missing executable Windows DLL host")
    for binary in (host, contents / "MacOS/Utatane", contents / "Frameworks/Sparkle.framework/Sparkle"):
        subprocess.run(["lipo", binary, "-verify_arch", *ARCHES], check=True)
    subprocess.run(["codesign", "--verify", "--strict", "--all-architectures", host], check=True)
    for arch in ARCHES:
        data = subprocess.check_output(["codesign", "-d", "--arch", arch, "--entitlements", "-", "--xml", host])
        if plistlib.loads(data) != {"com.apple.security.cs.allow-jit": True}:
            raise ValueError(f"Unexpected Windows DLL host entitlements for {arch}")
    check_sources(contents / "Resources/WindowsDLLHost")


if __name__ == "__main__":
    verify(Path(sys.argv[1]))
