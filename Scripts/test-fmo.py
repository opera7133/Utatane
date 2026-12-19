"""macOS only. Pass a built native SHIORI host or build a temporary one with Xcode tools."""
import ctypes as c
import mmap
import os
import random
import struct
import subprocess
import sys
import time
from pathlib import Path
import tempfile

if len(sys.argv) == 1:
    with tempfile.TemporaryDirectory() as tmp:
        host = Path(tmp) / "host"
        subprocess.run(["sh", Path(__file__).with_name("build-native-shiori-host.sh"), host], check=True)
        subprocess.run([sys.executable, "-I", "-S", __file__, host], check=True)
    sys.exit(0)

lib = c.CDLL(None, use_errno=True)
lib.sem_open.restype = c.c_void_p
lib.sem_open.argtypes = [c.c_char_p, c.c_int]
scope = str(random.randrange(100000, 1000000))
memory, mutex = [f"/utatane_{tag}_{os.getuid()}_{scope}".encode() for tag in ("fmo", "sem")]
command = [sys.argv[1], "--publish-fmo", scope]


def read():
    fd = lib.shm_open(memory, os.O_RDONLY, 0)
    if fd < 0:
        return None
    try:
        sem = lib.sem_open(mutex, 0)
        if sem in (None, c.c_void_p(-1).value):
            return None
        sem = c.c_void_p(sem)
        try:
            if lib.sem_trywait(sem):
                return None
            try:
                with mmap.mmap(fd, 65536, access=mmap.ACCESS_READ) as buf:
                    assert buf[:4] == struct.pack("<I", 65536)
                    return buf[4:].split(b"\0", 1)[0]
            finally:
                lib.sem_post(sem)
        finally:
            lib.sem_close(sem)
    finally:
        os.close(fd)


def expect(expected):
    deadline = time.monotonic() + 5
    while read() != expected:
        if time.monotonic() >= deadline:
            raise AssertionError(f"FMO did not become {expected!r}")
        time.sleep(0.01)


def send(proc, body):
    proc.stdin.write(struct.pack("<I", len(body)) + body)
    proc.stdin.flush()
    expect(body)


record = b"0" * 32 + ".name\x01さくら\r\n".encode()
with subprocess.Popen(command, stdin=subprocess.PIPE) as proc:
    send(proc, record)
    assert subprocess.run(command, input=b"", timeout=3).returncode == 1
    expect(record)
    # Kill a reader after acquiring the semaphore. No post is possible.
    reader = """
import ctypes as c, sys
lib = c.CDLL(None)
lib.sem_open.restype = c.c_void_p
lib.sem_open.argtypes = [c.c_char_p, c.c_int]
sem = lib.sem_open(sys.argv[1].encode(), 0)
assert sem not in (None, c.c_void_p(-1).value)
assert lib.sem_trywait(c.c_void_p(sem)) == 0
print("locked", flush=True)
sys.stdin.read()
"""
    with subprocess.Popen([sys.executable, "-I", "-S", "-c", reader, mutex.decode()],
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as client:
        assert client.stdout.readline() == b"locked\n"
        client.kill()
        client.wait(timeout=3)
    send(proc, b"")
    send(proc, record)
    proc.stdin.close()  # Same EOF as when the owning app dies.
    assert proc.wait(timeout=3) == 0
expect(None)
# Reproduce a parent crash with the publisher still running.
child = "import subprocess,sys,os; p=subprocess.Popen(sys.argv[1:],stdin=subprocess.PIPE);p.stdin.write(sys.stdin.buffer.read(100));p.stdin.flush();print('ok',flush=True);sys.stdin.read()"
with subprocess.Popen([sys.executable, "-c", child, *command], stdin=subprocess.PIPE, stdout=subprocess.PIPE) as parent:
    parent.stdin.write(struct.pack("<I", 96) + record.ljust(96))
    parent.stdin.flush()
    expect(record.ljust(96))
    parent.kill()
    parent.wait(timeout=3)
    expect(None)
print("FMO read, competing owner, removal, abandoned semaphore, EOF and parent crash passed")
