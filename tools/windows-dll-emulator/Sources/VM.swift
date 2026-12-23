import Foundation

let kernel = "kernel32.dll"
let windowAPIs: Set<WinAPI> = [.FindWindowA, .FindWindowW, .IsWindow, .EqualRect, .EnumDisplayMonitors, .RegisterClassExA, .RegisterClassExW, .UnregisterClassA, .UnregisterClassW, .CreateWindowExA, .CreateWindowExW, .DestroyWindow]
let libraries: [String: Set<WinAPI>] = [
    kernel: Set(WinAPI.allCases).subtracting(windowAPIs).subtracting([
        .ProcessPrng, .BCryptGenRandom, .SystemFunction036, .NtReadFile, .NtWriteFile, .RtlNtStatusToDosError
    ]),
    // Only Lua modules have offline Winsock stubs. No network or shell access.
    "ws2_32.dll": [], "shell32.dll": [], "user32.dll": windowAPIs, "bcryptprimitives.dll": [.ProcessPrng],
    "bcrypt.dll": [.BCryptGenRandom], "advapi32.dll": [.SystemFunction036],
    "api-ms-win-core-synch-l1-2-0.dll": [.WakeByAddressSingle, .WakeByAddressAll],
    "ntdll.dll": [.NtReadFile, .NtWriteFile, .RtlNtStatusToDosError]
]

func check(_ status: Int32) throws {
    if status == -1 {
        throw HostError("guest execution limit exceeded")
    }
    guard status == 0 else { throw HostError("guest execution failed: " + String(cString: cpu_error(status))) }
}

final class VM {
    let moduleName: String
    let wide: Bool
    let base: Word
    let size: Word
    let entry: Word
    let exports: [String: Word]
    let callbacks: [Word]
    var word: Word {
        wide ? 8 : 4
    }

    private(set) var dependency: PEImage?
    let workers = GuestWorkers()
    let extensions = LuaExtensions()
    private(set) var tlsVector: Word = 0
    private var attachReturns: [Word: (Word, Bool)] = [:]
    var unavailableExtension: String?
    private(set) var cpu: OpaquePointer?
    private var failure: Error?
    private var calls: UInt32 = 0
    static func checkFootprint(limit: Int = 512 << 20) throws {
        var usage = rusage()
        if getrusage(RUSAGE_SELF, &usage) == 0, usage.ru_maxrss > limit {
            throw HostError("Windows DLL memory limit exceeded")
        }
    }

    private var deadline: Word = 0
    private var pages: [UInt32]
    private var free = [Word(0x1000000) ..< Word(0x5000000)]
    private(set) var memory: [Word: Word] = [:]
    private var imports: [Word: (String, WinAPI?)] = [:]
    private var thunks: [String: Word] = [:]
    private var singleThreadReturns = Set<Word>()
    private var callbackCode = Set<Word>()
    private var offlineImports: [Word: String] = [:]
    private var runtimeImports: [Word: (String, String)] = [:]
    private var locale: Word = 0
    private(set) var floatingResult: Word = 0
    var cLocale: Word = 0
    var streamBuffers: Word = 0
    var crtTypes: Word = 0
    var crtLocaleNames: Word = 0
    var crtLocaleInfo: Word = 0
    var crtTime: Word = 0
    var crtErrno: Word = 0
    var crtErrorMessage: Word = 0
    var command: Word = 0
    var commandW: Word = 0
    var threadHandles = Set<Word>()
    var events: [Word: (manual: Bool, signaled: Bool)] = [:]
    var tls: [Word: Word] = [:]
    var lastError: Word = 0
    var exceptionFilter: Word = 0
    let started = DispatchTime.now().uptimeNanoseconds
    let saori = SAORIBridge()
    var files = VirtualFiles()
    let modules = Dictionary(uniqueKeysWithValues: libraries.filter { !$0.value.isEmpty }.keys.sorted().enumerated().map { ($1, Word(0x10001 + $0)) })

