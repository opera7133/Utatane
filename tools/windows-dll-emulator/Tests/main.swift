import CryptoKit
import Foundation

func expect(_ condition: @autoclosure () throws -> Bool, line: Int = #line) throws {
    if try !condition() {
        throw HostError("failed test at line \(line)")
    }
}

func reject(_ action: () throws -> Void, line: Int = #line) throws {
    do { try action() }
    catch is HostError { return }
    throw HostError("expected rejection at line \(line)")
}

func testState() throws {
    let fs = VirtualFiles()
    try fs.restore(Data(#"{"記録.dat":"AP8=","trace.log":"AA=="}"#.utf8))
    let restored = VirtualFiles()
    try restored.restore(fs.snapshot())
    try expect(restored.entries.count == 1)
    try expect(restored.entries["記録.dat"]?.data == Data([0, 255]))
    for invalid in [#"{"../a":""}"#, #"{"..\\a":""}"#, #"{"C:a":""}"#, #"{"a":"@@@"}"#, "[]", "{"] {
        try reject { try fs.restore(Data(invalid.utf8)) }
    }
    let original = VirtualFiles.File(Data("old".utf8))
    fs.entries = ["save": original]
    try expect(fs.copy("save", "save.bak", exclusive: false) == 0)
    original.data.removeAll()
    try expect(fs.entries["save.bak"]?.data == Data("old".utf8))
    try expect(fs.copy("save", "..\\outside", exclusive: false) != 0)
    try expect(VirtualFiles.path("C:\\Windows\\file.txt") == nil)
    try expect(VirtualFiles.path("\\\\?\\C:\\Utatane\\SAORI\\.\\Save") == "save")
    original.data = Data(count: Int(maxFrame))
    try reject { _ = try fs.snapshot() }
}

func testContent(_ run: (VirtualFiles) throws -> Void) throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    let master = root.appending(path: "module")
    let dict = master.appending(path: "Dic/日本語")
    try fm.createDirectory(at: dict, withIntermediateDirectories: true)
    let payload = Data("abc".utf8)
    let original = dict.appending(path: "Start.LUA")
    try payload.write(to: original)
    try Data().write(to: dict.appending(path: "End.lua"))
    try Data().write(to: dict.appending(path: ".hidden"))
    try Data().write(to: dict.appending(path: "engine.dll"))
    let outside = root.appending(path: "outside")
    try Data("private".utf8).write(to: outside)
    try fm.createSymbolicLink(at: dict.appending(path: "link"), withDestinationURL: outside)
    try fm.createSymbolicLink(at: master.appending(path: "parent"), withDestinationURL: root)
    try fm.linkItem(at: outside, to: dict.appending(path: "hardlink"))
    let fs = VirtualFiles()
    try reject { try close(VirtualFiles.openRoot(master.appending(path: "parent"))) }
    try reject { try close(VirtualFiles.openRoot(master.appending(path: "parent/module"))) }
    let fd = try VirtualFiles.openRoot(master)
    defer { close(fd) }
    try Data().write(to: master.appending(path: "SHIORI.dll"))
    try Data().write(to: master.appending(path: "Side.DLL"))
    try fm.createSymbolicLink(at: master.appending(path: "link.dll"), withDestinationURL: outside)
    try fm.linkItem(at: outside, to: master.appending(path: "hard.dll"))
    let manifest = try WindowsContentSnapshot.manifest(beside: master.appending(path: "SHIORI.dll"))
    try expect(manifest.keys.sorted() == ["Dic/日本語/End.lua", "Dic/日本語/Start.LUA"])
    try fs.mount(fd, shioriName: "shiori.dll", expectedDigest: WindowsContentSnapshot.digest(manifest))
    try expect(fs.siblingDLLs == ["side.dll"] && fs.file("side.dll") == nil)
    try expect(fs.resources.count == 2)
    try expect(fs.file("dic\\日本語\\start.lua")?.data == payload)
    try expect(VirtualFiles.path(directory + "\\Dic/日本語/Start.LUA") == "dic\\日本語\\start.lua")
    for bad in ["../x", "dic/../../x", "C:\\Users\\file", "\\\\remote\\share", "/etc/passwd", "X:foo", "file:stream", "bad\0name"] {
        try expect(VirtualFiles.path(bad) == nil)
    }
    try expect(fs.createDirectory("profile/save") == 3)
    try expect(fs.createDirectory("profile") == 0)
    try expect(fs.createDirectory("PROFILE") == 183)
    try expect(fs.createDirectory("profile/save") == 0)
    try expect(fs.copy("dic/日本語/start.lua", "profile/save/data", exclusive: true) == 0)
    try expect(fs.copy("profile/save/data", "dic/日本語/start.lua", exclusive: false) == 5)
    try expect(fs.move("profile/save/data", "../external", replace: true) == 5)
    try expect(fs.move("profile/save/data", "dic/日本語/start.lua", replace: true) == 5)
    try expect(fs.move("dic/日本語/start.lua", "temporary", replace: true) == 2)
    try expect(fs.move("profile/save/data", "temporary", replace: false) == 0)
    try expect(fs.copy("temporary", "profile/save/data", exclusive: true) == 0)
    try expect(fs.move("temporary", "profile/save/data", replace: false) == 183)
    try expect(fs.move("temporary", "profile/save/data", replace: true) == 0)
    let records = try fs.snapshot()
    let restored = VirtualFiles()
    try restored.restore(records)
    try expect(restored.entries.count == 1 && restored.file("profile\\save\\data")?.data == payload)
    try expect(restored.folders.contains("profile\\save") && !restored.folders.contains("dic"))
    for bad in [#"{"unknown\\file":""}"#, #"{"profile\\":"QQ=="}"#, #"{"dic\\日本語\\start.lua":"AA=="}"#, #"{"x\\":"","x":""}"#] {
        try reject { try fs.restore(Data(bad.utf8)) }
    }
    try run(fs)
    try expect(try Data(contentsOf: original) == payload)
    try expect(!fm.fileExists(atPath: master.appending(path: "profile").path))
}

func testListing(_ fs: VirtualFiles) throws {
    let search = fs.find(directory + "Dic\\日本語\\*.lua", directoriesOnly: false)
    guard let search else { throw HostError("expected a directory listing") }
    try expect(fs.next(search)?.0 == "End.lua")
    try expect(fs.next(search)?.0 == "Start.LUA")
    try expect(fs.next(search) == nil && fs.endSearch(search))
    try expect(fs.find("../*", directoriesOnly: false) == nil)
    try expect(fs.find("Dic/日本語/*.lua", directoriesOnly: true) == nil)
}

#if NATIVE
    func testAPI(_ vm: VM) throws {
        try testContent { fs in
            vm.files = fs
            let dest = try vm.allocate(640)
            // Exercise guest I/O, including paths that would reach an actual file on the host.
            for blocked in ["../outside", "..\\outside", "Dic/日本語/../../../outside",
                            directory + "..\\outside", "\\\\?\\" + directory + "..\\outside",
                            "Dic/日本語/link", "Dic/日本語/hardlink", "parent/outside"]
            {
                let wide = try vm.copy(utf16(blocked + "\0"))
                guard let encoded = (blocked + "\0").data(using: .shiftJIS) else { throw HostError("test path encoding") }
                let ansi = try vm.copy(encoded)
                try expect(try vm.invoke(.CreateFileW, [wide, 0x8000_0000, 0, 0, 3, 0, 0]) == Word.max)
                try expect(try vm.invoke(.CreateFileA, [ansi, 0x8000_0000, 0, 0, 3, 0, 0]) == Word.max)
                try expect(try vm.invoke(.FindFirstFileExW, [wide, 1, dest, 0, 0, 0]) == Word.max)
            }
            let path = try vm.copy(utf16("dic/日本語/start.lua\0"))
            let handle = try vm.invoke(.CreateFileW, [path, 0x8000_0000, 0, 0, 3, 0, 0])
            try expect(handle != Word.max)
            try expect(try vm.invoke(.ReadFile, [handle, dest, 3, dest + 8, 0]) == 1)
            try expect(try vm.read(dest, 3) == Data("abc".utf8))
            try expect(try vm.invoke(.WriteFile, [handle, dest, 3, dest + 8, 0]) == 0)
            try expect(try vm.invoke(.SetEndOfFile, [handle]) == 0)
            try expect(try vm.invoke(.CreateFileW, [path, 0x4000_0000, 0, 0, 2, 0, 0]) == Word.max)
            try expect(try vm.invoke(.SetFilePointerEx, [handle, Word.max, dest, 2]) == 1)
            try expect(try vm.number(dest, 8) == 2)
            try expect(try vm.invoke(.CloseHandle, [handle]) == 1)
            let pattern = try vm.copy(utf16("dic/日本語/Sta?t.*\0"))
            let search = try vm.invoke(.FindFirstFileExW, [pattern, 1, dest, 0, 0, 0])
            try expect(search != Word.max)
            try expect(try vm.string(dest + 44, wide: true) == "Start.LUA")
            try expect(try vm.number(dest + 32) == 3)
            try expect(try vm.invoke(.FindNextFileW, [search, dest]) == 0 && vm.lastError == 18)
            try expect(try vm.invoke(.FindClose, [search]) == 1)
            let ticks: Word = 116_444_736_001_230_000
            try vm.write(dest, bytes(ticks, 8))
            try expect(try vm.invoke(.FileTimeToSystemTime, [dest, dest + 8]) == 1)
            try expect(try vm.number(dest + 8, 2) == 1970)
            try expect(try vm.invoke(.SystemTimeToFileTime, [dest + 8, dest + 24]) == 1)
            try expect(try vm.number(dest + 24, 8) == ticks)
            try vm.write(dest, bytes(.max, 8))
            try expect(try vm.invoke(.FileTimeToSystemTime, [dest, dest + 8]) == 0)
            try expect(try vm.invoke(.QueryPerformanceFrequency, [dest]) == 1)
            try expect(try vm.number(dest, 8) == 10_000_000)
        }
    }
#endif

/// One section and a single export. The guest returns its input allocation unchanged.
func fixture(_ wide: Bool) -> Data {
    var data = Data(count: 1024)
    func put(_ offset: Int, _ value: Word, _ width: Int = 4) {
        data.replaceSubrange(offset ..< offset + width, with: bytes(value, Word(width)))
    }
    put(0, 0x5A4D, 2)
    put(60, 64)
    put(64, 0x4550)
    put(68, wide ? 0x8664 : 0x14C, 2)
    put(70, 1, 2)
    put(84, wide ? 240 : 224, 2)
    put(86, 0x2002, 2)
    let opt = 88
    put(opt, wide ? 0x20B : 0x10B, 2)
    put(opt + (wide ? 24 : 28), 0x1000_0000, wide ? 8 : 4)
    put(opt + 32, 4096)
    put(opt + 36, 512)
    put(opt + 56, 8192)
    put(opt + 60, 512)
    let dir = opt + (wide ? 112 : 96)
    put(dir - 4, 16)
    put(dir, 4096)
    put(dir + 4, 80)
    let section = dir + 128
    put(section + 8, 512)
    put(section + 12, 4096)
    put(section + 16, 512)
    put(section + 20, 512)
    put(section + 36, 0x6000_0020)
    put(512 + 20, 1)
    put(512 + 24, 1)
    put(512 + 28, 4096 + 40)
    put(512 + 32, 4096 + 44)
    put(512 + 36, 4096 + 48)
    put(512 + 40, 4096 + 80)
    put(512 + 44, 4096 + 52)
    data.replaceSubrange(564 ..< 572, with: "request\0".utf8)
    let echo: [UInt8] = wide ? [0x48, 0x89, 0xC8, 0xC3] : [0x8B, 0x44, 0x24, 4, 0xC2, 8, 0]
    data.replaceSubrange(592 ..< 592 + echo.count, with: echo)
    return data
}

func testPE(_ data: Data, _ wide: Bool) throws {
    let pe = try PEImage(data)
    try expect(pe.wide == wide && pe.exports["request"] == 0x1000_1050)
    for n in [0, 63, 112, 511, 1023] {
        try reject { _ = try PEImage(data.prefix(n)) }
    }
    let section = 88 + (wide ? 240 : 224)
    for (offset, value) in [(88 + 56, Word.max), (section + 36, 0xE000_0020), (section + 20, 1023), (512 + 40, 8192), (512 + 44, 0xFFFF_FFFF)] {
        var bad = data
        bad.replaceSubrange(offset ..< offset + 4, with: bytes(value, 4))
        try reject { _ = try PEImage(bad) }
    }
}

/// A second synthetic layout exercises the relocated TLS template and import address table.
func testDirectories(_ input: Data, _ wide: Bool) throws {
    var data = input
    let word = wide ? 8 : 4
    let dir = 88 + (wide ? 112 : 96)
    func put(_ offset: Int, _ value: Word, _ width: Int = 4) {
        data.replaceSubrange(offset ..< offset + width, with: bytes(value, Word(width)))
    }
    put(dir + 8, 4096 + 96)
    put(dir + 12, 40)
    put(512 + 96, 4096 + 144)
    put(512 + 108, 4096 + 176)
    put(512 + 112, 4096 + 160)
    put(512 + 144, 4096 + 192, word)
    data.replaceSubrange(688 ..< 701, with: "KERNEL32.dll\0".utf8)
    data.replaceSubrange(706 ..< 717, with: "GetVersion\0".utf8)
    put(dir + 5 * 8, 4096 + 224)
    put(dir + 5 * 8 + 4, 16)
    put(512 + 224, 4096)
    put(512 + 228, 16)
    put(dir + 9 * 8, 4096 + 256)
    put(dir + 9 * 8 + 4, 40)
    for (i, offset) in [320, 322, 328].enumerated() {
        let entry = 256 + i * word
        put(512 + 232 + i * 2, Word((wide ? 0xA000 : 0x3000) + entry), 2)
        put(512 + entry, 0x1000_1000 + Word(offset), word)
    }
    put(512 + 256 + 4 * word, 2)
    put(512 + 320, 0x0201, 2)
    var pe = try PEImage(data)
    try expect(pe.template == Data([1, 2, 0, 0]))
    try pe.bind { library, symbol in
        try expect(library == "kernel32.dll" && symbol == "GetVersion")
        return 0x100000
    }
    try expect(try pe.image.number(4096 + 160, pe.word) == 0x100000)
    if !wide {
        // A PE32 caller with a static Lua import and a separate DLL with no request export.
        var caller = data
        caller.replaceSubrange(688 ..< 698, with: "Lua54.DLL\0".utf8)
        caller.replaceSubrange(706 ..< 715, with: "lua_echo\0".utf8)
        var library = fixture(false)
        library.replaceSubrange(564 ..< 573, with: "lua_echo\0".utf8)
        try reject { _ = try PEImage(library) }
        let runtime = try PEImage(library, dependency: true)
        try expect(runtime.exports["lua_echo"] == 0x1000_1050)
        #if NATIVE
            // Tail-call the dependency through the relocated caller's import table.
            caller.replaceSubrange(592 ..< 598, with: Data([0xFF, 0x25]) + bytes(pe.base + 4096 + 160, 4))
            try reject { _ = try VM(caller) }
            try reject { _ = try VM(caller, lua: fixture(false)) }
            try reject { _ = try VM(caller, lua: fixture(true)) }
            try reject { _ = try VM(data, lua: library) }
            let vm = try VM(caller, lua: library)
            try vm.start()
            try expect(try vm.request(Data([7])) == Data([7]))
            try reject { try vm.write(runtime.base + 4096 + 80, Data([0])) }
            var module = caller
            module.replaceSubrange(564 ..< 577, with: "luaopen_echo\0".utf8)
            // A short stdcall DllMain accepts both attach and detach.
            module.replaceSubrange(104 ..< 108, with: bytes(4096 + 360, 4))
            module.replaceSubrange(872 ..< 880, with: [0xB8, 1, 0, 0, 0, 0xC2, 12, 0])
            // The worker waits for condition 7 and returns after being signaled.
            let wait = try vm.thunk(kernel, "SleepConditionVariableCS")
            let body = Data([0x6A, 0xFF, 0x6A, 0, 0x6A, 7, 0xB8]) + bytes(wait, 4) + Data([0xFF, 0xD0, 0xC2, 4, 0])
            module.replaceSubrange(900 ..< 900 + body.count, with: body)
            for path in ["../escape.dll", "C:/tmp/lib.dll", "/abs.dll", "lua54.dll", "lib/./bad.dll"] {
                try reject { try vm.extensions.register(path) { module } }
            }
            let modulePath = try vm.copy(Data("lib/echo.dll\0".utf8))
            let load = try vm.thunk(kernel, "LoadLibraryExA")
            try expect(try vm.call(load, [modulePath, 0, 0]) == 0)
            try vm.extensions.register("lib/Echo.dll") { module }
            try reject { try vm.extensions.register("lib/echo.dll") { module } }
            let handle = try vm.call(load, [modulePath, 0, 0])
            try expect(handle != 0 && handle != runtime.base && handle != pe.base)
            try expect(try vm.call(load, [modulePath, 0, 0]) == handle)
            let open = try vm.invoke(.GetProcAddress, [handle, vm.copy(Data("luaopen_echo\0".utf8))])
            try expect(open == handle + 4096 + 80)
            try expect(try vm.invoke(.GetProcAddress, [handle, vm.copy(Data("request\0".utf8))]) == 0)
            try reject { try vm.write(open, Data([0])) }
            let worker = try vm.workers.create([0, 0, handle + 4096 + 388, 0, 0, 0], in: vm)
            try expect(worker != 0)
            try expect(try vm.request(Data([8])) == Data([8]))
            try expect(vm.workers.wait(worker) == 258)
            vm.workers.wake(7, all: false)
            try expect(try vm.request(Data([9])) == Data([9]))
            try expect(vm.workers.wait(worker) == 0)
            try expect(try vm.invoke(.FreeLibrary, [handle]) == 1)
            try expect(try vm.call(vm.thunk("ws2_32.dll", "getaddrinfo"), [0, 0, 0, 0]) == 10050)
            try vm.close()
        #endif
    }
    let flag: Word = 1 << (wide ? 63 : 31)
    data.replaceSubrange(688 ..< 699, with: "WS2_32.dll\0".utf8)
    put(512 + 144, flag | 115, word)
    var ordinal = try PEImage(data)
    try ordinal.bind { library, symbol in
        try expect(library == "ws2_32.dll" && symbol == "#115")
        return 0x100020
    }
    try expect(try ordinal.image.number(4096 + 160, ordinal.word) == 0x100020)
    #if NATIVE
        // An unused Winsock import is harmless. Jumping through its IAT entry must stop the guest.
        let offline = try VM(data)
        try offline.start()
        try expect(try offline.request(Data([7])) == Data([7]))
        try offline.close()
        var calling = data
        let iat = offline.base + 4096 + 160
        let operand = wide ? iat - (offline.base + 4096 + 80 + 6) : iat
        let jump = Data([0xFF, 0x25]) + bytes(operand, 4)
        calling.replaceSubrange(592 ..< 598, with: jump)
        let blocked = try VM(calling)
        try blocked.start()
        do {
            _ = try blocked.request(Data([7]))
            throw HostError("expected Winsock call rejection")
        } catch let error as HostError where error.description == "unsupported Windows API: ws2_32.dll!#115" {}
    #endif
    for bad in [flag | 0x10001, flag - 1] {
        put(512 + 144, bad, word)
        var invalid = try PEImage(data)
        try reject { try invalid.bind { _, _ in 0 } }
    }
    put(512 + 228, 0)
    try reject { _ = try PEImage(data) }
}

#if NATIVE
    func testHeap(_ vm: VM) throws {
        let first = try vm.allocate(17)
        let second = try vm.allocate(1)
        try expect(first != 0 && first % 16 == 0 && second == first + 32)
        try expect(try vm.invoke(.HeapSize, [1, 0, first]) == 17)
        try vm.write(second, Data([71]))
        let reserved = try vm.invoke(.VirtualAlloc, [0, 4097, 0x3000, 4])
        try expect(reserved > second && reserved % 65536 == 0)
        try expect(vm.memory[reserved] == 8192)
        let gap = try vm.allocate(16)
        try expect(gap == second + 16)
        try expect(try vm.invoke(.VirtualFree, [reserved, 0, 0x8000]) == 1)
        try expect(vm.release(gap) == 0)
        try expect(vm.release(first) == 0)
        try expect(try vm.number(second, 1) == 71)
        try expect(vm.release(second) == 0)
        let merged = try vm.allocate(65536 + 8192)
        try expect(try merged == first && (vm.number(second, 1)) == 0)
        try expect(vm.release(merged) == 0)
        try expect(try vm.allocate(.max) == 0)
    }

    func testRuntime(_ vm: VM) throws {
        let advapi = try vm.copy(utf16("Advapi32\0"))
        let handle = try vm.invoke(.LoadLibraryExW, [advapi, 0, 0x800])
        try expect(handle != 0)
        try expect(try vm.invoke(.LoadLibraryExA, [vm.copy(Data("ADVAPI32.DLL\0".utf8)), 0, 0]) == handle)
        let symbol = try vm.copy(Data("SystemFunction036\0".utf8))
        try expect(try vm.invoke(.GetProcAddress, [handle, symbol]) == vm.thunk("advapi32.dll", "SystemFunction036"))
        try expect(try vm.invoke(.GetProcAddress, [handle, 36]) == 0)
        try expect(try vm.invoke(.GetProcAddress, [handle, vm.copy(Data("GetVersion\0".utf8))]) == 0)
        try expect(try vm.invoke(.LoadLibraryA, [vm.copy(Data("ws2_32.dll\0".utf8))]) == 0)
        try expect(try vm.invoke(.AreFileApisANSI, []) == 1)
        try expect(try vm.invoke(.IsProcessorFeaturePresent, [10]) == (vm.wide ? 1 : 0))
        let lock = try vm.allocate(vm.word)
        _ = try vm.invoke(.InitializeSRWLock, [lock])
        try expect(try vm.invoke(.TryAcquireSRWLockExclusive, [lock]) == 1)
        try expect(try vm.invoke(.TryAcquireSRWLockExclusive, [lock]) == 0)
        try reject { _ = try vm.invoke(.AcquireSRWLockExclusive, [lock]) }
        _ = try vm.invoke(.ReleaseSRWLockExclusive, [lock])
        _ = try vm.invoke(.AcquireSRWLockExclusive, [lock])
        _ = try vm.invoke(.ReleaseSRWLockExclusive, [lock])
        try reject { _ = try vm.invoke(.ReleaseSRWLockExclusive, [lock]) }
    }

    func testBridge(_ vm: VM, image: Data, real: Bool = false) throws {
        let path = try vm.copy(utf16(directory + "Saori\\Example.dll\0"))
        try expect(try vm.invoke(.GetModuleHandleW, [path]) == 0)
        try expect(!vm.saori.deniedLoad)
        try expect(try vm.invoke(.LoadLibraryW, [path]) == 0)
        try expect(vm.lastError == 126 && vm.saori.deniedLoad)
        try reject { try vm.saori.register("../outside.dll") { image } }
        try vm.saori.register("saori/example.dll") { image }
        try reject { try vm.saori.register("SAORI/Example.dll") { image } }
        let relative = try vm.copy(Data("saori/example.dll\0".utf8))
        let absolute = try vm.copy(Data((directory + "saori/example.dll\0").utf8))
        try expect(try vm.invoke(.LoadLibraryExA, [relative, 0, 8]) == 0)
        try expect(try vm.invoke(.LoadLibraryExA, [absolute, 0, 9]) == 0)
        try expect(try vm.invoke(.LoadLibraryExW, [path, 1, 8]) == 0)
        let handle = try vm.invoke(.LoadLibraryExA, [absolute, 0, 8])
        try expect(handle != 0)
        try expect(try vm.invoke(.LoadLibraryW, [path]) == handle)
        func proc(_ name: String) throws -> Word {
            try vm.invoke(.GetProcAddress, [handle, vm.copy(Data((name + "\0").utf8))])
        }
        try expect(try proc("notAnExport") == 0)
        for name in ["loadu", "load"] {
            let fn = try proc(name)
            if fn == 0 {
                continue
            }
            try expect(try vm.call(fn, [vm.copy(Data(directory.utf8)), Word(directory.utf8.count)]) != 0)
            break
        }
        let fn = try proc("request")
        try expect(fn != 0)
        let message = "EXECUTE SAORI/1.0\r\nSender: Utatane\r\nCharset: Shift_JIS\r\nSecurityLevel: local\r\nArgument0: length\r\nArgument1: 日本語\r\n\r\n".data(using: sjis)!
        let pointer = try vm.copy(bytes(Word(message.count), 4))
        let reply = try vm.call(fn, [vm.copy(message), pointer])
        let response = try vm.read(reply, vm.number(pointer))
        if real {
            try expect(String(decoding: response, as: UTF8.self).contains("Result: 3"))
        } else {
            try expect(response == message)
        }
        vm.release(pointer)
        vm.release(reply)
        try expect(try vm.invoke(.FreeLibrary, [handle]) == 1)
        try expect(try proc("request") == fn)
        let unload = try proc("unload")
        if unload != 0 {
            try vm.call(unload)
        }
        try expect(try vm.invoke(.FreeLibrary, [handle]) == 1)
        try expect(try proc("request") == 0)
    }

    func testLegacyAPI(_ vm: VM) throws {
        let out = try vm.allocate(592)
        let size: Word = vm.wide ? 48 : 28
        try expect(try vm.invoke(.VirtualQuery, [vm.base + 5, out, size]) == size)
        try expect(try vm.number(out, vm.word) == vm.base)
        try expect(try vm.invoke(.VirtualQuery, [vm.base, out, size - 1]) == 0)
        let reservation = try vm.invoke(.VirtualAlloc, [0, 8192, 0x2000, 1])
        try expect(reservation != 0)
        try expect(try vm.invoke(.VirtualQuery, [reservation, out, size]) == size)
        try expect(try vm.number(out + 4 * vm.word) == 0x2000)
        try expect(try vm.invoke(.VirtualAlloc, [reservation + 1, 128, 0x1000, 4]) == reservation)
        try vm.put32(reservation, 33)
        try expect(try vm.invoke(.VirtualAlloc, [reservation, 4096, 0x1000, 4]) == reservation)
        try expect(try vm.number(reservation) == 33)
        try expect(try vm.invoke(.VirtualAlloc, [reservation + 4096, 4097, 0x1000, 4]) == 0)
        try expect(try vm.invoke(.VirtualFree, [reservation, 4096, 0x4000]) == 1)
        try expect(try vm.invoke(.VirtualAlloc, [reservation, 4096, 0x1000, 4]) == reservation)
        try expect(try vm.number(reservation) == 0)
        try expect(try vm.invoke(.VirtualFree, [reservation, 0, 0x8000]) == 1)
        try expect(try vm.allocate(maxImage + 1) == 0)
        _ = try vm.invoke(.GlobalMemoryStatus, [out])
        try expect(try vm.number(out) == 8 + 6 * vm.word)
        _ = try vm.invoke(.GetSystemInfo, [out])
        try expect(try vm.number(out + 4) == page)
        let name = try vm.copy("記録.dat\0".data(using: sjis)!)
        let handle = try vm.invoke(.CreateFileA, [name, 0x4000_0000, 0, 0, 2, 0, 0])
        try expect(handle != .max)
        try expect(try vm.invoke(.SetFilePointer, [handle, 5, 0, 0]) == 5)
        try expect(try vm.invoke(.SetFilePointer, [handle, 0xFFFF_FFFE, 0, 1]) == 3)
        try expect(try vm.invoke(.CloseHandle, [handle]) == 1)
        try expect(try vm.invoke(.GetFileAttributesA, [name]) == 128)
        let search = try vm.invoke(.FindFirstFileA, [name, out])
        try expect(search != .max)
        try expect(try vm.string(out + 44, wide: false) == "記録.dat")
        try expect(try vm.invoke(.FindClose, [search]) == 1)
    }

    func testDictionaryRuntime(_ dll: Data) throws {
        let name = "辞書.dll"
        let vm = try VM(dll, filename: name)
        try vm.start()
        let out = try vm.allocate(512)
        for wide in [false, true] {
            let encoded = (directory + name).data(using: wide ? .utf16LittleEndian : sjis)!
            let capacity = Word(encoded.count / (wide ? 2 : 1))
            let api: WinAPI = wide ? .GetModuleFileNameW : .GetModuleFileNameA
            try expect(try vm.invoke(api, [vm.base, out, capacity + 1]) == capacity)
            try expect(try vm.string(out, wide: wide) == directory + name)
            try expect(try vm.invoke(api, [vm.base, out, capacity]) == capacity && vm.lastError == 122)
            try expect(try vm.number(out + capacity * (wide ? 2 : 1) - 1, 1) == 0)
        }
        let ticks: Word = 133_567_890_123_456_789
        try vm.write(out, bytes(ticks, 8))
        try expect(try vm.invoke(.FileTimeToLocalFileTime, [out, out + 8]) == 1)
        try expect(try vm.invoke(.LocalFileTimeToFileTime, [out + 8, out + 16]) == 1)
        try expect(try vm.number(out + 16, 8) == ticks)
        let handle = try vm.invoke(.CreateEventA, [0, 0, 1, 0])
        try expect(try vm.invoke(.WaitForSingleObject, [handle, 0]) == 0)
        try expect(try vm.invoke(.WaitForSingleObject, [handle, 0]) == 258)
        try expect(try vm.invoke(.CloseHandle, [handle]) == 1)
        if vm.wide {
            try reject { _ = try vm.thunk("msvcrt.dll", "malloc") }
            return
        }
        func crt(_ function: String, _ args: [Word]) throws -> Word {
            try vm.call(vm.thunk("msvcrt.dll", function), args)
        }
        let memory = try crt("calloc", [7, 2])
        try expect(vm.memory[memory] == 14)
        try expect(try crt("calloc", [0xFFFF_FFFF, 0xFFFF_FFFF]) == 0)
        try expect(try crt("memset", [memory, 65, 5]) == memory)
        try expect(try crt("strlen", [memory]) == 5)
        let number = try vm.copy(utf16("-123x\0"))
        try expect(try crt("wcstol", [number, out, 10]) == 0xFFFF_FF85)
        try expect(try vm.number(out) == number + 8)
        let mode = try vm.copy(utf16("rb\0"))
        for invalid in ["../private", "C:\\outside", "/etc/passwd"] {
            try expect(try crt("_wfopen", [vm.copy(utf16(invalid + "\0")), mode]) == 0)
        }
        vm.files.entries["data"] = .init(Data([1, 2, 3]))
        let file = try crt("_wfopen", [vm.copy(utf16("data\0")), mode])
        try expect(try crt("fread", [out, 2, 2, file]) == 1)
        try expect(try vm.read(out, 3) == Data([1, 2, 3]))
        try expect(try crt("ferror", [file]) == 0)
        try expect(try crt("fwrite", [out, 1, 1, file]) == 0)
        try expect(try crt("ferror", [file]) != 0)
        try expect(try crt("fclose", [file]) == 0)
        try reject { _ = try crt("unsupported", []) }
    }

    func testExecution(_ dll: Data) throws {
        let vm = try VM(dll)
        try vm.start()
        try testDictionaryRuntime(dll)
        try testHeap(vm)
        let input = Data("日本語".utf8)
        try expect(try vm.request(input) == input)
        let lead = try vm.copy(Data([0x81]))
        let dest = try vm.allocate(8)
        try expect(try vm.invoke(.MultiByteToWideChar, [932, 1, lead, 1, dest, 4]) == 1)
        try expect(try vm.number(dest, 2) == 0xFFFD)
        try expect(try vm.invoke(.MultiByteToWideChar, [932, 8, lead, 1, dest, 4]) == 0 && vm.lastError == 1113)
        try reject { _ = try vm.thunk("unknown.dll", "unknown") }
        try reject { try vm.write(vm.base + 4096, Data([0])) }
        try VM.checkFootprint()
        try reject { try VM.checkFootprint(limit: 1) }
        let probe = try VM(dll)
        try probe.start()
        try testContent { files in
            probe.files = files
            for name in ["absent.dll", "shiori.dll", "link.dll", "hard.dll", "../side.dll", "other/side.dll"] {
                let path = try probe.copy(utf16(name + "\0"))
                try expect(try probe.invoke(.LoadLibraryW, [path]) == 0)
                try expect(!probe.saori.deniedLoad)
            }
            let local = try probe.copy(utf16(directory + "SIDE.dll\0"))
            try expect(try probe.invoke(.GetModuleHandleW, [local]) == 0)
            try expect(!probe.saori.deniedLoad)
            try expect(try probe.invoke(.LoadLibraryExW, [local, 0, 8]) == 0)
            try expect(probe.lastError == 126 && probe.saori.deniedLoad)
        }
        try probe.close()
        try testAPI(vm)
        try testRuntime(vm)
        try testLegacyAPI(vm)
        try testBridge(vm, image: dll)
        if !vm.wide, let path = ProcessInfo.processInfo.environment["UTATANE_EMULATED_SAORI_TEST_DLL"] {
            let real = try Data(contentsOf: URL(filePath: path))
            try expect(SHA256.hash(data: real).map { String(format: "%02x", $0) }.joined() == "6de86a33ba550cd8fbe7a365ba6abdb59161275927d7dca1b0a5102bedf89102")
            try testBridge(VM(dll), image: real, real: true)
            print("Verified nested SSU request from a PE32 caller")
        }
        try vm.close()

        let path = URL(filePath: CommandLine.arguments[2]).appending(path: "echo.dll")
        try dll.write(to: path)
        let hash = SHA256.hash(data: dll).map { String(format: "%02x", $0) }.joined()
        func run(_ payload: Data, _ digest: String, status: Int32 = 0, extra: [String] = []) throws -> Data {
            let p = Process()
            p.executableURL = URL(filePath: CommandLine.arguments[1])
            p.arguments = [path.path, digest, "--state"] + extra
            p.environment = ["PATH": "/usr/bin:/bin"]
            let incoming = Pipe(), outgoing = Pipe()
            p.standardInput = incoming
            p.standardOutput = outgoing
            try p.run()
            try incoming.fileHandleForWriting.write(contentsOf: payload)
            try incoming.fileHandleForWriting.close()
            let result = try outgoing.fileHandleForReading.readToEnd() ?? Data()
            p.waitUntilExit()
            try expect(p.terminationReason == .exit)
            try expect(p.terminationStatus == status)
            return result
        }
        let state = bytes(2, 4) + Data("{}".utf8)
        let packet = bytes(Word(input.count), 4) + input
        try expect(try run(state + packet, hash) == Data(count: 4) + packet + state)
        let script = path.deletingLastPathComponent().appending(path: "test.dic")
        try Data("approved".utf8).write(to: script)
        let manifest = try WindowsContentSnapshot.manifest(beside: path)
        let flags = ["--content", "--content-sha256", WindowsContentSnapshot.digest(manifest)]
        try expect(try run(state + packet, hash, extra: flags) == Data(count: 4) + packet + state)
        try Data("changed".utf8).write(to: script)
        let stale = try run(state, hash, status: 1, extra: flags)
        try expect(String(decoding: stale.dropFirst(8), as: UTF8.self).contains("Content SHA-256 changed"))
        try expect(try run(bytes(3, 4) + Data("{}".utf8), hash, status: 1).number(0) == 0xFFFF_FFFF)
        try expect(try run(state, String(repeating: "0", count: 64), status: 1).number(0) == 0xFFFF_FFFF)
        if !vm.wide {
            let lua = path.deletingLastPathComponent().appending(path: "lua54.dll")
            try dll.write(to: lua)
            let wrong = try run(state, hash, status: 1, extra: ["--content", "--lua54", String(repeating: "0", count: 64)])
            try expect(String(decoding: wrong.dropFirst(8), as: UTF8.self).contains("SHA-256 changed"))
            var busy = dll
            busy.replaceSubrange(592 ..< 594, with: [0xEB, 0xFE])
            try busy.write(to: path)
            let busyHash = SHA256.hash(data: busy).map { String(format: "%02x", $0) }.joined()
            let response = try run(state + packet, busyHash, status: 1)
            try expect(try response.number(4) == 0xFFFF_FFFF)
            try expect(String(decoding: response.dropFirst(12), as: UTF8.self).contains("execution limit"))
        }
    }
#endif

do {
    try testState()
    try testContent(testListing)
    for wide in [false, true] {
        let image = fixture(wide)
        try testPE(image, wide)
        try testDirectories(image, wide)
        #if NATIVE
            try testExecution(image)
        #endif
    }
    #if NATIVE
        print("Passed PE32 and PE32+ execution, IPC, CP932, approval, state and parser checks")
    #else
        print("Passed PE32 and PE32+ parser and virtual state checks")
    #endif
} catch {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(1)
}
