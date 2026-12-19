#!/usr/bin/env python3
"""Experimental interpreter for explicitly approved Windows SHIORI and SAORI modules."""
import base64
import hashlib
import json
import os
import re
import stat
import struct
import sys
import time
import unicodedata

try:
    import pefile
    import unicorn as uc
    from unicorn import x86_const as reg
except ImportError:
    pefile = uc = reg = None

PAGE = 4096
IMAGE = 0x60000000
THUNKS = 0x100000
RETURN = THUNKS + 0x10000
HEAP = 0x1000000
HEAP_END = 0x5000000
STACK_END = 0x8000000
STACK_SIZE = 1 << 20
GDT = 0x9000000
TEB = GDT + PAGE
MAX_DLL = 16 << 20
MAX_IMAGE = 64 << 20
MAX_FRAME = 1 << 20
ERROR_FRAME = 0xFFFFFFFF
DIRECTORY = b"C:\\Utatane\\SAORI\\"
MODULE = DIRECTORY + b"module.dll"
KERNEL = b"kernel32.dll"


class HostError(Exception):
    pass


def aligned(size):
    return (size + PAGE - 1) & -PAGE


def safe_import_name(name):
    return re.sub(rb"[^a-zA-Z0-9_.!@?-]", b"?", name[:192]).decode()


def winapi(argc):
    def decorate(function):
        function.argc = argc
        return function
    return decorate


SYSTEM_IMPORTS = {
    b"user32.dll": {b"FindWindowA"},
    b"bcryptprimitives.dll": {b"ProcessPrng"},
    b"bcrypt.dll": {b"BCryptGenRandom"},
    b"advapi32.dll": {b"SystemFunction036"},
    b"api-ms-win-core-synch-l1-2-0.dll": {b"WakeByAddressSingle", b"WakeByAddressAll"},
    b"ntdll.dll": {b"NtReadFile", b"NtWriteFile", b"RtlNtStatusToDosError"},
}