    init(_ data: Data, filename: String = "module.dll", lua: Data? = nil) throws {
        guard VirtualFiles.valid(filename) else { throw HostError("invalid guest module name") }
        moduleName = directory + filename
        var pe = try PEImage(data)
        base = pe.base
        wide = pe.wide
        entry = pe.entry
        size = aligned(Word(pe.image.count))
        exports = pe.exports
        callbacks = pe.callbacks
        pages = Array(repeating: 1, count: Int(size / page))
        #if arch(arm64)
            // Unicorn's AArch64 fallback reads CTR_EL0, unavailable to macOS user processes.
            var lineSize = 0
            var length = MemoryLayout<Int>.size
            guard sysctlbyname("hw.cachelinesize", &lineSize, &length, nil, 0) == 0, lineSize > 0 else {
                throw HostError("CPU cache information unavailable for Windows DLL emulation")
            }
        #endif
        try check(cpu_open(&cpu, wide, Unmanaged.passUnretained(self).toOpaque()) { context, address in
            guard let context else { return }
            let vm = Unmanaged<VM>.fromOpaque(context).takeUnretainedValue()
            do { try vm.dispatch(address) }
            catch {
                vm.failure = error
                guest_stop(vm.cpu)
            }
        })
        try check(cpu_map(cpu, 0x1000000, Int(maxImage), 3))
        locale = try copy(Data("00000411\0".utf8))
        if let lua {
            var library = try PEImage(lua, dependency: true)
            let region = library.base ..< library.base + aligned(Word(library.image.count))
            guard !wide, !library.wide, library.template == nil, !region.overlaps(base ..< base + size) else {
                throw HostError("expected a separate x86 Lua runtime without static TLS")
            }
            try library.bind(thunk)
            var linked = false
            try pe.bind { module, symbol in
                guard module == "lua54.dll" else { return try thunk(module, symbol) }
                guard let address = library.exports[symbol] else { throw HostError("missing lua54.dll export") }
                linked = true
                return address
            }
            guard linked else { throw HostError("unused Lua dependency") }
            try check(cpu_map(cpu, library.base, region.count, 1))
            try write(library.base, library.image)
            for (range, access) in library.sections {
                try check(cpu_protect(cpu, library.base + range.lowerBound, range.count, access))
            }
            dependency = library
        } else {
            try pe.bind(thunk)
        }
        try check(cpu_map(cpu, base, Int(size), 1))
        try write(base, pe.image)
        for (range, access) in pe.sections {
            try protect(range, access)
        }
        if pe.template != nil || lua != nil {
            tlsVector = try copy(Data(count: Int(word) * (lua == nil ? 1 : 17)))
            if let template = pe.template {
                try write(tlsVector, bytes(copy(template), word))
            }
            try write(Word(CPU_TEB) + (wide ? 0x58 : 0x2C), bytes(tlsVector, word))
        }
        command = try copy((moduleName + "\0").data(using: sjis, allowLossyConversion: true) ?? Data([0]))
        commandW = try copy(utf16(moduleName + "\0"))
    }

    deinit { cpu_close(cpu) }

    private func protect(_ range: Range<Word>, _ access: UInt32) throws {
        try check(cpu_protect(cpu, base + range.lowerBound, range.count, access))
        for i in Int(range.lowerBound / page) ..< Int(range.upperBound / page) {
            pages[i] = access
        }
    }

    // Older runtimes first reserve inaccessible space, then commit smaller
    // writable chunks. These allocations share the bounded guest heap.
    private var reservations: [Word: Word] = [:]
    private var reservedPages = Set<Word>()

    private func reservation(_ address: Word, count: Word) -> Word? {
        reservations.first { address >= $0.key && count <= $0.value && address - $0.key <= $0.value - count }?.key
    }

