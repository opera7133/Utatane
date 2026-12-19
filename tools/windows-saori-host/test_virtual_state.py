"""Host-side tests for the snapshot boundary. No guest execution needed."""
import io
import runpy
import struct
import unittest
from pathlib import Path

host = runpy.run_path(str(Path(__file__).with_name("utatane-windows-saori-host.py")))


def packet(payload):
    return io.BytesIO(struct.pack("<I", len(payload)) + payload)


class VirtualStateTests(unittest.TestCase):
    def test_binary_round_trip_omits_logs(self):
        files = {"記録.dat": bytearray(b"\0\xff"), "trace.log": bytearray(b"ignored")}
        snapshot = host["save_state"](files)
        self.assertEqual(host["restore_state"](packet(snapshot)), {"記録.dat": b"\0\xff"})

    def test_rejects_paths_truncation_and_oversize(self):
        for payload in [b'{"../a":""}', b'{"..\\\\a":""}', b'{"C:a":""}', b'{"a":"@@@"}', b'[]']:
            with self.subTest(payload=payload), self.assertRaises(host["HostError"]):
                host["restore_state"](packet(payload))
        with self.assertRaises(host["HostError"]):
            host["restore_state"](io.BytesIO(b"\x03\0\0\0{}"))
        with self.assertRaises(host["HostError"]):
            host["save_state"]({"record": bytearray(host["MAX_FRAME"])})

    def test_backup_is_independent_of_truncation(self):
        vm = object.__new__(host["WindowsDLLVM"])
        original = bytearray(b"old")
        vm.files = {"save": original}
        vm.handles = {100: [original, 0, False]}
        vm.wide_string = lambda value: value
        self.assertEqual(vm.win_CopyFileExW("save", "save.bak", 0, 0, 0, 0), 1)
        original.clear()
        self.assertEqual(vm.files["save.bak"], b"old")
        self.assertEqual(vm.win_CopyFileExW("save", "..\\outside", 0, 0, 0, 0), 0)
        self.assertIsNone(vm.virtual_path("C:\\Windows\\file.txt"))


if __name__ == "__main__":
    unittest.main()