class WindowsDLLVM:
    def __init__(self, data):
        if pefile is None:
            raise HostError("missing Python helper dependencies (see requirements.txt)")
        pe = pefile.PE(data=data)
        machine = pe.FILE_HEADER.Machine
        self.wide = (machine, pe.PE_TYPE) == (0x8664, 0x20B)
        if not pe.is_dll() or not (self.wide or (machine, pe.PE_TYPE) == (0x14C, 0x10B)):
            raise HostError("expected an x86 or x64 Windows DLL")
        if any(section.Name.startswith(b"UPX") for section in pe.sections):
            raise HostError("unsupported packed PE image: UPX")
        if not 0 < pe.OPTIONAL_HEADER.SizeOfImage <= MAX_IMAGE:
            raise HostError("PE image exceeds size limit")
        directories = pe.OPTIONAL_HEADER.DATA_DIRECTORY
        for kind in ("COM_DESCRIPTOR", "DELAY_IMPORT"):
            index = pefile.DIRECTORY_ENTRY["IMAGE_DIRECTORY_ENTRY_" + kind]
            if index < len(directories) and directories[index].VirtualAddress:
                raise HostError(f"unsupported PE directory: {kind}")
        self.cpu = uc.Uc(uc.UC_ARCH_X86, uc.UC_MODE_64 if self.wide else uc.UC_MODE_32)
        self.pointer = "<Q" if self.wide else "<I"
        self.word = struct.calcsize(self.pointer)
        self.sp, self.ip, self.result = ((reg.UC_X86_REG_RSP, reg.UC_X86_REG_RIP, reg.UC_X86_REG_RAX)
                                         if self.wide else
                                         (reg.UC_X86_REG_ESP, reg.UC_X86_REG_EIP, reg.UC_X86_REG_EAX))
        self.arg_regs = (reg.UC_X86_REG_RCX, reg.UC_X86_REG_RDX, reg.UC_X86_REG_R8, reg.UC_X86_REG_R9)
        self.thunks, self.imports, self.memory, self.tls = {}, {}, {}, {}
        self.guest_thunk_end = 0
        # Mapping per allocation invalidates translated blocks during heavy heap use.
        self.cpu.mem_map(HEAP, HEAP_END - HEAP, uc.UC_PROT_READ | uc.UC_PROT_WRITE)
        self.free_ranges = [(HEAP, HEAP_END - HEAP)]
        self.libraries = {name: 0x10001 + n for n, name in enumerate([KERNEL, *SYSTEM_IMPORTS])}
        self.last_error = 0
        self.exception_filter = 0
        self.handles, self.files = {}, {}
        self.started = time.monotonic()
        self.cpu.mem_map(STACK_END - STACK_SIZE, STACK_SIZE, uc.UC_PROT_READ | uc.UC_PROT_WRITE)
        self.cpu.mem_map(THUNKS, RETURN - THUNKS + PAGE, uc.UC_PROT_READ | uc.UC_PROT_EXEC)
        self.cpu.hook_add(uc.UC_HOOK_CODE, self.dispatch, begin=THUNKS, end=RETURN - 1)
        self.configure_thread()
        self.locale_name = self.copy(b"00000411\0")
        self.tls_callbacks = []
        self.load_image(pe)
        self.command_line_w = self.copy((MODULE.decode() + "\0").encode("utf-16-le"))
        self.command_line = self.copy(MODULE + b"\0")

    def configure_thread(self):
        self.cpu.mem_map(TEB, PAGE, uc.UC_PROT_READ | uc.UC_PROT_WRITE)
        if self.wide:
            self.cpu.mem_write(TEB, struct.pack("<QQQ", 0xFFFFFFFFFFFFFFFF, STACK_END, STACK_END - STACK_SIZE))
            self.cpu.mem_write(TEB + 0x30, struct.pack("<Q", TEB))
            self.cpu.reg_write(reg.UC_X86_REG_GS_BASE, TEB)
            return

        def data_segment(base):
            return struct.pack("<HHBBBB", 0xFFFF, base & 0xFFFF, (base >> 16) & 0xFF,
                               0x93, 0xCF, base >> 24)

        self.cpu.mem_map(GDT, PAGE, uc.UC_PROT_READ)
        self.cpu.mem_write(GDT, bytes(8) + data_segment(0) + data_segment(TEB))
        self.cpu.reg_write(reg.UC_X86_REG_GDTR, (0, GDT, 23, 0))
        for register in (reg.UC_X86_REG_DS, reg.UC_X86_REG_ES, reg.UC_X86_REG_SS):
            self.cpu.reg_write(register, 8)
        self.cpu.reg_write(reg.UC_X86_REG_FS, 16)
        self.cpu.mem_write(TEB, struct.pack("<III", 0xFFFFFFFF, STACK_END, STACK_END - STACK_SIZE))
        self.u32(TEB + 0x18, TEB)

    def load_image(self, pe):
        preferred = pe.OPTIONAL_HEADER.ImageBase
        size = aligned(pe.OPTIONAL_HEADER.SizeOfImage)
        if getattr(pe, "DIRECTORY_ENTRY_BASERELOC", None):
            self.base = IMAGE
        elif 0x10000000 <= preferred <= 0x70000000 and preferred % PAGE == 0:
            self.base = preferred
        else:
            raise HostError("PE image cannot be relocated")
        self.image_size = size
        table = getattr(pe, "DIRECTORY_ENTRY_EXPORT", None)
        self.exports = {entry.name: self.base + entry.address for entry in table.symbols
                        if entry.name and not entry.forwarder} if table else {}
        if b"request" not in self.exports:
            raise HostError("missing DLL request export")
        self.entry = pe.OPTIONAL_HEADER.AddressOfEntryPoint
        bindings = []
        for library in getattr(pe, "DIRECTORY_ENTRY_IMPORT", ()):
            library_name = library.dll.lower()
            if library_name not in self.libraries:
                label = safe_import_name(library_name)
                raise HostError(f"unsupported Windows dependency: {label}")
            for symbol in library.imports:
                name = symbol.name or f"ordinal {symbol.ordinal}".encode()
                rva = symbol.address - preferred
                if not 0 <= rva <= size - self.word:
                    raise HostError("PE import slot outside image")
                bindings.append((self.base + rva, self.thunk(library_name, name)))
        data = pe.get_memory_mapped_image(max_virtual_address=MAX_IMAGE, ImageBase=self.base)
        if len(data) > size:
            raise HostError("PE mapped image exceeds declared size")
        self.cpu.mem_map(self.base, size, uc.UC_PROT_READ)
        self.cpu.mem_write(self.base, data)
        occupied = aligned(pe.OPTIONAL_HEADER.SizeOfHeaders)
        for section in sorted(pe.sections, key=lambda item: item.VirtualAddress):
            length = aligned(max(section.Misc_VirtualSize, section.SizeOfRawData))
            if not length:
                continue
            rva = section.VirtualAddress
            executable = bool(section.Characteristics & 0x20000000)
            writable = bool(section.Characteristics & 0x80000000)
            if rva % PAGE or rva < occupied or rva + length > size or (executable and writable):
                raise HostError("unsupported PE section layout or permissions")
            occupied = rva + length
            access = uc.UC_PROT_READ | (uc.UC_PROT_EXEC if executable else 0) | (uc.UC_PROT_WRITE if writable else 0)
            self.cpu.mem_protect(self.base + rva, length, access)
        for address, thunk in bindings:
            self.cpu.mem_write(address, struct.pack(self.pointer, thunk))

        tls_index = pefile.DIRECTORY_ENTRY["IMAGE_DIRECTORY_ENTRY_TLS"]
        if tls_index < len(pe.OPTIONAL_HEADER.DATA_DIRECTORY):
            tls = pe.OPTIONAL_HEADER.DATA_DIRECTORY[tls_index]
            if tls.VirtualAddress:
                self.setup_static_tls(self.base + tls.VirtualAddress, size)

    def setup_static_tls(self, address, size):
        # Read the relocated TLS directory. This VM has one module and one thread.
        def check(start, length):
            if not self.base <= start <= self.base + size - length:
                raise HostError("invalid PE TLS address")

        length = 4 * self.word + 8
        check(address, length)
        start, end, index, callbacks, zero, _ = struct.unpack(
            "<" + self.pointer[1] * 4 + "II", self.cpu.mem_read(address, length))
        if end < start or end - start + zero > MAX_FRAME:
            raise HostError("invalid PE TLS template")
        template = b""
        if end > start:
            check(start, end - start)
            template = bytes(self.cpu.mem_read(start, end - start))
        check(index, 4)
        self.u32(index, 0)
        block = self.copy((template + bytes(zero)) or b"\0")
        vector = self.copy(struct.pack(self.pointer, block))
        self.cpu.mem_write(TEB + (0x58 if self.wide else 0x2C), struct.pack(self.pointer, vector))
        if callbacks:
            for i in range(64):
                slot = callbacks + self.word * i
                check(slot, self.word)
                callback, = struct.unpack(self.pointer, self.cpu.mem_read(slot, self.word))
                if not callback:
                    break
                check(callback, 1)
                self.tls_callbacks.append(callback)
            else:
                raise HostError("too many PE TLS callbacks")

    def thunk(self, library, name):
        key = library, name
        if key not in self.thunks:
            address = THUNKS + len(self.thunks) * 32
            if address >= RETURN:
                raise HostError("too many Windows imports")
            label = safe_import_name(library + b"!" + name)
            method = None
            if library == KERNEL or name in SYSTEM_IMPORTS.get(library, ()):
                method = getattr(self, "win_" + name.decode("ascii", "replace"), None)
            self.thunks[key] = address
            if key == (KERNEL, b"EnumSystemLocalesA"):
                # Invoke the guest callback with the single virtual locale, then
                # return success using the Windows calling convention.
                locale = struct.pack("<I", self.locale_name)
                if self.wide:
                    code = b"\x48\x89\xc8\xb9" + locale + b"\x48\x83\xec\x28\xff\xd0\x48\x83\xc4\x28\xb8\x01\0\0\0\xc3"
                else:
                    code = b"\x8b\x44\x24\x04\x68" + locale + b"\xff\xd0\xb8\x01\0\0\0\xc2\x08\0"
                self.guest_thunk_start = address
                self.guest_thunk_end = address + len(code)
            else:
                self.imports[address] = (label, method)
                code = b"\xc3" if self.wide or method is None else struct.pack("<BH", 0xc2, 4 * method.argc)
            self.cpu.mem_write(address, code)
        return self.thunks[key]

    def dispatch(self, cpu, address, _size, _userdata):
        if self.guest_thunk_end and self.guest_thunk_start <= address < self.guest_thunk_end:
            return
        label, method = self.imports.get(address, ("invalid import entry", None))
        if time.monotonic() > self.deadline:
            raise HostError("Windows API execution timed out")
        if method is None:
            raise HostError(f"unsupported Windows API: {label}")
        if self.wide:
            args = [cpu.reg_read(register) for register in self.arg_regs[:method.argc]]
            if method.argc > 4:
                count = method.argc - 4
                args += struct.unpack(f"<{count}Q", cpu.mem_read(cpu.reg_read(self.sp) + 40, count * 8))
        else:
            args = struct.unpack(f"<{method.argc}I", cpu.mem_read(cpu.reg_read(self.sp) + 4, method.argc * 4))
        result = method(*args)
        cpu.reg_write(self.result, result & ((1 << (8 * self.word)) - 1))

    def call(self, address, *args):
        stack = STACK_END - (40 if self.wide else 4 * (1 + len(args)))
        self.cpu.reg_write(self.sp, stack)
        self.cpu.reg_write(reg.UC_X86_REG_EFLAGS, 0x202)
        self.cpu.mem_write(stack, struct.pack(self.pointer, RETURN))
        if self.wide:
            self.cpu.mem_write(stack + 8, bytes(32))
            for register, value in zip(self.arg_regs, args):
                self.cpu.reg_write(register, value)
        elif args:
            self.cpu.mem_write(stack + 4, struct.pack(f"<{len(args)}I", *args))
        # Per-instruction hooks overwhelm long Rust initialization. Bound execution
        # by Unicorn's wall clock and the independent IPC deadline in the parent.
        self.deadline = time.monotonic() + 3.8
        try:
            self.cpu.emu_start(address, RETURN, timeout=3_800_000)
        except uc.UcError as error:
            raise HostError(f"guest execution failed: {error}") from error
        if self.cpu.reg_read(self.ip) != RETURN:
            raise HostError("guest execution limit exceeded")
        return self.cpu.reg_read(self.result)

    def allocate(self, size):
        if not 0 <= size <= MAX_IMAGE:
            return 0
        pages = aligned(max(1, size))
        for index, (address, available) in enumerate(self.free_ranges):
            if available < pages:
                continue
            self.cpu.mem_write(address, bytes(pages))
            self.memory[address] = size, pages
            self.free_ranges[index:index + 1] = [(address + pages, available - pages)] if available > pages else []
            return address
        return 0

    def release(self, address):
        allocation = self.memory.pop(address, None)
        if allocation is None:
            return address
        pages = allocation[1]
        ranges = sorted([*self.free_ranges, (address, pages)])
        self.free_ranges = []
        for start, length in ranges:
            if self.free_ranges and sum(self.free_ranges[-1]) == start:
                previous, previous_length = self.free_ranges.pop()
                start, length = previous, previous_length + length
            self.free_ranges.append((start, length))
        return 0

    def copy(self, data):
        address = self.allocate(len(data))
        if not address:
            raise HostError("guest heap exhausted")
        self.cpu.mem_write(address, bytes(data))
        return address

    def u32(self, address, value=None):
        if value is None:
            return struct.unpack("<I", self.cpu.mem_read(address, 4))[0]
        self.cpu.mem_write(address, struct.pack("<I", value & 0xFFFFFFFF))

    def c_string(self, address, unit=1, limit=MAX_FRAME):
        data = bytearray()
        for index in range(0, limit, unit):
            part = self.cpu.mem_read(address + index, unit)
            if part == bytes(unit):
                return bytes(data)
            data.extend(part)
        raise HostError("unterminated Windows string")

    @winapi(4)
    def win_VirtualProtect(self, address, size, protection, previous):
        # Permit CRT updates of read-only data, keeping code pages immutable.
        if protection not in (2, 4) or not size:
            return 0
        first, end = address & -PAGE, aligned(address + size)
        for low, high, access in self.cpu.mem_regions():
            if self.base <= first and low <= first and end <= min(high + 1, self.base + self.image_size) and not access & uc.UC_PROT_EXEC:
                self.u32(previous, 4 if access & uc.UC_PROT_WRITE else 2)
                self.cpu.mem_protect(first, end - first, 3 if protection == 4 else 1)
                return 1
        return 0

    @winapi(3)
    def win_GetModuleFileNameW(self, module, output, size):
        if module not in (self.base, 0) or not size:
            return 0
        path = MODULE[:size - 1].decode()
        self.cpu.mem_write(output, (path + "\0").encode("utf-16-le"))
        return len(path) if len(path) == len(MODULE) else size

    @winapi(3)
    def win_GetEnvironmentVariableW(self, _name, _output, _size):
        self.last_error = 203
        return 0

    @winapi(2)
    def win_GetCurrentDirectoryW(self, size, output):
        name = DIRECTORY[:-1].decode()
        if size <= len(name):
            return len(name) + 1
        self.cpu.mem_write(output, (name + "\0").encode("utf-16-le"))
        return len(name)

    @winapi(2)
    def win_GetConsoleMode(self, _handle, _output):
        self.last_error = 6
        return 0

    @winapi(0)
    def win_GetConsoleOutputCP(self):
        return 0

    @winapi(7)
    def win_FormatMessageW(self, _flags, _source, _code, _lang, _buffer, _size, _args):
        self.last_error = 317
        return 0

    @staticmethod
    def valid_name(path):
        return (isinstance(path, str) and 0 < len(path) <= 255 and path not in (".", "..")
                and not any(c in path for c in "\\\x00/:"))

    def virtual_path(self, pointer):
        # Names are keys in a private, per-process map. No host filesystem access.
        path = self.wide_string(pointer).replace("/", "\\").casefold()
        if path.startswith("\\\\?\\"):
            path = path[4:]
        root = DIRECTORY.decode().casefold()
        if path.startswith(root):
            path = path[len(root):]
        while path.startswith(".\\"):
            path = path[2:]
        if not self.valid_name(path):
            return None
        return path

    @winapi(7)
    def win_CreateFileW(self, name, access, _share, _security, disposition, _flags, _template):
        path = self.virtual_path(name)
        if path is None or disposition not in range(1, 6):
            self.last_error = 5
            return -1
        exists = path in self.files
        if not exists and disposition in (3, 5):
            self.last_error = 2
            return -1
        if exists and disposition == 1:
            self.last_error = 80
            return -1
        if (not exists and len(self.files) >= 64) or len(self.handles) >= 128:
            self.last_error = 4
            return -1
        if not exists:
            self.files[path] = bytearray()
        data = self.files[path]
        if disposition in (2, 5):
            data.clear()
        self.last_error = 183 if exists and disposition in (2, 4) else 0
        handle = next(i for i in range(100, 228) if i not in self.handles)
        self.handles[handle] = [data, 0, bool(access & 4 and not access & 0x40000002)]
        return handle

    @winapi(1)
    def win_CloseHandle(self, handle):
        if self.handles.pop(handle, None) is not None:
            return 1
        self.last_error = 6
        return 0

    @winapi(1)
    def win_FlushFileBuffers(self, handle):
        return int(handle in self.handles)

    def transfer_file(self, write, handle, buffer, size):
        entry = self.handles.get(handle)
        if not entry or size > MAX_FRAME:
            self.last_error = 6 if not entry else 87
            return None
        data, position, append = entry
        if write:
            if append:
                position = len(data)
            end = position + size
            if end > MAX_FRAME or sum(map(len, self.files.values())) + max(0, end - len(data)) > 4 * MAX_FRAME:
                self.last_error = 112
                return None
            if position > len(data):
                data.extend(bytes(position - len(data)))
            if size:
                data[position:end] = self.cpu.mem_read(buffer, size)
        else:
            size = min(size, max(0, len(data) - position))
            if size:
                self.cpu.mem_write(buffer, bytes(data[position:position + size]))
        entry[1] = position + size
        return size

    @winapi(5)
    def win_WriteFile(self, handle, buffer, size, written, overlapped):
        count = None if overlapped else self.transfer_file(True, handle, buffer, size)
        if written:
            self.u32(written, count or 0)
        return int(count is not None)

    def nt_transfer(self, write, handle, iosb, buffer, size, offset):
        count = None if offset else self.transfer_file(write, handle, buffer, size)
        status = 0xC0000008 if count is None else 0xC0000011 if not write and not count and size else 0
        self.cpu.mem_write(iosb, struct.pack(self.pointer + self.pointer[1], status, count or 0))
        return status

    @winapi(9)
    def win_NtWriteFile(self, handle, _event, _apc, _context, iosb, buffer, size, offset, _key):
        return self.nt_transfer(True, handle, iosb, buffer, size, offset)

    @winapi(9)
    def win_NtReadFile(self, handle, _event, _apc, _context, iosb, buffer, size, offset, _key):
        return self.nt_transfer(False, handle, iosb, buffer, size, offset)

    @winapi(1)
    def win_RtlNtStatusToDosError(self, status):
        return {0: 0, 0xC0000008: 6, 0xC0000011: 38}.get(status, 317)

    @winapi(4)
    def win_GetFullPathNameW(self, name, size, buffer, part):
        path = self.virtual_path(name)
        if not path:
            self.last_error = 3
            return 0
        full = (DIRECTORY.decode() + path + "\0").encode("utf-16-le")
        if size < len(full) // 2:
            return len(full) // 2
        self.cpu.mem_write(buffer, full)
        if part:
            self.cpu.mem_write(part, struct.pack(self.pointer, buffer + 2 * len(DIRECTORY)))
        return len(full) // 2 - 1

    @winapi(6)
    def win_FindFirstFileExW(self, _name, _level, _result, _search, _filter, _flags):
        self.last_error = 2
        return -1

    @winapi(3)
    def win_GetModuleHandleExW(self, flags, name, output):
        if flags & 4:
            handle = self.base if self.base <= name < self.base + self.image_size else 0
        else:
            handle = self.win_GetModuleHandleW(name)
        self.cpu.mem_write(output, struct.pack(self.pointer, handle))
        return int(bool(handle))

    @winapi(0)
    def win_GetCurrentThread(self):
        return -2

    @winapi(2)
    def win_GetFileInformationByHandle(self, handle, output):
        if handle not in self.handles:
            self.last_error = 6
            return 0
        size = len(self.handles[handle][0])
        self.cpu.mem_write(output, struct.pack("<13I", 0x80, 0, 0, 0, 0, 0, 0, 1, 0, size, 1, 0, handle))
        return 1

    @winapi(2)
    def win_GetFileSize(self, handle, high):
        if handle not in self.handles:
            self.last_error = 6
            return -1
        if high:
            self.u32(high, 0)
        return len(self.handles[handle][0])

    @winapi(5)
    def win_ReadFile(self, handle, buffer, size, read, overlapped):
        count = None if overlapped else self.transfer_file(False, handle, buffer, size)
        if read:
            self.u32(read, count or 0)
        return int(count is not None)

    @winapi(6)
    def win_CopyFileExW(self, source, destination, _progress, _data, cancel, flags):
        old, new = self.virtual_path(source), self.virtual_path(destination)
        if old not in self.files:
            self.last_error = 2
            return 0
        # A virtual copy completes atomically without intermediate progress updates.
        if cancel and self.u32(cancel):
            self.last_error = 1235
            return 0
        if not new or old == new or (new in self.files and flags & 1):
            self.last_error = 5
            return 0
        if (len(self.files) >= 64 and new not in self.files
                or sum(map(len, self.files.values())) + len(self.files[old]) > 4 * MAX_FRAME):
            self.last_error = 112
            return 0
        self.files[new] = self.files[old].copy()
        return 1

    @winapi(4)
    def win_SetFileInformationByHandle(self, handle, kind, info, size):
        if handle not in self.handles:
            self.last_error = 6
            return 0
        if kind in (5, 6) and size >= 8:  # FileAllocationInfo / FileEndOfFileInfo
            length, = struct.unpack("<Q", self.cpu.mem_read(info, 8))
            data = self.handles[handle][0]
            if kind == 5 and len(data) <= length <= MAX_FRAME:
                return 1
            if length <= MAX_FRAME and sum(map(len, self.files.values())) + length - len(data) <= 4 * MAX_FRAME:
                del data[length:]
                data.extend(bytes(length - len(data)))
                return 1
        self.last_error = 87
        return 0

    def start(self):
        for callback in self.tls_callbacks:
            self.call(callback, self.base, 1, 0)
        if self.entry and not self.call(self.base + self.entry, self.base, 1, 0):
            raise HostError("DllMain rejected load")
        load = self.exports.get(b"loadu") or self.exports.get(b"load")
        if load and not self.call(load, self.copy(DIRECTORY + b"\0"), len(DIRECTORY)):
            raise HostError("DLL rejected load")

    def request(self, data):
        pointer = self.copy(data + b"\0")
        length_address = self.copy(struct.pack("<i", len(data)))
        result = self.call(self.exports[b"request"], pointer, length_address)
        length = self.u32(length_address)
        self.release(length_address)
        if not result and length == 0:
            return b""
        if not 0 <= length <= min(MAX_FRAME, self.memory.get(result, (-1,))[0]):
            raise HostError("invalid DLL response buffer")
        response = self.cpu.mem_read(result, length) if length else b""
        self.release(result)
        return response

    def close(self):
        if unload := self.exports.get(b"unload"):
            self.call(unload)
        if self.entry:
            self.call(self.base + self.entry, self.base, 0, 0)
        for callback in self.tls_callbacks:
            self.call(callback, self.base, 0, 0)

    @winapi(1)
    def win_GetSystemTimeAsFileTime(self, output):
        self.cpu.mem_write(output, struct.pack("<Q", 116444736000000000 + time.time_ns() // 100))
        return 0

    win_GetSystemTimePreciseAsFileTime = win_GetSystemTimeAsFileTime

    @winapi(1)
    def win_GetLocalTime(self, output):
        now = time.time()
        t = time.localtime(now)
        self.cpu.mem_write(output, struct.pack("<8H", t.tm_year, t.tm_mon, (t.tm_wday + 1) % 7,
                                               t.tm_mday, t.tm_hour, t.tm_min, t.tm_sec, int(now * 1000) % 1000))
        return 0

    @winapi(1)
    def win_QueryPerformanceCounter(self, output):
        self.cpu.mem_write(output, struct.pack("<Q", time.monotonic_ns() // 100))
        return 1

    @winapi(0)
    def win_GetProcessHeap(self):
        return 1

    win_GetCurrentProcessId = win_GetProcessHeap

    @winapi(0)
    def win_IsDebuggerPresent(self):
        return 0

    win_IsThreadAFiber = win_IsDebuggerPresent

    @winapi(1)
    def win_IsProcessorFeaturePresent(self, feature):
        return int(feature in (3, 6, 10))

    @winapi(1)
    def win_EncodePointer(self, pointer):
        return pointer

    win_DecodePointer = win_EncodePointer

    @winapi(1)
    def win_InitializeSListHead(self, address):
        self.cpu.mem_write(address, bytes(2 * self.word))
        return 0

    @winapi(1)
    def win_InterlockedFlushSList(self, address):
        first, = struct.unpack(self.pointer, self.cpu.mem_read(address, self.word))
        self.win_InitializeSListHead(address)
        return first

    @winapi(3)
    def win_InitializeCriticalSectionEx(self, address, _spin, _flags):
        self.win_InitializeCriticalSection(address)
        return 1

    @winapi(1)
    def win_FlsAlloc(self, _callback):
        return self.win_TlsAlloc()

    @winapi(0)
    def win_GetCommandLineW(self):
        return self.command_line_w

    def wide_string(self, pointer):
        return self.c_string(pointer, unit=2, limit=65536).decode("utf-16-le")

    @winapi(1)
    def win_GetModuleHandleW(self, name):
        return self.libraries.get(self.wide_string(name).lower().encode(), 0) if name else self.base

    @winapi(3)
    def win_LoadLibraryExW(self, name, _file, _flags):
        return self.win_GetModuleHandleW(name)

    @winapi(1)
    def win_FreeLibrary(self, handle):
        return int(handle in self.libraries.values())

    @winapi(2)
    def win_ProcessPrng(self, output, count):
        if count > MAX_FRAME:
            raise HostError("guest random request exceeds limit")
        if count:
            self.cpu.mem_write(output, os.urandom(count))
        return 1

    win_SystemFunction036 = win_ProcessPrng

    @winapi(4)
    def win_BCryptGenRandom(self, algorithm, output, count, flags):
        if algorithm or flags != 2:
            return 0xC000000D
        self.win_ProcessPrng(output, count)
        return 0

    @winapi(2)
    def win_GlobalAlloc(self, flags, size):
        return self.allocate(size) if not flags & ~0x40 else 0

    @winapi(1)
    def win_GlobalFree(self, address):
        return self.release(address)

    @winapi(1)
    def win_GlobalLock(self, address):
        return address if address in self.memory else 0

    @winapi(3)
    def win_HeapAlloc(self, _heap, flags, size):
        return self.allocate(size) if not flags & ~0x0C else 0

    @winapi(3)
    def win_HeapFree(self, _heap, _flags, address):
        return int(not self.release(address))

    @winapi(3)
    def win_HeapSize(self, _heap, _flags, address):
        return self.memory.get(address, (-1,))[0]

    @winapi(4)
    def win_HeapReAlloc(self, _heap, flags, address, size):
        original = self.memory.get(address)
        if original is None or flags & ~0x0C:
            return 0
        replacement = self.allocate(size)
        if replacement:
            count = min(size, original[0])
            if count:
                self.cpu.mem_write(replacement, bytes(self.cpu.mem_read(address, count)))
            self.release(address)
        return replacement

    @winapi(3)
    def win_HeapCreate(self, _options, _initial, _maximum):
        return 1

    @winapi(1)
    def win_HeapDestroy(self, _heap):
        return 1

    @winapi(4)
    def win_VirtualAlloc(self, address, size, kind, protection):
        return self.allocate(size) if not address and not kind & ~0x3000 and protection == 4 else 0

    @winapi(3)
    def win_VirtualFree(self, address, size, kind):
        return int(kind == 0x8000 and not size and not self.release(address))

    @winapi(1)
    def win_GetModuleHandleA(self, name):
        return self.libraries.get(self.c_string(name, limit=260).lower(), 0) if name else self.base

    win_LoadLibraryA = win_GetModuleHandleA

    @winapi(2)
    def win_GetProcAddress(self, library, name):
        if library == self.libraries[KERNEL] and name > 0xFFFF:
            symbol = self.c_string(name, limit=256)
            if hasattr(self, "win_" + symbol.decode("ascii", "replace")):
                return self.thunk(KERNEL, symbol)
        return 0

    @winapi(3)
    def win_GetModuleFileNameA(self, module, output, size):
        if module not in (self.base, 0) or not size:
            return 0
        path = MODULE[:size - 1]
        self.cpu.mem_write(output, path + b"\0")
        return len(path) if len(path) == len(MODULE) else size

    @winapi(0)
    def win_GetCommandLineA(self):
        return self.command_line

    @winapi(1)
    def win_GetStartupInfoA(self, output):
        size = 104 if self.wide else 68
        self.cpu.mem_write(output, struct.pack("<I", size) + bytes(size - 4))
        return 0

    @winapi(0)
    def win_GetVersion(self):
        return 0x17700006

    @winapi(1)
    def win_GetVersionExA(self, output):
        size = self.u32(output)
        if size not in (148, 156):
            return 0
        self.cpu.mem_write(output, struct.pack("<IIIII", size, 6, 0, 6000, 2) + bytes(size - 20))
        return 1

    @winapi(1)
    def win_SetUnhandledExceptionFilter(self, address):
        previous = self.exception_filter
        self.exception_filter = address
        return previous

    @winapi(0)
    def win_GetCurrentProcess(self):
        return -1

    @winapi(0)
    def win_GetCurrentThreadId(self):
        return 1

    @winapi(0)
    def win_GetTickCount(self):
        return int((time.monotonic() - self.started) * 1000) & 0xFFFFFFFF

    @winapi(0)
    def win_GetACP(self):
        return 932

    win_GetOEMCP = win_GetACP

    @winapi(1)
    def win_IsValidCodePage(self, code_page):
        return int(code_page in (932, 1252, 65001))

    @winapi(2)
    def win_GetCPInfo(self, code_page, output):
        if code_page not in (0, 1, 932, 1252, 65001):
            return 0
        japanese = code_page in (0, 1, 932)
        maximum = 2 if japanese else (4 if code_page == 65001 else 1)
        lead = b"\x81\x9f\xe0\xfc" if japanese else b""
        self.cpu.mem_write(output, struct.pack("<I", maximum) + b"?\0" + lead.ljust(14, b"\0"))
        return 1

    @winapi(0)
    def win_GetUserDefaultLCID(self):
        return 0x411

    @winapi(2)
    def win_IsValidLocale(self, locale, _flags):
        return int(locale in (0, 0x411, 0x400, 0x800))

    @winapi(4)
    def win_GetLocaleInfoA(self, locale, kind, output, capacity):
        return self.locale_info(locale, kind, output, capacity, "cp932", 1)

    @winapi(4)
    def win_GetLocaleInfoW(self, locale, kind, output, capacity):
        return self.locale_info(locale, kind, output, capacity, "utf-16-le", 2)

    def locale_info(self, locale, kind, output, capacity, encoding, unit):
        lookup = {
            1: "0411", 2: "日本語 (日本)", 3: "JPN", 4: "日本語", 5: "81", 6: "日本",
            7: "JPN", 8: "日本", 9: "0411", 10: "81", 11: "932", 12: ";",
            14: ".", 15: ",", 16: "3;0", 17: "2", 18: "1", 19: "0123456789",
            20: "¥", 21: "JPY", 22: ".", 23: ",", 24: "3;0", 25: "0", 26: "0", 27: "0", 28: "/", 29: ":", 30: "yyyy/MM/dd",
            0x50: "", 0x51: "-", 0x52: "1", 0x53: "1", 0x54: "0", 0x55: "0",
            0x56: "0", 0x57: "0", 0x1001: "Japanese", 0x1002: "Japan", 0x1004: "932", 0x1005: "H:mm:ss",
        }
        value = lookup.get(kind & ~0x80000000) if self.win_IsValidLocale(locale, 0) else None
        if value is None:
            self.last_error = 87
            return 0
        return self.conversion_result(output, capacity, value.encode(encoding) + bytes(unit), unit)

    @winapi(0)
    def win_GetLastError(self):
        return self.last_error

    @winapi(1)
    def win_SetLastError(self, code):
        self.last_error = code
        return 0

    @winapi(0)
    def win_TlsAlloc(self):
        for slot in range(64):
            if slot not in self.tls:
                self.tls[slot] = 0
                return slot
        return 0xFFFFFFFF

    @winapi(1)
    def win_TlsFree(self, slot):
        return int(self.tls.pop(slot, None) is not None)

    @winapi(1)
    def win_TlsGetValue(self, slot):
        self.last_error = 0 if slot in self.tls else 87
        return self.tls.get(slot, 0)

    @winapi(2)
    def win_TlsSetValue(self, slot, value):
        if slot not in self.tls:
            return 0
        self.tls[slot] = value
        return 1

    @winapi(1)
    def win_InitializeCriticalSection(self, address):
        self.cpu.mem_write(address, bytes(40 if self.wide else 24))
        return 0

    @winapi(1)
    def win_EnterCriticalSection(self, _address):
        # A single guest thread can take or release its own locks.
        return 0

    win_LeaveCriticalSection = win_EnterCriticalSection
    win_DeleteCriticalSection = win_EnterCriticalSection

    @winapi(2)
    def win_InterlockedExchange(self, address, value):
        original = self.u32(address)
        self.u32(address, value)
        return original

    @winapi(1)
    def win_InterlockedIncrement(self, address):
        value = self.u32(address) + 1
        self.u32(address, value)
        return value & 0xFFFFFFFF

    @winapi(1)
    def win_InterlockedDecrement(self, address):
        value = self.u32(address) - 1
        self.u32(address, value)
        return value & 0xFFFFFFFF

    @winapi(2)
    def win_FindWindowA(self, _class, _title):
        return 0

    @winapi(1)
    def win_GetStdHandle(self, _which):
        return 0

    @winapi(1)
    def win_GetFileType(self, _handle):
        if _handle in self.handles:
            return 1
        self.last_error = 6
        return 0

    @winapi(1)
    def win_SetHandleCount(self, count):
        return count

    @winapi(0)
    def win_GetEnvironmentStrings(self):
        return self.copy(b"\0\0")

    @winapi(0)
    def win_GetEnvironmentStringsW(self):
        return self.copy(bytes(4))

    @winapi(1)
    def win_FreeEnvironmentStringsA(self, address):
        return int(not self.release(address))

    win_FreeEnvironmentStringsW = win_FreeEnvironmentStringsA

    @winapi(3)
    def win_GetEnvironmentVariableA(self, _name, _output, _size):
        self.last_error = 203
        return 0


    @staticmethod
    def character_type(character):
        category = unicodedata.category(character)
        return (
            int(character.isupper()) | (int(character.islower()) << 1)
            | (int(category == "Nd") << 2) | (int(character.isspace()) << 3)
            | (int(category.startswith("P")) << 4) | (int(category == "Cc") << 5)
            | (int(character in " \t" or category == "Zs") << 6)
            | (int(character in "0123456789abcdefABCDEF") << 7)
            | (int(character.isalpha()) << 8) | (int(category != "Cn") << 9)
        )

    @winapi(4)
    def win_GetStringTypeW(self, kind, source, length, output):
        if kind != 1:
            self.last_error = 87
            return 0
        return self.write_character_types(self.conversion_input(source, length, 2).decode("utf-16-le", "surrogatepass"), output)

    @winapi(5)
    def win_GetStringTypeA(self, _locale, kind, source, length, output):
        if kind != 1:
            self.last_error = 87
            return 0
        return self.write_character_types(self.conversion_input(source, length, 1).decode("cp932", "replace"), output)

    def write_character_types(self, text, output):
        values = []
        for character in text:
            values.append(self.character_type(character))
            if ord(character) > 0xFFFF:
                values.append(0)
        self.cpu.mem_write(output, struct.pack(f"<{len(values)}H", *values))
        return 1

    @winapi(6)
    def win_LCMapStringW(self, _locale, flags, source, length, output, capacity):
        if flags not in (0x100, 0x200):
            self.last_error = 87
            return 0
        text = self.conversion_input(source, length, 2).decode("utf-16-le", "surrogatepass")
        mapped = text.lower() if flags == 0x100 else text.upper()
        return self.conversion_result(output, capacity, mapped.encode("utf-16-le", "surrogatepass"), 2)

    @winapi(6)
    def win_LCMapStringA(self, _locale, flags, source, length, output, capacity):
        if flags not in (0x100, 0x200):
            self.last_error = 87
            return 0
        text = self.conversion_input(source, length, 1).decode("cp932", "replace")
        mapped = text.lower() if flags == 0x100 else text.upper()
        return self.conversion_result(output, capacity, mapped.encode("cp932", "replace"), 1)

    @staticmethod
    def code_page(code):
        return {0: "cp932", 1: "cp932", 932: "cp932", 1252: "cp1252", 65001: "utf-8"}.get(code)

    def conversion_input(self, source, length, unit):
        # Windows receives a signed 32-bit count even with the x64 ABI.
        length &= 0xFFFFFFFF
        if length == 0xFFFFFFFF:
            return self.c_string(source, unit=unit) + bytes(unit)
        if 0 < length <= MAX_FRAME // unit:
            return bytes(self.cpu.mem_read(source, length * unit))
        raise ValueError("invalid Windows conversion length")

    def conversion_result(self, output, capacity, data, unit):
        length = len(data) // unit
        if capacity:
            if not output or length > capacity:
                self.last_error = 122
                return 0
            self.cpu.mem_write(output, data)
        return length

    @winapi(6)
    def win_MultiByteToWideChar(self, code_page, flags, source, length, output, capacity):
        codec = self.code_page(code_page)
        if not codec or flags & ~9:
            self.last_error = 87
            return 0
        try:
            source_data = self.conversion_input(source, length, 1)
            converted = source_data.decode(codec, "strict" if flags & 8 else "replace").encode("utf-16-le")
        except UnicodeError:
            self.last_error = 1113
            return 0
        except ValueError:
            self.last_error = 87
            return 0
        return self.conversion_result(output, capacity, converted, 2)

    @winapi(8)
    def win_WideCharToMultiByte(self, code_page, flags, source, length, output, capacity, default, used_default):
        codec = self.code_page(code_page)
        if not codec or flags & ~0x6A0:
            self.last_error = 87
            return 0
        try:
            source_data = self.conversion_input(source, length, 2)
            text = source_data.decode("utf-16-le", "strict" if flags & 0x80 else "replace")
        except UnicodeError:
            self.last_error = 1113
            return 0
        except ValueError:
            self.last_error = 87
            return 0
        substituted = False
        try:
            converted = text.encode(codec)
        except UnicodeEncodeError:
            fallback = bytes(self.cpu.mem_read(default, 1)) if default else b"?"
            converted = b"".join(character.encode(codec, "ignore") or fallback for character in text)
            substituted = True
        if used_default:
            self.u32(used_default, int(substituted))
        return self.conversion_result(output, capacity, converted, 1)


    win_FlsGetValue = win_TlsGetValue
    win_FlsSetValue = win_TlsSetValue
    win_FlsFree = win_TlsFree
    win_GetStartupInfoW = win_GetStartupInfoA
    win_WakeByAddressSingle = win_EnterCriticalSection
    win_WakeByAddressAll = win_EnterCriticalSection


def write_frame(output, data):
    output.write(struct.pack("<I", len(data)) + data)
    output.flush()


def approved_dll(path, expected_hash):
    descriptor = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    with os.fdopen(descriptor, "rb") as file:
        entry = os.fstat(file.fileno())
        if not stat.S_ISREG(entry.st_mode) or not 0 < entry.st_size <= MAX_DLL:
            raise HostError("approved DLL is not a regular file of supported size")
        data = file.read(MAX_DLL + 1)
    if len(data) > MAX_DLL or hashlib.sha256(data).hexdigest() != expected_hash:
        raise HostError("DLL SHA-256 changed; approve the new file before retrying")
    return data


def restore_state(incoming):
    header = incoming.read(4)
    if len(header) != 4 or not 0 < (size := struct.unpack("<I", header)[0]) <= MAX_FRAME:
        raise HostError("invalid virtual state size")
    payload = incoming.read(size)
    if len(payload) != size:
        raise HostError("truncated virtual state")
    try:
        records = json.loads(payload)
        if not isinstance(records, dict) or len(records) > 64:
            raise ValueError
        files = {}
        for key, value in records.items():
            if not WindowsDLLVM.valid_name(key) or not isinstance(value, str):
                raise ValueError
            files[key] = bytearray(base64.b64decode(value, validate=True))
        return files
    except (ValueError, RecursionError) as error:
        raise HostError("invalid virtual state") from error


def save_state(files):
    records = {name: base64.b64encode(data).decode() for name, data in files.items()
               if not name.endswith(".log")}
    payload = json.dumps(records, separators=(",", ":")).encode()
    if len(payload) > MAX_FRAME:
        raise HostError("virtual state exceeds limit")
    return payload


def serve(path, digest, incoming, outgoing, stateful=False):
    vm = WindowsDLLVM(approved_dll(path, digest))
    if stateful:
        vm.files = restore_state(incoming)
    vm.start()
    write_frame(outgoing, b"")
    while header := incoming.read(4):
        if len(header) != 4:
            raise HostError("truncated host request header")
        size, = struct.unpack("<I", header)
        if not 0 < size <= MAX_FRAME:
            raise HostError("invalid host request length")
        payload = incoming.read(size)
        if len(payload) != size:
            raise HostError("truncated host request")
        write_frame(outgoing, vm.request(payload))
    vm.close()
    if stateful:
        write_frame(outgoing, save_state(vm.files))


def main():
    outgoing = sys.stdout.buffer
    try:
        if (len(sys.argv) < 3 or sys.argv[3:] not in ([], ["--state"])
                or not re.fullmatch("[0-9a-f]{64}", sys.argv[2])):
            raise HostError("the helper requires a DLL path and approved SHA-256")
        serve(sys.argv[1], sys.argv[2], sys.stdin.buffer, outgoing, stateful=len(sys.argv) == 4)
    except Exception as error:
        if isinstance(error, HostError):
            message = str(error)
        else:
            message = f"unable to read or run approved PE image ({type(error).__name__})"
        try:
            outgoing.write(struct.pack("<I", ERROR_FRAME))
            write_frame(outgoing, message.encode()[:512])
        except BrokenPipeError:
            pass
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