    func virtualAlloc(_ a: [Word]) throws -> Word {
        guard a[1] > 0, a[1] <= maxImage, [0x1000, 0x2000, 0x3000].contains(a[2]),
              a[3] == 4 || (a[3] == 1 && a[2] == 0x2000) else { return fail(87) }
        if a[0] == 0 {
            let start = try allocate(a[1], virtual: true)
            guard start != 0 else { return fail(8) }
            reservations[start] = aligned(a[1])
            if a[2] == 0x2000 {
                try decommit(start, count: aligned(a[1]))
            }
            return start
        }
        guard a[2] == 0x1000, reservation(a[0], count: a[1]) != nil else { return fail(487) }
        let first = a[0] & ~(page - 1), end = aligned(a[0] + a[1])
        try check(cpu_protect(cpu, first, Int(end - first), 3))
        for position in stride(from: first, to: end, by: Int(page)) {
            reservedPages.remove(position)
        }
        return first
    }

    private func decommit(_ start: Word, count: Word) throws {
        try check(cpu_protect(cpu, start, Int(count), 0))
        try write(start, Data(count: Int(count)))
        for position in stride(from: start, to: start + count, by: Int(page)) {
            reservedPages.insert(position)
        }
    }

    func virtualFree(_ a: [Word]) throws -> Word {
        if a[2] == 0x8000, a[1] == 0, let length = reservations[a[0]] {
            try check(cpu_protect(cpu, a[0], Int(length), 3))
            reservations[a[0]] = nil
            for position in stride(from: a[0], to: a[0] + length, by: Int(page)) {
                reservedPages.remove(position)
            }
            return release(a[0]) == 0 ? 1 : 0
        }
        guard a[2] == 0x4000, let base = reservation(a[0], count: max(1, a[1])),
              let length = reservations[base], a[1] != 0 || a[0] == base else { return fail(487) }
        let first = a[0] & ~(page - 1)
        try decommit(first, count: a[1] == 0 ? length : aligned(a[0] + a[1]) - first)
        return 1
    }

    /// Report guest mappings only. MEMORY_BASIC_INFORMATION is 28 / 48 bytes.
    func virtualQuery(_ a: [Word]) throws -> Word {
        let length: Word = wide ? 48 : 28
        guard a[2] >= length else { return fail(122) }
        let address = a[0] & ~(page - 1)
        var allocation: Word = 0, protection: Word = 0, kind: Word = 0
        var end = address &+ page
        if (base ..< base + size).contains(address) {
            let index = Int((address - base) / page)
            allocation = base
            protection = [1: 2, 3: 4, 5: 32][pages[index]] ?? 1
            kind = 0x1000000
            let next = pages[index...].firstIndex { $0 != pages[index] } ?? pages.count
            end = base + Word(next) * page
        } else if let start = reservation(address, count: 1), let length = reservations[start] {
            allocation = start
            let reserved = reservedPages.contains(address)
            protection = reserved ? 0 : 4
            kind = 0x20000
            while end < start + length, reservedPages.contains(end) == reserved {
                end += page
            }
        } else {
            let regions: [Range<Word>] = [0x1000000 ..< 0x5000000,
                                          Word(CPU_STACK_END) - (1 << 20) ..< Word(CPU_STACK_END),
                                          Word(CPU_TEB) ..< Word(CPU_TEB) + page]
            if let range = regions.first(where: { $0.contains(address) }) {
                allocation = range.lowerBound
                protection = 4
                kind = 0x20000
                end = range.upperBound
            }
        }
        let state: Word = allocation == 0 ? 0x10000 : reservedPages.contains(address) ? 0x2000 : 0x1000
        var info = bytes(address, word) + bytes(allocation, word) + bytes(protection, word)
        info += bytes(end &- address, word) + bytes(state, 4) + bytes(protection, 4) + bytes(kind, word)
        try write(a[1], info)
        return length
    }

    func virtualProtect(_ a: [Word]) throws -> Word {
        guard a[0] >= base, a[0] < base + size, a[1] > 0, a[1] <= base + size - a[0],
              a[2] == 2 || a[2] == 4 else { return 0 }
        let start = (a[0] - base) / page
        let end = aligned(a[0] - base + a[1]) / page
        let old = pages[Int(start)]
        guard old != 5, pages[Int(start) ..< Int(end)].allSatisfy({ $0 == old }) else { return 0 }
        try put32(a[3], old == 3 ? 4 : 2)
        try protect(start * page ..< end * page, a[2] == 4 ? 3 : 1)
        return 1
    }

    func read(_ address: Word, _ count: Word) throws -> Data {
        guard count <= maxImage, address <= Word.max - count else { throw HostError("invalid guest read") }
        var data = Data(count: Int(count))
        if count > 0 {
            try check(data.withUnsafeMutableBytes { cpu_read(cpu, address, $0.baseAddress, $0.count) })
        }
        return data
    }

    func write(_ address: Word, _ data: Data) throws {
        guard !data.isEmpty else { return }
        guard address <= Word.max - Word(data.count) else { throw HostError("invalid guest write") }
        let range = address ..< address + Word(data.count)
        // Unicorn's host writes bypass page permissions. Only the loader may initialize code.
        if deadline != 0 {
            guard !range.overlaps(Word(CPU_THUNKS) ..< Word(CPU_RETURN) + page),
                  !range.overlaps(Word(CPU_GDT) ..< Word(CPU_TEB)) else { throw HostError("protected guest write") }
            for library in extensions.images + [dependency].compactMap(\.self) where range.overlaps(library.base ..< library.base + aligned(Word(library.image.count))) {
                guard range.lowerBound >= library.base, library.sections.contains(where: {
                    $0.1 == 3 && library.base + $0.0.lowerBound <= range.lowerBound && range.upperBound <= library.base + $0.0.upperBound
                }) else { throw HostError("read-only dependency section") }
            }
            let part = range.clamped(to: base ..< base + size)
            if !part.isEmpty {
                let first = Int((part.lowerBound - base) / page)
                let end = Int(aligned(part.upperBound - base) / page)
                guard pages[first ..< end].allSatisfy({ $0 == 3 }) else { throw HostError("read-only guest section") }
            }
        }
        try check(data.withUnsafeBytes { cpu_write(cpu, address, $0.baseAddress, $0.count) })
    }

    func number(_ address: Word, _ width: Word = 4) throws -> Word {
        try read(address, width).number(0, width)
    }

    func put32(_ address: Word, _ value: Word) throws {
        try write(address, bytes(value, 4))
    }

    func stringBytes(_ address: Word, unit: Word = 1, limit: Word = maxFrame) throws -> Data {
        guard address <= Word.max - limit else { throw HostError("invalid string address") }
        var result = Data()
        var pos = address
        while pos < address + limit {
            let remaining = min(address + limit - pos, page - pos % page, 256)
            let data = try read(pos, max(unit, remaining - remaining % unit))
            for i in stride(from: 0, to: data.count, by: Int(unit)) where data[i] == 0 && (unit == 1 || data[i + 1] == 0) {
                result.append(data.prefix(i))
                return result
            }
            result.append(data)
            pos += Word(data.count)
        }
        throw HostError("unterminated Windows string")
    }

    func string(_ address: Word, wide: Bool) throws -> String {
        let data = try stringBytes(address, unit: wide ? 2 : 1, limit: wide ? 65536 : 260)
        guard let value = String(data: data, encoding: wide ? .utf16LittleEndian : sjis) else { throw HostError("invalid guest name") }
        return value
    }

    /// Small CRT objects share pages. Keep the requested size for HeapSize and response validation.
    private func heapSpan(_ count: Word) -> Word {
        (max(1, count) + 15) & ~15
    }

    func allocate(_ count: Word, virtual: Bool = false) throws -> Word {
        guard count <= maxImage, memory.count < 262_144 else { return 0 }
        let capacity = virtual ? aligned(max(1, count)) : count
        let length = heapSpan(capacity)
        func startAddress(_ range: Range<Word>) -> Word {
            virtual ? (range.lowerBound + 0xFFFF) & ~0xFFFF : range.lowerBound
        }
        guard let i = free.firstIndex(where: { startAddress($0) + length <= $0.upperBound }) else { return 0 }
        let range = free[i]
        let start = startAddress(range)
        if start + length == range.upperBound {
            free.remove(at: i)
        } else {
            free[i] = start + length ..< range.upperBound
        }
        if start > range.lowerBound {
            free.insert(range.lowerBound ..< start, at: i)
        }
        memory[start] = capacity
        try write(start, Data(count: Int(length)))
        return start
    }

    @discardableResult func release(_ address: Word) -> Word {
        guard reservations[address] == nil, let length = memory.removeValue(forKey: address) else { return address }
        var begin = address
        var end = address + heapSpan(length)
        var i = 0, high = free.count
        while i < high {
            let mid = (high + i) / 2
            if free[mid].lowerBound > address {
                high = mid
            } else {
                i = mid + 1
            }
        }
        if i < free.count, free[i].lowerBound == end {
            end = free.remove(at: i).upperBound
        }
        if i > 0, free[i - 1].upperBound == begin {
            i -= 1
            begin = free.remove(at: i).lowerBound
        }
        free.insert(begin ..< end, at: i)
        return 0
    }

    func copy(_ data: Data) throws -> Word {
        let address = try allocate(Word(data.count))
        guard address != 0 else { throw HostError("guest heap exhausted") }
        try write(address, data)
        return address
    }

    func thunk(_ library: String, _ name: String) throws -> Word {
        let key = library + "!" + name
        if let existing = thunks[key] {
            return existing
        }
        let label = key.prefix(192).map { $0.isLetter || $0.isNumber || "_.!@?#-".contains($0) ? $0 : "?" }
        let runtime = !wide && Self.runtimeLibraries.contains(library)
        guard let allowed = runtime ? Set<WinAPI>() : libraries[library] else { throw HostError("unsupported Windows dependency: " + String(label)) }
        let api = WinAPI(rawValue: name).flatMap { allowed.contains($0) ? $0 : nil }
        let address = Word(CPU_THUNKS) + Word(thunks.count) * 32
        guard address < CPU_RETURN else { throw HostError("too many Windows imports") }
        let code: Data
        if library == "ws2_32.dll", dependency != nil, let slots = Self.offlineSockets[name] {
            offlineImports[address] = name
            code = Data([0xC2, slots * 4, 0])
        } else if runtime, name == "_initterm_e" {
            // As _initterm, but stop and return the first nonzero constructor result.
            code = Data([0x56, 0x8B, 0x74, 0x24, 8, 0x31, 0xC0, 0x3B, 0x74, 0x24, 12, 0x73, 15,
                         0x8B, 0x06, 0x83, 0xC6, 4, 0x85, 0xC0, 0x74, 0xEF, 0xFF, 0xD0,
                         0x85, 0xC0, 0x74, 0xE9, 0x5E, 0xC3])
            callbackCode.formUnion(address ..< address + Word(code.count))
        } else if runtime, name == "_initterm" {
            // cdecl. Preserve ESI and call non-null guest constructors in [first, last).
            code = Data([0x56, 0x8B, 0x74, 0x24, 8, 0x3B, 0x74, 0x24, 12, 0x73, 13,
                         0x8B, 0x06, 0x83, 0xC6, 4, 0x85, 0xC0, 0x74, 0xF1,
                         0xFF, 0xD0, 0xEB, 0xED, 0x5E, 0xC3])
            callbackCode.formUnion(address ..< address + Word(code.count))
        } else if runtime {
            runtimeImports[address] = (library, name)
            if Self.floatingFunctions.contains(name) {
                // PE32 returns double in ST(0). Load it from guest scratch storage.
                if floatingResult == 0 {
                    floatingResult = try copy(Data(count: 8))
                }
                code = Data([0xDD, 0x05]) + bytes(floatingResult, 4) + Data([0xC3])
                callbackCode.formUnion((address + 1) ..< address + Word(code.count))
            } else {
                code = Data([0xC3])
            }
        } else if api == .EnumSystemLocalesA {
            // Invoke the guest callback once for ja-JP, then return TRUE.
            if wide {
                code = Data([0x48, 0x89, 0xC8, 0xB9]) + bytes(locale, 4) + Data([0x48, 0x83, 0xEC, 40, 0xFF, 0xD0, 0x48, 0x83, 0xC4, 40, 0xB8, 1, 0, 0, 0, 0xC3])
            } else {
                code = Data([0x8B, 0x44, 0x24, 4, 0x68]) + bytes(locale, 4) + Data([0xFF, 0xD0, 0xB8, 1, 0, 0, 0, 0xC2, 8, 0])
            }
            callbackCode.formUnion(address ..< address + Word(code.count))
        } else {
            // Single-thread critical sections have no observable return value.
            if api == .EnterCriticalSection || api == .LeaveCriticalSection {
                singleThreadReturns.insert(address)
            } else {
                imports[address] = (String(label), api)
            }
            code = wide ? Data([0xC3]) : Data([0xC2, UInt8(4 * (api?.slotCount(wide: wide) ?? 0)), 0])
        }
        try check(code.withUnsafeBytes { cpu_write(cpu, address, $0.baseAddress, $0.count) })
        thunks[key] = address
        return address
    }

    /// Resume the caller only after TLS callbacks and DllMain have run on the
    /// guest stack. This keeps the original instruction and time limits active.
    func attach(_ image: PEImage, argumentCount: Int) throws {
        var functions = image.callbacks
        if image.entry != 0 {
            functions.append(image.base + image.entry)
        }
        guard !functions.isEmpty else { return }
        let finish = try returnThunk("attach:" + String(image.base))
        attachReturns[finish] = (image.base, image.entry != 0)
        var frame = [UInt32(functions[0])]
        frame += [UInt32](repeating: 0, count: argumentCount)
        for (i, _) in functions.enumerated() {
            let next = i + 1 < functions.count ? functions[i + 1] : finish
            frame += [UInt32(next), UInt32(image.base), 1, 0]
        }
        try check(cpu_prepend_calls(cpu, frame, frame.count, argumentCount))
    }

    func saoriThunk(_ handle: Word, _ name: String) throws -> Word {
        try returnThunk("saori:\(handle):\(name)")
    }

    private func returnThunk(_ key: String) throws -> Word {
        if let existing = thunks[key] {
            return existing
        }
        let address = Word(CPU_THUNKS) + Word(thunks.count) * 32
        guard address < CPU_RETURN else { throw HostError("too many Windows imports") }
        // UKADOC exports use cdecl. The calling SHIORI removes the x86 arguments.
        var ret: UInt8 = 0xC3
        try check(cpu_write(cpu, address, &ret, 1))
        thunks[key] = address
        return address
    }

    private func dispatch(_ address: Word) throws {
        if callbackCode.contains(address) || singleThreadReturns.contains(address) {
            return
        }
        guard DispatchTime.now().uptimeNanoseconds < deadline else { throw HostError("Windows API execution timed out") }
        calls &+= 1
        if calls & 255 == 0 {
            try Self.checkFootprint()
        }
        func arguments(_ count: Int) throws -> [Word] {
            var values = [Word](repeating: 0, count: count)
            try check(cpu_args(cpu, &values, count))
            return values
        }
        if let (base, checkResult) = attachReturns[address] {
            var value: UInt32 = 0
            try check(cpu_eax(cpu, &value))
            guard !checkResult || value != 0 else { throw HostError("Lua extension rejected load") }
            try check(cpu_result(cpu, base))
            return
        }
        if let name = offlineImports[address], let slots = Self.offlineSockets[name] {
            try check(cpu_result(cpu, offlineSocket(name, arguments(Int(slots)))))
            return
        }
        if let (library, name) = runtimeImports[address] {
            try check(cpu_result(cpu, runtimeCall(library, name, arguments)))
            return
        }
        if imports[address] == nil, let result = try saori.invoke(address, caller: self, arguments: arguments) {
            try check(cpu_result(cpu, result))
            return
        }
        guard let (label, api) = imports[address] else { throw HostError("invalid import entry") }
        guard let api else { throw HostError("unsupported Windows API: " + label) }
        var args = try arguments(api.slotCount(wide: wide))
        // LARGE_INTEGER is passed by value in two consecutive x86 stack slots.
        if !wide, api == .SetFilePointerEx {
            let high = args.remove(at: 2)
            args[1] |= high << 32
        }
        try check(cpu_result(cpu, invoke(api, args)))
    }

    @discardableResult func call(_ address: Word, _ args: [Word] = [], timeout: Word = Word(CPU_TIMEOUT_US)) throws -> Word {
        var result: Word = 0
        deadline = DispatchTime.now().uptimeNanoseconds + timeout * 1000
        let status = cpu_call(cpu, address, args, args.count, timeout, &result)
        if let failure {
            throw failure
        }
        try check(status)
        do { try workers.step(in: self, deadline: deadline) }
        catch { throw failure ?? error }
        if let failure {
            throw failure
        }
        return result
    }

    func start(performLoad: Bool = true, loadingContent: Bool = false) throws {
        if let library = dependency, library.entry != 0, try call(library.base + library.entry, [library.base, 1, 0]) == 0 {
            throw HostError("Lua DllMain rejected load")
        }
        for callback in callbacks {
            try call(callback, [base, 1, 0])
        }
        if entry != 0, try call(base + entry, [base, 1, 0]) == 0 {
            throw HostError("DllMain rejected load")
        }
        guard performLoad, let load = exports["loadu"] ?? exports["load"] else { return }
        do {
            let path = try copy(Data((directory + "\0").utf8))
            guard try call(load, [path, Word(directory.utf8.count)], timeout: loadingContent ? 16_000_000 : 6_800_000) != 0 else {
                throw HostError("DLL rejected load")
            }
        } catch let error as HostError {
            guard dependency != nil, let unavailableExtension else { throw error }
            throw HostError("unsupported Windows dependency: Lua probed " + unavailableExtension + " (" + error.description + ")")
        }
    }

    func request(_ message: Data) throws -> Data {
        guard let request = exports["request"] else { throw HostError("missing DLL request export") }
        let input = try copy(message + Data([0]))
        let length = try copy(bytes(Word(message.count), 4))
        let result = try call(request, [input, length])
        let count = try number(length)
        release(length)
        if result == 0, count == 0 {
            return Data()
        }
        guard let capacity = memory[result], count <= maxFrame, count <= capacity else { throw HostError("invalid DLL response buffer") }
        defer { release(result) }
        return try read(result, count)
    }

    func close(performUnload: Bool = true) throws {
        if performUnload, let unload = exports["unload"] {
            try call(unload)
        }
        if entry != 0 {
            try call(base + entry, [base, 0, 0])
        }
        for callback in callbacks {
            try call(callback, [base, 0, 0])
        }
        workers.stop()
        for image in extensions.images.reversed() {
            if image.entry != 0 {
                try call(image.base + image.entry, [image.base, 0, 0])
            }
            for callback in image.callbacks {
                try call(callback, [image.base, 0, 0])
            }
        }
        if let library = dependency, library.entry != 0 {
            try call(library.base + library.entry, [library.base, 0, 0])
        }
        try saori.close()
    }
}
